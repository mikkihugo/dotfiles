#!/usr/bin/env bash
# Apply one Home Manager MCP fragment to a client-owned JSON object.
set -euo pipefail

target=$1
fragment=$2
board_registry=${3:-}

fail() {
	printf 'MCP configuration: %s: %s\n' "$target" "$1" >&2
	exit 1
}

check_target() {
	[[ ! -L "$target" || -f "$target" ]] || fail 'symlink target is not a regular file'
	[[ ! -e "$target" || -f "$target" ]] || fail 'expected a regular file'
}

check_target
destination=$target
original=$target
link=
if [[ -L "$target" ]]; then
	link=$(readlink -- "$target")
	original=$(realpath -e -- "$target") || fail 'could not resolve symlink'
	destination=$original
	seed_source=$(jq -er '.checkoutSeed.source // ""' "$fragment") || fail 'invalid fragment'
	if [[ -n "$seed_source" && "$original" == */"$seed_source" ]]; then
		# A legacy bootstrap link may name a seed in any dotfiles checkout.
		manifest="${original%/"$seed_source"}/profiles/default/links.json"
		seed_target=$(jq -er '.checkoutSeed.target' "$fragment") || fail 'invalid fragment'
		if [[ -f "$manifest" ]] && jq -e --arg key "$seed_target" --arg source "$seed_source" '
		  .links[$key] == $source or .seeds[$key] == $source' "$manifest" >/dev/null 2>&1; then
			destination=$target
		fi
	fi
fi
if [[ -e "$destination" && "$destination" != "$target" && ! -w "$destination" ]]; then
	fail 'symlink destination is not writable'
fi
directory=$(dirname -- "$destination")
mkdir -p -- "$directory"
umask 077
work=$(mktemp -d -- "$directory/.mcp-merge.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

existed=false
if [[ -f "$target" ]]; then
	existed=true
	cat -- "$original" >"$work/original"
else
	printf '{}\n' >"$work/original"
fi

validator=${CLIENT_JSON_VALIDATOR:-$(dirname -- "${BASH_SOURCE[0]}")/validate-client-json.mjs}

valid_json() {
	node "$validator" "$1" 2>/dev/null
}

# An unreadable or incomplete participant registry leaves existing board
# registrations intact. A participant ID is used only as an eligibility guard.
participants='{}'
if [[ -n "$board_registry" && -f "$board_registry" ]] &&
	cat -- "$board_registry" >"$work/participants" 2>/dev/null &&
	valid_json "$work/participants"; then
	participants=$(jq -ces 'if length == 1 and (.[0].clients | type) == "object"
    then .[0].clients else {} end' "$work/participants" 2>/dev/null) || participants='{}'
fi

if ! valid_json "$work/original" ||
	! jq -es --slurpfile fragment "$fragment" --argjson participants "$participants" '
    def object: if type == "object" then . else {} end;
    if length != 1 or (.[0] | type) != "object" then
      error("expected exactly one JSON object")
    else .[0] end
    | $fragment[0] as $spec
    | (getpath($spec.key) | object
       | delpaths(($spec.staleServers // []) | map([.]))
       | if $spec.preserveBoard == false then del(.shared_agent_board) else . end) as $old
    | ($old + $spec.servers
       + (if $spec.board and ($participants[$spec.board.client] | type == "string" and length > 0)
          then {shared_agent_board: $spec.board.server} else {} end)) as $servers
    | setpath($spec.key; $servers)
    | . * ($spec.extra // {})
  ' "$work/original" >"$work/merged"; then
	fail 'invalid JSON or incompatible settings; file left unchanged'
fi

check_target
if [[ -L "$target" ]]; then
	[[ -n "$link" && "$(readlink -- "$target")" == "$link" ]] || fail 'symlink changed during merge'
elif [[ -n "$link" ]]; then
	fail 'symlink changed during merge'
fi
if [[ -n "$link" && "$(realpath -e -- "$target")" != "$original" ]]; then
	fail 'symlink destination changed during merge'
fi
if "$existed"; then
	cmp -s -- "$work/original" "$original" || fail 'file changed during merge'
	if [[ -z "$link" || "$destination" != "$target" ]] && cmp -s -- "$work/merged" "$destination"; then
		exit 0
	fi
	chmod --reference="$original" -- "$work/merged"
	if [[ -n "$link" && "$destination" == "$target" ]]; then
		chmod u+w -- "$work/merged"
	fi
else
	[[ ! -e "$target" ]] || fail 'file appeared during merge'
fi
mv -fT -- "$work/merged" "$destination"
