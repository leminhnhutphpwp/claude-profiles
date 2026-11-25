"""Import rules on a fake home (CLAUDE_PROFILES_ROOT). Run: python3 -m unittest discover -s tests"""
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from claude_profiles import cli, core  # noqa: E402

ACC_A, ORG_A = "aaaaaaaa-0000-0000-0000-000000000001", "0a0a0a0a-0000-0000-0000-000000000001"
ACC_B, ORG_B = "bbbbbbbb-0000-0000-0000-000000000002", "0b0b0b0b-0000-0000-0000-000000000002"
ACC_C, ORG_C = "cccccccc-0000-0000-0000-000000000003", "0c0c0c0c-0000-0000-0000-000000000003"


class Fake:
    def __init__(self, root):
        self.root = root

    def profile_dirs(self, n):
        xdg = os.path.join(self.root, ".config" if n == 0 else f".config-acc{n}")
        cfg = os.path.join(self.root, ".claude" if n == 0 else f".claude-acc{n}")
        return os.path.join(xdg, "Claude"), cfg

    def config(self, n, account, org):
        user_data, cfg = self.profile_dirs(n)
        os.makedirs(user_data, exist_ok=True)
        os.makedirs(cfg, exist_ok=True)
        with open(os.path.join(user_data, "config.json"), "w") as f:
            json.dump({"lastKnownAccountUuid": account, "sshTransportFlagLastAnswer": {"orgUuid": org},
                       "oauth:tokenCache": "must-not-be-read"}, f)
        os.makedirs(os.path.join(user_data, "claude-code-sessions", account, org), exist_ok=True)

    def record(self, n, account, org, uuid, cli_id, activity, title="t", prev=()):
        user_data, _ = self.profile_dirs(n)
        d = os.path.join(user_data, "claude-code-sessions", account, org)
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, f"local_{uuid}.json"), "w") as f:
            json.dump({"sessionId": f"local_{uuid}", "cliSessionId": cli_id, "previousCliSessionIds": list(prev),
                       "title": title, "cwd": "/w", "lastActivityAt": activity, "completedTurns": 1}, f)

    def marker(self, n, account, org, ident, content=None):
        user_data, _ = self.profile_dirs(n)
        with open(os.path.join(user_data, "claude-code-sessions", account, org, f"deleted_{ident}"), "w") as f:
            # no content = "deleted just now" (mtime), later than any fake activity
            if content:
                f.write(content)

    def transcript(self, n, cli_id, size=10, companion=False):
        _, cfg = self.profile_dirs(n)
        d = os.path.join(cfg, "projects", "-w")
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, f"{cli_id}.jsonl"), "w") as f:
            f.write("x" * size)
        if companion:
            os.makedirs(os.path.join(d, cli_id), exist_ok=True)
            with open(os.path.join(d, cli_id, "sub.jsonl"), "w") as f:
                f.write("y")


