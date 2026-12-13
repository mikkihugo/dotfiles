#!/usr/bin/env bash
# Verify dotfiles' .envrc forwards the filtered reference and fails closed.
set -euo pipefail
envrc=${1:?pass the actual .envrc}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/checkout/scripts/lib"
cat > "$work/checkout/scripts/lib/flake-source.sh" <<'HELPER'
#!/usr/bin/env bash
printf 'helper\n' >> "$TEST_LOG"
[[ ${TEST_SOURCE_FAIL:-0} != 1 ]] || exit 1
printf 'path:/nix/store/00000000000000000000000000000000-fixture\n'
HELPER
export TEST_LOG="$work/log"
run_case() (
  cd "$work/checkout"
  : > "$TEST_LOG"
  export TEST_SOURCE_FAIL="$1"
  watch_file() { :; }
  source_env() { :; }
  direnv() { :; }
  use() {
    [[ "$1" == flake && "$2" == path:/nix/store/00000000000000000000000000000000-fixture ]] || return 1
    printf 'use\n' >> "$TEST_LOG"
  }
  if [[ "$TEST_SOURCE_FAIL" == 1 ]]; then
    if source "$envrc"; then echo 'direnv accepted a failing source helper' >&2; exit 1; fi
    ! grep -Fxq use "$TEST_LOG"
  else
    source "$envrc"
    grep -Fxq helper "$TEST_LOG"
    grep -Fxq use "$TEST_LOG"
  fi
)
run_case 0
run_case 1
echo 'dotfiles direnv source caller: ok'
