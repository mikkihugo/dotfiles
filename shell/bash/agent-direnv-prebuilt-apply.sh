# shellcheck shell=bash disable=SC1003,SC1007,SC2016,SC2034
# agent-direnv-prebuilt-apply.sh — apply host-published prebuilt direnv export dumps (no nix eval).
# Producer: agent-direnv-publish on cc-se-sto-devbox-01 → $XDG_RUNTIME_DIR/agent-direnv/*.{bash,meta}
# Mirrors agent_direnv_try_shared_dump in hosts/_shared/nix-direnv-3.2.0.nix for
# BASH_ENV / agent-direnv cache sync when /etc/direnv is not on the load path.

_agent_direnv_prebuilt_strip_helper() {
	local candidate
	for candidate in \
		"${STRIP_AGENT_DIRENV_SNAPSHOT:-}" \
		/srv/infra/scripts/strip-agent-direnv-snapshot \
		"$(command -v strip-agent-direnv-snapshot 2>/dev/null)" \
		/run/current-system/sw/bin/strip-agent-direnv-snapshot; do
		[ -n "$candidate" ] && [ -x "$candidate" ] && {
			printf '%s\n' "$candidate"
			return 0
		}
	done
	return 1
}

_agent_direnv_prebuilt_schema_ok() {
	case "$1" in
	centralcloud.agent-direnv/prebuilt | centralcloud.agent-direnv/v2) return 0 ;;
	*) return 1 ;;
	esac
}

