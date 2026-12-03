#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"

if grep -Eq '(^|[[:space:]])export[[:space:]]+(SCCACHE_|RUSTC_(WORKSPACE_)?WRAPPER)' "$root/shell/bash/bashrc"; then
	printf 'shell must not export sccache or Rust compiler wrapper variables\n' >&2
	exit 1
fi

matrix="${DOTFILES_SCCACHE_MATRIX:?use checks.<system>.test-sccache-profile-scope}"

# Home Manager must neither install sccache nor configure compiler wrappers.
jq -e 'all(.[]; . == {cargoConfig: null, sccachePackages: [], wrapperVariables: []})' <<<"$matrix" >/dev/null || {
	jq '{
    "cc-se-sto-devbox-01": .["cc-se-sto-devbox-01"],
    "mikki-laptop": .["mikki-laptop"],
    "mikki-bunker": .["mikki-bunker"],
    "mhugo": .mhugo
  }' <<<"$matrix" >&2
	printf 'sccache must not be configured by home-manager\n' >&2
	exit 1
}

printf 'sccache profile scope contract: ok\n'
