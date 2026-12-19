import importlib.util
import pathlib
import os
import re
import subprocess
import tempfile
import tomllib
import unittest
from unittest.mock import patch

ROOT = pathlib.Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("merge", ROOT / "home/modules/merge-codex-developer-instructions.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

TEAM_RULES_HEADING = "Team rules (all sessions, all repositories)"
HOW_TO_ASK_HEADING = "How to ask"
# Claude words two of the shared asking rules differently; the literals below are
# the ones config/claude/CLAUDE.md actually carries, both only inside "How to ask".
CLAUDE_WORDING_MAPPING = {
    "understandable on its own": "each question self-contained",
    "60 seconds": "60 s",
}


def section(path: pathlib.Path, heading: str) -> str:
    """Return one level-2 section, up to the next level-1 or level-2 heading.

    Args:
        path: instruction file to read.
        heading: level-2 heading text, without the leading "## ".

    Returns:
        The section body, without its heading line.

    Raises:
        AssertionError: the heading is absent from the file.
    """
    marker = f"## {heading}\n"
    text = path.read_text()
    if marker not in text:
        raise AssertionError(f"{path} has no '## {heading}' section")
    return re.split(r"\n#{1,2} ", text.split(marker, 1)[1], maxsplit=1)[0]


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

    def activation_function(self, name):
        source = (ROOT / 'home/modules/agent-instructions.nix').read_text()
        start = source.index(f'    {name}() {{')
        end = source.index('\n    }', start) + len('\n    }')
        return source[start:end]

    def shell(self, script):
        return subprocess.run(['bash', '-e', '-c', script], env=os.environ.copy(),
                              capture_output=True, text=True)

    def test_backup_order(self):
        source = (ROOT / 'home/modules/agent-instructions.nix').read_text()
        self.assertIn('checkAgentInstructionPaths = lib.hm.dag.entryBefore ["checkLinkTargets"]', source)
        self.assertIn('backupAgentInstructions = lib.hm.dag.entryBetween ["linkGeneration"] ["installPackages" "writeBoundary"]', source)

    def test_preflight_rejects_symlinked_parent_without_copy(self):
        outside = tempfile.TemporaryDirectory()
        self.addCleanup(outside.cleanup)
        (pathlib.Path(outside.name) / 'AGENTS.md').write_text('old')
        (pathlib.Path(self.directory.name) / '.codex').symlink_to(outside.name)
        result = self.shell(self.activation_function('check_instruction_path') +
                            '\ncheck_instruction_path "$HOME/.codex" parent')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('Unsafe agent instruction path', result.stderr)
        self.assertEqual(sorted(p.name for p in pathlib.Path(outside.name).iterdir()), ['AGENTS.md'])

    def test_preflight_rejects_invalid_types_without_writes(self):
        home = pathlib.Path(self.directory.name)
        for name, kind in (('destination', 'destination'), ('parent', 'parent')):
            with self.subTest(kind=kind):
                path = home / name
                if kind == 'destination':
                    path.mkdir()
                else:
                    path.write_text('unchanged')
                before = sorted(p.name for p in home.iterdir())
                result = self.shell(self.activation_function('check_instruction_path') +
                                    f'\ncheck_instruction_path "$HOME/{name}" {kind}')
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('Unsafe agent instruction path', result.stderr)
                self.assertEqual(sorted(p.name for p in home.iterdir()), before)
                if kind == 'parent':
                    self.assertEqual(path.read_text(), 'unchanged')

    def test_regular_files_migrated(self):
        destination = pathlib.Path(self.directory.name) / 'destination'
        source = pathlib.Path(self.directory.name) / 'source'
        source.write_text('new')
        for contents in ('new', 'old'):
            with self.subTest(contents=contents):
                destination.write_text(contents)
                result = self.shell('run() { "$@"; }\n' + self.activation_function('backup_instruction') + '\n' + self.activation_function('replace_instruction') +
                                    '\ninstruction_destinations=()\ninstruction_sources=()\nbackup_instruction "$HOME/destination" "$HOME/source"\n' +
                                    'for i in "${!instruction_destinations[@]}"; do replace_instruction "${instruction_destinations[$i]}" "${instruction_sources[$i]}"; done')
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertTrue(destination.is_symlink())
                self.assertEqual(destination.resolve(), source)
                destination.unlink()
                backups = list(destination.parent.glob('destination.pre-dotfiles-*'))
                self.assertEqual(len(backups), int(contents == 'old'))
                if backups:
                    self.assertEqual(backups[0].read_text(), 'old')
                    backups[0].unlink()

    def test_backup_failure_keeps_all_destinations(self):
        home = pathlib.Path(self.directory.name)
        (home / 'first').write_bytes(b'same bytes')
        (home / 'first-source').write_bytes(b'same bytes')
        (home / 'second').write_bytes(b'original bytes')
        (home / 'second-source').write_bytes(b'new bytes')
        script = ('run() { if [ "$1" = cp ]; then return 1; fi; "$@"; }\n' +
                  self.activation_function('backup_instruction') +
                  '\ninstruction_destinations=()\ninstruction_sources=()\n' +
                  'backup_instruction "$HOME/first" "$HOME/first-source"\n' +
                  'backup_instruction "$HOME/second" "$HOME/second-source"\n' +
                  'for i in "${!instruction_destinations[@]}"; do replace_instruction "${instruction_destinations[$i]}" "${instruction_sources[$i]}"; done')
        result = self.shell(script)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('Failed to back up agent instruction', result.stderr)
        self.assertEqual((home / 'first').read_bytes(), b'same bytes')
        self.assertEqual((home / 'second').read_bytes(), b'original bytes')

    def test_second_replacement_failure_preserves_destinations(self):
        home = pathlib.Path(self.directory.name)
        for name, contents in (('first', 'old first'), ('second', 'old second'),
                               ('first-source', 'new first'), ('second-source', 'new second')):
            (home / name).write_text(contents)
        script = ('run() { if [ "$1" = mv ] && [ "$6" = "$HOME/second" ]; then return 1; fi; "$@"; }\n' +
                  self.activation_function('backup_instruction') + '\n' +
                  self.activation_function('replace_instruction') +
                  '\ninstruction_destinations=()\ninstruction_sources=()\n' +
                  'backup_instruction "$HOME/first" "$HOME/first-source"\n' +
                  'backup_instruction "$HOME/second" "$HOME/second-source"\n' +
                  'for i in "${!instruction_destinations[@]}"; do replace_instruction "${instruction_destinations[$i]}" "${instruction_sources[$i]}"; done')
        result = self.shell(script)
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn('Failed to replace agent instruction', result.stderr)
        self.assertTrue((home / 'first').is_symlink())
        self.assertEqual((home / 'first').resolve(), home / 'first-source')
        self.assertFalse((home / 'second').is_symlink())
        self.assertEqual((home / 'second').read_text(), 'old second')
        self.assertEqual(list(home.glob('*.dotfiles-tmp-*')), [])

    def test_team_rules_match(self):
        def rules(path):
            return section(path, TEAM_RULES_HEADING)
        self.assertEqual(rules(ROOT / 'config/codex/AGENTS.md'), rules(ROOT / 'config/codex/developer-instructions.md'))
        claude_path = ROOT / 'config/claude/CLAUDE.md'
        claude = (rules(claude_path) + section(claude_path, HOW_TO_ASK_HEADING)).lower()
        codex = rules(ROOT / 'config/codex/AGENTS.md').lower()
        shared = [
            ('merges', 'forgejo', 'review', 'falsifier'),
            ('claim live work',), ('host, cluster, dns',), ('doubt', 'falsifier'),
            ('orchestrator', 'push', 'merge'), ('local commit only',), ('understandable on its own',), ('recommended',), ('60 seconds',),
            ('full hostnames',), ('agent-access.md',), ('task',), ('5 minutes',),
        ]
        for keywords in shared:
            for keyword in keywords:
                self.assertIn(CLAUDE_WORDING_MAPPING.get(keyword, keyword), claude)
                self.assertIn(keyword, codex.replace('five minutes', '5 minutes'))
        for keyword in ('structured question tool', 'remote control', 'idle', 'unchanged', 'brief'):
            self.assertIn(keyword, codex)



if __name__ == '__main__':
    unittest.main()
