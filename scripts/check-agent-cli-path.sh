#!/usr/bin/env bash
# Check launcher precedence and whether each launcher has a usable installation.
set -u
status=0
mise_bin="$HOME/.local/bin/mise"
[ -x "$mise_bin" ] || mise_bin="$(command -v mise 2>/dev/null || true)"
IFS= read -r agent_dir < "${AGENT_CLI_BIN_FILE:-$(dirname -- "${BASH_SOURCE[0]}")/../shell/bash/agent-cli-bin}" || exit 1
agent_bin="$HOME/$agent_dir"
mise_data="${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}"
native_droid="$HOME/.local/share/factory-droid/bin/droid"
for tool in "$@"; do
  found="$(command -v "$tool" 2>/dev/null || true)"
  if [ "$found" != "$agent_bin/$tool" ]; then
    printf 'WARNING: %s resolves to %s; expected %s\n' "$tool" "${found:-<missing>}" "$agent_bin/$tool" >&2
    status=1
  fi
  selected="$(cd "$HOME" && MISE_OFFLINE=1 MISE_AUTO_INSTALL=0 "$mise_bin" which "$tool" 2>/dev/null || true)"
  if [[ "$selected" != "$mise_data"/installs/* ]] || [ ! -f "$selected" ] || [ ! -x "$selected" ]; then
    # Droid's managed launcher can select Factory's native install without mise.
    if [[ "$tool" != droid || "$found" != "$agent_bin/droid" ]] ||
      [ ! -f "$native_droid" ] || [ ! -x "$native_droid" ] ||
      [ "$found" -ef "$native_droid" ] ||
      ! native_version="$(timeout -k 1 5 "$native_droid" --version 2>/dev/null)" ||
      [ -z "$native_version" ] ||
      ! launcher_version="$(CENTRALCLOUD_OTEL_SKIP=1 timeout -k 1 8 "$found" --version 2>/dev/null)" ||
      [ "$launcher_version" != "$native_version" ]; then
      printf 'WARNING: no usable install for %s\n' "$tool" >&2
      status=1
    fi
  fi
  for dir in "$HOME/.local/bin" "$HOME/.npm-global/bin" "$HOME/.nix-profile/bin"; do
    if { [ -e "$dir/$tool" ] || [ -L "$dir/$tool" ]; } && [ ! "$dir/$tool" -ef "$agent_bin/$tool" ]; then
      printf '  other copy: %s\n' "$dir/$tool" >&2
    fi
  done
done
for expected in "$HOME/.npm-global/bin/codex" "$agent_bin/opencode"; do
  tool="${expected##*/}"
  found="$(command -v "$tool" 2>/dev/null || true)"
  if [ "$found" != "$expected" ]; then
    printf 'WARNING: %s resolves to %s; expected %s\n' "$tool" "${found:-<missing>}" "$expected" >&2
    status=1
  fi
done
if [ "$status" -ne 0 ]; then
  printf '%s\n' 'Agent CLI PATH check failed. Review copies above; no files were removed.' >&2
fi
exit "$status"
