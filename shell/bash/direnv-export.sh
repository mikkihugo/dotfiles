#!/usr/bin/env sh
# shellcheck disable=SC1090,SC2016,SC3043
# Load a repository environment for non-interactive shells without repeatedly
# evaluating the same repo. Consumers: bashrc, BASH_ENV (Claude/Codex/goose),
# zshenv (Cursor `zsh -c` — Cursor does not use the agent-shell wrapper as
# argv0; this sourced file is the live path), and the host-wide agent-shell
# wrapper.
# Matching Nix (impure OK, fallback != 1, DIRENV_DIR prefix of PWD): skip.
# Else eval a content-addressed dump from $XDG_RUNTIME_DIR/agent-direnv/.
# Miss: flock max 1, re-check cache, export, atomic mv, eval. `direnv allow`
# runs only when the export proves the RC blocked: allow rewrites the
# watch-listed allow stamp even when already valid, and every rewrite forces a
# full unload/load on the next prompt of each interactive shell on that root.
# Waiters queue on the lock and hit the cache; they do not start another export.
# Fills run with a deadline and close the loader admission descriptors.
# Fail-open fallback remains timeout 15s direnv export bash.
# Nested BASH_ENV after this loader already ran: dump hit only, never flock.
# Fill strips DIRENV_DIFF / DIRENV_WATCHES from the one-line dump (python3
# assignment scanner — not grep -v) and records # agent-direnv-root:<path>.
# Hits refuse a dump whose recorded root no longer has .envrc.
# IN_NIX_SHELL=impure from direnv is valid; do not recover with nix develop.

# direnv keeps a gzip+base64 snapshot of the environment in DIRENV_DIFF, and the
# snapshot embeds the environment it was taken from, so a shell that re-enters
# direnv repeatedly grows it super-linearly. Past MAX_ARG_STRLEN (32 * PAGE_SIZE,
# 128 KiB here) the kernel refuses EVERY exec in that shell with E2BIG. That
# surfaces as "argument list too long" from every command, and any tool that
# retries a failed exec turns into a fork storm; 142,940 bytes was measured on
# this host while load sat at 555. The snapshot is a cache direnv rebuilds on
# demand, so dropping an oversized one costs one recompute and revives the shell.
# This runs before every early return below, including DIRENV_DISABLE and the
# interactive and skip paths, because a poisoned value is inherited by children
# and has to be cleared wherever it is seen.
# Read through a defaulted temporary: ${#VAR} on an unset VAR aborts a shell
# running under `set -u`, and ${#VAR:-} is not valid bash. Callers include
# non-interactive shells spawned per just recipe line, so aborting here failed
# every gated push with "DIRENV_DIFF: unbound variable" while the checks
# themselves passed.
_direnv_diff_snapshot="${DIRENV_DIFF:-}"
if [ "${#_direnv_diff_snapshot}" -gt 65536 ]; then
	unset DIRENV_DIFF
fi
_direnv_watches_snapshot="${DIRENV_WATCHES:-}"
if [ "${#_direnv_watches_snapshot}" -gt 65536 ]; then
	unset DIRENV_WATCHES
fi
unset _direnv_diff_snapshot _direnv_watches_snapshot

# `direnv export` emits an absolute `export PATH=...` snapshot of whichever shell
# produced it, never a delta, and _direnv_cache_key hashes only cwd + .envrc +
# flake bytes -- no PATH component. So the first shell to fill a dump freezes its
# own PATH for every later shell, applying a dump overwrites PATH instead of
# merging it, and nothing invalidates that until the flake changes. A filler that
# never sourced hm-session-vars.sh (nested agent shell, service unit) therefore
# strips ~/.npm-global/bin and ~/.nix-profile/bin out of healthy shells: `codex`
# and `direnv-instant` stop resolving mid-session. It also spreads, because the
# downgraded shell goes on to fill other repositories' dumps -- the .dotfiles dump
# on this host was observed carrying jcode's PATH.
if [ -n "${DIRENV_DISABLE:-}" ] || [ "${-#*i}" != "$-" ]; then
	return 0
fi

# Snapshot the caller PATH before any dump or enter can replace it. Below the
# early return: an interactive shell exits above without _direnv_cleanup, so a
# snapshot taken earlier would linger as a stray variable in every such shell.
_direnv_caller_path="$PATH"

_direnv_skip_enter() {
	[ -n "${IN_NIX_SHELL:-}" ] || return 1
	[ "${NIX_DIRENV_DID_FALLBACK:-}" != "1" ] || return 1
	_direnv_active_root="${DIRENV_DIR#-}"
	[ -n "$_direnv_active_root" ] || return 1
	case "$PWD/" in
	"$_direnv_active_root/"*)
		unset _direnv_active_root
		return 0
		;;
	esac
	unset _direnv_active_root
	return 1
}

# Ceiling on concurrent flake evaluations across the whole host, and the longest
# a shell waits (in 0.2s ticks, so 100 = 20s) for a peer to publish a dump.
_DIRENV_MAX_PARALLEL=10
_DIRENV_WAIT_TICKS=100

