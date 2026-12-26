"""Opt-in GTK test for an isolated graphical session and disposable keyring."""
import base64
import json
import os
import subprocess
import time
from pathlib import Path

if not os.environ.get("TW_BRIDGE") or os.environ.get("TW_ISOLATED_GTK") != "1":
    raise SystemExit("Run with the test driver in a disposable desktop session.")

from letters import Service, Trouble, arguments
from playback import Player
from recording import Recorder
from twogether import App, Gtk, GLib

class MutedPlayer(Player):
    # The UI and decoder are real, but PCM goes only to a test sink.
    received = 0

    def output(self, gst):
        sink = gst.ElementFactory.make("fakesink")
        sink.set_property("signal-handoffs", True)
        sink.set_property("sync", True)
        def handoff(_, data, pad):
            self.received += data.get_size()
        sink.connect("handoff", handoff)
        return sink


class ToneRecorder(Recorder):
    allow = False

    def source(self, gst):
        if not self.allow:
            return None
        tone = gst.ElementFactory.make("audiotestsrc")
        tone.set_property("is-live", True)
        tone.set_property("volume", 0.05)
        return tone


app = App()
app.recorder = ToneRecorder()
app.player = MutedPlayer()
app.vault.attributes = {"environment": "synthetic-ui-test"}
peer_api = Service()
mail = Path(os.environ["TW_BRIDGE"])
result = False
deadline = time.monotonic() + 78


def nodes(parent):
    yield parent
    child = parent.get_first_child()
    while child is not None:
        yield from nodes(child)
        child = child.get_next_sibling()


def all_of(cls):
    return [node for node in nodes(app.workspace) if isinstance(node, cls)]


def tap(title):
    item = next((b for b in all_of(Gtk.Button) if b.get_label() == title), None)
    assert item is not None and item.get_sensitive(), "Control unavailable on " + app.active_page
    item.emit("clicked")


def shown(fragment):
    return any(fragment in x.get_label() for x in all_of(Gtk.Label))


def capture(tag):
    # Only a private disposable Xvfb display is eligible for evidence.
    if os.environ.get("TW_XVFB_CAPTURE") and os.environ.get("DISPLAY") == ":47":
        dest = Path(os.environ["TW_XVFB_CAPTURE"])
        size = f"0,0,{app.win.get_width() + 10},{app.win.get_height() + 10}"
        subprocess.run(["scrot", "-o", "-a", size, str(dest / (tag + ".png"))],
                       check=True, timeout=3)


def token(address):
    return json.loads((mail / address).read_text())["token"]


