#!/usr/bin/env bash
# Offline contract for scripts/lib/flake-source.sh and nix/lib: one reference
# on stdout, git+file for a plain Git checkout, the pre-copy filter for jj and
# exports, every excluded name dropped at any depth, an explicit exception
# kept, and the secret rule (tracked kept, ignored excluded, untracked refused).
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
git -C "$checkout" init -q
commit() { git -C "$checkout" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm "$1"; }
git -C "$checkout" add flake.nix .gitignore .env.example secrets/api.age
commit fixture
git_ref="git+file://$tmp/git%20checkout"
[[ "$(one_ref "$checkout")" == "$git_ref" ]] || fail 'Git checkout did not use git+file'
# A new secret staged with git add would be copied by git+file: refuse it.
touch "$checkout/.env"
git -C "$checkout" add .env
refuses .env "$checkout"
git -C "$checkout" rm -q --cached .env
refuses .env "$checkout"
rm -- "$checkout/.env"
[[ "$(one_ref "$checkout")" == "$git_ref" ]] || fail 'Git checkout did not recover'
# The lists are newline-separated: a name containing a newline must refuse.
nl_name="$checkout/x"$'\n'".env"
touch "$nl_name"
if bash "$helper" "$checkout" >"$tmp/ref" 2>"$tmp/err"; then fail 'newline file name was admitted'; fi
[[ ! -s "$tmp/ref" ]] || fail 'newline refusal printed a reference'
grep -Fq newline "$tmp/err" || fail 'newline refusal did not say why'
rm -- "$nl_name"

# jj-colocated: the filter.
mkdir "$checkout/.jj"
touch "$checkout/.env.local" "$checkout/age-keys.txt" "$checkout/local.yaml" "$checkout/new.nix"
ref="$(one_ref "$checkout")"
out="${ref#path:}"
[[ "$ref" == path:/nix/store/* ]] || fail "colocated jj used its Git index: $ref"
[[ -f "$out/.env.example" && -f "$out/secrets/api.age" && -f "$out/new.nix" ]] || fail 'committed or new source lost'
[[ ! -e "$out/.env.local" && ! -e "$out/age-keys.txt" && ! -e "$out/.jj" ]] || fail 'ignored secret or .jj entered the store'
[[ ! -e "$out/local.yaml" ]] || fail 'ignored file matching no secret pattern entered the store'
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
if bash "$helper" "$tmp/missing" >"$tmp/ref" 2>/dev/null || [[ -s "$tmp/ref" ]]; then fail 'invalid root was admitted'; fi
printf 'flake-source contract: ok\n'
