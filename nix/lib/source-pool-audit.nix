{pkgs}:
pkgs.runCommand "dotfiles-direnv-source-pool" {
  nativeBuildInputs = [pkgs.git pkgs.jujutsu pkgs.nix pkgs.jq];
} ''
  set -euo pipefail
  export HOME="$TMPDIR/home" NIX_REMOTE="local?root=$TMPDIR/store"
  mkdir -p "$HOME" "$TMPDIR/helper/scripts/lib" "$TMPDIR/helper/nix/lib" "$TMPDIR/git checkout/.worktrees/lane"
  cp ${../../scripts/lib/flake-source.sh} "$TMPDIR/helper/scripts/lib/flake-source.sh"
  cp ${./filtered-source.nix} "$TMPDIR/helper/nix/lib/filtered-source.nix"
  cp ${./source-policy.nix} "$TMPDIR/helper/nix/lib/source-policy.nix"
  helper="$TMPDIR/helper/scripts/lib/flake-source.sh"
  checkout="$TMPDIR/git checkout"
  printf '{ outputs = _: {}; }\n' > "$checkout/flake.nix"
  printf 'clean\n' > "$checkout/tracked.txt"
  truncate -s 8388608 "$checkout/.worktrees/lane/untracked"
  git -C "$checkout" init -q
  git -C "$checkout" add flake.nix tracked.txt
  git -C "$checkout" -c user.email=fixture@example.invalid -c user.name=fixture commit -qm fixture
  project_git() {
    ref=$(bash "$helper" "$checkout") || return 1
    DOTFILES_TEST_REF="$ref" nix --extra-experimental-features 'nix-command flakes' eval --offline --impure --raw \
      --expr '(builtins.getFlake (builtins.getEnv "DOTFILES_TEST_REF")).outPath'
  }
  clean=$(project_git)
  test ! -e "$TMPDIR/store$clean/.worktrees"
  grep -Fxq clean "$TMPDIR/store$clean/tracked.txt"
  printf 'dirty\n' > "$checkout/tracked.txt"
  dirty=$(project_git)
  test "$clean" != "$dirty"
  test ! -e "$TMPDIR/store$dirty/.worktrees"
  grep -Fxq dirty "$TMPDIR/store$dirty/tracked.txt"
  printf 'staged lane\n' > "$checkout/.worktrees/lane/staged"
  git -C "$checkout" add -f .worktrees/lane/staged
  if bash "$helper" "$checkout" > "$TMPDIR/ref" 2> "$TMPDIR/error"; then
    echo 'staged workspace was admitted' >&2; exit 1
  fi
  grep -Fq .worktrees "$TMPDIR/error"
  git -C "$checkout" rm -q --cached .worktrees/lane/staged
  jj_checkout="$TMPDIR/jj checkout"
  jj --config user.name=fixture --config user.email=fixture@example.invalid git init --colocate "$jj_checkout" >/dev/null
  printf '{ outputs = _: {}; }\n' > "$jj_checkout/flake.nix"
  printf 'clean\n' > "$jj_checkout/tracked.txt"
  jj -R "$jj_checkout" --config user.name=fixture --config user.email=fixture@example.invalid commit -m fixture >/dev/null
  jj -R "$jj_checkout" --ignore-working-copy log --no-graph -r 'parents(@)' -T commit_id >/dev/null
  mkdir -p "$jj_checkout/.worktrees/lane"
  truncate -s 8388608 "$jj_checkout/.worktrees/lane/untracked"
  clean_ref=$(bash "$helper" "$jj_checkout")
  case "$clean_ref" in path:/nix/store/*) ;; *) exit 1 ;; esac
  grep -Fxq clean "$TMPDIR/store''${clean_ref#path:}/tracked.txt"
  printf 'dirty\n' > "$jj_checkout/tracked.txt"
  ref=$(bash "$helper" "$jj_checkout")
  case "$ref" in path:/nix/store/*) ;; *) exit 1 ;; esac
  test "$ref" != "$clean_ref"
  snapshot="$TMPDIR/store''${ref#path:}"
  test ! -e "$snapshot/.worktrees"
  grep -Fxq dirty "$snapshot/tracked.txt"
  grep -Fq 'scripts/lib/flake-source.sh' ${../../.envrc}
  ! grep -Eq '^use flake path:[.]' ${../../.envrc}
  bash ${../../scripts/test-direnv-source-caller.sh} ${../../.envrc}
  touch "$out"
''