_direnv_cleanup() {
	unset _direnv_lock _direnv_cache_dir _direnv_key _direnv_file _direnv_tmp _direnv_root
	unset _direnv_stripped _direnv_strip_helper _direnv_hdr _direnv_recorded _direnv_old _direnv_export
	unset _direnv_slot _direnv_ticks _DIRENV_MAX_PARALLEL _DIRENV_WAIT_TICKS
	unset _direnv_caller_path _direnv_restore_rest _direnv_restore_entry
	unset _direnv_loader _direnv_line _direnv_kept _direnv_refresh_active _direnv_eval_wait _direnv_stale_file _direnv_dump_age
	unset -f _direnv_take_slot _direnv_await_cache 2>/dev/null || true
	unset -f _direnv_stale_dump _direnv_refresh_detached _direnv_prune_root_generations _direnv_dump_within_age _direnv_export_for_fill 2>/dev/null || true
	unset -f _direnv_restore_caller_path 2>/dev/null || true
	unset -f _direnv_skip_enter _direnv_cleanup _direnv_envrc_root \
		_direnv_cache_key _direnv_store_paths_exist _direnv_eval_hit _direnv_fill_cache \
		_direnv_try_host_prebuilt _direnv_prune_dead_dumps _direnv_do_enter 2>/dev/null || true
}

# Re-append every caller PATH entry the applied environment dropped. Append and
# never prepend: the repository environment must keep winning for anything it
# actually provides; this only restores what a frozen snapshot removed.
_direnv_restore_caller_path() {
	[ -n "${_direnv_caller_path:-}" ] || return 0
	_direnv_restore_rest="$_direnv_caller_path"
	while [ -n "$_direnv_restore_rest" ]; do
		_direnv_restore_entry="${_direnv_restore_rest%%:*}"
		case "$_direnv_restore_rest" in
		*:*) _direnv_restore_rest="${_direnv_restore_rest#*:}" ;;
		*) _direnv_restore_rest= ;;
		esac
		[ -n "$_direnv_restore_entry" ] || continue
		case ":$PATH:" in
		*":$_direnv_restore_entry:"*) ;;
		*) PATH="${PATH:+$PATH:}$_direnv_restore_entry" ;;
		esac
	done
	export PATH
	unset _direnv_restore_rest _direnv_restore_entry
}

if _direnv_skip_enter; then
	_direnv_cleanup
	return 0
fi

# Cursor `zsh -c` sanitizes PATH. If direnv/coreutils/flock are missing, pull
# them from the system profiles. Do not prepend when they already resolve —
# tests (and anyone with a wrapped direnv) must keep their PATH winner.
if [ "${AGENT_DIRENV_PREBUILT_ONLY:-}" != 1 ] && { ! command -v direnv >/dev/null 2>&1 ||
	! command -v timeout >/dev/null 2>&1 ||
	! command -v sha256sum >/dev/null 2>&1 ||
	! command -v flock >/dev/null 2>&1 ||
	! command -v python3 >/dev/null 2>&1; }; then
	PATH="/run/current-system/sw/bin:/etc/profiles/per-user/${USER:-mhugo}/bin:${HOME}/.nix-profile/bin:/usr/bin:${PATH}"
fi

# Home Manager supplies coreutils, but fail open if a dependency is absent;
# never replace the bounded contract with an unbounded fallback.
if [ "${AGENT_DIRENV_PREBUILT_ONLY:-}" != 1 ] && { ! command -v direnv >/dev/null 2>&1 || ! command -v timeout >/dev/null 2>&1; }; then
	_direnv_cleanup
	return 0
fi

_direnv_do_enter() {
	# Never trace this function: xtrace prints the eval argument already
	# expanded, so a traced agent shell writes out the whole `export DIRENV_DIFF=`
	# blob, which decodes to the previous environment and may include secrets
	# that direnv remembers to restore on exit. This matters more
	# than the interactive loaders: zsh's envExtra sources ONLY this file, so for
	# `zsh -c` agent shells it is the single dotfiles file in play.
	# Same rule and same zsh caveat as _load_sops_secrets in shell/bash/bashrc.
	# SC3043: this file carries a POSIX sh shebang, and `local` is not POSIX --
	# but the guard means it is only ever reached under bash, where it is valid.
	# shellcheck disable=SC3043
	[ -n "${BASH_VERSION:-}" ] && local -
	[ -n "${ZSH_VERSION:-}" ] && setopt localoptions
	set +x

	unset DIRENV_DIFF DIRENV_WATCHES
	# Allow only when the export proves the RC blocked: `direnv allow` rewrites
	# the allow stamp even when it is already valid, the stamp sits in every
	# loaded shell's watch list, and each rewrite forces a full unload/load on
	# the next prompt of every interactive shell holding this root.
	_direnv_export="$(timeout 15s direnv export bash 2>/dev/null)" || {
		direnv allow . >/dev/null 2>&1 || true
		_direnv_export="$(timeout 15s direnv export bash 2>/dev/null)" || true
	}
	eval "$_direnv_export" || true
	unset _direnv_export
	_direnv_restore_caller_path
}

