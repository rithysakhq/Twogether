"""Small, strictly loopback-only adapter for the synthetic development service."""
from __future__ import annotations

import base64
import http.client
import json
import os
import re
from dataclasses import dataclass, field
from datetime import date, datetime, timezone
from pathlib import Path
from typing import Any

Document = dict[str, Any]


class Trouble(Exception):
    messages = {
        "offline": "You’re offline. Keep writing and try again when you’re connected.",
        "signed_out": "Your session has ended. Sign in again with a fresh code.",
        "local_email": "For this local build use an address ending in @example.test.",
        "invalid_code": "That code didn’t work. Check the six digits or request another.",
        "name_required": "Use a first name of up to 48 characters.",
        "slow_down": "Too many tries. Give it a little time and try again.",
        "invite_changed": "Your invitation changed on another device. Check the latest one before trying again.",
        "expired": "That invitation has expired or been used. Ask for a new one.",
        "self": "This code is yours. Send it to your partner.",
        "already_paired": "One of you is already paired.",
        "pair_changed": "Your pairing has changed. Check your connection.",
        "day_changed": "A new day has started. Your note wasn’t sent to a different question.",
        "already_sent": "A note was already delivered for this question.",
        "skip_closed": "One of you has already sent a note.",
        "timezone": "Choose an IANA time zone such as Australia/Brisbane or UTC.",
        "length": "Write up to 1,500 characters.",
        "export": "Choose a new file in a writable folder on this computer.",
        "visit_changed": "The date changed on another device. Check the current plan and try again.",
        "visit_date": "Choose today or a future date in your shared calendar.",
        "microphone": "Couldn’t save a voice note. Check microphone access and AAC support, record for at least a second, or write instead.",
        "audio": "That recording couldn’t be played. Check your sound output and installed AAC codecs.",
        "locked": "Both of you need to answer before listening.",
        "storage": "Your keyring isn’t available. Unlock it or continue in memory for this session.",
    }

    def __init__(self, code: str):
        self.code = code
        super().__init__(self.messages.get(code, "That didn’t work. Try again in a moment."))


def local_zone() -> str:
    try:
        zone = str(Path("/etc/localtime").resolve(strict=True)).partition("/zoneinfo/")[2]
        if "/" in zone and not zone.startswith(("posix/", "right/")):
            return zone
    except OSError:
        pass
    return "UTC"


def local_time(value: str) -> datetime:
    return datetime.fromisoformat(value.replace("Z", "+00:00")).astimezone()


def unlocked(day: Document) -> bool:
    return (day.get("state") == "revealed" and isinstance(day.get("mine"), dict)
            and isinstance(day.get("theirs"), dict))


def consistent(day: Document) -> bool:
    if day.get("state") == "revealed":
        return unlocked(day)
    if day.get("theirs") is not None or day.get("favourite"):
        return False
    if day.get("state") == "waiting":
        return isinstance(day.get("mine"), dict)
    return day.get("state") in ("open", "skipped") and day.get("mine") is None


def validate(session: Document, value: Document) -> Document:
    try:
        if session["user"]["id"] != value["me"]["id"]:
            raise Trouble("invalid")
        day = value.get("today")
        if (value.get("pair") is None) != (day is None) or (day is not None and not consistent(day)):
            raise Trouble("invalid")
        return value
    except (KeyError, TypeError, AttributeError):
        raise Trouble("invalid") from None


def key(value: Document) -> Document | None:
    if not value.get("pair") or not value.get("today"):
        return None
    return dict(person=value["me"]["id"], pair=value["pair"]["id"],
                day=value["today"]["id"], prompt=value["today"]["prompt"])


def arguments(value: Document) -> Document:
    current = key(value)
    if current is None:
        raise Trouble("pair_changed")
    current.pop("person")
    return current


def live_invite(invite: Document | None) -> Document | None:
    if invite and local_time(invite["expires"]) > datetime.now(timezone.utc):
        return invite
    return None


def valid_audio(data: bytes) -> bool:
    return 16 <= len(data) <= 524288 and data[4:8] == b"ftyp"


def decode_audio(encoded: str) -> bytes:
    try:
        if not isinstance(encoded, str) or len(encoded) > 699052:
            raise Trouble("audio")
        data = base64.b64decode(encoded, validate=True)
    except (TypeError, ValueError):
        raise Trouble("audio") from None
    if not valid_audio(data):
        raise Trouble("audio")
    return data


