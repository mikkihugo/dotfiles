import importlib.util
import pathlib
import os
import re
import tempfile
import tomllib
import unittest
from unittest.mock import patch

ROOT = pathlib.Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("merge", ROOT / "home/modules/merge-codex-developer-instructions.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class MergeTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.path = pathlib.Path(self.directory.name) / "config.toml"
        self.instructions = self.path.with_name("instructions")
        self.instructions.write_text("hello\n")
        self.home_patch = patch.dict(os.environ, {"HOME": self.directory.name})
        self.home_patch.start()
        self.addCleanup(self.home_patch.stop)

    def merge(self):
        module.merge(self.path, self.instructions)

    def test_missing_and_current(self):
        self.merge()
        original = self.path.read_bytes()
        self.assertEqual(self.path.stat().st_mode & 0o777, 0o600)
        self.merge()
        self.assertEqual(self.path.read_bytes(), original)

    def test_ordinary_nan_and_crlf(self):
        for source in (b'[features]\nmemories = false\n', b'value = nan\nother = inf\n', b'[features]\r\nmemories = false\r\n'):
            with self.subTest(source=source):
                self.path.write_bytes(source)
                self.merge()
                result = self.path.read_bytes()
                self.assertIn(source, result)
                self.assertEqual(tomllib.loads(result.decode())['developer_instructions'], 'hello\n')
                if b'\r\n' in source:
                    self.assertNotIn(b'\n', result.replace(b'\r\n', b''))

    def test_mixed_endings(self):
        source = b'# comment\n[features]\r\nmemories = false\r\n'
        self.path.write_bytes(source)
        self.merge()
        result = self.path.read_bytes()
        self.assertTrue(result.startswith(b'# comment\n'))
        self.assertTrue(result.endswith(b'[features]\r\nmemories = false\r\n'))
        self.assertEqual(tomllib.loads(self.path.read_text())['developer_instructions'], 'hello\n')

    def test_replace_with_mixed_endings(self):
        self.path.write_bytes(b'# comment\ndeveloper_instructions = "old"\r\nvalue = 1\r\n')
        self.merge()
        result = self.path.read_bytes()
        self.assertTrue(result.startswith(b'# comment\n'))
        self.assertTrue(result.endswith(b'value = 1\r\n'))
        self.assertIn(b'hello\r\n', result)
        self.assertEqual(tomllib.loads(result.decode())['developer_instructions'], 'hello\n')

    def test_write_before_final_check(self):
        self.path.write_text('value = 1\n')
        real_snapshot = module.snapshot
        calls = 0
        def interleave(path):
            nonlocal calls
            calls += 1
            if calls == 2:
                path.write_text('value = 2\n')
            return real_snapshot(path)
        with patch.object(module, 'snapshot', side_effect=interleave):
            self.merge()
        self.assertEqual(tomllib.loads(self.path.read_text())['value'], 2)

    def test_malformed_and_symlink(self):
        self.path.write_text('invalid = [')
        with self.assertRaises(SystemExit):
            self.merge()
        self.assertEqual(self.path.read_text(), 'invalid = [')
        self.path.unlink()
        self.path.symlink_to(self.instructions)
        with self.assertRaises(SystemExit):
            self.merge()
        self.assertEqual(self.instructions.read_text(), 'hello\n')

    def test_concurrent_writer(self):
        self.path.write_text('[features]\nmemories = true\n')
        real_snapshot = module.snapshot
        calls = 0
        def interleave(path):
            nonlocal calls
            calls += 1
            if calls == 2:
                path.write_text('[features]\nmemories = false\n')
            return real_snapshot(path)
        with patch.object(module, 'snapshot', side_effect=interleave):
            self.merge()
        self.assertIn('memories = false', self.path.read_text())
        self.assertIn('developer_instructions', self.path.read_text())

    def test_symlinked_parent_refused(self):
        outside = tempfile.TemporaryDirectory()
        self.addCleanup(outside.cleanup)
        target = pathlib.Path(outside.name) / "config.toml"
        target.write_bytes(b'value = 1\n')
        link = pathlib.Path(self.directory.name) / ".codex"
        link.symlink_to(outside.name, target_is_directory=True)
        with self.assertRaises(SystemExit):
            module.merge(link / "config.toml", self.instructions)
        self.assertEqual(target.read_bytes(), b'value = 1\n')

    def test_backup_order(self):
        source = (ROOT / 'home/modules/agent-instructions.nix').read_text()
        self.assertIn('backupAgentInstructions = lib.hm.dag.entryBefore ["checkLinkTargets"]', source)

    def test_team_rules_match(self):
        def rules(path):
            return re.split(r'\n#{1,2} ', path.read_text().split('## Team rules (all sessions, all repositories)\n', 1)[1], maxsplit=1)[0]
        self.assertEqual(rules(ROOT / 'config/codex/AGENTS.md'), rules(ROOT / 'config/codex/developer-instructions.md'))
        claude = rules(ROOT / 'config/claude/CLAUDE.md').lower()
        codex = rules(ROOT / 'config/codex/AGENTS.md').lower()
        shared = [
            ('merges', 'forgejo', 'review', 'falsifier'),
            ('claim live work',), ('host, cluster, dns',), ('doubt', 'falsifier'),
            ('orchestrator', 'push', 'merge'), ('local commit only',), ('understandable on its own',), ('recommended',), ('60 seconds',),
            ('full hostnames',), ('agent-access.md',), ('task',), ('5 minutes',),
        ]
        for keywords in shared:
            for keyword in keywords:
                self.assertIn(keyword, claude)
                self.assertIn(keyword, codex.replace('five minutes', '5 minutes'))
        for keyword in ('structured question tool', 'remote control', 'idle', 'unchanged', 'brief'):
            self.assertIn(keyword, codex)



if __name__ == '__main__':
    unittest.main()
