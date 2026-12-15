#!/usr/bin/env bash
# Merge the Nix-selected Goose defaults and seed its runtime credential.
set -euo pipefail

export FRAGMENT=$1
directory="$HOME/.config/goose"
config="$directory/config.yaml"
secrets="$directory/secrets.yaml"
export TOKEN_FILE="$HOME/.config/sops-nix/secrets/llm_gateway_api_key"

mkdir -p -- "$directory"
umask 077
work=$(mktemp -d -- "$directory/.goose-merge.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
printf '{}\n' >"$work/empty.yaml"

yaml() {
	yq --yaml-fix-merge-anchor-to-spec=true -p=yaml -o=yaml "$@"
}

replace_if_changed() {
	if [[ -L "$2" ]] || ! cmp -s -- "$1" "$2"; then
		mv -fT -- "$1" "$2"
	fi
	chmod 600 -- "$2"
}

source="$work/empty.yaml"
if [[ -f "$config" ]]; then
	source="$config"
fi

readable_yaml() {
	if ! types=$(yaml -r 'tag' "$1" 2>/dev/null) || [[ "$types" == *$'\n'* ]]; then
		printf 'WARNING: %s is not valid YAML for a single document\n' "$1" >&2
		return 1
	fi
}

if ! readable_yaml "$source"; then
	source="$work/empty.yaml"
	types=
fi
case "$types" in
'!!map' | '!!null' | '') ;;
*)
	if [[ ! -L "$config" ]]; then
		printf 'WARNING: %s does not contain a YAML object\n' "$config" >&2
		exit 0
	fi
	source="$work/empty.yaml"
	;;
esac

# Edit the YAML nodes directly so unrelated tags, values and anchors survive.
# shellcheck disable=SC2016
yaml '
  explode(.) | load(strenv(FRAGMENT)) as $spec
  | . = ((. // {}) + $spec.settings)
  | del(.GOOSE_PROVIDER, .GOOSE_MODEL)
  | .providers = ((.providers | select(tag == "!!map")) // {})
  | (.providers[] | select(tag == "!!map") | .enabled) = false
  | (.providers[] | select(tag == "!!map") | .configured) = false
  | .providers *= $spec.providers
  | .extensions = (((.extensions | select(tag == "!!map")) // {}) + $spec.extensions)
  | del(.extensions.orchestrator, .extensions."centralcloud-mcp-gateway")
' "$source" >"$work/config.yaml"
replace_if_changed "$work/config.yaml" "$config"

if [[ -f "$TOKEN_FILE" ]] && grep -q '[^[:space:]]' "$TOKEN_FILE"; then
	source="$work/empty.yaml"
	if [[ -f "$secrets" && ! -L "$secrets" ]]; then
		if readable_yaml "$secrets"; then
			source="$secrets"
		fi
	fi
	yaml '
	  . = ((. | select(tag == "!!map")) // {})
	  | .OPENAI_API_KEY = (load_str(strenv(TOKEN_FILE)) | sub("^\\s+|\\s+$", ""))
	' "$source" >"$work/secrets.yaml"
	replace_if_changed "$work/secrets.yaml" "$secrets"
else
	printf 'WARNING: missing sops llm_gateway_api_key; goose secrets.yaml not seeded\n' >&2
fi
