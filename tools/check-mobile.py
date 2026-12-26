"""Drive a Twogether simulator against a disposable PostgreSQL service.
Only use a dedicated, signed-out simulator and a new private evidence directory.
"""
import argparse
import json
import os
import plistlib
import re
import shutil
import signal
import statistics
import subprocess
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = "app.twogether.letters.local"


def sim(*args, timeout=12):
    return subprocess.run(["xcrun", "simctl", *args], timeout=timeout, capture_output=True,
                          text=True, check=True).stdout.strip()


def container(udid, bundle):
    path = Path(sim("get_app_container", udid, bundle, "data")).resolve()
    if udid not in path.parts or "Containers/Data/Application" not in str(path):
        raise ValueError("Unexpected test container")
    return path / "tmp"


def relay(source, target):
    if source.is_symlink() or not source.is_file() or not 0 < source.stat().st_size <= 4096:
        return False
    scratch = target.with_suffix(".new")
    with scratch.open("xb") as output:
        output.write(source.read_bytes())
    scratch.replace(target)
    return True


def check_device(udid):
    inventory = json.loads(sim("list", "devices", "-j"))["devices"]
    candidates = [device for devices in inventory.values() for device in devices if device["udid"] == udid]
    if not (len(candidates) == 1 and candidates[0]["name"] == "Twogether"
            and candidates[0]["state"] == "Shutdown" and candidates[0].get("isAvailable")):
        raise ValueError("Specify one available, shut down Twogether simulator by UDID")


def plan(build, out, mode, interruptions):
    originals = list(build.glob("Twogether_iphonesimulator*.xctestrun"))
    if len(originals) != 1:
        raise ValueError("Pass the product directory from one build-for-testing")
    original = originals[0]
    doc = plistlib.loads(original.read_bytes())
    ui = doc["TwogetherUITests"]
    settings = ui.setdefault("EnvironmentVariables", {})
    settings["TW_MEASURE" if mode == "measure" else "TW_LOCAL_JOURNEY"] = "1"
    if interruptions:
        settings["TW_TEST_INTERRUPTION"] = "1"
    ui["SystemAttachmentLifetime"] = "deleteAlways"
    ui["UserAttachmentLifetime"] = "keepAlways"
    # Keep the generated test plan untouched. Relocate only this copy.
    def patch(value):
        if isinstance(value, str):
            return value.replace("__TESTROOT__", str(original.parent))
        if isinstance(value, dict):
            return {k: patch(v) for k, v in value.items()}
        if isinstance(value, list):
            return [patch(v) for v in value]
        return value
    target = out / "Journey.xctestrun"
    target.write_bytes(plistlib.dumps(patch(doc)))
    return target, ui["TestHostBundleIdentifier"]


def report(out):
    metrics = []
    for i in range(1, 5):
        frames = json.loads((out / f"frames-{i}.json").read_bytes())
        requests = json.loads((out / f"counts-{i}.json").read_bytes())
        # The clock is shared by the simulator and its loopback companion.
        frames["reveal"] -= requests["submission"]
        if any(frames[k] < 0 for k in ("reveal", "edit", "feedback", "history", "ready")):
            raise ValueError("Inconsistent clocks")
        if frames["frames"] <= 0:
            raise ValueError("No intervals sampled")
        calls = requests["calls"]
        metrics.append(dict(frames, state=calls.get("state", 0), answer=calls["answer"],
                            historyCalls=calls["history"]))
    rows = []
    for key in ["ready", "edit", "feedback", "reveal", "history", "medianMs", "p95Ms",
                "frames", "over25ms", "state", "answer", "historyCalls"]:
        values = [r.get(key, 0) for r in metrics]
        rows.append(f"{key:14} median {statistics.median(values):7.2f}   range {min(values):7.2f} … {max(values):7.2f}")
    summary = "Four process relaunches • milliseconds or counts\n" + "\n".join(rows)
    print(summary)
    (out / "summary.txt").write_text(summary + "\n")


