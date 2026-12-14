#!/usr/bin/env bash
# shell/bash/agent-shell-env.sh — BASH_ENV hook for agent / non-interactive bash.
#
# shellcheck source=shell/bash/agent-cli-path.sh
if [ -r "$HOME/.dotfiles/shell/bash/agent-cli-path.sh" ]; then
	. "$HOME/.dotfiles/shell/bash/agent-cli-path.sh"
	_agent_cli_path
fi

# Enter Nix once for Claude/Codex/goose/kimi `bash -c` via BASH_ENV.
# shellcheck disable=SC1091
export DIRENV_CONFIG="${DIRENV_CONFIG:-$([ -d /etc/direnv ] && echo /etc/direnv || echo "$HOME/.config/direnv")}"

[ -f "$HOME/.dotfiles/shell/bash/agent-direnv-export.sh" ] &&
	. "$HOME/.dotfiles/shell/bash/agent-direnv-export.sh"

# A direnv snapshot can replace PATH. Restore the managed launchers while
# preserving the order of the repository's tool directories.
if command -v _agent_cli_path >/dev/null 2>&1; then
	_agent_cli_path
fi

# OpenBao CLI address. home.nix sets this via home.sessionVariables, which only
# reaches LOGIN shells; agent `bash -c` shells miss it, and `bao` then falls back
# to its built-in default (https://127.0.0.1:8200) where nothing listens --
# surfacing as a bogus "connection refused / OpenBao is down" diagnosis.
# Mirrors the BAO_ADDR declaration in home/home.nix; keep the two in sync.
# A caller-supplied BAO_ADDR still wins.
if [ -z "${BAO_ADDR:-}" ]; then
	case "${HOSTNAME%%.*}" in
	cc-se-sto-devbox-01) BAO_ADDR=http://vault-active.vault.svc.cluster.local:8200 ;;
	*) BAO_ADDR=https://kv.centralcloud.net ;;
	esac
fi
export BAO_ADDR

# DIRENV_NIX_EVAL_* stays unset here. The host queue in /etc/direnv reads bare
# seconds and appends the unit itself. A caller-supplied bare number still wins.
# Do not point DIRENV_CONFIG at ~/.config/direnv.