_direnv_envrc_root() {
	_direnv_walk=$PWD
	while [ -n "$_direnv_walk" ]; do
		if [ -f "$_direnv_walk/.envrc" ]; then
			_direnv_canon=$(CDPATH='' cd -P -- "$_direnv_walk" 2>/dev/null && pwd -P) ||
				_direnv_canon=$_direnv_walk
			printf '%s\n' "$_direnv_canon"
			unset _direnv_walk _direnv_canon
			return 0
		fi
		[ "$_direnv_walk" = / ] && break
		_direnv_walk=${_direnv_walk%/*}
		[ -n "$_direnv_walk" ] || _direnv_walk=/
	done
	unset _direnv_walk
	return 1
}

_direnv_cache_key() {
	local _direnv_material
	_direnv_material=$(
		cd -P -- "$1" || exit 1
		printf 'cwd:%s\n' "$1"
		for name in .envrc flake.lock flake.nix .agent-direnv-inputs devshell.toml; do
			if [ -f "$name" ]; then sha256sum -- "$1/$name" || exit 1; fi
		done
		if [ -f .agent-direnv-inputs ]; then
			while IFS= read -r name || [ -n "$name" ]; do
				name="${name#"${name%%[![:space:]]*}"}"
				name="${name%"${name##*[![:space:]]}"}"
				case "$name" in '' | \#*) continue ;; esac
				case "/$name/" in //* | */../* | */./*) exit 1 ;; esac
				[ -f "$name" ] && [ ! -L "$name" ] || exit 1
				sha256sum -- "$1/$name" || exit 1
			done <.agent-direnv-inputs
		fi
	) || return 1
	printf '%s\n' "$_direnv_material" | sha256sum
}

_direnv_store_paths_exist() {
	_direnv_store_paths=$(rg -o '/nix/store/[[:alnum:].+_-]+' "$1" 2>/dev/null || true)
	while IFS= read -r _direnv_store_path; do
		[ -z "$_direnv_store_path" ] || [ -e "$_direnv_store_path" ] || {
			unset _direnv_store_paths _direnv_store_path
			return 1
		}
	done <<EOF
$_direnv_store_paths
EOF
	unset _direnv_store_paths _direnv_store_path
	return 0
}

# Does this dump describe an environment, or only direnv's own bookkeeping?
#
# direnv emits DIRENV_FILE and DIRENV_DIR even when the .envrc fails. A dump
# that carries nothing else describes no shell at all: applying it leaves the
# caller with no environment, and the repository operator refuses the root
# ("invalid Nix environment for repository root ..."). It also sticks: the
# dump looks like a successful hit, so the loader never fills again and the
# root stays broken until the tree content changes.
_direnv_dump_has_environment() {
	local file="$1"
	[ -s "$file" ] || return 1
	grep -o "export [^;]*" -- "$file" 2>/dev/null |
		sed -e "s/^export DIRENV_FILE=.*//" -e "s/^export DIRENV_DIR=.*//" |
		grep -q .
}

_direnv_dump_within_age() {
	local _direnv_stamp _direnv_now
	_direnv_stamp=$(stat -c %Y -- "$1") || return 1
	_direnv_now=$(date +%s) || return 1
	_direnv_dump_age=$((_direnv_now - _direnv_stamp))
	[ "$_direnv_dump_age" -ge 0 ] && [ "$_direnv_dump_age" -le 86400 ]
}

_direnv_eval_hit() {
	_direnv_file="${_direnv_cache_dir}/${_direnv_key}.bash"
	[ -s "$_direnv_file" ] && _direnv_dump_within_age "$_direnv_file" || return 1
	_direnv_store_paths_exist "$_direnv_file" || {
		rm -f -- "$_direnv_file"
		return 1
	}
	# A dump that carries only direnv's bookkeeping is a fill that failed and
	# was published anyway. Applying it leaves the shell with no environment,
	# and the hit looks successful, so the loader never refills and the root
	# stays broken. Drop it and let the next shell fill again.
	if ! _direnv_dump_has_environment "$_direnv_file"; then
		rm -f -- "$_direnv_file"
		return 1
	fi
	IFS= read -r _direnv_hdr <"$_direnv_file" || true
	case "$_direnv_hdr" in
	"# agent-direnv-envrc-root:"*)
		_direnv_recorded=${_direnv_hdr#\# agent-direnv-envrc-root:}
		if [ "$_direnv_recorded" != "$_direnv_root" ] || [ ! -f "${_direnv_recorded}/.envrc" ]; then
			rm -f -- "$_direnv_file"
			unset _direnv_hdr _direnv_recorded
			return 1
		fi
		;;
	"# agent-direnv-root:"*)
		_direnv_recorded=${_direnv_hdr#\# agent-direnv-root:}
		if [ "$_direnv_recorded" != "$_direnv_root" ] || [ ! -d "$_direnv_recorded" ]; then
			rm -f -- "$_direnv_file"
			unset _direnv_hdr _direnv_recorded
			return 1
		fi
		;;
	esac
	unset _direnv_hdr _direnv_recorded
	# Source the dump. eval "$(<file)" hits ARG_MAX on nix-direnv exports.
	# Ignore source status: dumps may end on a non-zero builtin, and deleting
	# the cache on that re-stormed every Cursor zsh -c.
	# shellcheck disable=SC1090
	. "$_direnv_file" 2>/dev/null || true
	# Strip already removed these from new dumps; always drop them after
	# source so a stale one-line dump cannot re-poison ARG_MAX. The 64KiB
	# guard at the top of this file remains for inherited skip paths.
	unset DIRENV_DIFF DIRENV_WATCHES NIX_DIRENV_DID_FALLBACK
	_direnv_restore_caller_path
	# The two size guards that used to sit here measured ${#DIRENV_DIFF} and
	# ${#DIRENV_WATCHES} on the line after that unconditional unset, so their
	# length could never exceed the threshold and the unsets they guarded could
	# never run. Dead either way -- but under `set -u` measuring an unset
	# variable aborts the shell, so on this path the dead code was the only
	# thing the guards reliably did. The 64KiB guard at the top of this file
	# still covers inherited skip paths, which is where a poisoned value can
	# actually arrive.
	return 0
}

_direnv_prune_dead_dumps() {
	[ -d "$_direnv_cache_dir" ] || return 0
	# find, not a glob: this file is sourced from zsh, and unmatched
	# globs abort the whole Cursor zsh -c under nomatch.
	# Only abandoned temps. A fresh one belongs to a fill whose `direnv export`
	# is still writing it; deleting that lost the fill's output, so every miss in
	# a herd erased its peers' work and no dump ever published.
	find "$_direnv_cache_dir" -maxdepth 1 -name '.*.tmp' -type f -mmin +60 -delete 2>/dev/null || true
	find "$_direnv_cache_dir" -maxdepth 1 -name '*.bash' -type f -print |
		while IFS= read -r _direnv_old; do
			[ -f "$_direnv_old" ] || continue
			IFS= read -r _direnv_hdr <"$_direnv_old" || continue
			case "$_direnv_hdr" in
			"# agent-direnv-envrc-root:"*)
				_direnv_recorded=${_direnv_hdr#\# agent-direnv-envrc-root:}
				if [ ! -f "${_direnv_recorded}/.envrc" ]; then
					rm -f -- "$_direnv_old"
				fi
				;;
			"# agent-direnv-root:"*)
				_direnv_recorded=${_direnv_hdr#\# agent-direnv-root:}
				if [ ! -d "$_direnv_recorded" ]; then
					rm -f -- "$_direnv_old"
				fi
				;;
			esac
		done
	# -mmin +60 as well: between a filler opening its lock and flocking it,
	# flock -n below would see it unheld.
	find "$_direnv_cache_dir" -maxdepth 1 -name '*.lock' -type f -mmin +60 -print |
		while IFS= read -r _direnv_old; do
			[ -f "$_direnv_old" ] || continue
			_direnv_stem=${_direnv_old%.lock}
			# A lock with no dump yet is also what an in-flight fill holds.
			# Unlinking it lets the next shell lock a fresh inode and start a
			# second evaluation of the same root, so remove only unheld locks,
			# and unlink while holding it.
			if [ ! -f "${_direnv_stem}.bash" ]; then
				flock -n -- "$_direnv_old" rm -f -- "$_direnv_old" 2>/dev/null || true
			fi
		done
	unset _direnv_old _direnv_hdr _direnv_recorded _direnv_stem
}

# Keep the newest two dumps per root: the current one plus one stale generation
# for stale-while-revalidate. $XDG_RUNTIME_DIR is a small tmpfs.
_direnv_prune_root_generations() {
	find "$_direnv_cache_dir" -maxdepth 1 -name '*.bash' -type f -printf '%T@ %p\n' 2>/dev/null |
		sort -rn |
		while IFS= read -r _direnv_line; do
			_direnv_old=${_direnv_line#* }
			IFS= read -r _direnv_hdr <"$_direnv_old" || continue
			case "$_direnv_hdr" in
			"# agent-direnv-envrc-root:${_direnv_root}" | "# agent-direnv-root:${_direnv_root}") ;;
			*) continue ;;
			esac
			_direnv_kept=$((${_direnv_kept:-0} + 1))
			[ "$_direnv_kept" -le 2 ] || rm -f -- "$_direnv_old"
		done
}

