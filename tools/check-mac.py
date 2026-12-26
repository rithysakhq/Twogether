"""Run the Mac SwiftUI journey in an invisible, non-key window."""
import argparse
import contextlib
import http.server
import json
import os
import plistlib
import re
import secrets
import signal
import statistics
import subprocess
import tempfile
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


@contextlib.contextmanager
def inbox(directory):
    """Provide only two synthetic inboxes across the xctest sandbox boundary."""
    nonce = secrets.token_urlsafe()

    class Delivery(http.server.BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def do_POST(self):
            if (self.path != "/" or self.headers.get("Origin") or self.headers.get("Sec-Fetch-Site")
                    or self.headers.get("Host") != "127.0.0.1:" + str(self.server.server_port)
                    or self.headers.get("X-Test-Inbox") != nonce
                    or self.headers.get("Transfer-Encoding")
                    or self.headers.get("Content-Length") not in {"17", "18"}):
                return self.send_error(403)
            address = self.rfile.read(int(self.headers["Content-Length"]))
            if address not in {b"rory@example.test", b"blair@example.test"}:
                return self.send_error(403)
            mail = directory / address.decode("ascii")
            if not mail.is_file() or mail.is_symlink():
                return self.send_error(404)
            token = json.loads(mail.read_bytes())["token"]
            if not re.fullmatch(r"[0-9]{6}", token):
                return self.send_error(400)
            data = json.dumps({"token": token}).encode("ascii")
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    class Mail(http.server.HTTPServer):
        def get_request(self):
            sock, address = super().get_request()
            sock.settimeout(4)
            return sock, address

    with Mail(("127.0.0.1", 0), Delivery) as mail:
        worker = threading.Thread(target=mail.serve_forever)
        worker.start()
        try:
            yield {"TW_TEST_INBOX_PORT": str(mail.server_port), "TW_TEST_INBOX_NONCE": nonce}
        finally:
            mail.shutdown()
            worker.join(6)


def run(products, output, measure):
    os.umask(0o077)
    candidates = list(products.glob("TwogetherMac*.xctestrun"))
    if len(candidates) != 1 or ROOT == output or ROOT in output.parents:
        raise ValueError("Choose one built test product and a fresh output directory outside Git")
    output.mkdir(mode=0o700)
    plan = plistlib.loads(candidates[0].read_bytes())

    def interrupted(*_):
        raise InterruptedError

    for sig in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, interrupted)
    with tempfile.TemporaryDirectory(prefix="test-", dir=output) as tmp, inbox(Path(tmp)) as mail:
        box = Path(tmp)
        settings = plan["TwogetherMacTests"].setdefault("EnvironmentVariables", {})
        settings.update(TW_MAILBOX=tmp, TW_MAC_JOURNEY="1", TW_EVIDENCE=str(output), **mail)
        runner = box / "Desktop.xctestrun"
        # Let plistlib escape path components in the generated XML.
        def relocate(value):
            if isinstance(value, str):
                return value.replace("__TESTROOT__", str(products))
            if isinstance(value, dict):
                return {k: relocate(v) for k, v in value.items()}
            if isinstance(value, list):
                return [relocate(v) for v in value]
            return value
        flags = ["--measure", "--mac"] if measure else []

        log = output / "service.log"
        with log.open("w") as stream:
            service = subprocess.Popen(["node", "tools/journey-service.mjs", *flags], cwd=ROOT,
                                       stdout=stream, stderr=stream,
                                       env=dict(os.environ, TW_BRIDGE=tmp, TW_MAILBOX=tmp))
            try:
                for _ in range(100):
                    if service.poll() is not None:
                        raise RuntimeError("Check service.log and availability of loopback port 47832")
                    if "listening" in log.read_text():
                        break
                    time.sleep(0.2)
                else:
                    raise TimeoutError("Database startup timed out")
                def wait_for(name):
                    marker = box / name
                    for _ in range(100):
                        if marker.is_file() and marker.stat().st_size > 0:
                            return marker
                        if service.poll() is not None:
                            raise RuntimeError("Service exited. Check service.log")
                        time.sleep(0.05)
                    raise TimeoutError("Missing " + name)

                samples = []
                for number in range(1, 5 if measure else 2):
                    suffix = f"-{number}" if measure else ""
                    test = "testMeasuredDesktop" if measure else "testDesktopLetters"
                    if measure:
                        wait_for(f"ready-{number}")
                        folder = output / f"pass-{number}"
                        folder.mkdir(mode=0o700)
                        settings.update(TW_MAC_JOURNEY="0", TW_MAC_MEASURE="1", TW_EVIDENCE=str(folder))
                    runner.write_bytes(plistlib.dumps(relocate(plan)))
                    with (output / f"mac{suffix}.log").open("w") as target:
                        subprocess.run(["xcodebuild", "-xctestrun", str(runner),
                                        "-destination", "platform=macOS,arch=" + os.uname().machine,
                                        "-parallel-testing-enabled", "NO", "-collect-test-diagnostics", "never",
                                        "-only-testing:TwogetherMacTests/DesktopJourney/" + test,
                                        "-resultBundlePath", str(output / f"Run{suffix}.xcresult"),
                                        "test-without-building"], cwd=ROOT, stdout=target, stderr=target,
                                       timeout=55 if measure else 110, check=True)
                    if measure:
                        (box / f"completed-{number}").touch()
                        requests = json.loads(wait_for(f"counts-{number}").read_bytes())
                        metrics = json.loads((folder / "window.json").read_bytes())
                        metrics["revealMs"] = metrics.pop("revealEpoch") - requests["submission"]
                        if metrics["revealMs"] < 0 or requests["round"] != number:
                            raise RuntimeError("Inconsistent clocks or test round")
                        samples.append({**metrics, "calls": requests["calls"]})
                if measure:
                    (output / "samples.json").write_text(json.dumps(samples, indent=2) + "\n")
                    lines = ["4 fresh processes, offscreen ms, median [minimum, maximum]"]
                    for key in sorted(k for k in samples[0] if k.endswith("Ms")):
                        values = [row[key] for row in samples]
                        lines.append(f"{key} {statistics.median(values):.2f} "
                                     f"[{min(values):.2f}, {max(values):.2f}]")
                    lines.append("Requests each pass " + str([row["calls"] for row in samples]))
                    (output / "summary.txt").write_text("\n".join(lines) + "\n")
                    print("\n".join(lines))
                    return
                for example in ("welcome", "sealed", "reveal-light", "reveal-dark", "reveal-large", "memories"):
                    if not (output / (example + ".png")).is_file():
                        raise RuntimeError("Missing evidence for " + example)
                print("Mac journey passed. Evidence saved to", output)
            finally:
                for sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
                    signal.signal(sig, signal.SIG_IGN)
                (box / "finished-service").touch()
                try:
                    service.wait(timeout=8)
                except subprocess.TimeoutExpired:
                    service.terminate()
                    service.wait(timeout=6)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--products", type=Path, default=ROOT / "apple/build")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--measure", action="store_true", help="Run four fresh test hosts with a seeded archive")
    options = parser.parse_args()
    run(options.products.resolve(), options.output.resolve(), options.measure)
