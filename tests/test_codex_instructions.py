import importlib.util
import pathlib
import re
import tempfile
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
                if b'\r\n' in source:
                    self.assertNotIn(b'\n', result.replace(b'\r\n', b''))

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

    def test_team_rules_match(self):
        def rules(path):
            return re.split(r'\n#{1,2} ', path.read_text().split('## Team rules (all sessions, all repositories)\n', 1)[1], maxsplit=1)[0]
        self.assertEqual(rules(ROOT / 'config/codex/AGENTS.md'), rules(ROOT / 'config/codex/developer-instructions.md'))


if __name__ == '__main__':
    unittest.main()
