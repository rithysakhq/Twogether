import json
import os
import unittest
import tempfile
from pathlib import Path
from unittest.mock import patch

from letters import Journal, Service, Trouble, arguments, consistent, unlocked, validate, write_export

ROOT = Path(__file__).resolve().parent.parent


class ContractTests(unittest.TestCase):
    def test_shared_cases(self):
        data = json.loads((ROOT / "shared/contract-v1.json").read_text())
        self.assertEqual(data["version"], 1)
        for case in data["cases"]:
            self.assertEqual(consistent(case["day"]), case["valid"])
            self.assertEqual(unlocked(case["day"]), case["unlocked"])

    def test_incomplete_and_cross_account_snapshots_are_rejected(self):
        person = dict(id="ash")
        with self.assertRaises(Trouble):
            validate(dict(user=person), dict(me=person, pair=dict(id="other")))
        with self.assertRaises(Trouble):
            validate(dict(user=person), dict(me=dict(id="linden")))

    def test_no_demo_email_leaves_the_machine(self):
        with patch("http.client.HTTPConnection") as client, self.assertRaises(Trouble):
            Service().request("invalid")
        client.assert_not_called()

    def test_only_current_drafts_persist(self):
        person = dict(id="ash")
        book = Journal(session=dict(user=person))
        sample = dict(me=person, pair=dict(id="earlier"),
                      today=dict(state="open", id="2026-12-04", prompt="paper-22"))
        book.apply(sample)
        book.edit("Late breakfast", True)
        saved = Journal.restore(book.serialize())
        self.assertTrue(saved.draft["pending"])
        saved.apply({**sample, "pair": dict(id="current")})
        self.assertIsNone(saved.draft)
        self.assertNotIn("Late breakfast", saved.serialize())
        book.apply({**sample, "today": dict(sample["today"], state="revealed", mine=dict(text="Late breakfast"),
                                            theirs=dict(text="An early lunch"))})
        self.assertNotIn("Late breakfast", book.serialize())
        self.assertNotIn("An early lunch", book.serialize())


@unittest.skipUnless(os.getenv("TW_BRIDGE"), "Run via the disposable desktop test driver")
class PairTests(unittest.TestCase):
    def test_two_sessions(self):
        api = Service()
        def register(name):
            email = name.lower() + "@example.test"
            api.request(email)
            mail = Path(os.environ["TW_BRIDGE"]) / email
            session = api.verify(email, json.loads(mail.read_text())["token"])
            api.state(session, "profile", name=name, zone="Australia/Brisbane")
            return session

        one, two, guest = [register(n) for n in ("Ash", "Linden", "Sage")]
        invite = api.state(one, "invite")["invite"]
        with self.assertRaises(Trouble):
            api.state(one, "join", code=invite["code"])
        state = api.state(two, "join", code=invite["code"])
        args = arguments(state)
        peer = args["pair"]
        self.assertEqual(api.state(one, "answer", **args, text="Black tea")["today"]["state"], "waiting")
        self.assertNotIn("Black tea", json.dumps(api.state(two)))
        self.assertFalse(api.history(two, peer)["memories"])
        with self.assertRaises(Trouble):
            api.history(guest, peer)
        self.assertTrue(unlocked(api.state(two, "answer", **args, text="Green tea")["today"]))
        api.state(two, "favourite", **args, enabled=True)
        self.assertEqual(len(api.history(two, peer, "black", True)["memories"]), 1)
        self.assertEqual(len(api.history(one, peer, "green", True)["memories"]), 0)
        exported = api.call(one, "export", confirm=one["user"]["id"])
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "Archive.json"
            write_export(str(path), exported)
            self.assertEqual(path.stat().st_mode & 0o077, 0)
            self.assertIn("Black tea", path.read_text())
            self.assertNotIn("Green tea", path.read_text())
            with self.assertRaises(Trouble):
                write_export(str(path), exported)
        api.state(two, "unpair", pair=peer, confirm=two["user"]["id"])
        with self.assertRaises(Trouble):
            api.history(one, peer)
        for session in one, two, guest:
            api.logout(session)


if __name__ == "__main__":
    unittest.main()