# Apply host-published v2 dumps (producer: devshell-prewarm on the devbox).
_direnv_try_host_prebuilt() {
	[ -n "${_direnv_root:-}" ] || return 1
	[ -n "${BASH_VERSION:-}" ] || return 1
	_direnv_prebuilt_helper=""
	for _direnv_prebuilt_helper in \
		"$HOME/.dotfiles/shell/bash/agent-direnv-prebuilt-apply.sh" \
		"/srv/infra/scripts/agent-direnv-prebuilt-apply.sh"; do
		[ -f "$_direnv_prebuilt_helper" ] && break
	done
	[ -n "$_direnv_prebuilt_helper" ] && [ -f "$_direnv_prebuilt_helper" ] || return 1
	# shellcheck disable=SC1090
	. "$_direnv_prebuilt_helper" || return 1
	if agent_direnv_prebuilt_try_apply "$_direnv_root"; then
		printf 'agent-direnv: applied host prebuilt for %s\n' "$_direnv_root" >&2
		unset _direnv_prebuilt_helper
		return 0
	fi
	unset _direnv_prebuilt_helper
	return 1
}

_direnv_export_for_fill() {
	# Avoid the legacy cleanup matcher for the literal `timeout ... direnv export`.
	BASH_ENV=/dev/null timeout --kill-after=5s 120s bash --noprofile --norc \
		-c 'exec direnv export bash' 8>&- 9>&-
}

