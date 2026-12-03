#!/usr/bin/env bash
# Two contracts:
#  1. Every scripts/test-* is either a named Hydra check or a host check in repo-check.
#  2. Every relative path that home/modules (and the other nix sources the
#     activation package is built from) pulls in exists in the repository. The
#     activation package is built in Hydra, so a reference to a missing script
#     or config file must fail here, statically, before an activation build.
#
# Falsifier for (2): add `${../../scripts/missing}` to any home module, or
# `${./borg/}` to a module without a home/modules/borg directory; this test
# must fail.
#
# Retired with the local nix build gate (repo-check.sh no longer builds locally):
# untracked docs skip the build, a dirty referenced file requests the build,
# and the gate must not over-match scripts/repo-check.sh.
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

# Nix sources the activation package is built from. config/direnv is scanned
# because the vendored direnv export-shell guard is referenced from a .nix file
# there, not from a home module.
nix_source_roots=("$root/home" "$root/flake.nix" "$root/config/direnv")
# Interpolations and file reads are real path references, never prose.
path_reference_re='(\$\{|builtins\.(readFile|readDir|path) +)\.{1,2}/[A-Za-z0-9_./+-]*'
any_relative_token_re='(\.{1,2}/)+[A-Za-z0-9_./+-]+'

# Print "<repo-relative file>\t<token>" for each match of the regex $1.
scan_nix_sources() {
	grep -rHoE "$1" "${nix_source_roots[@]}" 2>/dev/null | sed -E "s#^$root/##; s#:#\t#"
}

# Resolve a token against the referencing file's directory: `../x` from
# home/modules/y.nix is home/x while from home/y.nix it is the repo-root x, so a
# flat prefix grep cannot resolve them.
resolve_reference() {
	realpath -m --relative-to="$root" "$(dirname "$root/$1")/$2"
}

failures=0
report_missing() {
	printf 'FAIL: %s references %s (%s) but it does not exist\n' "$1" "$2" "$3" >&2
	failures=$((failures + 1))
}

# The scan must see references at all, or every check below passes vacuously.
module_scripts="$(grep -rhoE '\.\./\.\./scripts/[A-Za-z0-9_.-]+' "$root/home/modules" | sort -u)"
if [[ -z "$module_scripts" ]]; then
	echo "FAIL: no ../../scripts/ references found under home/modules; this test's own scan is broken" >&2
	exit 1
fi
while IFS= read -r reference; do
	script="${reference#../../}"
	if [[ -e "$root/$script" ]]; then
		printf 'ok   %s exists\n' "$script"
	else
		report_missing home/modules "$reference" "$script"
	fi
done <<<"$module_scripts"

# `${./dir/}` interpolates a whole directory (home/modules/borg when present).
# A prose token such as the remote `./borg/` path in a string is not one, so
# only real interpolations and file reads must resolve.
path_references="$(scan_nix_sources "$path_reference_re")"
if [[ -z "$path_references" ]]; then
	echo "FAIL: no path interpolations or file reads found; this test's own scan is broken" >&2
	exit 1
fi
while IFS=$'\t' read -r file match; do
	token="${match##*[ \{]}"
	resolved="$(resolve_reference "$file" "$token")"
	[[ -e "$root/$resolved" ]] || report_missing "$file" "$token" "$resolved"
done <<<"$path_references"

# Any relative token that lands in scripts/ or config/ names a repository file
# even outside an interpolation; it must exist. Other tokens (remote paths,
# `./...`) are not checked.
any_references="$(scan_nix_sources "$any_relative_token_re")"
purpose_backbone_referenced=false
while IFS=$'\t' read -r file token; do
	resolved="$(resolve_reference "$file" "$token")"
	case "$resolved" in
	scripts/* | config/*)
		[[ -e "$root/$resolved" ]] || report_missing "$file" "$token" "$resolved"
		;;
	*) ;;
	esac
	[[ "$resolved" != config/agents/purpose-backbone.md ]] || purpose_backbone_referenced=true
done <<<"$any_references"

# builtins.readFile'd markdown is a real dependency: it must stay referenced and present.
if [[ "$purpose_backbone_referenced" != true || ! -e "$root/config/agents/purpose-backbone.md" ]]; then
	echo "FAIL: config/agents/purpose-backbone.md is no longer referenced by a module, or is missing" >&2
	failures=$((failures + 1))
fi

if ((failures > 0)); then
	printf '%s missing relative path reference(s)\n' "$failures" >&2
	exit 1
fi
echo "every module-referenced script and config path exists"
