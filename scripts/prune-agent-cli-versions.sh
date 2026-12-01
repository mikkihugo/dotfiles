#!/usr/bin/env bash
# Keep the newest two releases, the selected release and one working fallback.
set -u
retained_recent_versions=2
mise_bin=$1
shift
mise_data="${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}"
for tool in "$@"; do
  selected=$(cd "$HOME" && MISE_OFFLINE=1 MISE_AUTO_INSTALL=0 timeout -k 1 2 "$mise_bin" which "$tool" 2>/dev/null) || continue
  case "$selected" in "$mise_data"/installs/*/*/*) ;; *) continue ;; esac
  relative=${selected#"$mise_data"/installs/}
  backend=${relative%%/*}
  relative=${relative#*/}
  version=${relative%%/*}
  executable=${relative#*/}
  backend_dir="$mise_data/installs/$backend"
  selected_dir=$(realpath -e -- "$backend_dir/$version") || continue
  case "$selected_dir" in "$backend_dir"/*) ;; *) continue ;; esac
  [ -f "$selected_dir/$executable" ] && [ -x "$selected_dir/$executable" ] || continue
  timeout -k 1 5 "$selected_dir/$executable" --version >/dev/null 2>&1 || continue
  versions=()
  while IFS= read -r -d '' directory; do
    [ -d "$directory" ] && [ ! -L "$directory" ] && versions+=("$directory")
  done < <(printf '%s\0' "$backend_dir"/* | LC_ALL=C sort -zVr)
  fallback=
  for directory in "${versions[@]}"; do
    [ "$directory" != "$selected_dir" ] || continue
    if [ -f "$directory/$executable" ] && [ -x "$directory/$executable" ] &&
      timeout -k 1 5 "$directory/$executable" --version >/dev/null 2>&1; then
      fallback=$directory
      break
    fi
  done
  # Never discard the only known working release or prune without a fallback.
  [ -n "$fallback" ] || continue
  index=0
  for directory in "${versions[@]}"; do
    index=$((index + 1))
    if [ "$index" -le "$retained_recent_versions" ] || [ "$directory" = "$selected_dir" ] || [ "$directory" = "$fallback" ]; then
      continue
    fi
    rm -rf -- "$directory"
  done
done
