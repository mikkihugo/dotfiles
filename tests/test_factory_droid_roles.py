#!/usr/bin/env python3
"""Contract test for the Factory droid role assignments.

Checks three things that fail silently in production:

1. Every droid's `model:` is a custom model id that exists in the shared
   9Router catalog. An undefined id does not error; Droid falls back to the
   default model and the droid quietly stops being the role it claims.
2. Every droid file in `config/factory/droids/` is linked by
   `home/modules/files.nix`. Home Manager enumerates these one by one, so a
   droid file that is not listed never reaches `~/.factory/droids/`.
3. Every droid carries the shared `## Coordination` rules, so a new role
   cannot be added without the live-change and board-read rules.

Run: python3 tests/test_factory_droid_roles.py
"""

from __future__ import annotations

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DROID_DIR = ROOT / "config" / "factory" / "droids"
FILES_NIX = ROOT / "home" / "modules" / "files.nix"

# Custom model ids that exist in the shared Factory 9Router catalog (revision
# 44, re-verified live with `droid doctor --checks custom-models` on
# 2026-12-10) or in this host's personal settings. Keep this list explicit:
# the point of the test is to catch a droid pointing at an id nobody serves.
ALLOWED_MODELS = {
    # Volume and mission work.
    "custom:9router-minimax-m3-1-flash",
    # ChatGPT plan, review and reasoning precision.
    "custom:chatgpt-gpt-6-2-sol",
    "custom:chatgpt-gpt-6-1-terra",
    # Kimi plan: highest bug-finding recall in the Kodus PR-review benchmark.
    "custom:9router-kimi-k3-1-pro",
    # Ollama Cloud: Amazon Ergo, Mistral Large 4.
    "custom:9router-ergo",
    "custom:9router-mistral-large-4",
    # OpenCode Go: LongCat 2.5, Qwen 4 Max, GLM-5.3 Flash.
    "custom:9router-longcat-2-5",
    "custom:9router-qwen4-max",
    "custom:9router-glm-5-3-flash",
}

FRONTMATTER = re.compile(r"\A---\n(.*?)\n---\n", re.DOTALL)


def parse_droid(path: Path) -> dict[str, str]:
    text = path.read_text(encoding="utf-8")
    match = FRONTMATTER.match(text)
    if match is None:
        raise AssertionError(f"{path.name}: no YAML frontmatter block")
    fields: dict[str, str] = {}
    for line in match.group(1).splitlines():
        if not line.strip() or line.startswith((" ", "\t", "#")):
            continue
        key, _, value = line.partition(":")
        fields[key.strip()] = value.strip()
    return fields


def linked_droid_names() -> set[str]:
    text = FILES_NIX.read_text(encoding="utf-8")
    return set(re.findall(r'"\.factory/droids/([^"]+)"\s*=\s*\{', text))


class DroidRoleTest(unittest.TestCase):
    def setUp(self) -> None:
        self.droid_files = sorted(DROID_DIR.glob("*.md"))
        self.assertTrue(self.droid_files, "no droid definitions found")

    def test_every_droid_model_is_a_known_custom_id(self) -> None:
        for path in self.droid_files:
            with self.subTest(droid=path.name):
                model = parse_droid(path).get("model", "")
                self.assertTrue(
                    model.startswith("custom:"),
                    f"{path.name}: model must be a custom id, got {model!r}",
                )
                self.assertIn(
                    model,
                    ALLOWED_MODELS,
                    f"{path.name}: model {model!r} is not in the shared catalog",
                )

    def test_every_droid_has_name_description_and_effort(self) -> None:
        for path in self.droid_files:
            with self.subTest(droid=path.name):
                fields = parse_droid(path)
                self.assertTrue(fields.get("name"), f"{path.name}: missing name")
                self.assertTrue(
                    fields.get("description"), f"{path.name}: missing description"
                )
                self.assertIn(
                    fields.get("reasoningEffort", ""),
                    {"low", "medium", "high", "none"},
                    f"{path.name}: invalid reasoningEffort",
                )

    def test_droid_names_are_unique(self) -> None:
        names: list[str] = []
        for path in self.droid_files:
            names.append(parse_droid(path).get("name", path.stem))
        self.assertEqual(len(names), len(set(names)), "duplicate droid names")

    def test_every_droid_file_is_linked_by_home_manager(self) -> None:
        linked = linked_droid_names()
        for path in self.droid_files:
            with self.subTest(droid=path.name):
                self.assertIn(
                    path.name,
                    linked,
                    f"{path.name} is not linked in home/modules/files.nix",
                )

    def test_no_unlinked_droid_entries_in_files_nix(self) -> None:
        linked = linked_droid_names()
        for name in sorted(linked):
            with self.subTest(droid=name):
                self.assertTrue(
                    (DROID_DIR / name).exists(),
                    f"files.nix links {name}, but no such droid file exists",
                )

    def test_every_droid_carries_coordination_rules(self) -> None:
        for path in self.droid_files:
            with self.subTest(droid=path.name):
                body = path.read_text(encoding="utf-8")
                self.assertIn(
                    "## Coordination",
                    body,
                    f"{path.name}: missing the shared Coordination rules",
                )


if __name__ == "__main__":
    unittest.main(verbosity=2)