# The host producer publishes at most 7200 seconds of validity.
_agent_direnv_prebuilt_dates_ok() {
	local created="$1" expires="$2" now="$3"
	[[ "$created" =~ ^[0-9]{1,10}$ && "$expires" =~ ^[0-9]{1,10}$ && "$now" =~ ^[0-9]{1,10}$ ]] || return 1
	created=$((10#$created))
	expires=$((10#$expires))
	now=$((10#$now))
	[ "$created" -le "$now" ] && [ "$expires" -gt "$created" ] &&
		[ $((expires - created)) -le 7200 ] && [ "$now" -le "$expires" ]
}

# Lane-keyed CARGO_TARGET_DIR and direnv_layout_dir after a canonical dump applies
# to a different checkout path (bind-in-publisher; see Engine ADR engine-direnv-workspace-bind).
_agent_direnv_bind_engine_workspace() {
	local root="$1"
	local bind_script="$root/.nix/engine-direnv-bind-workspace.sh"
	[ -f "$bind_script" ] || return 0
	# shellcheck disable=SC1090
	. "$bind_script" "$root"
}

_agent_direnv_prebuilt_header_matches() {
	local header="$1" repo="$2" key="$3" system="$4" devshell="$5"
	case "$header" in
	"# agent-direnv-prebuilt repo=$repo key=$key system=$system devshell=$devshell rebind=-") return 0 ;;
	"# agent-direnv-v2 repo=$repo key=$key system=$system devshell=$devshell rebind=-") return 0 ;;
	*) return 1 ;;
	esac
}

_agent_direnv_prebuilt_apply_dump() {
	local root="$1" repo="$2" consumer_kind="$3" identity_root="$4" dump="$5"
	local apply_dump strip_helper

	strip_helper="$(_agent_direnv_prebuilt_strip_helper)" || return 1
	[ -f "$dump" ] && [ -r "$dump" ] || return 1

	apply_dump="$dump"
	if [ "$consumer_kind" = lane ] && [ "$identity_root" != "$root" ]; then
		apply_dump="$(mktemp "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/agent-direnv/.lane-rebind.XXXXXX")" || return 1
		sed "s|${identity_root}|${root}|g" "$dump" >"$apply_dump" || {
			rm -f "$apply_dump"
			return 1
		}
	fi

	if ! "$strip_helper" --validate --admit-root "$root" --repository "$repo" --bash "$(command -v bash)" <"$apply_dump" 2>/dev/null; then
		[ "$apply_dump" != "$dump" ] && rm -f "$apply_dump"
		return 1
	fi

	# shellcheck disable=SC1090
	. "$apply_dump" || {
		[ "$apply_dump" != "$dump" ] && rm -f "$apply_dump"
		return 1
	}
	[ "$apply_dump" != "$dump" ] && rm -f "$apply_dump"
	unset DIRENV_DIFF DIRENV_WATCHES
	return 0
}

_agent_direnv_prebuilt_newest_dump_for_repo() {
	local repo="$1"
	local meta m meta_repo expires_at created now best_created=0 best_dump=
	now="$(date +%s)"
	for meta in "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/agent-direnv"/*.meta; do
		[ -f "$meta" ] && [ -r "$meta" ] || continue
		meta_repo="$(awk -F= '$1 == "repo" {print $2; exit}' "$meta")"
		[ "$meta_repo" = "$repo" ] || continue
		expires_at="$(awk -F= '$1 == "expires_at" {print $2; exit}' "$meta")"
		case "$expires_at" in
		'' | *[!0-9]*) continue ;;
		esac
		[ "$now" -le "$expires_at" ] || continue
		created="$(awk -F= '$1 == "created_at" {print $2; exit}' "$meta")"
		case "$created" in
		'' | *[!0-9]*) continue ;;
		esac
		m="${meta%.meta}.bash"
		[ -f "$m" ] && [ -r "$m" ] || continue
		if [ "$created" -gt "$best_created" ]; then
			best_created=$created
			best_dump=$m
		fi
	done
	[ -n "$best_dump" ] || return 1
	printf '%s\n' "$best_dump"
}

agent_direnv_prebuilt_try_apply() {
	local root="${1:-$PWD}"
	local repo
	local system devshell rebind rebind_digest inputs_digest material name path digest key
	local dump meta schema meta_repo meta_key meta_system meta_devshell meta_rebind
	local created_at expires_at now header strip_helper resolved_root resolved_input
	local -a declared_inputs=() protected_args=()
	local declared

	[ -n "${BASH_VERSION:-}" ] || return 1
	# Match the host publisher's physical roots. A canonical dump carries
	# root-bound settings even when a lane happens to have the same lock.
	case "$root" in
	/home/mhugo/code/jcode) repo=jcode ;;
	/home/mhugo/code/singularity-engine) repo=singularity-engine ;;
	/srv/infra) repo=infra ;;
	*) return 1 ;;
	esac

	system="${NIX_SYSTEM:-x86_64-linux}"
	devshell=default
	rebind=-
	rebind_digest=-
	inputs_digest=-
	declared_inputs=()

	if [ -e "$root/.agent-direnv-inputs" ]; then
		[ -f "$root/.agent-direnv-inputs" ] && [ ! -L "$root/.agent-direnv-inputs" ] || return 1
		inputs_digest="$(sha256sum -- "$root/.agent-direnv-inputs")"
		inputs_digest="${inputs_digest%% *}"
		while IFS= read -r declared || [ -n "$declared" ]; do
			declared="${declared#"${declared%%[![:space:]]*}"}"
			declared="${declared%"${declared##*[![:space:]]}"}"
			[ -n "$declared" ] && [ "${declared#\#}" = "$declared" ] || continue
			case "$declared" in
			/* | ../* | */../* | */.. | *'*'* | *'?'* | *'['* | *']'*) return 1 ;;
			esac
			resolved_root="$(realpath -e -- "$root")" || return 1
			resolved_input="$(realpath -m -- "$root/$declared")" || return 1
			case "$resolved_input" in "$resolved_root"/*) ;; *) return 1 ;; esac
			declared_inputs+=("$declared")
		done <"$root/.agent-direnv-inputs"
	fi

	material="$(
		printf 'repo:%s\nsystem:%s\ndevShell:%s\n' "$repo" "$system" "$devshell"
		for name in .envrc flake.lock flake.nix; do
			path="$root/$name"
			digest=-
			if [ -f "$path" ]; then
				digest="$(sha256sum -- "$path")"
				digest="${digest%% *}"
			fi
			printf '%s:%s\n' "$name" "$digest"
		done
		printf 'inputs:%s\n' "$inputs_digest"
		for declared in "${declared_inputs[@]}"; do
			path="$root/$declared"
			digest=-
			if [ -f "$path" ] && [ ! -L "$path" ]; then
				digest="$(sha256sum -- "$path")"
				digest="${digest%% *}"
			fi
			printf 'input:%s:%s\n' "$declared" "$digest"
		done
		printf 'rebind:%s\n' "$rebind_digest"
	)"
	key="$(printf '%s\n' "$material" | sha256sum)"
	key="${key%% *}"
	dump="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/agent-direnv/$key.bash"
	meta="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/agent-direnv/$key.meta"
	[ -f "$dump" ] && [ ! -L "$dump" ] && [ -r "$dump" ] && [ ! -w "$dump" ] || return 1
	[ -f "$meta" ] && [ ! -L "$meta" ] && [ -r "$meta" ] && [ ! -w "$meta" ] || return 1

	schema="$(awk -F= '$1 == "schema" {print $2}' "$meta")"
	meta_repo="$(awk -F= '$1 == "repo" {print $2}' "$meta")"
	meta_key="$(awk -F= '$1 == "key" {print $2}' "$meta")"
	meta_system="$(awk -F= '$1 == "system" {print $2}' "$meta")"
	meta_devshell="$(awk -F= '$1 == "devshell" {print $2}' "$meta")"
	meta_rebind="$(awk -F= '$1 == "rebind" {print $2}' "$meta")"
	created_at="$(awk -F= '$1 == "created_at" {print $2}' "$meta")"
	expires_at="$(awk -F= '$1 == "expires_at" {print $2}' "$meta")"
	now="$(date +%s)"
	_agent_direnv_prebuilt_schema_ok "$schema" || return 1
	[ "$meta_repo" = "$repo" ] || return 1
	[ "$meta_key" = "$key" ] || return 1
	[ "$meta_system" = "$system" ] || return 1
	[ "$meta_devshell" = "$devshell" ] || return 1
	[ "$meta_rebind" = "$rebind" ] || return 1
	_agent_direnv_prebuilt_dates_ok "$created_at" "$expires_at" "$now" || return 1

	IFS= read -r header <"$dump" || return 1
	_agent_direnv_prebuilt_header_matches "$header" "$repo" "$key" "$system" "$devshell" || return 1

	strip_helper="$(_agent_direnv_prebuilt_strip_helper)" || return 1
	"$strip_helper" --validate --admit-root "$root" --repository "$repo" --bash "$(command -v bash)" <"$dump" 2>/dev/null || return 1

	if [ "${_agent_direnv_emit_only:-}" = 1 ]; then
		cat -- "$dump"
		return
	fi

	# shellcheck disable=SC1090
	. "$dump" || return 1
	unset DIRENV_DIFF DIRENV_WATCHES
	if [ "$repo" = "singularity-engine" ]; then
		_agent_direnv_bind_engine_workspace "$root" || return 1
	fi
	return 0
}

# Validate and emit without sourcing, for non-Bash consumers.
agent_direnv_prebuilt_emit() {
	local _agent_direnv_emit_only=1
	agent_direnv_prebuilt_try_apply "$@"
}

# Write a ~/.cache/agent-direnv snapshot from a valid prebuilt dump (no nix eval).
agent_direnv_prebuilt_write_snapshot() {
	local root="$1"
	local out_dir="$2"
	local repo identity_root
	local system devshell rebind_digest inputs_digest material name path digest key
	local dump meta schema meta_repo meta_key meta_system meta_devshell meta_rebind created_at expires_at now header strip_helper stripped
	local -a declared_inputs=()
	local declared resolved_root resolved_input stat_result

	[ -n "${BASH_VERSION:-}" ] || return 1
	[ -n "$root" ] && [ -n "$out_dir" ] || return 1
	identity_root="$root"
	case "$root" in
	/home/mhugo/code/jcode) repo=jcode ;;
	/home/mhugo/code/singularity-engine) repo=singularity-engine ;;
	/srv/infra) repo=infra ;;
	*) return 1 ;;
	esac

	system="${NIX_SYSTEM:-x86_64-linux}"
	devshell=default
	rebind_digest=-
	inputs_digest=-
	declared_inputs=()

	if [ -e "$identity_root/.agent-direnv-inputs" ]; then
		[ -f "$identity_root/.agent-direnv-inputs" ] && [ ! -L "$identity_root/.agent-direnv-inputs" ] || return 1
		inputs_digest="$(sha256sum -- "$identity_root/.agent-direnv-inputs")"
		inputs_digest="${inputs_digest%% *}"
		while IFS= read -r declared || [ -n "$declared" ]; do
			declared="${declared#"${declared%%[![:space:]]*}"}"
			declared="${declared%"${declared##*[![:space:]]}"}"
			[ -n "$declared" ] && [ "${declared#\#}" = "$declared" ] || continue
			case "$declared" in
			/* | ../* | */../* | */.. | *'*'* | *'?'* | *'['* | *']'*) return 1 ;;
			esac
			resolved_root="$(realpath -e -- "$identity_root")" || return 1
			resolved_input="$(realpath -m -- "$identity_root/$declared")" || return 1
			case "$resolved_input" in "$resolved_root"/*) ;; *) return 1 ;; esac
			declared_inputs+=("$declared")
		done <"$identity_root/.agent-direnv-inputs"
	fi

	material="$(
		printf 'repo:%s\nsystem:%s\ndevShell:%s\n' "$repo" "$system" "$devshell"
		for name in .envrc flake.lock flake.nix; do
			path="$identity_root/$name"
			digest=-
			if [ -f "$path" ]; then
				digest="$(sha256sum -- "$path")"
				digest="${digest%% *}"
			fi
			printf '%s:%s\n' "$name" "$digest"
		done
		printf 'inputs:%s\n' "$inputs_digest"
		for declared in "${declared_inputs[@]}"; do
			path="$identity_root/$declared"
			digest=-
			if [ -f "$path" ] && [ ! -L "$path" ]; then
				digest="$(sha256sum -- "$path")"
				digest="${digest%% *}"
			fi
			printf 'input:%s:%s\n' "$declared" "$digest"
		done
		printf 'rebind:%s\n' "$rebind_digest"
	)"
	key="$(printf '%s\n' "$material" | sha256sum)"
	key="${key%% *}"
	dump="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/agent-direnv/$key.bash"
	meta="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/agent-direnv/$key.meta"
	[ -f "$dump" ] && [ ! -L "$dump" ] && [ -r "$dump" ] && [ ! -w "$dump" ] || return 1
	[ -f "$meta" ] && [ ! -L "$meta" ] && [ -r "$meta" ] && [ ! -w "$meta" ] || return 1

	schema="$(awk -F= '$1 == "schema" {print $2}' "$meta")"
	meta_repo="$(awk -F= '$1 == "repo" {print $2}' "$meta")"
	meta_key="$(awk -F= '$1 == "key" {print $2}' "$meta")"
	meta_system="$(awk -F= '$1 == "system" {print $2}' "$meta")"
	meta_devshell="$(awk -F= '$1 == "devshell" {print $2}' "$meta")"
	meta_rebind="$(awk -F= '$1 == "rebind" {print $2}' "$meta")"
	created_at="$(awk -F= '$1 == "created_at" {print $2}' "$meta")"
	expires_at="$(awk -F= '$1 == "expires_at" {print $2}' "$meta")"
	now="$(date +%s)"
	_agent_direnv_prebuilt_schema_ok "$schema" || return 1
	[ "$meta_repo" = "$repo" ] || return 1
	[ "$meta_key" = "$key" ] || return 1
	[ "$meta_system" = "$system" ] && [ "$meta_devshell" = "$devshell" ] && [ "$meta_rebind" = - ] || return 1
	_agent_direnv_prebuilt_dates_ok "$created_at" "$expires_at" "$now" || return 1

	IFS= read -r header <"$dump" || return 1
	_agent_direnv_prebuilt_header_matches "$header" "$repo" "$key" "$system" "$devshell" || return 1

	strip_helper="$(_agent_direnv_prebuilt_strip_helper)" || return 1
	stripped="$(mktemp "${TMPDIR:-/tmp}/agent-direnv-prebuilt.XXXXXX")" || return 1
	if ! "$strip_helper" --admit-root "$root" --repository "$repo" --bash "$(command -v bash)" <"$dump" >"$stripped" 2>/dev/null ||
		[ ! -s "$stripped" ]; then
		rm -f "$stripped"
		return 1
	fi

	mkdir -p "$out_dir" || {
		rm -f "$stripped"
		return 1
	}
	if (printf '# agent-direnv-root:%s\n' "$root" && cat "$stripped") >"$out_dir/env"; then
		:
	else
		rm -f "$stripped" "$out_dir/env" "$out_dir/fingerprint"
		return 1
	fi
	rm -f "$stripped"
	if (
		printf '%s\n' "$root" || return 1
		for name in .envrc flake.nix flake.lock; do
			if [ -e "$root/$name" ]; then
				stat_result="$(stat -c '%Y %s' "$root/$name")" || return 1
				printf '%s %s ' "$name" "$stat_result" || return 1
			fi
		done
		printf '\n' && date -u +%FT%TZ
	) >"$out_dir/fingerprint"; then
		:
	else
		rm -f "$out_dir/env" "$out_dir/fingerprint"
		return 1
	fi
	return 0
}
