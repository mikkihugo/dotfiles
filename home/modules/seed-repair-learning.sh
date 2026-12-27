#!/usr/bin/env bash
# Seed only a missing package after Home Manager releases its previous link.
# Purpose sync can atomically exchange this real directory on the next refresh.
set -euo pipefail
source_dir=${1:?expected a repair-learning package}
root=$HOME/.agents/skills
dest=$root/repair-learning
[[ ! -L $HOME/.agents && ! -L $root ]] || exit 1
[[ ! -e $dest && ! -L $dest ]] || exit 0
[[ -f $source_dir/SKILL.md && -f $source_dir/references/persona-prompts.md ]]
mkdir -p -- "$root"
stage=$(mktemp -d "$root/.repair-learning.seed.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
cp -R -- "$source_dir/." "$stage/"
chmod -R u+rwX "$stage"
mv -Tn -- "$stage" "$dest"
