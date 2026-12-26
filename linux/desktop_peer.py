"""Exercise the GTK client's service against the C# companion, without a display."""
import base64
import json
import os
import time
import unittest
from pathlib import Path

from letters import Service, Trouble, arguments, unlocked


class DesktopPeer(unittest.TestCase):
    def test_both_orders(self):
        bridge = Path(os.environ["TW_BRIDGE"])
        api = Service()
        email = "maple@example.test"
        api.request(email)
        me = api.verify(email, json.loads((bridge / email).read_text())["token"])
        api.state(me, "profile", name="Maple", zone="Australia/Brisbane")
        previous = None
        for turn in (1, 2):
            def signal(label, body="ok"):
                target = bridge / f"{turn}-{label}"
                temp = target.with_suffix(".new")
                temp.write_text(body)
                temp.rename(target)

            def wait(label):
                target = bridge / f"{turn}-{label}"
                until = time.monotonic() + 15
                while not target.exists():
                    if time.monotonic() > until:
                        self.fail("Desktop exchange stalled at " + label)
                    time.sleep(0.03)
                return target.read_text()

            first = turn == 2
            if first:
                signal("offer", api.state(me, "invite", expected="")["invite"]["code"])
                wait("linked")
            else:
                api.state(me, "join", code=wait("offer"))
                signal("linked")
                wait("locked")

            state = api.state(me)
            args = arguments(state)
            pair = args["pair"]
            self.assertNotEqual(previous, pair)
            previous = pair
            self.assertEqual(state["pair"]["zone"], "Australia/Brisbane" if first else "UTC")
            self.assertEqual(state["today"]["state"], "open")
            self.assertFalse(api.history(me, pair)["memories"])
            if not first:
                self.assertNotIn("postcard 1", json.dumps(state))
                with self.assertRaises(Trouble) as denied:
                    api.call(me, "audio", pair=pair, day=args["day"], speaker="theirs")
                self.assertEqual(denied.exception.code, "locked")

            # Synthetic container bytes exercise the transport, not the decoder.
            sample = b"\0" * 4 + b"ftypM4A " + b"\0" * 10 + bytes([2, turn])
            own, other = f"A yellow canoe {turn}", f"A blue postcard {turn}"
            sent = api.state(me, "answer", **args, text=own, audio=base64.b64encode(sample).decode())
            if first:
                self.assertEqual(sent["today"]["state"], "waiting")
                signal("locked")
                wait("revealed")
            else:
                self.assertTrue(unlocked(sent["today"]))
                signal("revealed")

            day = api.state(me)["today"]
            self.assertTrue(unlocked(day))
            self.assertEqual(day["theirs"]["text"], other)
            self.assertEqual(day["mine"]["text"], own)
            self.assertEqual(api.audio(me, pair, day, "theirs"), sample[:-2] + bytes([1, turn]))
            self.assertEqual([d["id"] for d in api.history(me, pair, "postcard")["memories"]], [args["day"]])
            self.assertFalse(api.sunday(me, pair, "this")["entries"])
            signal("checked")
            wait("ended")
            for operation in ("history", "audio"):
                with self.assertRaises(Trouble) as denied:
                    api.call(me, operation, pair=pair, day=args["day"], speaker="theirs")
                self.assertEqual(denied.exception.code, "pair_changed")
            signal("revoked")
        api.logout(me)


if __name__ == "__main__":
    unittest.main()
