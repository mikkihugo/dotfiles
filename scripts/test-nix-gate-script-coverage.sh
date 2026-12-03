#!/usr/bin/env bash
# Every repository test is either a named Hydra check or a host check in repo-check.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
: "${DOTFILES_TEST_SCRIPTS:?use checks.<system>.test-nix-gate-script-coverage}"
: "${DOTFILES_TEST_CHECKS:?missing check names}"
: "${DOTFILES_HOST_TESTS:?missing host test names}"

expected=()
while IFS= read -r script; do
	if grep -Fxq "$script" <<<"$DOTFILES_HOST_TESTS"; then
		grep -Fq "scripts/$script\"" "$root/scripts/repo-check.sh"
	else
		expected+=("${script%.*}")
		if grep -Fq "scripts/$script\"" "$root/scripts/repo-check.sh"; then
			printf 'FAIL: %s also runs in repo-check\n' "$script" >&2
			exit 1
		fi
	fi
done <<<"$DOTFILES_TEST_SCRIPTS"

diff -u --label 'expected checks' --label 'declared checks' \
	<(printf '%s\n' "${expected[@]}" | LC_ALL=C sort) \
	<(LC_ALL=C sort <<<"$DOTFILES_TEST_CHECKS")
printf 'every script test has one check entry point\n'
