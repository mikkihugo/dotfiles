#!/usr/bin/env bash
# Update a Codex MCP server and verify the resulting TOML before publishing it.
set -euo pipefail

target=$1
fragment=$2
directory=$(dirname -- "$target")

merge() (
	set -euo pipefail
	if [[ -L "$target" || -L "$directory" ]]; then
		echo "refusing to edit a symlink" >&2
		exit 1
	fi
	mkdir -p -- "$directory"
	umask 077
	local work
	work=$(mktemp -d -- "$directory/.codex-merge.XXXXXXXX")
	trap 'rm -rf -- "$work"' EXIT
	local original="$work/original.toml"
	local merged="$work/merged.toml"

	local existed=false before expected actual
	if [[ -f "$target" ]]; then
		existed=true
		cat -- "$target" >"$original"
	elif [[ -e "$target" ]]; then
		echo 'expected a regular file' >&2
		exit 1
	else
		touch -- "$original"
	fi

	before=$(taplo get -o json -f "$original" | jq -ceS .)
	expected=$(jq -ceS --slurpfile fragment "$fragment" '.mcp_servers.purpose_tool = $fragment[0]' <<<"$before")
	[[ "$before" != "$expected" ]] || exit 0

	local command
	command=$(jq -e .command "$fragment")
	toml set-literal "$original" mcp_servers.purpose_tool "{ command = $command }" >"$merged"
	actual=$(taplo get -o json -f "$merged" | jq -ceS .)
	[[ "$actual" == "$expected" ]] || {
		echo 'unexpected TOML change' >&2
		exit 1
	}

	if [[ -L "$target" || -L "$directory" ]] ||
		{ "$existed" && ! cmp -s -- "$original" "$target"; } ||
		{ ! "$existed" && [[ -e "$target" ]]; }; then
		echo 'file changed during merge' >&2
		exit 1
	fi
	cmp -s -- "$merged" "$target" || mv -fT -- "$merged" "$target"
)

# Codex previously treated an unreadable or incompatible client config as a warning.
# Keep errexit active inside the subshell by invoking it outside the conditional.
set +e
merge
status=$?
set -e
if [[ $status != 0 ]]; then
	printf 'WARNING: %s left unchanged\n' "$target" >&2
fi
