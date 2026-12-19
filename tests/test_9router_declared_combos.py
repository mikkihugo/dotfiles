#!/usr/bin/env python3
"""Contract test for the declared 9router Kimi combo membership.

`kimi-k3.1-pro` and `kimi-k2.8` must route to distinct upstream models. When a
combo carries fallback members from another route, 9router's empty-response
failover silently serves answers from that other upstream instead of failing.

Run: python3 tests/test_9router_declared_combos.py
"""

from __future__ import annotations

import json
import unittest
from pathlib import Path
from typing import TypedDict

ROOT = Path(__file__).resolve().parent.parent
DECLARED_JSON = ROOT / "config" / "9router" / "declared.json"
KIMI_K3_1_PRO_COMBO = "kimi-k3.1-pro"
KIMI_K2_8_COMBO = "kimi-k2.8"
KIMI_K3_1_PRO_MEMBERS = ["kimi/k3.1-pro"]
KIMI_K2_8_MEMBERS = ["kimi/kimi-for-coding"]


class DeclaredCombo(TypedDict):
    """Declared 9router combo entry."""

    name: str
    kind: str | None
    models: list[str]


def load_combos() -> list[DeclaredCombo]:
    """Read the declared combos from config/9router/declared.json.

    Returns:
        The combo entries declared for the gateway.

    Raises:
        AssertionError: If the file is missing, unreadable, or has no combos list.
    """
    if not DECLARED_JSON.is_file():
        raise AssertionError(f"missing declared combos file: {DECLARED_JSON}")
    data = json.loads(DECLARED_JSON.read_text(encoding="utf-8"))
    combos = data.get("combos")
    if not isinstance(combos, list) or not combos:
        raise AssertionError(f"{DECLARED_JSON}: no combos list")
    return combos


def combo_members(combo_name: str) -> list[str]:
    """Return the ordered upstream members of one declared combo.

    Args:
        combo_name: Name of the combo to look up.

    Returns:
        Ordered list of upstream model identifiers.

    Raises:
        AssertionError: If the combo is absent or its models field is invalid.
    """
    matches = [combo for combo in load_combos() if combo.get("name") == combo_name]
    if len(matches) != 1:
        raise AssertionError(
            f"{DECLARED_JSON}: expected 1 combo named {combo_name!r}, got {len(matches)}"
        )
    members = matches[0].get("models")
    if not isinstance(members, list) or not all(isinstance(m, str) for m in members):
        raise AssertionError(f"{combo_name}: models must be a list of strings")
    return members


class DeclaredKimiCombosTest(unittest.TestCase):
    """Verify Kimi combos keep single, disjoint upstream routes."""

    def test_kimi_k3_1_pro_members_when_declared_route_only_to_k3_1_pro(self) -> None:
        self.assertEqual(combo_members(KIMI_K3_1_PRO_COMBO), KIMI_K3_1_PRO_MEMBERS)

    def test_kimi_k2_8_members_when_declared_route_only_to_kimi_for_coding(
        self,
    ) -> None:
        self.assertEqual(combo_members(KIMI_K2_8_COMBO), KIMI_K2_8_MEMBERS)

    def test_kimi_combo_members_when_compared_share_no_upstream(self) -> None:
        shared = set(combo_members(KIMI_K3_1_PRO_COMBO)) & set(
            combo_members(KIMI_K2_8_COMBO)
        )
        self.assertEqual(shared, set())


if __name__ == "__main__":
    unittest.main(verbosity=2)
