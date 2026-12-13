#!/usr/bin/env bash
# hook-tool.sh — run one changed-file hook tool without ever blocking on the
# machine instead of the change.
#
# Purpose: git hooks must be cheap and must not depend on direnv or a loaded
# devShell. A tool that is not on PATH, or that cannot finish inside its budget
# because the host is loaded, is skipped with a notice. The real gate for every
# check is Hydra (`hydra/pr`), which has the pinned toolchain and the capacity.
# A tool that runs and reports a finding still fails the hook.
# Usage: hook-tool.sh <tool> [args...]
# Env: HOOK_TOOL_TIMEOUT_SEC (default 8).
# Consumer: lefthook.yml.
# Falsifier: a missing tool or a timeout exits non-zero, or a finding exits 0.
set -uo pipefail
# BASH_ENV can load direnv into every non-interactive bash; a hook must not.
unset BASH_ENV
export DIRENV_DISABLE=1
tool="${1:?usage: hook-tool.sh <tool> [args...]}"
shift
if ! command -v "$tool" >/dev/null 2>&1; then
	echo "hook: $tool is not on PATH; skipped (hydra/pr is the gate)" >&2
	exit 0
fi
rc=0
timeout "${HOOK_TOOL_TIMEOUT_SEC:-8}" "$tool" "$@" || rc=$?
if [ "$rc" -eq 124 ]; then
	echo "hook: $tool did not finish in ${HOOK_TOOL_TIMEOUT_SEC:-8}s; skipped (hydra/pr is the gate)" >&2
	exit 0
fi
exit "$rc"