_direnv_fill_cache() {
	unset DIRENV_DIFF DIRENV_WATCHES
	if _direnv_try_host_prebuilt; then
		return 0
	fi
	_direnv_tmp="${_direnv_cache_dir}/.${_direnv_key}.$$.tmp"
	_direnv_stripped="${_direnv_tmp}.stripped"
	_direnv_strip_helper="${HOME}/.dotfiles/shell/bash/direnv-strip-snapshot.py"
	# `direnv allow` only after a failed export (blocked RC) -- an unconditional
	# allow rewrites the watch-listed stamp and forces a reload on the next
	# prompt of every interactive shell holding this root (see _direnv_do_enter).
	# A foreground fill keeps the nix eval-slot wait short (direnvrc defaults to
	# 300s, sized for detached refreshes and the direnv-instant daemon); a cold
	# agent shell with no stale dump must not block for five minutes.
	unset NIX_DIRENV_DID_FALLBACK
	_direnv_eval_wait="${DIRENV_NIX_EVAL_WAIT:-20}"
	[ "${_direnv_refresh_active:-}" != 1 ] || _direnv_eval_wait="${DIRENV_NIX_EVAL_WAIT:-300}"
	if DIRENV_NIX_EVAL_WAIT=$_direnv_eval_wait _direnv_export_for_fill >"$_direnv_tmp" 2>/dev/null; then
		:
	else
		case $? in
		124 | 137) : >"$_direnv_tmp" ;;
		*)
			direnv allow . >/dev/null 2>&1 || true
			DIRENV_NIX_EVAL_WAIT=$_direnv_eval_wait _direnv_export_for_fill >"$_direnv_tmp" 2>/dev/null ||
				: >"$_direnv_tmp"
			;;
		esac
	fi
	unset _direnv_eval_wait
	# nix-direnv fell back to its previous environment (eval failed, or the eval
	# gate in direnvrc refused a slot). Publishing that under the new key would
	# pass it off as fresh until the flake changes again: use it, never cache it.
	if [ -s "$_direnv_tmp" ] && grep -qF 'NIX_DIRENV_DID_FALLBACK=' "$_direnv_tmp" 2>/dev/null; then
		if [ "${_direnv_refresh_active:-}" != 1 ]; then
			# shellcheck disable=SC1090
			. "$_direnv_tmp" 2>/dev/null || true
			unset DIRENV_DIFF DIRENV_WATCHES
			_direnv_restore_caller_path
		fi
		rm -f -- "$_direnv_tmp"
		return 0
	fi
	if [ -s "$_direnv_tmp" ]; then
		# Byte-safe assignment strip. grep -v is a no-op or a dump-killer on
		# nix-direnv's single semicolon-joined line.
		if ! command -v python3 >/dev/null 2>&1 ||
			[ ! -f "$_direnv_strip_helper" ] ||
			! python3 "$_direnv_strip_helper" <"$_direnv_tmp" >"$_direnv_stripped" ||
			[ ! -s "$_direnv_stripped" ]; then
			rm -f -- "$_direnv_tmp" "$_direnv_stripped"
			return 1
		fi
		# Only a dump that describes an environment may be published. A fill
		# that stopped before the shell - the .envrc failed, or it exported
		# direnv's own bookkeeping and then died - yields a dump with
		# nothing else in it. Caching that leaves every later shell for this
		# root with no environment, and the loader never retries because the
		# hit looks successful. A failed fill is a miss, not an environment.
		if ! _direnv_dump_has_environment "$_direnv_stripped"; then
			rm -f -- "$_direnv_tmp" "$_direnv_stripped"
			return 1
		fi
		local _direnv_current_key
		_direnv_current_key=$(_direnv_cache_key "$_direnv_root") || _direnv_current_key=
		if [ "${_direnv_current_key%% *}" != "$_direnv_key" ]; then
			rm -f -- "$_direnv_tmp" "$_direnv_stripped"
			return 1
		fi
		{
			if [ -f "${_direnv_root}/.envrc" ]; then
				printf '# agent-direnv-envrc-root:%s\n' "$_direnv_root"
				printf '# agent-direnv-envrc-sha256:%s\n' "$(sha256sum <"${_direnv_root}/.envrc" | cut -d' ' -f1)"
			else
				printf '# agent-direnv-root:%s\n' "$_direnv_root"
			fi
			cat -- "$_direnv_stripped"
		} >"$_direnv_tmp"
		rm -f -- "$_direnv_stripped"
		chmod 0600 "$_direnv_tmp" 2>/dev/null || true
		mv -f -- "$_direnv_tmp" "${_direnv_cache_dir}/${_direnv_key}.bash"
		_direnv_prune_root_generations
		_direnv_eval_hit && return 0
	fi
	rm -f -- "$_direnv_tmp" "$_direnv_stripped"
	return 1
}

