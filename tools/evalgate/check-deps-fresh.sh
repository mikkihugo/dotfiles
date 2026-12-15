#!/usr/bin/env bash
# Check that the go2nix lock matches the module dependencies.
set -euo pipefail
cd "$(dirname "$0")"
go2nix check -lockfile go2nix.toml
