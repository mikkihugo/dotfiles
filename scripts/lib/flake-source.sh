#!/usr/bin/env bash
# Print exactly one flake reference for a dotfiles checkout on stdout, or
# nothing and a non-zero exit. A plain Git checkout uses git+file (the index).
# jj checkouts (their Git index can lag the working copy) and exports use the
# pre-copy filter in nix/lib/filtered-source.nix; never path: of the root.
# Both routes apply the secret rule in nix/lib/source-policy.nix first.
set -euo pipefail
die() {
  printf 'flake-source: %s\n' "$*" >&2
  exit 1
}
[[ $# -eq 1 && -n "$1" ]] || die 'usage: flake-source.sh <checkout root>'
root="$(CDPATH='' cd -- "$1" && pwd -P)" || die "cannot resolve directory: $1"
[[ -f "$root/flake.nix" ]] || die "missing flake.nix under $root"
script_dir="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"

# "Committed" is Git HEAD (colocated jj keeps it at @-) or jj @- in a jj-only
# checkout. The index does not count: colocated jj writes intent-to-add
# entries for new files, and git+file copies them.
lists="$(mktemp -d)"
trap 'rm -rf -- "$lists"' EXIT
index_file="" untracked_file="" committed_file=""
git_root=false
# Write a NUL-separated listing as the newline list the filter reads. A name
# containing a newline would split into other names, so it refuses.
newline_list() {
  "$@" >"$lists/raw" || return 1
  if [[ "$(tr -dc '\n' <"$lists/raw" | wc -c)" -ne 0 ]]; then
    die "refusing a file name containing a newline under $root"
  fi
  tr '\0' '\n' <"$lists/raw"
}
if [[ -e "$root/.git" || -L "$root/.git" ]] && command -v git >/dev/null &&
  [[ -z "${GIT_DIR:-}${GIT_WORK_TREE:-}${GIT_INDEX_FILE:-}${GIT_COMMON_DIR:-}" ]] &&
  [[ "$(git -C "$root" rev-parse --show-toplevel 2>/dev/null)" == "$root" ]]; then
  git_root=true
  newline_list git -C "$root" ls-files -z --cached >"$lists/index" ||
    die "cannot list indexed files under $root"
  newline_list git -C "$root" ls-files -z --others --exclude-standard >"$lists/untracked" ||
    die "cannot list untracked files under $root"
  : >"$lists/committed"
  if git -C "$root" rev-parse --verify --quiet 'HEAD^{commit}' >/dev/null; then
    newline_list git -C "$root" ls-tree -r -z --name-only HEAD >"$lists/committed" ||
      die "cannot list the committed revision under $root"
  fi
  index_file="$lists/index" untracked_file="$lists/untracked" committed_file="$lists/committed"
elif [[ -e "$root/.jj" || -L "$root/.jj" ]] && command -v jj >/dev/null; then
  # Read @- without snapshotting; on failure secret-like files refuse.
  if (cd "$root" && jj --ignore-working-copy --color=never file list -r @-) >"$lists/committed" 2>/dev/null; then
    committed_file="$lists/committed"
  fi
fi

# $1 = 1: secret rule only, prints "ok"; 0: filtered copy, prints its path.
filter_eval() {
  unset DIRENV_DIFF DIRENV_WATCHES
  DOTFILES_SOURCE_ROOT="$root" DOTFILES_SOURCE_FILTER="$script_dir/../../nix/lib/filtered-source.nix" \
    DOTFILES_SOURCE_INDEX="$index_file" DOTFILES_SOURCE_UNTRACKED="$untracked_file" \
    DOTFILES_SOURCE_COMMITTED="$committed_file" DOTFILES_SOURCE_CHECK_ONLY="$1" \
    nix --extra-experimental-features 'nix-command flakes' eval --offline --impure --raw --expr '
      toString (import (/. + builtins.getEnv "DOTFILES_SOURCE_FILTER") {
        root = /. + builtins.getEnv "DOTFILES_SOURCE_ROOT";
        indexFile = builtins.getEnv "DOTFILES_SOURCE_INDEX";
        untrackedFile = builtins.getEnv "DOTFILES_SOURCE_UNTRACKED";
        committedFile = builtins.getEnv "DOTFILES_SOURCE_COMMITTED";
        checkOnly = builtins.getEnv "DOTFILES_SOURCE_CHECK_ONLY" == "1";
      })
    '
}

if [[ "$git_root" == true && ! -e "$root/.jj" && ! -L "$root/.jj" ]] &&
  git -C "$root" ls-files --error-unmatch -- flake.nix >/dev/null 2>&1; then
  [[ "$(filter_eval 1)" == ok ]] || die "secret rule refused the Git index under $root"
  # Encode bytes that are not URL-safe so the path cannot be parsed as syntax.
  LC_ALL=C
  url_path=""
  for ((i = 0; i < ${#root}; i++)); do
    byte="${root:i:1}"
    case "$byte" in
    [a-zA-Z0-9/._~-]) url_path+="$byte" ;;
    *)
      printf -v encoded '%%%02X' "'$byte"
      url_path+="$encoded"
      ;;
    esac
  done
  printf 'git+file://%s\n' "$url_path"
  exit 0
fi

source_path="$(filter_eval 0)" || die "filtered source evaluation failed for $root"
[[ "$source_path" =~ ^/nix/store/[a-z0-9]{32}-filtered-flake-source$ ]] ||
  die "unexpected filtered source path: $source_path"
printf 'path:%s\n' "$source_path"
