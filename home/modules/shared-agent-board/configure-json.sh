#!/usr/bin/env bash
# Validate all board client files before enrollment, then merge the Nix fragments.
set -euo pipefail

fragment=$1
shift
state="$HOME/.local/state/shared-agent-board"
validator=${CLIENT_JSON_VALIDATOR:-$(dirname -- "${BASH_SOURCE[0]}")/../validate-client-json.mjs}
[[ -d "$state" && -f "$state/participants.json" ]] || exit 0

umask 077
exec 9>>"$state/.enrollment.lock"
flock -x 9
work=$(mktemp -d -- "$state/.board-config.XXXXXXXX")
pending=
trap 'rm -rf -- "$work"; if [[ -n "$pending" ]]; then rm -f -- "$pending"; fi' EXIT

validate_target() {
	local file=$1 parent
	if [[ -L "$file" ]]; then
		printf 'refusing to replace symlink: %s\n' "$file" >&2
		exit 1
	fi
	if [[ -e "$file" && ! -f "$file" ]]; then
		printf 'not a regular file: %s\n' "$file" >&2
		exit 1
	fi
	parent=$(dirname -- "$file")
	while [[ ! -d "$parent" ]]; do
		if [[ -e "$parent" || -L "$parent" ]]; then
			printf 'not a directory: %s\n' "$parent" >&2
			exit 1
		fi
		parent=$(dirname -- "$parent")
	done
}

specs=$(jq -ce '.[]' "$fragment")
destinations=()
while IFS= read -r spec; do
	path="$HOME/$(jq -r '.path' <<<"$spec")"
	if [[ ! -e "$path" && "$(jq -r '.existingOnly // false' <<<"$spec")" == true ]]; then
		continue
	fi
	validate_target "$path"
	i=${#destinations[@]}
	destinations+=("$path")
	if [[ -f "$path" ]]; then
		cat -- "$path" >"$work/$i.original"
		input="$work/$i.original"
	else
		input="$work/empty"
		printf '{}\n' >"$input"
	fi
	if ! node "$validator" "$input" 2>/dev/null ||
		! jq -es --argjson spec "$spec" '
		def object: if type == "object" then . else error("expected an object") end;
		if length == 1 then .[0] | object else error("expected exactly one JSON object") end
		| if $spec.servers then
		    .mcpServers = (if has("mcpServers") then .mcpServers | object else {} end)
		    | .mcpServers += $spec.servers
		  else
		    if has("hooks") then .hooks |= object else .hooks = {} end
		    | if ($spec | has("version")) and (has("version") | not)
		      then .version = $spec.version else . end
		    | reduce ($spec.hooks | to_entries[]) as $event (.;
		        if (.hooks | has($event.key)) then . else .hooks[$event.key] = [] end
		        | .hooks[$event.key] |=
		            if type != "array" then error("expected an array of hooks")
		            elif $spec.version then
		              if index($event.value) == null then . + [$event.value] else . end
		            elif any(.[]; (.hooks | type) != "array" or any(.hooks[]; type != "object"))
		            then error("expected each hook group to contain a hooks array")
		            elif any(.[] | .hooks[]; .command == $event.value.hooks[0].command)
		            then . else . + [$event.value] end)
		  end
	' "$input" >"$work/$i.merged"; then
		printf 'Shared Agent Board: invalid configuration at %s\n' "$path" >&2
		exit 1
	fi
done <<<"$specs"

# Keep the existing enrollment and legacy adapter for external clients.
"$@"

for i in "${!destinations[@]}"; do
	path=${destinations[$i]}
	validate_target "$path"
	if [[ -e "$work/$i.original" ]]; then
		cmp -s -- "$work/$i.original" "$path" || {
			echo "file changed during merge: $path" >&2
			exit 1
		}
		if cmp -s -- "$work/$i.merged" "$path"; then
			continue
		fi
	elif [[ -e "$path" ]]; then
		echo "file appeared during merge: $path" >&2
		exit 1
	fi
	directory=$(dirname -- "$path")
	mkdir -p -- "$directory"
	pending=$(mktemp -- "$directory/.board-config.XXXXXXXX")
	cat -- "$work/$i.merged" >"$pending"
	mv -fT -- "$pending" "$path"
	pending=
done
