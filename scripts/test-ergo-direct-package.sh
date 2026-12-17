#!/usr/bin/env bash
# Purpose: `ergo` on PATH is the Engine ergo package itself, installed by
#   Home Manager, with no launcher or wrapper in between (Mikael 2026-12-10
#   00:09 CET: "WE DONT USE LAUNCHER").
# Consumer: scripts/repo-check.sh (bash-unit-tests).
# Failure boundary: a launcher, a wrapper or a stale manifest digest creeps
#   back, and `ergo` starts a Nix client or is refused by its own manifest.
# Falsifier: re-add tools/ergo-launcher, point file.".local/bin/ergo" at a
#   launcher, or leave command_contract_digest at the old value, and this
#   must fail.
#
# Hermetic and offline: reads repository files only. No network, no
# `nix eval`, no `nix build`.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"

failures=0
fail() {
	printf 'FAIL: %s\n' "$1" >&2
	failures=$((failures + 1))
}
ok() {
	printf 'ok   %s\n' "$1"
}

# The route-table digest the deployed ergo reports
# (`ergo ops contract check`, 2026-12-17). A manifest digest must move in the
# same change as the ergo pin when the pinned binary's canonical route-table
# digest changes; unchanged routes keep the same digest across pin bumps.
deployed_digest="sha256:f17e543c3716aa8ab34e3be560871796deec8e33b5d55c888532ea8e2851862a"

# (a) The launcher source is gone.
if [[ -e "$root/tools/ergo-launcher" ]]; then
	fail "tools/ergo-launcher still exists"
else
	ok "tools/ergo-launcher is gone"
fi

# (b) No launcher wiring remains outside docs.
hits="$(cd "$root" && rg -n "ergo-launcher|ergoLauncher" \
	--glob "!docs/**" --glob "!.worktrees/**" --glob "!scripts/test-ergo-direct-package.sh" . || true)"
if [[ -n "$hits" ]]; then
	fail "launcher references remain:"
	printf '%s\n' "$hits" >&2
else
	ok "no ergo-launcher reference outside docs"
fi

# (c) Home Manager installs the Engine ergo package at ~/.local/bin/ergo.
module="$root/home/modules/repository-operator.nix"
if rg -q 'source = "\$\{ergo\}/bin/ergo";' "$module"; then
	ok "file.\".local/bin/ergo\" is the Engine ergo package"
else
	fail "file.\".local/bin/ergo\" is not \${ergo}/bin/ergo in $module"
fi
if rg -q 'REPOSITORY_OPERATOR_BIN = "\$\{ergo\}/bin/ergo";' "$module"; then
	ok "REPOSITORY_OPERATOR_BIN is the Engine ergo package"
else
	fail "REPOSITORY_OPERATOR_BIN is not \${ergo}/bin/ergo in $module"
fi

# (d) The Engine input is a Forgejo input, not GitHub.
if rg -q 'url = "git\+ssh://git@git\.centralcloud\.net:2222/singularity/singularity-engine(\?[^"]*)?";' "$root/flake.nix"; then
	ok "singularity-engine input is on Forgejo"
else
	fail "singularity-engine input is not the Forgejo git+ssh URL"
fi

# (e) The manifest digest is the deployed route-table digest.
manifest="$root/.purpose/repository-operator-target.v1.json"
if rg -q "\"command_contract_digest\": \"$deployed_digest\"" "$manifest"; then
	ok "manifest digest is the deployed route-table digest"
else
	fail "manifest digest is not $deployed_digest"
fi

if ((failures > 0)); then
	printf '%d failure(s)\n' "$failures" >&2
	exit 1
fi
printf 'all checks passed\n'
