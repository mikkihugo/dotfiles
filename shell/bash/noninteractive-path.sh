#!/usr/bin/env bash
# shell/bash/noninteractive-path.sh — BASH_ENV hook for NON-interactive bash.
#
# Why: HM's ~/.bashrc early-returns on `[[ $- == *i* ]] || return`, so
# non-interactive/agent shells (Claude Code, Cursor agent, CI, `bash -c`) never
# source shell/bash/bashrc and never get its wrapper-precedence restore. mise's
# `activate` hook-env prepends tool INSTALL dirs (…/mise/installs/<tool>/latest)
# ahead of ~/.local/bin, so bare `vtcode`/`goose` hit the raw upstream
# binary (no llm-gateway routing, no OTEL) instead of the HM gateway wrapper.
#
# This is the non-interactive twin of the `export PATH="$HOME/.local/bin:$PATH"`
# line in shell/bash/bashrc. PATH first, then the shared direnv enter-once
# loader (allow + export; skip when IN_NIX_SHELL already matches $PWD).
# No mise activate, no SOPS — those stay in the interactive path.
#
# Idempotent: a sentinel stops re-prepend in inherited grandchild shells.

if [ -z "${__CC_LOCALBIN_FIRST:-}" ]; then
	# Force the HM wrapper dir ahead of any mise install dirs inherited from a
	# parent that ran `mise activate`. A duplicate later in PATH is harmless.
	export PATH="$HOME/.local/bin:$PATH"
	export __CC_LOCALBIN_FIRST=1
fi

# Agent shells can start without Home Manager's session PATH.
case ":$PATH:" in
*":$HOME/.npm-global/bin:"*) ;;
*) export PATH="${PATH:+$PATH:}$HOME/.npm-global/bin" ;;
esac

# Enter Nix once for Claude/Codex/goose/kimi `bash -c` via BASH_ENV.
# shellcheck disable=SC1091
[ -f "$HOME/.dotfiles/shell/bash/direnv-export.sh" ] &&
	. "$HOME/.dotfiles/shell/bash/direnv-export.sh"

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

# DIRENV_NIX_EVAL_SLOTS is not exported here on purpose. Its only reader is
# config/direnv/direnvrc, which defaults it to 4 itself, so the default lives
# in exactly one place and a caller-supplied value still wins there.
