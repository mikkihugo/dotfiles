"""Checks that Codex can see the agent roles and skills Home Manager installs.

Purpose: Codex only lists a skill when its directory is a symlink or its
SKILL.md is a regular file (a symlinked SKILL.md is skipped), and it only
spawns roles that exist as ~/.codex/agents/*.toml. These checks fail when a
role file is not installed or a skill would be linked as a bare SKILL.md.
Pure standard library, so they run without a Nix build.
"""
import os
import pathlib
import re
import subprocess
import tempfile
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


def shell_function(source, name):
    lines = source.splitlines()
    start = next(i for i, line in enumerate(lines) if line.strip() == f"{name}() {{")
    indent = len(lines[start]) - len(lines[start].lstrip())
    end = next(i for i in range(start + 1, len(lines))
               if lines[i] == " " * indent + "}")
    return "\n".join(line[indent:] for line in lines[start:end + 1])


class AgentRoleInstallTest(unittest.TestCase):
    def test_every_role_file_is_installed_without_a_list(self):
        source = nix_source()
        self.assertIn("builtins.attrNames (builtins.readDir ../../config/codex/agents)", source)
        self.assertNotRegex(source, r'codex/agents/[A-Za-z0-9_-]+\.toml',
                            "role files must come from readDir, not a hand-kept list")
        self.assertNotIn('".codex/agents/${roleFile}"', source)
        self.assertIn('check_instruction_path "$HOME/.codex/agents/${roleFile}" destination', source)
        self.assertIn('installCodexAgentRoles = lib.hm.dag.entryAfter ["linkGeneration"]', source)
        self.assertIn('run ${pkgs.bash}/bin/bash ${./install-codex-roles.sh} ${../../config/codex/agents}', source)
        subprocess.run(["bash", "tests/codex-role-install.sh"], cwd=ROOT, check=True)

    def test_role_files_are_valid_and_complete(self):
        files = sorted(AGENTS_DIR.iterdir())
        self.assertTrue(files)
        for path in files:
            with self.subTest(role=path.name):
                self.assertEqual(path.suffix, ".toml")
                self.assertTrue(path.is_file() and not path.is_symlink())
                role = tomllib.loads(path.read_text())
                self.assertEqual(role["name"], path.stem)
                self.assertIn(f"~/.dotfiles/config/codex/agents/{path.name} and apply it as the servers rule in AGENTS.md says", path.read_text())
                for nickname in role.get("nickname_candidates", []):
                    self.assertRegex(nickname, r"^[A-Za-z0-9 _-]+$")
                for key in ("description", "developer_instructions"):
                    self.assertTrue(role.get(key, "").strip(), key)

    def test_read_only_helpers(self):
        for name, model, effort in (("quick-check", "gpt-6-luna", "low"),
                                    ("researcher", "gpt-6.1-terra", "medium")):
            role = tomllib.loads((AGENTS_DIR / f"{name}.toml").read_text())
            self.assertEqual((role["model"], role["model_reasoning_effort"], role["sandbox_mode"]),
                             (model, effort, "read-only"))

    def test_repair_personas_present(self):
        present = {p.stem for p in AGENTS_DIR.glob("*.toml")}
        self.assertEqual(REPAIR_ROLES - present, set())
        self.assertIn("mr-beam", present)


class SkillInstallTest(unittest.TestCase):
    def test_skills_are_linked_as_directories_not_files(self):
        source = nix_source()
        self.assertIn("agentSkillDirectories = {", source)
        for name in ("repair-learning", "using-skills", "purpose-first"):
            self.assertRegex(source, rf"\n\s+{name} =\s+")
        self.assertIn('".agents/skills/${skillName}"', source)
        nested = re.findall(r'"\.(?:agents|codex)/skills/[^"/$]+/[^"]+"', source)
        self.assertEqual(nested, [], "a link under a skill directory makes SKILL.md a bare symlink")
        link_block = source[source.index("agentSkillLinks ="):source.index("mergeCodexDeveloperInstructions =")]
        self.assertNotIn("recursive = true", link_block)

    def test_repair_learning_prefers_the_purpose_bundle(self):
        source = nix_source()
        self.assertIn('then purposeSkills + "/repair-learning"', source)
        self.assertIn('else ../../config/agents/skills/repair-learning', source)

    def test_repo_skill_sources_have_regular_skill_files(self):
        skills = ROOT / "config/agents/skills"
        found = sorted(skills.glob("*/SKILL.md"))
        self.assertIn(skills / "repair-learning/SKILL.md", found)
        for path in found:
            with self.subTest(skill=path.parent.name):
                self.assertFalse(path.is_symlink())
                front = path.read_text().split("---")[1]
                self.assertRegex(front, rf"(?m)^name:\s*{re.escape(path.parent.name)}\s*$")
                self.assertRegex(front, r"(?m)^description:\s*\S")
        self.assertTrue((skills / "repair-learning/references/persona-prompts.md").is_file())

    def test_preflight_covers_every_skill_directory(self):
        source = nix_source()
        self.assertIn('check_skill_directory "$HOME/.agents/skills/${skillName}"', source)
        self.assertNotIn('repair-learning" parent', source)


class SkillDirectoryPreflightTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.home = pathlib.Path(self.directory.name)
        self.function = shell_function(nix_source(), "check_skill_directory")

    def check(self, relative):
        return subprocess.run(["bash", "-e", "-c", f'{self.function}\ncheck_skill_directory "$HOME/{relative}"'],
                              env={**os.environ, "HOME": str(self.home)}, capture_output=True, text=True)

    def test_absent_directory_is_accepted(self):
        self.assertEqual(self.check("skills/none").returncode, 0)

    def test_old_per_file_layout_is_accepted(self):
        skill = self.home / "skills/old/references"
        skill.mkdir(parents=True)
        (self.home / "skills/old/SKILL.md").symlink_to("/nix/store/aaa-files/SKILL.md")
        (skill / "doc.md").symlink_to("/nix/store/aaa-files/doc.md")
        self.assertEqual(self.check("skills/old").returncode, 0)

    def test_local_file_is_refused_and_kept(self):
        skill = self.home / "skills/local"
        skill.mkdir(parents=True)
        (skill / "SKILL.md").write_text("mine")
        result = self.check("skills/local")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("local file would be lost", result.stderr)
        self.assertEqual((skill / "SKILL.md").read_text(), "mine")

    def test_foreign_symlink_inside_is_refused(self):
        skill = self.home / "skills/foreign"
        skill.mkdir(parents=True)
        (skill / "SKILL.md").symlink_to("/tmp/elsewhere.md")
        self.assertNotEqual(self.check("skills/foreign").returncode, 0)

    def test_symlink_outside_store_is_refused(self):
        (self.home / "skills").mkdir()
        (self.home / "skills/out").symlink_to(self.home)
        result = self.check("skills/out")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("outside the Nix store", result.stderr)

    def test_regular_file_is_refused(self):
        (self.home / "skills").mkdir()
        (self.home / "skills/file").write_text("x")
        self.assertNotEqual(self.check("skills/file").returncode, 0)

    def test_store_symlink_is_accepted(self):
        store = pathlib.Path("/nix/store")
        entries = [p for p in store.iterdir() if p.is_dir()][:1] if store.is_dir() else []
        if not entries:
            self.skipTest("no /nix/store entry to link to")
        (self.home / "skills").mkdir()
        (self.home / "skills/linked").symlink_to(entries[0])
        self.assertEqual(self.check("skills/linked").returncode, 0)


if __name__ == "__main__":
    unittest.main()
