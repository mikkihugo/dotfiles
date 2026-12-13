#!/usr/bin/env bash
# Print exactly one flake reference for a dotfiles checkout on stdout, or
# nothing and a non-zero exit. A plain Git checkout uses git+file (the index).
# jj checkouts (their Git index can lag the working copy) and exports use the
# pre-copy filter in nix/lib/filtered-source.nix; never path: of the root.
# Both routes apply the secret rule in nix/lib/source-policy.nix first; a
# committed secret-like file must also still hold its committed bytes.
set -euo pipefail
die() {
  printf 'flake-source: %s\n' "$*" >&2
  exit 1
}
[[ $# -eq 1 && -n "$1" ]] || die 'usage: flake-source.sh <checkout root>'
root="$(CDPATH='' cd -- "$1" && pwd -P)" || die "cannot resolve directory: $1"
[[ -f "$root/flake.nix" ]] || die "missing flake.nix under $root"
script_dir="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"

# Agent shells can put a refusing VCS shim (exit 126) first on PATH. Prefer
# the profile's own binaries; DOTFILES_SOURCE_GIT / DOTFILES_SOURCE_JJ override.
resolve_tool() {
  local candidate
  for candidate in "$2" "${HOME:-/nonexistent}/.nix-profile/bin/$1" \
    "/etc/profiles/per-user/${USER:-}/bin/$1" "/run/current-system/sw/bin/$1"; do
    if [[ -n "$candidate" && -x "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  command -v "$1" || true
}
git_bin="$(resolve_tool git "${DOTFILES_SOURCE_GIT:-}")"
jj_bin="$(resolve_tool jj "${DOTFILES_SOURCE_JJ:-}")"
git_() {
  local status=0
  "$git_bin" -C "$root" "$@" || status=$?
  [[ $status -ne 126 ]] || die "git refused to run ($git_bin); set DOTFILES_SOURCE_GIT to a real git"
  return "$status"
}
# From the root, so jj prints paths relative to it; never snapshot.
jj_() {
  (CDPATH='' cd -- "$root" && "$jj_bin" --ignore-working-copy --color=never "$@")
}

# "Committed" is the set of files present in every parent of the working copy:
# jj parents(@) when jj can read the checkout, else Git HEAD plus any
# MERGE_HEAD. During a merge a file committed on only one side does not count.
# The index does not count: colocated jj writes intent-to-add entries for new
# files, and git+file copies them.
lists="$(mktemp -d)"
trap 'rm -rf -- "$lists"' EXIT
index_file="" untracked_file="" committed_file="" verified_file=""
# The revisions "committed" was read from, and a git command that can read
# their trees and hash working files (see verify_committed).
verify_parents=() verify_git=()
git_root=false
jj_root=false
[[ -e "$root/.jj" || -L "$root/.jj" ]] && jj_root=true
# Write a NUL-separated listing as the newline list the filter reads. A name
# containing a newline would split into other names, so it refuses.
newline_list() {
  "$@" >"$lists/raw" || return 1
  if [[ "$(tr -dc '\n' <"$lists/raw" | wc -c)" -ne 0 ]]; then
    die "refusing a file name containing a newline under $root"
  fi
  tr '\0' '\n' <"$lists/raw" | LC_ALL=C sort -u
}
# Intersect the file lists of the given revisions into $lists/committed.
# $1 = git or jj. Fails, leaving $lists/committed alone, when any revision
# cannot be listed.
committed_in_all() {
  local tool="$1" rev first=true
  shift
  for rev in "$@"; do
    if [[ "$tool" == git ]]; then
      newline_list git_ ls-tree -r -z --name-only "$rev" >"$lists/rev" || return 1
    else
      newline_list jj_ file list -r "$rev" -T 'path ++ "\0"' >"$lists/rev" 2>/dev/null || return 1
    fi
    if [[ "$first" == true ]]; then
      mv -- "$lists/rev" "$lists/all"
      first=false
    else
      LC_ALL=C comm -12 "$lists/all" "$lists/rev" >"$lists/both"
      mv -- "$lists/both" "$lists/all"
    fi
  done
  [[ "$first" == false ]] && mv -- "$lists/all" "$lists/committed"
}
if [[ -n "$git_bin" ]]; then
  "$git_bin" --version >/dev/null 2>&1 || [[ $? -ne 126 ]] ||
    die "git refused to run ($git_bin); set DOTFILES_SOURCE_GIT to a real git"
fi
if [[ -e "$root/.git" || -L "$root/.git" ]] && [[ -n "$git_bin" ]] &&
  [[ -z "${GIT_DIR:-}${GIT_WORK_TREE:-}${GIT_INDEX_FILE:-}${GIT_COMMON_DIR:-}" ]] &&
  [[ "$(git_ rev-parse --show-toplevel 2>/dev/null)" == "$root" ]]; then
  git_root=true
  newline_list git_ ls-files -z --cached >"$lists/index" ||
    die "cannot list indexed files under $root"
  newline_list git_ ls-files -z --others --exclude-standard >"$lists/untracked" ||
    die "cannot list untracked files under $root"
  : >"$lists/committed"
  if git_ rev-parse --verify --quiet 'HEAD^{commit}' >/dev/null; then
    parents=(HEAD)
    merge_head="$(git_ rev-parse --path-format=absolute --git-path MERGE_HEAD)"
    if [[ -f "$merge_head" ]]; then
      mapfile -t merge_parents <"$merge_head"
      parents+=("${merge_parents[@]}")
    fi
    committed_in_all git "${parents[@]}" || die "cannot list the committed revision under $root"
    verify_parents=("${parents[@]}") verify_git=(git_)
  fi
  index_file="$lists/index" untracked_file="$lists/untracked" committed_file="$lists/committed"
fi
if [[ "$jj_root" == true && -n "$jj_bin" ]]; then
  # Read parents(@) without snapshotting. When jj cannot read the checkout,
  # a colocated one keeps Git's answer and a jj-only one knows no commit, so
  # every secret-like file refuses.
  if mapfile -t jj_parents < <(jj_ log --no-graph -r 'parents(@)' -T 'commit_id ++ "\n"' 2>/dev/null) &&
    [[ ${#jj_parents[@]} -gt 0 ]] && committed_in_all jj "${jj_parents[@]}"; then
    committed_file="$lists/committed"
    # With the Git backend jj commit ids are Git commit ids in this store.
    # Without one nothing verifies, so every committed secret-like file refuses.
    verify_parents=("${jj_parents[@]}") verify_git=()
    if [[ -n "$git_bin" ]] && jj_git_dir="$(jj_ git root 2>/dev/null)" && [[ -n "$jj_git_dir" ]]; then
      verify_git=("$git_bin" --git-dir="$jj_git_dir")
    fi
  elif [[ "$git_root" != true ]]; then
    committed_file=""
  fi
fi

# $1 = check: secret rule only, prints "ok"; copy: filtered copy, prints its
# path; list: the committed secret-like files, one per line.
filter_eval() {
  unset DIRENV_DIFF DIRENV_WATCHES
  DOTFILES_SOURCE_ROOT="$root" DOTFILES_SOURCE_FILTER="$script_dir/../../nix/lib/filtered-source.nix" \
    DOTFILES_SOURCE_INDEX="$index_file" DOTFILES_SOURCE_UNTRACKED="$untracked_file" \
    DOTFILES_SOURCE_COMMITTED="$committed_file" DOTFILES_SOURCE_VERIFIED="$verified_file" \
    DOTFILES_SOURCE_MODE="$1" \
    nix --extra-experimental-features 'nix-command flakes' eval --offline --impure --raw --expr '
      toString (import (/. + builtins.getEnv "DOTFILES_SOURCE_FILTER") {
        root = /. + builtins.getEnv "DOTFILES_SOURCE_ROOT";
        indexFile = builtins.getEnv "DOTFILES_SOURCE_INDEX";
        untrackedFile = builtins.getEnv "DOTFILES_SOURCE_UNTRACKED";
        committedFile = builtins.getEnv "DOTFILES_SOURCE_COMMITTED";
        verifiedFile = builtins.getEnv "DOTFILES_SOURCE_VERIFIED";
        checkOnly = builtins.getEnv "DOTFILES_SOURCE_MODE" == "check";
        listCommittedSecrets = builtins.getEnv "DOTFILES_SOURCE_MODE" == "list";
      })
    '
}

git_ref=false
if [[ "$git_root" == true && "$jj_root" != true ]] &&
  git_ ls-files --error-unmatch -- flake.nix >/dev/null 2>&1; then
  git_ref=true
fi

# Write to $lists/verified the committed secret-like files that hold their
# committed bytes: working-tree blob id and mode equal to the entry in every
# parent and, on the git+file route (which copies the index), any index entry
# too. Only the files the policy calls secret-like are hashed. Anything else
# (an edit, staged or not, a mode change, a conflict, a merge parent with
# other content, an unreadable tree) leaves the file out, and the filter then
# refuses it by name. A file absent from the working tree copies nothing.
verify_committed() {
  local listed line meta path i mode
  local -a candidates=() regular=() oids=()
  local -A want=() seen=() work=() staged=()
  : >"$lists/verified"
  listed="$(filter_eval list)" || return 1
  [[ -n "$listed" ]] || return 0
  mapfile -t candidates <<<"$listed"
  [[ ${#verify_git[@]} -gt 0 && ${#verify_parents[@]} -gt 0 ]] || return 0
  for i in "${!verify_parents[@]}"; do
    while IFS= read -r -d '' line; do
      meta="${line%%$'\t'*}" path="${line#*$'\t'}"
      seen[$path]=$((${seen[$path]:-0} + 1))
      if [[ "$i" -eq 0 ]]; then
        want[$path]="$meta"
      elif [[ "${want[$path]-}" != "$meta" ]]; then
        want[$path]='!'
      fi
    done < <(GIT_LITERAL_PATHSPECS=1 "${verify_git[@]}" ls-tree -r -z --full-tree "${verify_parents[i]}" -- "${candidates[@]}")
  done
  for path in "${candidates[@]}"; do
    if [[ -L "$root/$path" ]]; then
      work[$path]="120000 blob $(readlink -n -- "$root/$path" | "${verify_git[@]}" hash-object --stdin)"
    elif [[ -f "$root/$path" ]]; then
      regular+=("$path")
    elif [[ ! -e "$root/$path" ]]; then
      work[$path]=absent
    fi
  done
  if [[ ${#regular[@]} -gt 0 ]]; then
    mapfile -t oids < <(for path in "${regular[@]}"; do printf '%s/%s\n' "$root" "$path"; done |
      "${verify_git[@]}" hash-object --no-filters --stdin-paths)
    [[ ${#oids[@]} -eq ${#regular[@]} ]] || return 1
    for i in "${!regular[@]}"; do
      mode=100644
      [[ -x "$root/${regular[i]}" ]] && mode=100755
      work[${regular[i]}]="$mode blob ${oids[i]}"
    done
  fi
  if [[ "$git_ref" == true ]]; then
    while IFS= read -r -d '' line; do
      meta="${line%%$'\t'*}" path="${line#*$'\t'}"
      # "<mode> <oid> <stage>"; a second entry or a conflict stage never matches.
      if [[ -z "${staged[$path]+set}" && "${meta##* }" == 0 ]]; then
        meta="${meta% *}"
        staged[$path]="${meta%% *} blob ${meta#* }"
      else
        staged[$path]='!'
      fi
    done < <(GIT_LITERAL_PATHSPECS=1 git_ ls-files -s -z -- "${candidates[@]}")
  fi
  for path in "${candidates[@]}"; do
    [[ "${seen[$path]:-0}" -eq ${#verify_parents[@]} && "${want[$path]-!}" != '!' ]] || continue
    case "${work[$path]-}" in absent | "${want[$path]}") ;; *) continue ;; esac
    case "${staged[$path]-absent}" in absent | "${want[$path]}") ;; *) continue ;; esac
    printf '%s\n' "$path"
  done >"$lists/verified"
}
if [[ -n "$committed_file" ]]; then
  verify_committed || die "cannot verify committed secret-like files under $root"
  verified_file="$lists/verified"
fi

if [[ "$git_ref" == true ]]; then
  route="$(filter_eval check)" || die "source policy refused the Git index under $root"
  case "$route" in ok) ;; copy) git_ref=false ;; *) die "unknown source policy result";; esac
fi
if [[ "$git_ref" == true ]]; then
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

source_path="$(filter_eval copy)" || die "filtered source evaluation failed for $root"
[[ "$source_path" =~ ^/nix/store/[a-z0-9]{32}-filtered-flake-source$ ]] ||
  die "unexpected filtered source path: $source_path"
printf 'path:%s\n' "$source_path"
