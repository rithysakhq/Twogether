# Twogether for Linux

Requires Linux with GTK 4.10 or newer, Python 3.10+, PyGObject, the GTK and Secret introspection bindings, and an unlocked desktop Secret Service collection. The app uses GTK widgets and a local development connection. If the keyring is unavailable, Twogether warns you and keeps the session in memory. It never writes a plaintext credential file.

Start the [synthetic service](../backend/README.md). From the repository root, run `python3 -B linux/twogether.py`. Use Ctrl+1, Ctrl+2 and Ctrl+3 for navigation, Ctrl+Enter to send and Ctrl+R to refresh. An invitation only goes to your clipboard if you choose Copy. Export writes an unencrypted owner-only JSON file after confirmation. This is a development package only.

## Validation

```sh
python3 -B -m unittest discover -s linux -v
# Stop any manual Twogether service before the next two commands.
node tools/check-desktop.mjs --linux
# Only inside a dedicated disposable desktop or VM with its own unlocked keyring
TW_ISOLATED_GTK=1 node tools/check-desktop.mjs --gtk
```

The last check uses real GTK controls and a temporary test keyring entry. A standalone headless session can use Xvfb, Cairo, a new session bus and a disposable GNOME Keyring. Give the session a private runtime directory and keep the same synthetic mailbox for both clients. Do not point test processes at a personal keyring. The test requires a display. Captures are opt-in with a dedicated virtual display at :47 and an existing private directory in TW_XVFB_CAPTURE.

## Packaging

Stage into a new directory. No system installation or root privileges are required.

```sh
stage="$(mktemp -d)"
make -C linux install PREFIX=/usr DESTDIR="$stage"
tar -C "$stage" -czf "$stage/Twogether-linux.tar.gz" usr
"$stage/usr/bin/twogether"
```

Package the staged usr tree with the dependencies above. The desktop entry expects twogether on PATH. Keep the installed program, CSS, mark, icon and desktop file together. No web engine, Java runtime or npm dependency is required by the desktop UI.
