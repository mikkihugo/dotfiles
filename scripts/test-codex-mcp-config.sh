#!/usr/bin/env bash
# The Purpose server update preserves unowned TOML dates and works with the
# standard table, inline table, and dotted-key forms emitted by Codex.
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
printf '{"command":"/new/purpose"}\n' >"$scratch/fragment.json"
for form in $'[mcp_servers.purpose_tool]\ncommand = "old"\nargs = ["old"]' $'[mcp_servers]\npurpose_tool = { command = "old", args = ["old"] }' $'mcp_servers.purpose_tool.command = "old"\nmcp_servers.purpose_tool.args = ["old"]' ''; do
	printf '# keep this comment\nstamp = 2026-12-15\n%s\n' "$form" >"$scratch/config.toml"
	bash "$root/home/modules/normalize-client-toml.sh" "$scratch/config.toml" "$scratch/fragment.json"
	grep -Fxq 'stamp = 2026-12-15' "$scratch/config.toml"
	grep -Fxq '# keep this comment' "$scratch/config.toml"
	taplo get -f "$scratch/config.toml" -o json |
		jq -e '.mcp_servers.purpose_tool == {command: "/new/purpose"}' >/dev/null
	cp -- "$scratch/config.toml" "$scratch/expected"
	bash "$root/home/modules/normalize-client-toml.sh" "$scratch/config.toml" "$scratch/fragment.json"
	cmp -s -- "$scratch/config.toml" "$scratch/expected"
done