def journey():
    yield
    assert app.safe and app.active_page == "welcome"
    capture("welcome")
    tap("Show me how")
    yield
    tap("Open both notes")
    yield
    tap("Get started")
    yield
    fields = all_of(Gtk.Entry)
    fields[0].set_text("Robin")
    fields[1].set_text("robin@example.test")
    tap("Send code")
    yield
    assert app.active_page == "code"
    all_of(Gtk.Entry)[0].set_text(token("robin@example.test"))
    tap("Continue")
    yield
    assert app.active_page == "pair", "Could not finish local registration"
    capture("pair")
    tap("Create an invitation")
    yield
    assert app.book.invite
    peer_api.state(app.book.session, "invite")
    app.refresh()
    yield
    assert app.book.invite is None and app.book.state["invitationId"]
    capture("replaced")
    tap("Replace previous code")
    yield
    assert app.book.invite and app.book.state["invitationId"] == app.book.invite["id"]
    partner = "finch@example.test"
    peer_api.request(partner)
    peer = peer_api.verify(partner, token(partner))
    peer_api.state(peer, "profile", name="Finch", zone="America/New_York")
    paired = peer_api.state(peer, "join", code=app.book.invite["code"])
    args = arguments(paired)
    app.refresh()
    yield
    assert app.active_page == "today"
    print("GTK signed in and paired across zones")
    capture("today-light")
    settings = Gtk.Settings.get_default()
    normal_font = settings.get_property("gtk-font-name")
    settings.set_property("gtk-font-name", "Sans 15")
    yield
    capture("today-large")
    settings.set_property("gtk-font-name", normal_font)
    yield
    tone = os.environ.get("TW_SYNTHETIC_AAC")
    if tone:
        start = "Record a voice note · 45 sec"
        tap(start)
        yield
        assert not app.recorder.active and app.message.get_visible() and not app.book.draft
        capture("no-microphone")
        app.recorder.allow = True
        tap(start)
        yield
        assert app.recorder.active
        tap("Cancel recording")
        yield
        assert not app.recorder.active and not app.book.draft
        for i in range(2):
            tap(start)
            for _ in range(18):
                yield
                if app.recorder.elapsed >= 2:
                    break
            assert app.recorder.elapsed >= 2
            capture("recording")
            app.send()
            assert not app.busy
            tap("Stop recording")
            for _ in range(13):
                yield
                if not app.recorder.active:
                    break
            assert app.book.draft and app.book.draft.get("clip")
            if i == 0:
                tap("Discard recording")
                yield
                assert not app.book.draft
        capture("preview")
        clip = app.book.draft["clip"]
        preview = f"Preview recording · 0:{clip['seconds']:02d}"
        tap(preview)
        for _ in range(14):
            yield
            if app.playing is None:
                break
        assert app.player.received > 0 and not app.playing
        app.player.received = 0
        print("GTK missing input, cancellation, discard, AAC capture and preview passed")
    all_of(Gtk.TextView)[0].get_buffer().set_text("Bread straight from the oven")
    yield
    yield
    saved = app.vault.read()
    assert saved and "Bread straight" in saved
    if tone:
        assert app.book.restore(saved).draft["clip"] == clip
    tap("Send my note")
    yield
    assert shown("Sent and sealed")
    capture("sealed")
    assert "Bread straight" not in json.dumps(peer_api.state(peer))
    assert not peer_api.history(peer, args["pair"])["memories"]
    assert "Bread straight" not in app.vault.read()
    print("GTK Secret Service draft restored then cleared. First answer remained locked.")
    if tone:
        try:
            peer_api.call(peer, "audio", pair=args["pair"], day=args["day"], speaker="theirs")
            raise AssertionError("A sealed recording became accessible")
        except Trouble as error:
            assert error.code == "locked"
    sent = clip["encoded"] if tone else None
    clip = {"audio": base64.b64encode(Path(tone).read_bytes()).decode("ascii")} if tone else {}
    peer_api.state(peer, "answer", **args, text="Warm cinnamon and apple", **clip)
    app.refresh()
    yield
    assert shown("Warm cinnamon") and shown("Bread straight")
    assert "Warm cinnamon" not in app.vault.read()
    capture("reveal-light")
    if tone:
        assert "audio" not in app.vault.read() and sent not in app.vault.read()
        heard = peer_api.audio(peer, args["pair"], peer_api.state(peer)["today"], "theirs")
        assert base64.b64encode(heard).decode("ascii") == sent
        if os.environ.get("TW_XVFB_CAPTURE") and os.environ.get("DISPLAY") == ":47":
            # Generated by ToneRecorder only. Useful for a second platform's decoder.
            with (Path(os.environ["TW_XVFB_CAPTURE"]) / "linux-tone.m4a").open("wb") as output:
                output.write(heard)
        print("GTK verified sealed denial and exact partner bytes after the second answer")
        tap("Play Finch’s voice note")
        for _ in range(12):
            yield
            if app.player.received > 0 and app.playing is None:
                break
        assert app.player.received > 0 and app.playing is None and app.player.pipeline is None
        print("GTK decoded authenticated AAC into an isolated PCM test sink.")
        tap("Play Finch’s voice note")
        yield
        assert app.playing
        capture("playing")
        tap("Stop playback")
        yield
        assert app.playing is None and app.player.pipeline is None
    tap("Favourite")
    yield
    tap("Memories")
    yield
    assert shown("Warm cinnamon")
    search = all_of(Gtk.SearchEntry)[0]
    search.set_text("cinnamon")
    tap("Search")
    yield
    assert shown("Bread straight")
    capture("memories-light")
    tap("Our Sunday Letter")
    yield
    assert app.active_page == "sunday" and "Bread straight" in app.week_text
    assert "Warm cinnamon" not in app.week_text
    capture("sunday-light")
    all_of(Gtk.TextView)[0].get_buffer().set_text("A letter from the kitchen")
    tap("Review for sharing")
    yield
    assert shown("Review before sharing") and shown("A letter from the kitchen")
    yield
    record = app.book.restore(app.vault.read())
    assert "Warm cinnamon" not in app.vault.read()
    assert record.state == {}  # no revealed snapshot restored offline
    record.apply(peer_api.state(app.book.session))
    assert record.saved_week(app.week_page) == "A letter from the kitchen"
    capture("review-light")
    tap("Back to editing")
    yield
    assert app.week_text == "A letter from the kitchen"
    tap("Last week")
    yield
    assert shown("Which day")
    tap("This week")
    yield
    assert app.week_text == "A letter from the kitchen"
    tap("Back to memories")
    yield
    print("GTK Sunday Letter included own words, retained a private edit and stopped at review.")
    tap("Us")
    yield
    capture("us-light")
    tap("Plan a visit")
    yield
    assert all_of(Gtk.Calendar)
    capture("visit-picker")
    tap("Save for both")
    yield
    assert app.active_page == "us" and app.book.state["pair"]["visit"] == args["day"]
    assert peer_api.state(peer)["pair"]["visit"] == args["day"]
    capture("visit-shared")
    tap("Read questions in Spanish")
    yield
    assert "¿" in app.book.state["today"]["question"] and "¿" not in peer_api.state(peer)["today"]["question"]
    tap("Read questions in English")
    yield
    print("GTK shared visit calendar and independent question language passed.")
    all_of(Gtk.DropDown)[0].set_selected(2)
    yield
    tap("Today")
    yield
    capture("reveal-dark")
    tap("Memories")
    yield
    capture("memories-dark")
    tap("Us")
    yield
    capture("us-dark")
    tap("Memories")
    yield
    print("GTK mutual reveal, favourite, history search, navigation and theme passed.")
    prior = app.book.state["today"]
    peer_api.state(peer, "unpair", pair=args["pair"], confirm=peer["user"]["id"])
    if tone:
        try:
            peer_api.audio(app.book.session, args["pair"], prior, "theirs")
            raise AssertionError("Stale playback accessible")
        except Trouble as error:
            assert error.code == "pair_changed"
    app.refresh()
    yield
    assert not app.week_page and not app.week_text and not app.book.weekly
    assert "A letter from the kitchen" not in app.vault.read()
    assert app.active_page == "pair" and not app.memories and not shown("Warm cinnamon")
    tap("Sign out")
    yield
    assert app.active_page == "welcome"
    assert app.vault.read() is None
    peer_api.logout(peer)
    print("GTK unpair, dismissal of old history and sign-out passed.")


steps = journey()
def advance():
    global result
    try:
        if time.monotonic() >= deadline:
            raise TimeoutError("GTK test deadline")
        if app.busy or app.checking or app.win is None:
            return GLib.SOURCE_CONTINUE
        next(steps)
        return GLib.SOURCE_CONTINUE
    except StopIteration:
        result = True
    except Exception as error:
        # Never print the entered code, session or response.
        tb = error.__traceback__
        while tb.tb_next:
            tb = tb.tb_next
        print("GTK failure", type(error).__name__, "at", Path(tb.tb_frame.f_code.co_filename).name,
              tb.tb_lineno, "page", app.active_page, "message visible", app.message.get_visible())
    if app.win:
        app.win.close()
    else:
        app.quit()
    return GLib.SOURCE_REMOVE


GLib.timeout_add(380, advance)
app.run([])
if not result:
    raise SystemExit(1)