if ! _direnv_root=$(_direnv_envrc_root); then
	_direnv_cleanup
	export BASH_ENV="${BASH_ENV:-$HOME/.dotfiles/shell/bash/noninteractive-path.sh}"
	return 0
fi

# Prebuilt-only consumers never enter local export, refresh, sleep, or service paths.
if [ "${AGENT_DIRENV_PREBUILT_ONLY:-}" = 1 ]; then
	_direnv_prebuilt_helper="${HOME}/.dotfiles/shell/bash/agent-direnv-prebuilt-apply.sh"
	if [ -n "${BASH_VERSION:-}" ] && [ -r "$_direnv_prebuilt_helper" ]; then
		. "$_direnv_prebuilt_helper"
		if agent_direnv_prebuilt_try_apply "$_direnv_root"; then
			_direnv_restore_caller_path
		else
			printf 'agent-direnv: no valid prebuilt export for %s\n' "$_direnv_root" >&2
		fi
	elif [ -r "$_direnv_prebuilt_helper" ] && command -v bash >/dev/null 2>&1; then
		_direnv_prebuilt_tmp=$(mktemp "${TMPDIR:-/tmp}/agent-direnv-loader.XXXXXX") || _direnv_prebuilt_tmp=
		if [ -n "$_direnv_prebuilt_tmp" ] &&
			env -u BASH_ENV -u ENV bash --noprofile --norc -c '. "$1"; agent_direnv_prebuilt_emit "$2"' bash "$_direnv_prebuilt_helper" "$_direnv_root" >"$_direnv_prebuilt_tmp" &&
			[ -s "$_direnv_prebuilt_tmp" ]; then
			. "$_direnv_prebuilt_tmp"
			_direnv_restore_caller_path
		else
			printf 'agent-direnv: no valid prebuilt export for %s\n' "$_direnv_root" >&2
		fi
		[ -z "$_direnv_prebuilt_tmp" ] || rm -f -- "$_direnv_prebuilt_tmp"
	else
		printf 'agent-direnv: prebuilt helper unavailable for %s\n' "$_direnv_root" >&2
	fi
	unset _direnv_prebuilt_helper _direnv_prebuilt_tmp
	_direnv_cleanup
	export BASH_ENV="${BASH_ENV:-$HOME/.dotfiles/shell/bash/noninteractive-path.sh}"
	return 0
fi

# Canonical read-only Engine observation tree: host prebuilt direnv export + .envrc
# agent_direnv_try_shared_dump are authoritative. Do not publish a parallel
# per-agent dump here; still honor an existing hit, otherwise one direnv export.
# This branch returns before the nested-root guard further down. direnv's own
# bash sources BASH_ENV, so a marker has to be set and honored here or every
# export starts another `timeout 15s direnv export bash`.
_direnv_canonical_engine_ro="/home/mhugo/code/singularity-engine"
if [ "$_direnv_root" = "$_direnv_canonical_engine_ro" ]; then
	if [ "${AGENT_DIRENV_EXPORT_TRIED_ROOT:-}" = "$_direnv_root" ]; then
		_direnv_cleanup
		export BASH_ENV="${BASH_ENV:-$HOME/.dotfiles/shell/bash/noninteractive-path.sh}"
		return 0
	fi
	export AGENT_DIRENV_EXPORT_TRIED=1
	export AGENT_DIRENV_EXPORT_TRIED_ROOT="$_direnv_root"
	if command -v sha256sum >/dev/null 2>&1; then
		_direnv_cache_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/agent-direnv"
		_direnv_key=$(_direnv_cache_key "$_direnv_root") || _direnv_key=
		_direnv_key=${_direnv_key%% *}
		if [ -n "$_direnv_key" ] && _direnv_eval_hit; then
			_direnv_cleanup
			export BASH_ENV="${BASH_ENV:-$HOME/.dotfiles/shell/bash/noninteractive-path.sh}"
			return 0
		fi
	fi
	_direnv_do_enter
	_direnv_cleanup
	export BASH_ENV="${BASH_ENV:-$HOME/.dotfiles/shell/bash/noninteractive-path.sh}"
	return 0
fi
unset _direnv_canonical_engine_ro

_direnv_cache_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/agent-direnv"
_direnv_lock="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/agent-direnv-export.lock"
_direnv_key=

