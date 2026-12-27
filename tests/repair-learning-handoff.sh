#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
export HOME
HOME=$(mktemp -d)
trap 'rm -rf -- "$HOME"' EXIT
pkg=$repo/config/agents/skills/repair-learning
dest=$HOME/.agents/skills/repair-learning
seed() {
	bash "$repo/home/modules/seed-repair-learning.sh" "$pkg"
}
# After the old generation removes its link, a legacy host needs a real copy.
seed
test ! -L "$dest"
diff -r "$pkg" "$dest"
# A sync-first package, including local edits, must remain untouched.
printf '%s\n' 'synced version' >"$dest/SKILL.md"
seed
grep -qx 'synced version' "$dest/SKILL.md"
# A concurrent publisher can replace the seed as a single directory.
cp -R "$pkg" "$HOME/bundle"
mv --exchange -T "$HOME/bundle" "$dest"
diff -r "$pkg" "$dest"
mv "$dest" "$HOME/previous"
ln -s "$HOME/missing" "$dest"
seed
test -L "$dest"