@dataclass(repr=False)
class Journal:
    session: Document = field(default_factory=dict)
    state: Document = field(default_factory=dict)
    invite: Document | None = None
    draft: Document | None = None
    weekly: list[Document] = field(default_factory=list)

    def _week_key(self, page: Document) -> Document:
        user = self.session["user"]["id"]
        pair = self.state.get("pair", {}).get("id")
        if not pair or page.get("author") != user or page.get("pairId") != pair:
            raise Trouble("pair_changed")
        return dict(author=user, pair=pair, ending=page["ending"],
                    days=[item["day"] for item in page["entries"]])

    def saved_week(self, page: Document) -> str | None:
        # Require a fresh server page before resolving a protected edit.
        identity = self._week_key(page)
        self.weekly = [row for row in self.weekly
                       if row["key"]["ending"] != page["ending"] or row["key"] == identity]
        return next((row["text"] for row in self.weekly if row["key"] == identity), None)

    def edit_week(self, page: Document, text: str | None) -> None:
        identity = self._week_key(page)
        if not identity["days"] or (text is not None and len(text) > 24000):
            raise Trouble("invalid")
        self.weekly = [row for row in self.weekly if row["key"]["ending"] != page["ending"]]
        if text is not None:
            self.weekly.insert(0, dict(key=identity, text=text))
            del self.weekly[2:]

    def apply(self, result: Document) -> None:
        self.state = validate(self.session, result)
        pair = result.get("pair", {}).get("id")
        self.weekly = [row for row in self.weekly if pair and row["key"]["pair"] == pair
                       and row["key"]["author"] == self.session["user"]["id"]]
        if result.get("pair"):
            self.invite = None
        else:
            previous = self.invite
            if previous and (not previous.get("id") or previous["id"] != result.get("invitationId")):
                previous = None
            self.invite = live_invite(result.get("invite") or previous)
        if (result.get("today", {}).get("state") != "open"
                or (self.draft and self.draft["key"] != key(result))):
            self.draft = None

    def edit(self, text: str, pending: bool = False) -> None:
        if self.state.get("today", {}).get("state") == "open":
            clip = (self.draft or {}).get("clip")
            self.draft = dict(key=key(self.state), text=text, pending=pending) if text or clip else None
            if clip:
                self.draft["clip"] = clip

    def attach(self, data: bytes | None, seconds: int = 0) -> None:
        if self.state.get("today", {}).get("state") != "open":
            raise Trouble("day_changed")
        if data is not None and (not valid_audio(data) or type(seconds) is not int or not 1 <= seconds <= 45):
            raise Trouble("audio")
        draft = self.draft or dict(key=key(self.state), text="")
        draft.pop("clip", None)
        if data is not None:
            draft["clip"] = dict(encoded=base64.b64encode(data).decode("ascii"), seconds=seconds)
        draft["pending"] = False
        self.draft = draft if data is not None or draft["text"] else None

    def serialize(self) -> str:
        # A cached prompt can open offline. Weekly edits are accessible only
        # after a fresh authorised history response with matching favourite dates.
        prompt = None
        if self.state and validate(self.session, self.state).get("today", {}).get("state") == "open":
            prompt = {k: self.state[k] for k in ("me", "pair", "today")}
        draft = self.draft if prompt and self.draft and self.draft["key"] == key(prompt) else None
        return json.dumps(dict(session=self.session, state=prompt, weekly=self.weekly,
                               invite=self.invite if not self.state.get("pair") else None, draft=draft),
                          ensure_ascii=False)

    @classmethod
    def restore(cls, data: str) -> Journal:
        try:
            record = json.loads(data)
            journal = cls(session=record["session"], invite=live_invite(record["invite"]))
            for row in record.get("weekly", [])[:2]:
                identity, text = row["key"], row["text"]
                if (identity["author"] != journal.session["user"]["id"] or not identity["pair"]
                        or not isinstance(text, str) or len(text) > 24000
                        or not isinstance(identity["days"], list) or not 1 <= len(identity["days"]) <= 7):
                    raise Trouble("storage")
                safe = {k: identity[k] for k in ("author", "pair", "ending", "days")}
                journal.weekly.append(dict(key=safe, text=text))
            if record.get("state") and record["state"]["today"]["state"] == "open":
                journal.draft = record.get("draft")
                journal.apply(record["state"])
                clip = (journal.draft or {}).get("clip")
                if clip:
                    decode_audio(clip["encoded"])
                    if type(clip["seconds"]) is not int or not 1 <= clip["seconds"] <= 45:
                        raise Trouble("storage")
            return journal
        except (KeyError, ValueError, TypeError, AttributeError):
            raise Trouble("storage") from None


def personal_entries(value: Document) -> list[Document]:
    if not isinstance(value.get("entries"), list):
        raise Trouble("invalid")
    entries = []
    for item in value["entries"]:
        if (not isinstance(item, dict) or not isinstance(item.get("voice"), bool)
                or not all(isinstance(item.get(k), str) for k in ("day", "question", "text"))):
            raise Trouble("invalid")
        entries.append({k: item[k] for k in ("day", "question", "text", "voice")})
    return entries


