#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"

usage() {
	printf '%s\n' 'Usage: repo-check.sh [--help | --lint FILE...]'
}

lint_files() {
	local file
	local -a nix_files=()
	for file in "$@"; do
		[[ $file != *.nix ]] || nix_files+=("$file")
	done
	if ((${#nix_files[@]})); then
		alejandra --check "${nix_files[@]}"
		for file in "${nix_files[@]}"; do
			statix check "$file"
		done
		deadnix --fail "${nix_files[@]}"
	fi
	bash "$root/scripts/lint-staged-shell.sh" shellcheck "$@"
	bash "$root/scripts/lint-staged-shell.sh" shfmt "$@"
}

case "$#:${1-}" in
0:)
	printf '%s\n' 'See the matching revision in Hydra at https://hydra.centralcloud.net for x86_64-linux.checks and the Home Manager activation jobs.'
	status=0
	# Compares the vendored guard with the actual infra checkout at INFRA_ROOT.
	bash "$root/scripts/test-infra-guard-drift.sh" || status=1
	# Reads the live wrapper and its interpreter from the invoking user's home.
	node --test "$root/scripts/test-deployed-stable-shell.mjs" || status=1
	exit "$status"
	;;
1:--help)
	usage
	;;
*:--lint)
	shift
	if (($# == 0)); then
		usage >&2
		exit 2
	fi
	lint_files "$@"
	;;
*)
	usage >&2
	exit 2
	;;
esac
