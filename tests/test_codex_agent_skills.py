"""Checks that Codex can see the agent roles Home Manager installs.

Purpose: Codex only spawns roles that exist as ~/.codex/agents/*.toml. These
checks fail when a role file is not installed. Home Manager installs no skills
(they come through ergo serve and ccgw); the flake check home-no-agent-skills
enforces that. Pure standard library, so they run without a Nix build.
"""
import pathlib
import tomllib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
MODULE = ROOT / "home/modules/agent-instructions.nix"
AGENTS_DIR = ROOT / "config/codex/agents"
REPAIR_ROLES = {
    "repair-adversarial-reviewer", "repair-combatant", "repair-coordinator",
    "repair-domain-specialist", "repair-evaluation-lead", "repair-evidence-scout",
    "repair-lesson-distiller", "repair-promotion-reviewer", "repair-reproducer",
    "repair-secretary",
}


def nix_source():
    return MODULE.read_text()


class AgentRoleInstallTest(unittest.TestCase):
    def test_every_role_file_is_installed_without_a_list(self):
        source = nix_source()
        self.assertIn("builtins.attrNames (builtins.readDir ../../config/codex/agents)", source)
        self.assertNotRegex(source, r'codex/agents/[A-Za-z0-9_-]+\.toml',
                            "role files must come from readDir, not a hand-kept list")
        for marker in ('".codex/agents/${roleFile}"', 'check_instruction_path "$HOME/.codex/agents/${roleFile}" destination',
                       'backup_instruction "$HOME/.codex/agents/${roleFile}"'):
            self.assertIn(marker, source)

    def test_role_files_are_valid_and_complete(self):
        files = sorted(AGENTS_DIR.iterdir())
        self.assertTrue(files)
        for path in files:
            with self.subTest(role=path.name):
                self.assertEqual(path.suffix, ".toml")
                self.assertTrue(path.is_file() and not path.is_symlink())
                role = tomllib.loads(path.read_text())
                self.assertEqual(role["name"], path.stem)
                for key in ("description", "developer_instructions"):
                    self.assertTrue(role.get(key, "").strip(), key)

    def test_repair_personas_present(self):
        present = {p.stem for p in AGENTS_DIR.glob("*.toml")}
        self.assertEqual(REPAIR_ROLES - present, set())
        self.assertIn("mr-beam", present)


if __name__ == "__main__":
    unittest.main()