class ImportRules(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        os.environ["CLAUDE_PROFILES_ROOT"] = self.tmp.name
        f = self.fake = Fake(self.tmp.name)
        f.config(0, ACC_A, ORG_A)
        f.config(1, ACC_B, ORG_B)
        # already in acc1 (by previous cli id)
        f.record(1, ACC_B, ORG_B, "11111111-x", "cli-shared", 5)
        f.record(0, ACC_A, ORG_A, "22222222-x", "cli-new", 6, prev=["cli-shared"])
        # importable, with companion folder; an older duplicate in another org
        f.record(0, ACC_A, ORG_A, "33333333-x", "cli-3", 30, title="newest")
        f.record(0, ACC_A, "0c0c0c0c-old", "33333333-x", "cli-3", 10, title="older")
        f.transcript(0, "cli-3", 100, companion=True)
        # deleted in another profile
        f.record(0, ACC_A, ORG_A, "44444444-x", "cli-4", 20)
        f.transcript(0, "cli-4")
        f.marker(1, ACC_B, ORG_B, "local_44444444-x")
        # no transcript anywhere
        f.record(0, ACC_A, ORG_A, "55555555-x", "cli-5", 25)
        # an old Claude-3p folder of main without config.json: main keeps using its normal folder
        os.makedirs(os.path.join(self.tmp.name, ".config", "Claude-3p", "claude-code-sessions"))

    def tearDown(self):
        del os.environ["CLAUDE_PROFILES_ROOT"]
        self.tmp.cleanup()

    def analyze(self, allow=()):
        return core.SessionWorld(core.discover()).analyze(core.find_profile("acc1"), allow_deleted=allow)

    def test_missing(self):
        s = self.analyze()
        self.assertEqual([m.record.id for m in s.missing], ["33333333-x"])
        self.assertEqual(s.missing[0].record.title, "newest")
        self.assertEqual(s.missing[0].bytes, 101)
        self.assertEqual(s.deleted_skipped, 1)
        self.assertEqual(s.no_transcript_skipped, 1)

    def test_marker_in_third_profile_does_not_block(self):
        # deleted only in acc2 (neither the target acc1 nor the record's own folder): still importable
        self.fake.config(2, ACC_C, ORG_C)
        self.fake.record(0, ACC_A, ORG_A, "77777777-x", "cli-7", 40)
        self.fake.transcript(0, "cli-7")
        self.fake.marker(2, ACC_C, ORG_C, "local_77777777-x")
        self.assertIn("77777777-x", [m.record.id for m in self.analyze().missing])
        # ...but not into acc2 itself
        s2 = core.SessionWorld(core.discover()).analyze(core.find_profile("acc2"))
        self.assertNotIn("77777777-x", [m.record.id for m in s2.missing])

    def test_used_after_deletion_is_not_deleted(self):
        # deleted in the target at t=100, but the session was active at t=500 afterwards
        self.fake.record(0, ACC_A, ORG_A, "88888888-x", "cli-8", 500)
        self.fake.transcript(0, "cli-8")
        self.fake.marker(1, ACC_B, ORG_B, "local_88888888-x", content="100")
        self.assertIn("88888888-x", [m.record.id for m in self.analyze().missing])
        # a marker newer than the last activity still blocks
        self.fake.record(0, ACC_A, ORG_A, "99999999-x", "cli-9", 50)
        self.fake.transcript(0, "cli-9")
        self.fake.marker(1, ACC_B, ORG_B, "local_99999999-x", content="100")
        self.assertNotIn("99999999-x", [m.record.id for m in self.analyze().missing])

    def test_allow_deleted_only_when_named(self):
        self.assertIn("44444444-x", [m.record.id for m in self.analyze(allow={"44444444"}).missing])

    def test_import(self):
        s = self.analyze()
        result = core.import_sessions(s.missing, s)
        self.assertEqual(len(result.added), 1)
        self.assertEqual(len(result.copied), 2)  # jsonl + companion folder
        dest = os.path.join(self.tmp.name, ".claude-acc1", "projects", "-w", "cli-3.jsonl")
        self.assertTrue(os.path.isfile(dest) and not os.path.islink(dest))
        with open(os.path.join(result.backup_dir, "manifest.json")) as h:
            manifest = json.load(h)
        self.assertEqual(manifest["addedRecords"], result.added)
        self.assertTrue(os.path.isdir(os.path.join(result.backup_dir, ACC_B)))
        self.assertTrue(result.backup_dir.startswith(os.path.join(self.tmp.name, ".local", "share", "ClaudeProfiles")))
        self.assertEqual(self.analyze().missing, [])

    def test_never_overwrites(self):
        s = self.analyze()
        existing = os.path.join(s.store, "local_33333333-x.json")
        with open(existing, "w") as h:
            h.write("keep")
        result = core.import_sessions(s.missing, s)
        self.assertEqual(result.added, [])
        with open(existing) as h:
            self.assertEqual(h.read(), "keep")

    def test_cli_exit_codes(self):
        self.assertEqual(cli.run(["--import", "acc1"]), 2)
        self.assertEqual(cli.run(["--import", "nope", "x"]), 2)
        self.assertEqual(cli.run(["--import", "acc1", "deadbeef"]), 1)
        self.assertIsNone(cli.run([]))

    def test_formats(self):
        import datetime
        self.assertEqual(core.format_size(0), "0 MB")
        self.assertEqual(core.format_size(int(2.8 * 1048576)), "2.8 MB")
        self.assertEqual(core.format_size(99 * 1048576), "99 MB")
        self.assertEqual(core.format_size(int(4.41 * 1024 * 1048576)), "4.41 GB")
        now = datetime.datetime(2026, 11, 17)
        ms = datetime.datetime(2026, 3, 4, 5, 6).timestamp() * 1000
        self.assertEqual(core.format_date(ms, now), "04/03 05:06")
        self.assertEqual(core.format_date(datetime.datetime(2025, 3, 4).timestamp() * 1000, now), "04/03/25")


class ThirdPartyMode(unittest.TestCase):
    """Claude-3p is the second userData folder of the same profile (third-party inference mode)."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        os.environ["CLAUDE_PROFILES_ROOT"] = self.tmp.name
        self.fake = Fake(self.tmp.name)
        self.fake.config(0, ACC_A, ORG_A)
        self.fake.config(2, ACC_B, ORG_B)
        # acc2 normal mode: one session with its transcript in ~/.claude-acc2
        self.fake.record(2, ACC_B, ORG_B, "aaaa0000-x", "cli-a", 10)
        self.fake.transcript(2, "cli-a", 7)
        # acc2 third-party mode, used more recently, another account
        self.third = os.path.join(self.tmp.name, ".config-acc2", "Claude-3p")
        store = os.path.join(self.third, "claude-code-sessions", ACC_C, ORG_C)
        os.makedirs(store)
        with open(os.path.join(self.third, "config.json"), "w") as f:
            json.dump({"lastKnownAccountUuid": ACC_C, "sshTransportFlagLastAnswer": {"orgUuid": ORG_C}}, f)
        os.utime(os.path.join(self.tmp.name, ".config-acc2", "Claude", "config.json"), (1000, 1000))
        with open(os.path.join(store, "local_bbbb0000-x.json"), "w") as f:
            json.dump({"sessionId": "local_bbbb0000-x", "cliSessionId": "cli-b", "lastActivityAt": 20}, f)
        self.fake.transcript(2, "cli-b", 3)

    def tearDown(self):
        del os.environ["CLAUDE_PROFILES_ROOT"]
        self.tmp.cleanup()

    def test_newer_3p_folder_is_the_active_store(self):
        p = core.find_profile("acc2")
        self.assertTrue(p.is_3p)
        self.assertEqual(p.account().account_id, ACC_C)
        s = core.SessionWorld(core.discover()).analyze(p)
        self.assertEqual(s.store, os.path.join(self.third, "claude-code-sessions", ACC_C, ORG_C))
        self.assertEqual([e.record.id for e in s.existing], ["bbbb0000-x"])

    def test_sessions_move_from_normal_to_3p_mode(self):
        s = core.SessionWorld(core.discover()).analyze(core.find_profile("acc2"))
        self.assertEqual([m.record.id for m in s.missing], ["aaaa0000-x"])
        self.assertEqual(s.missing[0].copies, [])   # transcript already in ~/.claude-acc2
        result = core.import_sessions(s.missing, s)
        self.assertEqual(result.added, [os.path.join(s.store, "local_aaaa0000-x.json")])
        self.assertEqual(core.SessionWorld(core.discover()).analyze(core.find_profile("acc2")).missing, [])

    def test_3p_sessions_are_sources_for_other_profiles(self):
        s = core.SessionWorld(core.discover()).analyze(core.find_profile("main"))
        self.assertFalse(core.find_profile("main").is_3p)
        self.assertEqual(sorted(m.record.id for m in s.missing), ["aaaa0000-x", "bbbb0000-x"])

    def test_older_3p_folder_is_ignored_as_store(self):
        os.utime(os.path.join(self.third, "config.json"), (10, 10))
        self.assertFalse(core.find_profile("acc2").is_3p)


if __name__ == "__main__":
    unittest.main()
