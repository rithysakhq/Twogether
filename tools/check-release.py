"""Check locally built preview artifacts before sharing a development build.

Pass a Release .app directory or an Android merged Release manifest as XML.
This checks the local-only boundary, not signing or production readiness.
"""
import argparse
import plistlib
from pathlib import Path
from xml.etree import ElementTree

ANDROID = "{http://schemas.android.com/apk/res/android}"


def require(test, reason):
    if not test:
        raise ValueError(reason)


def apple(bundle):
    mac = (bundle / "Contents").is_dir()
    root = bundle / "Contents" if mac else bundle
    plist = plistlib.loads((root / "Info.plist").read_bytes())
    app = "app.twogether.mac" if mac else "app.twogether.letters"
    require(plist["CFBundleIdentifier"] == app, "Wrong preview bundle identifier")
    require("NSMicrophoneUsageDescription" not in plist, "Microphone purpose string in preview")
    require(not plist.get("NSAppTransportSecurity"), "Transport exceptions in preview")
    exe = "TwogetherMac" if mac else "Twogether"
    require(plist["CFBundleExecutable"] == exe, "Unexpected executable")
    data = ((root / "MacOS" if mac else root) / exe).read_bytes()
    for marker in (b"127.0.0.1:47832", b"TW_MEASURE_PASS", b"TW_TEST_INBOX_", b"twogether-frames-"):
        require(marker not in data, "Development transport or test instrument in preview")
    print("Apple preview identifiers, executable markers and purpose strings checked")


def android(manifest):
    document = ElementTree.parse(manifest).getroot()
    require(document.get("package") == "app.twogether.android", "Wrong application ID")
    for child in document:
        if child.tag.startswith("uses-permission"):
            require(child.get(ANDROID + "name") not in {
                "android.permission.INTERNET", "android.permission.RECORD_AUDIO",
                "android.permission.POST_NOTIFICATIONS", "android.permission.SCHEDULE_EXACT_ALARM",
                "android.permission.USE_EXACT_ALARM"}, "Development permission in preview")
    app = document.find("application")
    require(app is not None, "Missing application")
    for key in ("allowBackup", "usesCleartextTraffic"):
        require(app.get(ANDROID + key) == "false", key + " must be explicitly off")
    require(app.get(ANDROID + "debuggable", "false") == "false", "Debuggable preview")
    require(app.get(ANDROID + "networkSecurityConfig") is None, "Local transport config in preview")
    for item in app.iter():
        name = item.get(ANDROID + "name", "")
        require(not name.endswith(".ReminderReceiver"), "Local reminder receiver in preview")
        require(item.get(ANDROID + "host") != "twogether.example.test", "Test link in preview")
    print("Android preview manifest permissions, routes, backup and transport flags checked")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("artifacts", type=Path, nargs="+")
    for path in parser.parse_args().artifacts:
        if path.is_dir() and path.suffix == ".app":
            apple(path)
        else:
            android(path)
