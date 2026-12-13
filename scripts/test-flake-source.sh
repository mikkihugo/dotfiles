#!/usr/bin/env bash
# Offline contract for scripts/lib/flake-source.sh and nix/lib: one reference
# on stdout, git+file for a plain Git checkout, the pre-copy filter for jj and
# exports, every excluded name dropped at any depth, an explicit exception
# kept, and the secret rule (committed with its committed bytes kept, ignored
# excluded, untracked or modified since the commit refused).
set -euo pipefail
root="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
fail() {
  printf 'flake-source contract: %s\n' "$*" >&2
  exit 1
}

# A copy of the helper and policy with fixture exceptions; production
# exceptions stay an explicit, empty list.
repo="$tmp/repo"
mkdir -p "$repo/nix/lib" "$repo/scripts/lib"
cp -- "$root"/nix/lib/*.nix "$repo/nix/lib/"
cp -- "$root/scripts/lib/flake-source.sh" "$repo/scripts/lib/"
sed -i 's/exceptions = \[\];/exceptions = ["nested\/target" "keep\/.npmrc"];/' "$repo/nix/lib/source-policy.nix"
grep -Fq '"keep/.npmrc"' "$repo/nix/lib/source-policy.nix" || fail 'fixture could not register its exceptions'
sed -i '/hiddenInputs = \[/a\    ".gitignore" ".env.example"' "$repo/nix/lib/source-policy.nix"
helper="$repo/scripts/lib/flake-source.sh"

one_ref() {
  local out
  out="$(bash "$helper" "$1")" || return 1
  [[ "$(printf '%s\n' "$out" | wc -l)" -eq 1 && "$out" == *:* ]] || fail "helper printed other than one reference: $out"
  printf '%s\n' "$out"
}
refuses() {
  if bash "$helper" "$2" >"$tmp/ref" 2>"$tmp/err"; then fail "secret-like $1 was admitted"; fi
  [[ ! -s "$tmp/ref" ]] || fail "refusal for $1 printed a reference"
  grep -Fq "$1" "$tmp/err" || fail "refusal did not name $1"
}

# Export without Git: every excluded name, at the root and nested.
tree="$tmp/tree"
mkdir -p "$tree/nested" "$tree/keep"
printf '{ outputs = _: {}; }\n' >"$tree/flake.nix"
excluded=(.git .jj .jj.extra .worktrees .direnv .tower .swarm target node_modules _build deps)
for name in "${excluded[@]}"; do
  mkdir -p "$tree/$name" "$tree/nested/$name"
  touch "$tree/$name/file" "$tree/nested/$name/file"
done
ln -s keep "$tree/result"
ln -s ../keep "$tree/nested/result-test"
touch "$tree/keep/file" "$tree/keep/.npmrc" "$tree/keep/id_ed25519.pub"
ref="$(one_ref "$tree")"
out="${ref#path:}"
[[ "$ref" == path:/nix/store/* ]] || fail "export did not use the filter: $ref"
[[ -f "$out/keep/file" && -f "$out/nested/target/file" ]] || fail 'ordinary source or tracked exception lost'
[[ -f "$out/keep/.npmrc" && -f "$out/keep/id_ed25519.pub" ]] || fail 'secret-rule exception or public key lost'
for name in "${excluded[@]}" result; do
  [[ ! -e "$out/$name" && ! -L "$out/$name" ]] || fail "admitted $name"
  if [[ "$name" != target ]]; then [[ ! -e "$out/nested/$name" && ! -L "$out/nested/$name" ]] || fail "admitted nested/$name"; fi
done
[[ ! -L "$out/nested/result-test" ]] || fail 'admitted nested/result-test'
touch "$tree/nested/.env.production"
refuses nested/.env.production "$tree"
rm -- "$tree/nested/.env.production"


# Plain Git checkout: git+file, tracked files only. "Committed" (Git HEAD,
# which colocated jj keeps at @-) decides the secret rule, never the index.
checkout="$tmp/git checkout"
mkdir -p "$checkout/secrets"
printf '{ outputs = _: {}; }\n' >"$checkout/flake.nix"
printf '.env.*\n!.env.example\nage-keys.txt\nlocal.yaml\n' >"$checkout/.gitignore"
touch "$checkout/.env.example" "$checkout/secrets/api.age"
printf 'clean tracked\n' >"$checkout/tracked.txt"
git -C "$checkout" init -q
commit() { git -C "$checkout" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm "$1"; }
git -C "$checkout" add flake.nix .gitignore .env.example secrets/api.age tracked.txt
commit fixture
mkdir -p "$checkout/.worktrees/lane"
truncate -s 8388608 "$checkout/.worktrees/lane/untracked-sentinel"
git_ref="git+file://$tmp/git%20checkout"
[[ "$(one_ref "$checkout")" == "$git_ref" ]] || fail 'Git checkout did not use git+file'
clean_source="$(DOTFILES_TEST_REF="$git_ref" nix --extra-experimental-features 'nix-command flakes' eval --offline --impure --raw --expr '(builtins.getFlake (builtins.getEnv "DOTFILES_TEST_REF")).outPath')" ||
  fail 'cannot resolve clean Git checkout source'
[[ ! -e "$clean_source/.worktrees" ]] || fail 'clean Git snapshot admitted the workspace pool'
grep -Fxq 'clean tracked' "$clean_source/tracked.txt" || fail 'clean Git snapshot lost tracked bytes'
printf 'dirty tracked\n' >"$checkout/tracked.txt"
git_source="$(DOTFILES_TEST_REF="$git_ref" nix --extra-experimental-features 'nix-command flakes' eval --offline --impure --raw --expr '(builtins.getFlake (builtins.getEnv "DOTFILES_TEST_REF")).outPath')" ||
  fail 'cannot resolve Git checkout source'
[[ ! -e "$git_source/.worktrees" ]] || fail 'Git snapshot admitted the workspace pool'
grep -Fxq 'dirty tracked' "$git_source/tracked.txt" || fail 'Git snapshot lost tracked dirty bytes'
# A tracked hidden path requires the filtered route even for clean Git.
mkdir -p "$checkout/.factory" "$checkout/nested/.claude" "$checkout/.nix"
touch "$checkout/.factory/state" "$checkout/nested/.claude/state" "$checkout/.opaque" "$checkout/.envrc" "$checkout/.nix/direnv.sh" "$checkout/.nix/scratch"
git -C "$checkout" add .factory nested .opaque .envrc .nix
projected="$(one_ref "$checkout")"
[[ "$projected" == path:/nix/store/* ]] || fail 'tracked hidden inputs bypassed projection'
projected="${projected#path:}"
[[ ! -e "$projected/.factory" && ! -e "$projected/nested/.claude" && ! -e "$projected/.opaque" && ! -e "$projected/.nix/scratch" ]] || fail 'hidden inputs copied'
[[ -f "$projected/.envrc" && -f "$projected/.nix/direnv.sh" ]] || fail 'declared hidden inputs missing'
git -C "$checkout" reset -q -- .factory nested .opaque .envrc .nix
# A force-staged lane entry is refused before git+file can copy it.
printf 'staged lane data\n' >"$checkout/.worktrees/lane/staged.txt"
git -C "$checkout" add -f .worktrees/lane/staged.txt
refuses .worktrees "$checkout"
git -C "$checkout" rm -q --cached .worktrees/lane/staged.txt
# A new secret staged with git add would be copied by git+file: refuse it.
touch "$checkout/.env"
git -C "$checkout" add .env
refuses .env "$checkout"
git -C "$checkout" rm -q --cached .env
refuses .env "$checkout"
rm -- "$checkout/.env"
[[ "$(one_ref "$checkout")" == "$git_ref" ]] || fail 'Git checkout did not recover'
# A committed secret is admitted only with its committed bytes and mode: an
# unstaged edit, a staged one and a mode change all refuse until the committed
# file is restored. git+file copies the index, so there a staged edit refuses
# even with the working file restored; the filter copies the working tree.
modified_refuses() { # $1 checkout (HEAD holds the committed file), $2 file, $3 route
  printf 'DUMMY=uncommitted\n' >"$1/$2"
  refuses "$2" "$1"
  git -C "$1" add -- "$2"
  refuses "$2" "$1"
  git -C "$1" show "HEAD:$2" >"$1/$2"
  if [[ "${3:-}" == git+file ]]; then refuses "$2" "$1"; fi
  git -C "$1" reset -q -- "$2"
  chmod +x "$1/$2"
  refuses "$2" "$1"
  chmod -x "$1/$2"
}
modified_refuses "$checkout" .env.example git+file
[[ "$(one_ref "$checkout")" == "$git_ref" ]] || fail 'Git checkout did not recover from a modified secret'
# The lists are newline-separated: a name containing a newline must refuse.
nl_name="$checkout/x"$'\n'".env"
touch "$nl_name"
if bash "$helper" "$checkout" >"$tmp/ref" 2>"$tmp/err"; then fail 'newline file name was admitted'; fi
[[ ! -s "$tmp/ref" ]] || fail 'newline refusal printed a reference'
grep -Fq newline "$tmp/err" || fail 'newline refusal did not say why'
rm -- "$nl_name"

# A refusing agent VCS shim (exit 126) first on PATH does not change the
# answer: the helper prefers the profile's git. Named explicitly, it fails loudly.
shim="$tmp/shim"
mkdir -p "$shim" "$tmp/home/.nix-profile/bin"
printf '#!/bin/sh\nexit 126\n' >"$shim/git"
cp -- "$shim/git" "$shim/jj"
chmod +x "$shim/git" "$shim/jj"
ln -s "$(command -v git)" "$tmp/home/.nix-profile/bin/git"
[[ "$(HOME="$tmp/home" PATH="$shim:$PATH" one_ref "$checkout")" == "$git_ref" ]] ||
  fail 'a refusing git shim on PATH changed the reference'
if DOTFILES_SOURCE_GIT="$shim/git" bash "$helper" "$checkout" >"$tmp/ref" 2>"$tmp/err"; then fail 'a refusing git was accepted'; fi
grep -Fq 'refused to run' "$tmp/err" || fail 'git refusal did not say why'

# Both routes refuse a tracked path under an excluded name; on this route a
# staged one counts too, since git+file copies the index.
mkdir -p "$checkout/pkg/node_modules"
touch "$checkout/pkg/node_modules/x"
git -C "$checkout" add pkg/node_modules/x
refuses pkg/node_modules "$checkout"
git -C "$checkout" rm -q --cached pkg/node_modules/x
rm -r -- "$checkout/pkg"

# During a merge "committed" means in every parent (HEAD and MERGE_HEAD): a
# secret committed on one side only refuses until the merge is concluded.
base_branch="$(git -C "$checkout" rev-parse --abbrev-ref HEAD)"
touch "$checkout/both.key"
git -C "$checkout" add both.key
commit both
git -C "$checkout" switch -q -c side
touch "$checkout/side.nix"
git -C "$checkout" add side.nix
commit side
git -C "$checkout" switch -q "$base_branch"
touch "$checkout/ours.key"
git -C "$checkout" add ours.key
commit ours
[[ "$(one_ref "$checkout")" == "$git_ref" ]] || fail 'committed secrets were refused'
git -C "$checkout" -c user.name=fixture -c user.email=fixture@example.invalid merge -q --no-ff --no-commit side
refuses ours.key "$checkout"
git -C "$checkout" merge --abort
[[ "$(one_ref "$checkout")" == "$git_ref" ]] || fail 'Git checkout did not recover after the merge'
# A secret in both parents whose merged content matches one parent only refuses.
git -C "$checkout" switch -q -c side-content
printf 'DUMMY=side\n' >"$checkout/both.key"
git -C "$checkout" add both.key
commit side-content
git -C "$checkout" switch -q "$base_branch"
git -C "$checkout" -c user.name=fixture -c user.email=fixture@example.invalid merge -q --no-ff --no-commit side-content
[[ -s "$checkout/both.key" ]] || fail 'merge fixture did not take the side content'
refuses both.key "$checkout"
git -C "$checkout" merge --abort
[[ "$(one_ref "$checkout")" == "$git_ref" ]] || fail 'Git checkout did not recover after the content merge'

# jj-colocated: the filter.
mkdir "$checkout/.jj"
touch "$checkout/.env.local" "$checkout/age-keys.txt" "$checkout/local.yaml" "$checkout/new.nix"
printf 'clean tracked\n' >"$checkout/tracked.txt"
clean_ref="$(one_ref "$checkout")"
[[ ! -e "${clean_ref#path:}/.worktrees" ]] || fail 'clean jj snapshot admitted the workspace pool'
grep -Fxq 'clean tracked' "${clean_ref#path:}/tracked.txt" || fail 'clean jj snapshot lost tracked bytes'
printf 'dirty tracked\n' >"$checkout/tracked.txt"
ref="$(one_ref "$checkout")"
[[ "$ref" != "$clean_ref" ]] || fail 'jj snapshot did not change after a tracked edit'
out="${ref#path:}"
[[ "$ref" == path:/nix/store/* ]] || fail "colocated jj used its Git index: $ref"
[[ ! -e "$out/.worktrees" ]] || fail 'jj snapshot admitted the workspace pool'
grep -Fxq 'dirty tracked' "$out/tracked.txt" || fail 'jj snapshot lost tracked dirty bytes'
[[ -f "$out/.env.example" && -f "$out/secrets/api.age" && -f "$out/new.nix" ]] || fail 'committed or new source lost'
[[ ! -e "$out/.env.local" && ! -e "$out/age-keys.txt" && ! -e "$out/.jj" ]] || fail 'ignored secret or .jj entered the store'
[[ ! -e "$out/local.yaml" ]] || fail 'ignored file matching no secret pattern entered the store'
[[ ! -s "$out/.env.example" ]] || fail 'committed secret entered the store with other content'
# The filter copies the working tree: uncommitted secret content refuses too.
modified_refuses "$checkout" .env.example
# jj writes intent-to-add entries for new files; that is not a commit.
touch "$checkout/.env"
git -C "$checkout" add -N .env
refuses .env "$checkout"
git -C "$checkout" rm -q --cached .env
rm -- "$checkout/.env"
# Secret names match case-insensitively.
for name in secrets/id_rsa secrets/ID_ECDSA_SK x.PEM Kubeconfig prod.kubeconfig; do
  touch "$checkout/$name"
  refuses "$name" "$checkout"
  rm -- "$checkout/$name"
done
# A committed directory with an excluded name must be a listed exception.
mkdir -p "$checkout/pkg/deps"
touch "$checkout/pkg/deps/lock"
git -C "$checkout" add pkg/deps/lock
commit deps
refuses pkg/deps "$checkout"
# The git+file route refuses it as well, instead of copying it.
rm -r -- "$checkout/.jj"
refuses pkg/deps "$checkout"

# A real colocated jj checkout whose working copy is a merge: only files in
# both parents count as committed.
if command -v jj >/dev/null; then
  jr="$tmp/jj repo"
  jjc() { jj -R "$jr" --config user.name=fixture --config user.email=fixture@example.invalid "$@" >/dev/null 2>&1; }
  jj_id() { jj -R "$jr" --ignore-working-copy log --no-graph -r @- -T change_id; }
  jj git init --colocate "$jr" >/dev/null 2>&1 || fail 'cannot create the jj fixture'
  printf '{ outputs = _: {}; }\n' >"$jr/flake.nix"
  touch "$jr/both.key"
  jjc commit -m base
  jj_base="$(jj_id)"
  touch "$jr/a.key"
  jjc commit -m a
  jj_a="$(jj_id)"
  jjc new "$jj_base"
  touch "$jr/b.nix"
  jjc commit -m b
  jj_b="$(jj_id)"
  jjc new "$jj_a" "$jj_b"
  refuses a.key "$jr"
  jjc new "$jj_a"
  ref="$(one_ref "$jr")"
  [[ "$ref" == path:/nix/store/* && -f "${ref#path:}/a.key" && -f "${ref#path:}/both.key" ]] ||
    fail 'jj single-parent checkout lost committed secrets'
  # Not snapshotted (the helper never snapshots), so the edit is uncommitted.
  modified_refuses "$jr" a.key
  [[ "$(one_ref "$jr")" == path:/nix/store/* ]] || fail 'jj checkout did not recover from a modified secret'
  # A merge whose working copy matches one parent only refuses.
  jjc new "$jj_base"
  printf 'DUMMY=c\n' >"$jr/both.key"
  jjc commit -m c
  jj_c="$(jj_id)"
  jjc new "$jj_b" "$jj_c"
  refuses both.key "$jr"
  # jj without Git colocation verifies through its Git store.
  jo="$tmp/jj only"
  jj git init --no-colocate "$jo" >/dev/null 2>&1 || fail 'cannot create the jj-only fixture'
  printf '{ outputs = _: {}; }\n' >"$jo/flake.nix"
  touch "$jo/c.key"
  jj -R "$jo" --config user.name=fixture --config user.email=fixture@example.invalid commit -m base >/dev/null 2>&1
  [[ ! -e "$jo/.git" ]] || fail 'jj-only fixture is colocated'
  ref="$(one_ref "$jo")"
  [[ "$ref" == path:/nix/store/* && -f "${ref#path:}/c.key" ]] || fail 'jj-only checkout lost a committed secret'
  printf 'DUMMY=uncommitted\n' >"$jo/c.key"
  refuses c.key "$jo"
fi
if bash "$helper" "$tmp/missing" >"$tmp/ref" 2>/dev/null || [[ -s "$tmp/ref" ]]; then fail 'invalid root was admitted'; fi
printf 'flake-source contract: ok\n'
