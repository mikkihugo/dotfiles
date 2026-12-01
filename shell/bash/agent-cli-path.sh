#!/usr/bin/env bash
# Keep the agent launchers and existing local wrappers visible after mise or
# direnv adjusts PATH. The general mise shim directory is a fallback.
_agent_cli_path() {
	local rest entry ordered=
	local shims="$HOME/.local/share/mise/shims"
	rest="$HOME/bin:$HOME/.local/share/agent-cli/bin:$HOME/.local/bin:${PATH:-}:$HOME/.npm-global/bin"
	while [ -n "$rest" ]; do
		entry="${rest%%:*}"
		case "$rest" in
		*:*) rest="${rest#*:}" ;;
		*) rest= ;;
		esac
		[ -n "$entry" ] && [ "$entry" != "$shims" ] || continue
		case ":$ordered:" in
		*":$entry:"*) ;;
		*) ordered="${ordered:+$ordered:}$entry" ;;
		esac
	done
	export PATH="$ordered:$shims"
}
