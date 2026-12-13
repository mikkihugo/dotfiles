#!/usr/bin/env bash
# Fixture test for scripts/repo-readback.sh. No network, a few seconds.
# shellcheck disable=SC2329 # has/lacks are invoked through chk
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
script="$here/../scripts/repo-readback.sh"
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
export HOME="$t/home" GIT_CONFIG_GLOBAL="$t/gitconfig" GIT_CONFIG_SYSTEM=/dev/null
git config --global user.email t@example.invalid
git config --global user.name t
git config --global init.defaultBranch main
mkdir -p "$HOME/code"
cd "$HOME/code"

mk() { # mk <name> : repo with one commit pushed to a local "forgejo" bare remote
	git init -q "$1" && git -C "$1" commit -q --allow-empty -m init
	git init -q --bare "$t/remotes/$1.git" 2>/dev/null || { mkdir -p "$t/remotes" && git init -q --bare "$t/remotes/$1.git"; }
	git -C "$1" remote add origin "$t/remotes/$1.git"
	git -C "$1" push -q origin main
	git -C "$1" fetch -q origin
	git -C "$1" branch -q -u origin/main main
}

mk clean
mk ahead && git -C ahead commit -q --allow-empty -m local
mk stashy && echo x >stashy/f && git -C stashy add f && git -C stashy stash -q
mk dirtyold && echo x >dirtyold/f && touch -d '3 days ago' dirtyold/f
mk stagedold && echo x >stagedold/f && git -C stagedold add f && touch -d "3 days ago" stagedold/f
mk dirtynew && echo x >dirtynew/f
mk wtrepo && git -C wtrepo worktree add -q "$HOME/code/wtrepo-lane" -b lane && touch -d '3 days ago' "$HOME/code/wtrepo-lane/.git" && echo y >"$HOME/code/wtrepo-lane/g" && touch -d '3 days ago' "$HOME/code/wtrepo-lane/g"
git init -q noremote && git -C noremote commit -q --allow-empty -m c
mk gh && git -C gh remote set-url origin https://github.com/example/gh.git
mk det && git -C det checkout -q --detach && git -C det commit -q --allow-empty -m detached
mk ren && echo a >ren/"my file" && git -C ren add . && git -C ren commit -q -m f && git -C ren push -q origin main && git -C ren mv "my file" "b b" && touch -d "3 days ago" "ren/b b"
git init -q aaa-bad && echo garbage >aaa-bad/.git/HEAD                # unreadable repo sorted first must not stop the scan
mkdir -p clean/node_modules/pkg && git init -q clean/node_modules/pkg # must be pruned

out="$t/out.tsv"
line=$(REPO_READBACK_OUT="$out" bash "$script")
echo "$line"

has() { # has <dir> <reason>
	awk -F'\t' -v p="$HOME/code/$1" -v r="$2" '$1==p && index(","$3",", ","r",")' "$out" | grep -q .
}
lacks() { ! awk -F'\t' -v p="$HOME/code/$1" '$1==p' "$out" | grep -q .; }
fail=0
chk() { if ! "$@"; then
	echo "FAIL: $*"
	fail=1
fi; }
chk has ahead unpushed
chk has stashy stash
chk has dirtyold dirty-old
chk has wtrepo-lane dirty-old
chk has noremote no-remote
chk has noremote unpushed
chk has gh github-remote
chk lacks clean
chk has aaa-bad repo-unreadable
chk lacks dirtynew
chk has det detached-unpushed
chk has ren dirty-old
chk has stagedold dirty-old
chk lacks clean/node_modules/pkg
case "$line" in "repo-readback: partial=1 repos=11 "*) ;; *)
	echo "FAIL: summary $line"
	fail=1
	;;
esac
[ "$(head -n1 "$out" | tr '\t' ' ' | wc -w)" -eq 10 ] || {
	echo "FAIL: header"
	fail=1
}
[ "$fail" -eq 0 ] && echo "repo-readback test: ok"
exit "$fail"
