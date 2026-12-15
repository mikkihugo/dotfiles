#!/usr/bin/env bash
# Decrypt only at activation time and install the PEM with owner-only permissions.
set -euo pipefail

source=$1
path=$2
destination=$3
label=$4

if ! document=$(sops --decrypt --output-type json "$source" 2>/dev/null); then
	printf 'WARNING: could not decrypt %s SSH key from SOPS\n' "$label" >&2
	exit 0
fi

if [[ -L "$destination" ]]; then
	destination=$(realpath -m -- "$destination")
fi

umask 077
temporary=$(mktemp -- "$(dirname -- "$destination")/.ssh-key.XXXXXXXX")
trap 'rm -f -- "$temporary"' EXIT
if ! printf '%s' "$document" | jq -je --argjson path "$path" '
    getpath($path)
    | if type != "string" then error("missing SSH private key")
      elif endswith("\n") then . else . + "\n" end
  ' >"$temporary"; then
	printf 'Could not extract %s SSH key from %s\n' "$label" "$source" >&2
	exit 1
fi
mv -fT -- "$temporary" "$destination"
