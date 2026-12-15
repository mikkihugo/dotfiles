#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")"/../.. && pwd)"
PROFILE=${1:?profile required}
MANIFEST="$ROOT_DIR/profiles/$PROFILE/links.json"

if [[ ! -f "$MANIFEST" ]]; then
	echo "Missing manifest: $MANIFEST" >&2
	exit 1
fi

BACKUP_DIR="${DOTFILES_BACKUP_DIR:-$HOME/.dotfiles-backup-$(date +%Y%m%d-%H%M%S)}"
export DOTFILES_BACKUP_DIR="$BACKUP_DIR"
mkdir -p "$BACKUP_DIR"

if ! command -v jq >/dev/null 2>&1; then
	flake_ref=$(bash "$ROOT_DIR/scripts/lib/flake-source.sh" "$ROOT_DIR")
	exec nix shell --extra-experimental-features 'nix-command flakes' --inputs-from "$flake_ref" nixpkgs#jq --command bash "$0" "$PROFILE"
fi

expand_target() {
	local rest=$1 prefix='' match name
	# The dollar signs are literal characters in the manifest syntax.
	# shellcheck disable=SC2016
	local variable='\$\{([a-zA-Z_][a-zA-Z_0-9]*)\}|\$([a-zA-Z_][a-zA-Z_0-9]*)'
	while [[ "$rest" =~ $variable ]]; do
		match=${BASH_REMATCH[0]}
		name=${BASH_REMATCH[1]:-${BASH_REMATCH[2]}}
		prefix+="${rest%%"$match"*}${!name-$match}"
		rest=${rest#*"$match"}
	done
	rest=$prefix$rest
	# shellcheck disable=SC2088
	case "$rest" in
	'~') printf '%s' "$HOME" ;;
	'~/'*) printf '%s/%s' "$HOME" "${rest:2}" ;;
	*) printf '%s' "$rest" ;;
	esac
}

# Parse the complete manifest before changing any links.
links=$(jq -ces 'if length != 1 or (.[0] | type) != "object" then error("expected one manifest")
  else .[0] | (((.links // {}) | to_entries | map(. + {seed: false}))
    + ((.seeds // {}) | to_entries | map(. + {seed: true})))
  | if all(.[]; .value | type == "string") then . else error("link sources must be strings") end
  end' "$MANIFEST")
while IFS= read -r -d '' raw_target && IFS= read -r -d '' raw_source && IFS= read -r -d '' seed; do
	target=$(expand_target "$raw_target")
	if [[ "$raw_source" != /* ]]; then
		raw_source="$ROOT_DIR/$raw_source"
	fi
	source=$(realpath -e -- "$raw_source") || {
		echo "Source missing: $raw_source" >&2
		exit 1
	}
	mkdir -p -- "$(dirname -- "$target")"
	if [[ "$seed" == true ]]; then
		if [[ ! -e "$target" && ! -L "$target" ]]; then
			install -m 600 -- "$source" "$target"
			printf 'seeded %s from %s\n' "$target" "$source"
		fi
		continue
	fi
	if [[ "$target" -ef "$source" ]]; then
		continue
	fi
	if [[ -e "$target" || -L "$target" ]]; then
		case "$target" in
		"$HOME"/*) backup_path="$BACKUP_DIR/${target#"$HOME"/}" ;;
		*) backup_path="$BACKUP_DIR/$(basename -- "$target")" ;;
		esac
		mkdir -p -- "$(dirname -- "$backup_path")"
		mv -fT -- "$target" "$backup_path"
	fi
	ln -s -- "$source" "$target"
	printf 'linked %s -> %s\n' "$target" "$source"
done < <(jq -j '.[] | .key, "\u0000", .value, "\u0000", (.seed | tostring), "\u0000"' <<<"$links")