def weekly_letter(value: Document, author: str, pair: str) -> Document:
    if value.get("author") != author or value.get("pairId") != pair:
        raise Trouble("invalid")
    entries = personal_entries(value)
    try:
        ending = date.fromisoformat(value["ending"])
        if ending.isoweekday() != 7 or len(entries) > 7:
            raise Trouble("invalid")
        last = date.min
        for item in entries:
            day = date.fromisoformat(item["day"])
            if (day <= last or not 0 <= (ending - day).days <= 6 or not item["question"]
                    or not (item["text"] or item["voice"])):
                raise Trouble("invalid")
            last = day
    except (KeyError, TypeError, ValueError):
        raise Trouble("invalid") from None
    return dict(author=author, pairId=pair, ending=ending.isoformat(), entries=entries)


def compose_week(page: Document, me: str, partner: str) -> str:
    if not page["entries"]:
        return ""
    paragraphs = [f"Dear {partner},", "Here’s what I want to remember from our week."]
    for item in page["entries"]:
        text = item["text"] or "I left this answer in a voice note."
        paragraphs.append(f"“{item['question']}”\n{text}")
    paragraphs.append(f"Until our next hello,\n{me}")
    return "\n\n".join(paragraphs)


def write_export(path: str, value: Document) -> None:
    if (type(value.get("version")) is not int or value["version"] != 1
            or not all(isinstance(value.get(k), str) for k in ("name", "zone"))):
        raise Trouble("invalid")
    output = dict(version=1, name=value["name"], zone=value["zone"], entries=personal_entries(value))
    write_letter(path, json.dumps(output, indent=2, ensure_ascii=False))


def write_letter(path: str, text: str) -> None:
    if not path:
        raise Trouble("export")
    # A new, owner-readable local file only. Never follow or overwrite a symlink.
    try:
        descriptor = os.open(path, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
        with os.fdopen(descriptor, "w", encoding="utf-8") as file:
            file.write(text)
    except OSError:
        raise Trouble("export") from None


class Service:
    def _post(self, path: str, data: Document, session: Document | None = None) -> Document:
        # HTTPConnection bypasses system proxies and never follows redirects.
        conn = http.client.HTTPConnection("127.0.0.1", 47832, timeout=7)
        headers = {"Content-Type": "application/json", "Cache-Control": "no-store"}
        if session:
            headers["Authorization"] = "Bearer " + session["access_token"]
        try:
            conn.request("POST", path, json.dumps(data).encode("utf-8"), headers)
            response = conn.getresponse()
            if response.status == 401:
                raise Trouble("signed_out")
            result = json.loads(response.read(2_000_000))
            if not isinstance(result, dict):
                raise Trouble("invalid")
            if "error" in result:
                raise Trouble(result["error"])
            if response.status != 200:
                raise Trouble("invalid")
            return result
        except (OSError, http.client.HTTPException):
            raise Trouble("offline") from None
        except (ValueError, KeyError, TypeError):
            raise Trouble("invalid") from None
        finally:
            conn.close()

    def request(self, email: str) -> None:
        if not re.fullmatch(r"[a-z0-9._+-]+@example\.test", email):
            raise Trouble("local_email")
        self._post("/auth/v1/otp", dict(email=email))

    def verify(self, email: str, code: str) -> Document:
        return self._post("/auth/v1/verify", dict(email=email, token=code, type="email"))

    def logout(self, session: Document) -> None:
        self._post("/auth/v1/logout", {}, session)

    def call(self, session: Document, op: str, **args: Any) -> Document:
        return self._post("/rest/v1/rpc/together_v1", dict(op=op, arg=args), session)

    def state(self, session: Document, op: str = "state", **args: Any) -> Document:
        return validate(session, self.call(session, op, **args))

    def audio(self, session: Document, pair: str, day: Document, speaker: str) -> bytes:
        if speaker not in ("mine", "theirs") or not unlocked(day) or not day[speaker].get("voice"):
            raise Trouble("locked")
        response = self.call(session, "audio", pair=pair, day=day["id"], speaker=speaker)
        return decode_audio(response.get("audio"))

    def sunday(self, session: Document, pair: str, week: str) -> Document:
        response = self.call(session, "history", pair=pair, sunday=week)
        return weekly_letter(response, session["user"]["id"], pair)

    def history(self, session: Document, pair: str, query: str = "",
                favourites: bool = False, before: str | None = None) -> Document:
        page = self.call(session, "history", pair=pair, query=query, favourites=favourites, before=before)
        if page.get("pairId") != pair or not all(unlocked(d) for d in page.get("memories", [dict()])):
            raise Trouble("invalid")
        return page
