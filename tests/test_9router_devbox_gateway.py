#!/usr/bin/env python3
"""Purpose contract: devbox 9router gateway stays retired after migration to WSL.

Purpose: Prevent Home Manager on cc-fr-lau-devbox-01 from re-creating or starting
the retired 9router gateway unit (which would race WSL's gateway and rotate
OAuth refresh tokens concurrently).
Consumer: Operators and agents running `home-manager switch` on devbox after
9router moved to WSL (127.0.0.1:20128).
Falsifier: Evaluating home/modules/9router.nix for hostname
"cc-fr-lau-devbox-01" yields a truthy mkIf condition (managed config active).
If this assertion fails while devbox still gets a unit, the guard regressed.

Run: python3 tests/test_9router_devbox_gateway.py
"""

from __future__ import annotations

import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MODULE = ROOT / "home" / "modules" / "9router.nix"


class DevboxGatewayRetiredTest(unittest.TestCase):
    def test_devbox_module_config_is_disabled(self) -> None:
        nix_expr = (
            f"let m = import {MODULE} {{ "
            "lib = import <nixpkgs/lib>; pkgs = {}; hostname = \"cc-fr-lau-devbox-01\"; "
            "ninerouter = null; }; in m.config.condition or true"
        )
        out = subprocess.check_output(
            ["nix-instantiate", "--eval", "--expr", nix_expr],
            text=True,
        ).strip()
        self.assertEqual(
            out,
            "false",
            "9router module still manages a devbox config block on cc-fr-lau-devbox-01",
        )


if __name__ == "__main__":
    unittest.main()
