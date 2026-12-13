#!/usr/bin/env bash
# Purpose: prove the BASH_ENV direnv hook never re-enters direnv from inside
#   an .envrc evaluation, honours the skip and already-loaded cases, exits fast
#   outside a repository, applies a fast export, and never kills a slow one.
# Consumer: shell/bash/agent-direnv-export.sh (sourced via agent-shell-env.sh).
# Falsifier: a nested or skipped shell calls direnv, or a slow export is
#   killed before it finishes.
set -euo pipefail
hook=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)/shell/bash/agent-direnv-export.sh
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/bin" "$work/repo" "$work/plain" "$work/tmp"
: >"$work/repo/.envrc"
export TEST_LOG="$work/calls" TEST_DONE="$work/done"
cat >"$work/bin/direnv" <<'STUB'
#!/usr/bin/env bash
[[ $1 == export ]] || exit 0
printf 'export %s\n' "$PWD" >>"$TEST_LOG"
sleep "${TEST_DIRENV_DELAY:-0}"
printf 'finished\n' >>"$TEST_DONE"
printf 'export TEST_APPLIED=yes;\n'
STUB
# The hook takes the managed (host queue) branch when nix-eval-queue resolves.
printf '#!/bin/sh\nexit 0\n' >"$work/bin/nix-eval-queue"
chmod +x "$work/bin/direnv" "$work/bin/nix-eval-queue"

run() {
	# $1 directory; remaining arguments are environment assignments.
	local dir=$1
	shift
	(
		cd -- "$dir"
		env -i HOME="$work" PATH="$work/bin:$PATH" TMPDIR="$work/tmp" TEST_LOG="$TEST_LOG" \
			TEST_DONE="$TEST_DONE" XDG_RUNTIME_DIR="$work/tmp" "$@" \
			bash --noprofile --norc -c '. "$1"; printf "%s\n" "${TEST_APPLIED:-none}"' hook "$hook"
	)
}
calls() { if [[ -f $TEST_LOG ]]; then wc -l <"$TEST_LOG"; else echo 0; fi; }

# Inside an .envrc evaluation, with the opt-out, already loaded, or outside a
# repository: no direnv call at all.
[[ $(run "$work/repo" DIRENV_IN_ENVRC=1 2>/dev/null) == none ]]
[[ $(run "$work/repo" NIX_DIRENV_SKIP_DEVSHELL=1 2>/dev/null) == none ]]
[[ $(run "$work/repo" "DIRENV_DIR=-$work/repo" 2>/dev/null) == none ]]
[[ $(run "$work/plain" 2>/dev/null) == none ]]
[[ $(calls) == 0 ]]

# A fast export is applied.
[[ $(run "$work/repo" 2>/dev/null) == yes ]]
[[ $(calls) == 1 ]]

# A slow export is left running: the shell returns within its wait without the
# environment, and the export still completes afterwards.
: >"$TEST_DONE"
start=$SECONDS
[[ $(run "$work/repo" AGENT_DIRENV_WAIT_SECONDS=1 TEST_DIRENV_DELAY=3 2>/dev/null) == none ]]
(( SECONDS - start < 3 ))
for _ in $(seq 50); do
	[[ -s $TEST_DONE ]] && break
	sleep 0.2
done
[[ $(cat "$TEST_DONE") == finished ]]
# The abandoned result is cleaned up once the export finishes.
for _ in $(seq 25); do
	[[ -z $(find "$work/tmp" -name 'agent-direnv-export.*' -print -quit) ]] && break
	sleep 0.2
done
[[ -z $(find "$work/tmp" -name 'agent-direnv-export.*' -print -quit) ]]
echo 'agent direnv managed enter: ok'