# A wrapper and its exec'd bash share one repository root. Skip the second
# entry before hashing or reading the dump, but do not let a parent shell from
# another repository suppress this root's environment.
if [ "${AGENT_DIRENV_EXPORT_TRIED_ROOT:-}" = "$_direnv_root" ]; then
	_direnv_cleanup
	export BASH_ENV="${BASH_ENV:-$HOME/.dotfiles/shell/bash/noninteractive-path.sh}"
	return 0
fi

if command -v sha256sum >/dev/null 2>&1; then
	_direnv_key=$(_direnv_cache_key "$_direnv_root") || _direnv_key=
	_direnv_key=${_direnv_key%% *}
	if [ -n "$_direnv_key" ] && _direnv_eval_hit; then
		_direnv_cleanup
		export BASH_ENV="${BASH_ENV:-$HOME/.dotfiles/shell/bash/noninteractive-path.sh}"
		return 0
	fi
	_direnv_prune_dead_dumps
fi

export AGENT_DIRENV_EXPORT_TRIED=1
export AGENT_DIRENV_EXPORT_TRIED_ROOT="$_direnv_root"

mkdir -p "$_direnv_cache_dir" 2>/dev/null || true
chmod 0700 "$_direnv_cache_dir" 2>/dev/null || true

# Serialize per repository root, not host-wide. One global lock made every shell
# in every repository queue behind whichever repo happened to be evaluating, and
# with a cache that could not publish they each burned the full wait and returned
# with no environment. Per-root locking keeps the part that matters -- same-root
# shells still dedupe to a single evaluation, so no flake is ever built twice --
# and drops the part that serialized unrelated repositories against each other.
if [ -n "$_direnv_key" ]; then
	_direnv_lock="${_direnv_cache_dir}/${_direnv_key}.lock"
fi

# Host-wide ceiling, so N cold repositories cannot start N evaluations at once.
# Slots are probed non-blocking: a shell that finds all of them busy learns so
# immediately and waits for the dump instead of joining a queue. fd 8 holds the
# slot, fd 9 below holds the per-root lock.
_direnv_take_slot() {
	_direnv_slot=0
	while [ "$_direnv_slot" -lt "$_DIRENV_MAX_PARALLEL" ]; do
		# Create the slot in a subshell: `exec` with redirections and no command
		# applies them to THIS shell permanently, so an `exec ... 2>/dev/null`
		# would send every later diagnostic on this shell to /dev/null. That is
		# not hypothetical -- it silently swallowed a wrapper's stderr until the
		# cargo-pgrx contract test caught it. Keep suppression inside a subshell
		# or on a real command, never on a bare exec.
		if (
			umask 077
			: >>"${_direnv_cache_dir}/slot.${_direnv_slot}"
		) 2>/dev/null; then
			exec 8>>"${_direnv_cache_dir}/slot.${_direnv_slot}"
			if flock -n 8 2>/dev/null; then
				return 0
			fi
			exec 8>&-
		fi
		_direnv_slot=$((_direnv_slot + 1))
	done
	return 1
}

# Poll for a dump a peer is filling. Re-checking beats blocking on the lock: the
# moment any filler publishes, every waiter returns on its next tick for the
# cost of one file read.
_direnv_await_cache() {
	_direnv_ticks=0
	while [ "$_direnv_ticks" -lt "$_DIRENV_WAIT_TICKS" ]; do
		sleep 0.2 2>/dev/null || return 1
		if [ -n "$_direnv_key" ] && _direnv_eval_hit; then
			return 0
		fi
		_direnv_ticks=$((_direnv_ticks + 1))
	done
	return 1
}

# Stale-while-revalidate. Operator 2026-10-24: an agent running a generation or
# two behind is fine; an agent blocked behind a cold evaluation is not. On a miss
# whose root still has an older dump (the flake moved on), serve the newest one
# at once and refresh in a detached loader run. Ordering is load-bearing:
#   - the recursion marker above is already exported, and the refresh clears it
#     only for its own entry, so the `direnv export` it starts (which re-enters
#     this loader through BASH_ENV) cannot fork a second refresh;
#   - the fork happens before the stale dump is sourced, so the refresh exports
#     from the caller's PATH, not a frozen snapshot (see the PATH note above);
#   - the refresh takes the per-root lock and a slot non-blocking, so a herd of
#     stale shells still starts at most one evaluation per root.
_direnv_loader="${AGENT_DIRENV_LOADER:-$HOME/.dotfiles/shell/bash/direnv-export.sh}"

