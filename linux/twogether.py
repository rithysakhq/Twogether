#!/usr/bin/env python3
"""Twogether for GTK 4. Synthetic development build only."""
from __future__ import annotations

import sys
import time
from concurrent.futures import ThreadPoolExecutor

from letters import Journal, Service, Trouble, arguments, live_invite, local_time, local_zone
from keyring_store import Vault
from playback import Player
from recording import Recorder
from stationery import Gtk, Paper, ReadingColumn, action, box, inset, label, mark
from pages import Pages
from gi.repository import Gio, GLib


class App(Gtk.Application, Pages):
    def __init__(self):
        super().__init__(application_id="app.twogether.Letters.Local")
        self.api, self.book, self.vault = Service(), Journal(), Vault()
        self.pool = ThreadPoolExecutor(max_workers=1, thread_name_prefix="Letters")
        self.recorder = Recorder()
        self.player, self.playing, self.play_id = Player(), None, 0
        self.safe = True
        self.active_page = "welcome"
        self.name = self.email = self.query = ""
        self.memories = []
        self.more = None
        self.only_stars = False
        self.week_page, self.week_choice, self.week_text, self.week_review = None, "this", "", False
        self.busy = self.checking = self.closed = self.offline = False
        self.generation = self.save_source = self.search_id = 0
        self.last_check = 0.0
        self.win = None

    def do_activate(self):
        if self.win is not None:
            self.win.present()
            return
        self.theme = Paper()
        self.win = Gtk.ApplicationWindow(application=self, title="Twogether")
        self.win.set_default_size(940, 760)
        self.win.set_size_request(420, 430)
        self.win.add_css_class("letters")
        self.win.connect("close-request", self.close)
        self.win.connect("notify::is-active", self.activity_changed)
        self.shell = box(gap=0)
        self.win.set_child(self.shell)
        header = Gtk.HeaderBar()
        heading = Gtk.Label(label="Twogether")
        heading.add_css_class("wordmark")
        heading.set_single_line_mode(True)
        header.set_title_widget(heading)
        self.refresh_button = action("Refresh", self.refresh)
        header.pack_end(self.refresh_button)
        self.spinner = Gtk.Spinner()
        header.pack_start(self.spinner)
        self.win.set_titlebar(header)
        self.message = label("", "message")
        self.message.set_visible(False)
        self.shell.append(self.message)
        self.workspace = box(horizontal=True, gap=0)
        self.workspace.set_vexpand(True)
        self.shell.append(self.workspace)
        self.workspace.append(inset(label("Opening your notes…", "hint"), 32))
        for i, name in enumerate(["today", "memories", "us"], 1):
            self.shortcut(name, f"<Control>{i}", lambda page=name: self.goto(page))
        self.shortcut("refresh", "<Control>r", self.refresh)
        self.shortcut("submit", "<Control>Return", self.send)
        self.win.present()
        self.perform(self.vault.read, self.restored, on_error=self.storage_unavailable)
        GLib.timeout_add_seconds(1, self.tick)

    def shortcut(self, name, key, callback):
        item = Gio.SimpleAction.new(name, None)
        item.connect("activate", lambda *_: callback())
        self.add_action(item)
        self.set_accels_for_action("app." + name, [key])

    def close(self, *_):
        self.recorder.cancel()
        self.stop_playback()
        self.closed = True
        if self.save_source:
            GLib.source_remove(self.save_source)
            self.save_source = 0
            self.persist()
        self.pool.shutdown(wait=False)
        return False

    def activity_changed(self, *_):
        if self.win.is_active():
            self.refresh()
        else:
            if self.recorder.active:
                self.recorder.cancel()
                self.render()
                self.notice("Recording cancelled when you left the window. Your text is here.")
            self.stop_playback()
            if self.save_source:
                self.save()

    def tick(self):
        if self.closed:
            return GLib.SOURCE_REMOVE
        if self.book.invite and not live_invite(self.book.invite):
            self.book.invite = None
            self.persist()
            if self.active_page == "pair":
                self.render()
                self.notice("That invitation expired. Create a fresh one when you’re ready.")
        if self.win.is_active() and self.book.session:
            day = self.book.state.get("today", {})
            interval = 7 if self.offline else 1 if not day or day["state"] == "waiting" else 12
            if time.monotonic() - self.last_check >= interval:
                self.refresh()
        return GLib.SOURCE_CONTINUE

    def notice(self, text=""):
        self.message.set_text(text)
        self.message.set_visible(bool(text))

    def perform(self, operation, success, *, quiet=False, on_error=None):
        """Serialize writes. A late read can never restore a signed-out account."""
        if self.closed or self.busy or (quiet and self.checking):
            return
        if quiet:
            self.checking = True
        else:
            self.busy = True
            self.generation += 1
            self.workspace.set_sensitive(False)
            self.spinner.start()
            self.notice()
        generation = self.generation

        def deliver(future):
            if self.closed:
                return GLib.SOURCE_REMOVE
            if quiet:
                self.checking = False
            else:
                self.busy = False
                self.workspace.set_sensitive(True)
                self.spinner.stop()
            if generation != self.generation:
                return GLib.SOURCE_REMOVE
            try:
                success(future.result())
            except Trouble as error:
                (on_error or self.failed)(error)
            except (KeyError, ValueError, AttributeError, TypeError):
                self.failed(Trouble("invalid"))
            return GLib.SOURCE_REMOVE

        self.pool.submit(operation).add_done_callback(lambda result: GLib.idle_add(deliver, result))

    def failed(self, error):
        if error.code == "signed_out":
            self.clear()
        elif error.code == "offline":
            self.offline = True
            if self.book.session and not self.book.state:
                self.navigate("reconnect")
        elif error.code in {"day_changed", "pair_changed", "already_sent", "already_paired", "visit_changed", "invite_changed"}:
            self.refresh()
        self.notice(str(error))

    def storage_unavailable(self, error):
        self.safe = False
        self.render()
        self.notice(str(error))

    def restored(self, data):
        if data:
            self.book = Journal.restore(data)
        if self.book.session:
            self.active_page = "today" if self.book.state else "reconnect"
            self.refresh()
        self.render()

    def save(self):
        if self.save_source:
            GLib.source_remove(self.save_source)
            self.save_source = 0
        self.persist()

    def save_later(self):
        if self.save_source:
            GLib.source_remove(self.save_source)
        def run():
            self.save_source = 0
            self.persist()
            return GLib.SOURCE_REMOVE
        self.save_source = GLib.timeout_add(240, run)

    def persist(self):
        if not self.safe:
            return
        payload = self.book.serialize() if self.book.session else None
        def done(future):
            if future.exception() is not None and not self.closed:
                GLib.idle_add(self.warn_storage)
        self.pool.submit(self.vault.write, payload).add_done_callback(done)

    def warn_storage(self):
        self.safe = False
        self.notice("Couldn’t update the keyring. This session is in memory. Check your keyring before leaving.")
        return GLib.SOURCE_REMOVE

    def refresh(self, manual=False):
        if self.busy or self.checking or not self.book.session or self.closed:
            return
        self.last_check = time.monotonic()
        account = self.book.session
        self.perform(lambda: self.api.state(account), lambda value: self.receive(value, quiet=True), quiet=True)

    def receive(self, value, quiet=False):
        previous = self.book.state
        previous_id = previous.get("pair", {}).get("id")
        previous_invite = self.book.invite
        self.book.apply(value)
        if self.offline:
            self.notice()
        self.offline = False
        self.last_check = time.monotonic()
        if quiet and previous == value and self.book.invite == previous_invite:
            return
        new_id = value.get("pair", {}).get("id")
        if (new_id != previous_id or
                previous.get("me", {}).get("language") != value["me"].get("language")):
            self.clear_history()
        self.persist()
        if not value["me"]["name"]:
            self.navigate("profile")
        elif not new_id:
            if not quiet or self.active_page not in ("join", "pair", "preview", "account"):
                self.navigate("pair")
            elif self.active_page == "pair" and (self.book.invite != previous_invite or
                    previous.get("invitationId") != value.get("invitationId")):
                self.render()
        elif new_id != previous_id or self.active_page not in ("today", "memories", "us", "sunday", "visit"):
            self.navigate("today")
        elif self.active_page == "memories":
            self.history()
        elif self.active_page == "visit":
            if not quiet:
                self.navigate("us")
        elif self.active_page == "sunday" and self.week_page is None:
            self.goto("memories")
        elif (self.active_page not in ("us", "sunday") or not quiet or
              (self.active_page == "us" and previous.get("pair", {}).get("visit") != value["pair"].get("visit"))):
            self.render()

    def request_mail(self, email, name):
        if self.busy:
            return
        self.email, self.name = email.strip().lower(), name.strip()
        destination = self.email
        self.perform(lambda: self.api.request(destination), lambda _: self.navigate("code"))

    def verify(self, token):
        address = self.email
        def verified(account):
            self.email = ""
            self.book = Journal(session=account)
            self.persist()
            def initial(value):
                if not value["me"]["name"] and self.name:
                    self.book.apply(value)
                    self.navigate("profile")
                    self.change("profile", name=self.name, zone=local_zone())
                else:
                    self.receive(value)
            self.perform(lambda: self.api.state(account), initial)
        self.perform(lambda: self.api.verify(address, token.strip()), verified)

    def change(self, op, **args):
        if self.busy or not self.book.session:
            return
        account = self.book.session
        if op in ("invite", "cancelInvite"):
            args["expected"] = self.book.state.get("invitationId", "")

        def received(value):
            if op == "cancelInvite":
                self.book.invite = None
            self.receive(value)
        self.perform(lambda: self.api.state(account, op, **args), received)

    def send(self):
        draft = self.book.draft
        if (self.active_page != "today" or self.busy or self.recorder.active or not draft
                or not (draft["text"].strip() or draft.get("clip"))
                or len(draft["text"]) > 1500 or self.book.state.get("today", {}).get("state") != "open"):
            return
        self.book.edit(draft["text"], pending=True)
        self.save()
        self.render()
        clip = {"audio": draft["clip"]["encoded"]} if draft.get("clip") else {}
        self.change("answer", **arguments(self.book.state), text=draft["text"], **clip)

    def clear_history(self):
        self.week_page, self.week_choice, self.week_text, self.week_review = None, "this", "", False
        self.memories, self.more, self.query, self.only_stars = [], None, "", False
        self.search_id += 1

    def history(self, more=False):
        if self.busy or not self.book.state.get("pair"):
            return
        account = self.book.session
        pair = self.book.state["pair"]["id"]
        self.search_id += 1
        stamp = self.search_id
        params = (account, pair, self.query, self.only_stars, self.more if more else None)
        def received(page):
            if stamp == self.search_id and self.active_page == "memories":
                self.memories = (self.memories if more else []) + page["memories"]
                self.more = page.get("next")
                self.render()
        self.perform(lambda: self.api.history(*params), received)

    def clear(self):
        self.generation += 1
        self.book = Journal()
        self.name = self.email = ""
        self.offline = False
        self.clear_history()
        self.save()
        self.navigate("welcome")

    def sign_out(self):
        if self.busy:
            return
        session = self.book.session
        self.clear()
        if session:
            def revoke():
                try:
                    self.api.logout(session)
                except Trouble:
                    GLib.idle_add(self.notice, "Signed out here. The offline server session expires automatically.")
            self.pool.submit(revoke)

    def delete(self):
        account = self.book.session
        args = dict(confirm=account["user"]["id"])
        if self.book.state.get("pair"):
            args["pair"] = self.book.state["pair"]["id"]
        def removed(result):
            if result.get("deleted") is not True:
                raise Trouble("invalid")
            self.clear()
        self.perform(lambda: self.api.call(account, "delete", **args), removed)

    def navigate(self, page):
        if self.busy:
            return
        self.active_page = page
        self.notice()
        self.render()

    def goto(self, page):
        if not self.busy and self.book.state.get("pair"):
            self.navigate(page)
            if page == "memories":
                self.history()

    def render(self):
        self.recorder.cancel()
        self.stop_playback()
        # Release the old editor before detaching it from the focus chain.
        focus = self.win.get_focus()
        if focus and focus.is_ancestor(self.workspace):
            self.win.set_focus(None)
        while child := self.workspace.get_first_child():
            self.workspace.remove(child)
        self.refresh_button.set_visible(bool(self.book.session))
        if self.book.state.get("pair"):
            rail = box(style="rail", gap=10)
            rail.append(mark())
            group = None
            for page in ("today", "memories", "us"):
                control = Gtk.ToggleButton(label=page.title())
                if group:
                    control.set_group(group)
                group = control
                control.add_css_class("flat")
                control.set_active(page == self.active_page or (page == "memories" and self.active_page == "sunday"))
                control.connect("clicked", lambda _, to=page: self.goto(to))
                rail.append(control)
            self.workspace.append(rail)
        scroll = Gtk.ScrolledWindow(hexpand=True, vexpand=True)
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        inner = inset(box(gap=18), 24)
        inner.set_halign(Gtk.Align.CENTER)
        if not self.book.state.get("pair"):
            inner.set_valign(Gtk.Align.CENTER)
        self.compose(inner)
        if self.active_page == "today":
            inner.set_halign(Gtk.Align.FILL)
            column = box()
            column.append(inner)
            column.set_layout_manager(ReadingColumn())
            scroll.set_child(column)
        else:
            scroll.set_child(inner)
        self.workspace.append(scroll)


if __name__ == "__main__":
    raise SystemExit(App().run(sys.argv))
