#!/usr/bin/env bash
# Check the current shell's executable resolution and mise's actual selection.
set -u
status=0
mise_bin="$HOME/.local/bin/mise"
[ -x "$mise_bin" ] || mise_bin="$(command -v mise 2>/dev/null || true)"
for tool in claude copilot cursor-agent grok droid kimi gemini goose vtcode kilocode; do
  found="$(command -v "$tool" 2>/dev/null || true)"
  case "$found" in
    "$HOME/.local/share/mise/shims/"*|"$HOME/.local/share/mise/installs/"*) ;;
    *) printf 'WARNING: %s resolves to %s; expected mise\n' "$tool" "${found:-<missing>}" >&2; status=1 ;;
  esac
  selected="$(cd "$HOME" && "$mise_bin" which "$tool" 2>/dev/null || true)"
  case "$selected" in
    "$HOME/.local/share/mise/installs/"*) ;;
    *) printf 'WARNING: mise has no active install for %s (shim may fall through)\n' "$tool" >&2; status=1 ;;
  esac
  for dir in "$HOME/.local/bin" "$HOME/.npm-global/bin" "$HOME/.nix-profile/bin"; do
    if [ -e "$dir/$tool" ] || [ -L "$dir/$tool" ]; then
      printf '  other copy: %s\n' "$dir/$tool" >&2
    fi
  done
done
for pair in 'codex:.npm-global/bin/codex' 'opencode:.local/bin/opencode'; do
  tool="${pair%%:*}"
  expected="$HOME/${pair#*:}"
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