# Newest same-root dump whose store paths survive GC. find -printf, not a glob:
# zsh nomatch aborts on an empty glob.
_direnv_stale_dump() {
	local _direnv_rc_digest
	_direnv_rc_digest=$(sha256sum <"$_direnv_root/.envrc") || return 1
	_direnv_rc_digest=${_direnv_rc_digest%% *}
	find "$_direnv_cache_dir" -maxdepth 1 -name '*.bash' -type f -printf '%T@ %p\n' 2>/dev/null |
		sort -rn |
		while IFS= read -r _direnv_line; do
			_direnv_old=${_direnv_line#* }
			{
				IFS= read -r _direnv_hdr && IFS= read -r _direnv_recorded
			} <"$_direnv_old" || continue
			[ "$_direnv_hdr" = "# agent-direnv-envrc-root:$_direnv_root" ] &&
				[ "$_direnv_recorded" = "# agent-direnv-envrc-sha256:$_direnv_rc_digest" ] &&
				_direnv_dump_within_age "$_direnv_old" || continue
			_direnv_store_paths_exist "$_direnv_old" || continue
			printf '%s\n' "$_direnv_old"
			break
		done
}

_direnv_refresh_detached() {
	command -v setsid >/dev/null 2>&1 || return 1
	[ -f "$_direnv_loader" ] || return 1
	# The single quotes are intended: $1/$2 expand in the child bash.
	# shellcheck disable=SC2016
	AGENT_DIRENV_REFRESH=1 AGENT_DIRENV_EXPORT_TRIED_ROOT='' \
		setsid -f bash -c 'cd "$1" && . "$2"' bash "$_direnv_root" "$_direnv_loader" \
		</dev/null >/dev/null 2>&1
}

if [ "${AGENT_DIRENV_REFRESH:-}" = 1 ]; then
	# Detached refresh: publish or give up quietly. Never wait, never fall back
	# to an unbounded enter; the next stale shell retries.
	unset AGENT_DIRENV_REFRESH
	_direnv_refresh_active=1
	if [ -n "$_direnv_key" ] && command -v flock >/dev/null 2>&1 && (
		umask 077
		: >>"$_direnv_lock"
	) 2>/dev/null; then
		{
			if flock -n 9 && ! _direnv_eval_hit && _direnv_take_slot; then
				_direnv_fill_cache || true
				exec 8>&-
			fi
		} 9>>"$_direnv_lock"
	fi
	_direnv_cleanup
	return 0
fi

if [ -n "$_direnv_key" ] && _direnv_stale_file=$(_direnv_stale_dump) &&
	[ -n "$_direnv_stale_file" ] && _direnv_dump_within_age "$_direnv_stale_file"; then
	_direnv_refresh_detached || true
	_direnv_file=$_direnv_stale_file
	# shellcheck disable=SC1090
	. "$_direnv_file" 2>/dev/null || true
	export NIX_DIRENV_DID_FALLBACK=1
	printf 'direnv: using stale last-good shell dump (age %ss) for %s\n' "$_direnv_dump_age" "$_direnv_root" >&2
	unset DIRENV_DIFF DIRENV_WATCHES _direnv_stale_file
	_direnv_restore_caller_path
	_direnv_cleanup
	export BASH_ENV="${BASH_ENV:-$HOME/.dotfiles/shell/bash/noninteractive-path.sh}"
	return 0
fi
unset _direnv_stale_file

# Host prebuilt before queueing on the export lock (devshell-prewarm producer).
if [ -n "$_direnv_key" ] && _direnv_try_host_prebuilt; then
	_direnv_restore_caller_path
	_direnv_cleanup
	export BASH_ENV="${BASH_ENV:-$HOME/.dotfiles/shell/bash/noninteractive-path.sh}"
	return 0
fi
# Self-heal: kick the host producer when dumps are missing.
/run/wrappers/bin/sudo -n systemctl start --no-block devshell-prewarm.service 2>/dev/null ||
	systemctl start --no-block devshell-prewarm.service 2>/dev/null || true

if command -v flock >/dev/null 2>&1 && (
	umask 077
	: >>"$_direnv_lock"
) 2>/dev/null; then
	{
		# 20s, not 90s: this wait exists only to let a peer publish the dump, and
		# a publish that has not landed in 20s will not land inside 90 either.
		# That 20s is this lock only, not a per-shell bound. A shell that loses
		# every race chains 20s here, then 20s in _direnv_await_cache, then the
		# fail-open `timeout 15s direnv export` — 55s worst case. Better than the
		# 90s+15s it replaces, but do not read "20s" as the ceiling.
		# Every branch must leave the shell with an environment -- the previous
		# timeout branch only logged, so a shell that lost the race continued
		# with no Nix environment at all, which is what kept the queue alive.
		if ! flock -w 20 9; then
			_direnv_await_cache || _direnv_do_enter
		elif _direnv_skip_enter; then
			:
		elif [ -n "$_direnv_key" ] && _direnv_eval_hit; then
			:
		elif [ -n "$_direnv_key" ] && _direnv_take_slot; then
			_direnv_fill_cache || _direnv_do_enter
			exec 8>&-
		else
			_direnv_await_cache || _direnv_do_enter
		fi
	} 9>>"$_direnv_lock"
else
	_direnv_do_enter
fi

_direnv_cleanup

# Child bash (Claude/Codex/goose/kimi/vtcode) reuses this loader via BASH_ENV.
export BASH_ENV="${BASH_ENV:-$HOME/.dotfiles/shell/bash/noninteractive-path.sh}"