def run(args):
    os.umask(0o077)
    udid, mode = args.udid, args.mode
    measuring = mode == "measure"
    if measuring and args.interruptions:
        raise ValueError("Measure and interruption checks run separately")
    check_device(udid)
    out = args.output.resolve()
    if out == ROOT or ROOT in out.parents:
        raise ValueError("Choose a fresh directory outside the repository")
    out.mkdir(mode=0o700)
    test_plan, host = plan(args.products.resolve(), out, mode, args.interruptions)
    started = time.monotonic()
    box = Path(tempfile.mkdtemp(prefix="mail-", dir=out))
    env = dict(os.environ, TW_SIMULATOR_PAIR="1", TW_BRIDGE=str(box), TW_MAILBOX=str(box),
               TW_EVIDENCE=str(out / "android"))
    env.pop("TW_TEST_VOICE", None)
    processes = []
    pipe = None
    revoked = False
    launched = False

    def log(event):
        line = f"{time.monotonic() - started:.3f} {event}"
        print(line, flush=True)
        with (out / "timeline.txt").open("a") as f:
            print(line, file=f)

    def spawn(name, command, cwd=ROOT):
        with (out / (name + ".log")).open("w") as log_file:
            p = subprocess.Popen(command, cwd=cwd, stdin=subprocess.DEVNULL, stdout=log_file,
                                 stderr=log_file, env=env)
        processes.append(p)
        return p

    def interrupt(*_):
        raise InterruptedError

    for sig in [signal.SIGTERM, signal.SIGHUP]:
        signal.signal(sig, interrupt)
    try:
        server = spawn("service", ["node", "tools/journey-service.mjs"] + (["--measure"] if measuring else []))
        for _ in range(100):
            if server.poll() is not None:
                raise RuntimeError("Local service failed, see service.log")
            if "listening" in (out / "service.log").read_text():
                break
            time.sleep(0.2)
        else:
            raise TimeoutError("Database startup timed out")
        log("Disposable database ready")
        case = "testMeasuredHistory" if measuring else "testTwoWayLetters"
        xcode = spawn("ios", ["xcodebuild", "-xctestrun", str(test_plan),
                              "-destination", "platform=iOS Simulator,id=" + udid,
                              "-resultBundlePath", str(out / "Run.xcresult"), "-parallel-testing-enabled", "NO",
                              "-collect-test-diagnostics", "never",
                              "-only-testing:TwogetherUITests/LocalPairJourney/" + case, "test-without-building"])
        launched = True
        peer = None
        copied = set()
        to_peer = [f"{name}-{i}" for i in (1, 2) for name in ("invite", "ended")] + ["sealed-1", "replied-2", "finished"]
        to_apple = [f"{name}-{i}" for i in (1, 2) for name in ("joined", "checked", "denied")] + ["sealed-2", "replied-1"]
        if measuring:
            to_peer = [f"completed-{i}" for i in range(1, 5)]
            to_apple = [f"ready-{i}" for i in range(1, 5)]
        mail = box / "fern@example.test"
        while xcode.poll() is None:
            if time.monotonic() - started > 320 or server.poll() is not None:
                raise TimeoutError("Journey expired or the service stopped")
            tail = (out / "ios.log").read_text(errors="replace")[-6000:]
            if "Collecting debug information to assist test failure triage" in tail:
                raise RuntimeError("Test stopped, see ios.log")
            if pipe is None:
                if "Test Case" in tail and "LocalPairJourney" in tail:
                    try:
                        candidate = container(udid, host) / "twogether-test"
                        if not candidate.is_symlink() and (candidate / "active").exists():
                            pipe = candidate
                    except subprocess.CalledProcessError:
                        pass
                time.sleep(0.35)
                continue
            if mail.exists() and "verification" not in copied:
                try:
                    token = json.loads(mail.read_bytes())["token"]
                except json.JSONDecodeError:
                    continue
                if not re.fullmatch("[0-9]{6}", token):
                    raise ValueError("Invalid synthetic code")
                (pipe / "verification.new").write_text(token)
                (pipe / "verification.new").replace(pipe / "verification")
                del token
                copied.add("verification")
                log("Handed synthetic mail to the simulator test runner")
                if not measuring:
                    (out / "android").mkdir()
                    tasks = ([":app:testDebugUnitTest", "--rerun", "--tests", "*LocalJourneyTest"]
                             if mode == "compose" else
                             ["-PdomainOnly", ":core:test", "--rerun", "--tests", "*LocalPairTest"])
                    peer = spawn("kotlin", ["./gradlew", "--no-daemon", "--max-workers=1",
                                             "-Dorg.gradle.java.installations.auto-download=false", *tasks], ROOT / "android")
            for source, dest, names in [(pipe, box, to_peer), (box, pipe, to_apple)]:
                for name in names:
                    if name not in copied and relay(source / name, dest / name):
                        copied.add(name)
                        log(name)
            if args.interruptions:
                for marker, reply in [("revoke", "revoked"), ("disconnect", "offline"),
                                      ("reconnect", "online"), ("restore-microphone-prompt", "prompt-restored")]:
                    if marker in copied or not (pipe / marker).is_file():
                        continue
                    if marker == "revoke":
                        sim("privacy", udid, "revoke", "microphone", PACKAGE)
                        revoked = True
                    elif marker == "restore-microphone-prompt":
                        sim("privacy", udid, "reset", "microphone", PACKAGE)
                        revoked = False
                    elif marker == "disconnect":
                        (box / "disconnected").touch()
                    else:
                        (box / "disconnected").unlink()
                    copied.add(marker)
                    (pipe / reply).write_text("ready")
                    log(reply)
            for shot in pipe.glob("*.png"):
                if not shot.is_symlink() and shot.name not in copied and re.fullmatch(r"[\w-]+\.png", shot.name):
                    shutil.copyfile(shot, out / shot.name)
                    copied.add(shot.name)
                    log(shot.name)
            if measuring:
                for i in range(1, 5):
                    result = f"frames-{i}.json"
                    if (pipe / f"completed-{i}").exists() and result not in copied:
                        origin = container(udid, PACKAGE) / ("twogether-" + result)
                        if origin.exists() and not origin.is_symlink():
                            shutil.copyfile(origin, out / result)
                            origin.unlink()
                            copied.add(result)
                            log(result)
                    count = f"counts-{i}"
                    if count not in copied and relay(box / count, out / (count + ".json")):
                        copied.add(count)
                        (pipe / count).write_text("ready")
            if peer and peer.poll() not in (None, 0):
                raise RuntimeError("Kotlin peer failed, see kotlin.log")
            time.sleep(0.15)
        if xcode.returncode or pipe is None:
            raise RuntimeError("Simulator journey failed, see ios.log")
        if measuring:
            for i in range(1, 5):
                if f"frames-{i}.json" not in copied or f"counts-{i}" not in copied:
                    raise RuntimeError("Missing performance sample")
            report(out)
        elif not peer or peer.wait(timeout=30) or "denied-2" not in copied:
            raise RuntimeError("The clients did not complete both sender orders")
        log("All four timing rounds passed" if measuring else "Both orders and former partner checks passed")
    finally:
        for sig in [signal.SIGTERM, signal.SIGHUP, signal.SIGINT]:
            signal.signal(sig, signal.SIG_IGN)
        (box / "finished-service").touch()
        for child in reversed(processes):
            if child == processes[0] and child.poll() is None:
                try:
                    child.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    pass
            if child.poll() is None:
                child.terminate()
                try:
                    child.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait(timeout=3)
        try:
            if revoked:
                sim("privacy", udid, "reset", "microphone", PACKAGE)
        finally:
            if pipe is not None:
                shutil.rmtree(pipe, ignore_errors=True)
            shutil.rmtree(box, ignore_errors=True)
            if launched:
                sim("shutdown", udid, timeout=32)
                log("Dedicated simulator shut down")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--udid", required=True)
    parser.add_argument("--products", type=Path, default=ROOT / "apple/build")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--mode", choices=["core", "compose", "measure"], default="core")
    parser.add_argument("--interruptions", action="store_true")
    run(parser.parse_args())
