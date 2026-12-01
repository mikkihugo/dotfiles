#!/usr/bin/env bash
# Keep the managed agent launchers visible after mise or direnv adjusts PATH.
_agent_cli_path() {
	local agent_dir rest entry ordered=
	local shims="$HOME/.local/share/mise/shims"
	local mise_data="${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}"
	IFS= read -r agent_dir < "${AGENT_CLI_BIN_FILE:-$HOME/.dotfiles/shell/bash/agent-cli-bin}" || return 1
	rest="$HOME/$agent_dir:${PATH:-}:$HOME/bin:$HOME/.local/bin:$HOME/.npm-global/bin"
	# Keep interactive operator overrides ahead of managed launchers.
	case "$-" in
	*i*) rest="$HOME/bin:$rest" ;;
	esac
	while [ -n "$rest" ]; do
		entry="${rest%%:*}"
		case "$rest" in
		*:*) rest="${rest#*:}" ;;
		*) rest= ;;
		esac
		[ -n "$entry" ] && [ "$entry" != "$shims" ] || continue
		# Bootstrap mise exposes Cursor's bundled node and rg here. The managed
		# Cursor launcher resolves the executable directly with mise which.
		case "${entry%/}" in
		"${mise_data%/}"/installs/cursor-agent/*/dist-package) continue ;;
		esac
		case ":$ordered:" in
		*":$entry:"*) ;;
		*) ordered="${ordered:+$ordered:}$entry" ;;
		esac
	done
	export PATH="$ordered:$shims"
}
