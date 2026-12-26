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

## Audio and letters

For replay install GStreamer 1.0 with introspection bindings, base, good, bad and libav plug-ins. Verify availability of appsrc, qtdemux, aacparse, avdec_aac, audioconvert, audioresample and autoaudiosink in your distribution. Playback requests a fresh authenticated clip for a revealed day and pushes a bounded byte buffer through [GStreamer appsrc](https://gstreamer.freedesktop.org/documentation/app/appsrc.html). Stop, loss of focus, navigation or completion clears the pipeline. Text works without the optional decoder.

Recording needs a working PulseAudio input (including PipeWire's PulseAudio support) or the PipeWire source plugin, plus avenc_aac, aacparse, [mp4mux](https://gstreamer.freedesktop.org/documentation/isomp4/mp4mux.html) and [appsink](https://gstreamer.freedesktop.org/documentation/app/appsink.html). Microphone capture only starts on request. Audio runs in memory for up to 45 seconds and is attached to the private, day-bound draft after Stop. A new recording replaces the previous one only on success. Navigation or focus loss cancels capture. An unavailable input leaves text available.

For a muted decoder test in the same isolated environment as the GTK check, set `TW_SYNTHETIC_AAC` to a one-second mono AAC/M4A test tone before running the driver. Use synthetic audio only. The GTK journey supplies a tone source and a muted fakesink. It exercises missing input, cancellation, AAC encoding, preview, discard, Secret Service persistence, one-sided denial, mutual replay and subsequent denial after unpairing. On the private Xvfb display, the capture directory also receives the generated tone for decoder tests. A local tone can be created with

```sh
fixture="$(mktemp -d)"
export TW_SYNTHETIC_AAC="$fixture/tone.m4a"
gst-launch-1.0 -q audiotestsrc num-buffers=43 samplesperbuffer=1024 ! audio/x-raw,rate=44100,channels=1 ! audioconvert ! avenc_aac ! aacparse ! mp4mux ! filesink location="$TW_SYNTHETIC_AAC"
TW_ISOLATED_GTK=1 node tools/check-desktop.mjs --gtk
```

In Memories, Our Sunday Letter gathers a week of your own words from favourite days you both answered. The desktop keyring holds up to two recent edits. Reopening requires a fresh match on the account, relationship, week and favourite dates. Restore original discards an edit after confirmation. Signing out or leaving a pair clears these edits. Saving a separate plaintext copy requires review, confirmation and a new local filename. JSON exports use the same field allowlist as the other clients.
