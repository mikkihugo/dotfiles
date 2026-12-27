#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export HOME="$root/home"
roles=$HOME/.codex/agents
src=$root/source
mkdir -p "$roles" "$src"
activate() { "$BASH" home/modules/install-codex-roles.sh "$src"; }
echo first >"$src/a.toml"
echo second >"$src/b.toml"
echo unrelated >"$roles/user.toml"
echo edited >"$roles/b.toml"
ln -s "/nix/store/old-codex-role" "$roles/a.toml"
activate
for f in a.toml b.toml; do
	test ! -L "$roles/$f"
	test "$(stat -c %a "$roles/$f")" = 600
	cmp "$roles/$f" "$src/$f"
done
grep -qx edited "$roles"/b.toml.pre-dotfiles-*
inode=$(stat -c %i "$roles/a.toml")
activate
test "$inode" = "$(stat -c %i "$roles/a.toml")"
echo update >"$src/a.toml"
manifest=$roles/.dotfiles-roles.sha256
cp "$manifest" "$root/valid"
echo "bad invalid/path" >>"$manifest"
if activate; then exit 1; fi
grep -qx first "$roles/a.toml"
mv "$root/valid" "$manifest"
ln -s "$roles/user.toml" "$roles/c.toml"
echo third >"$src/c.toml"
if activate; then exit 1; fi
grep -qx first "$roles/a.toml"
grep -qx unrelated "$roles/user.toml"
rm "$roles/c.toml" "$src/b.toml"
activate
test ! -e "$roles/b.toml"
grep -qx update "$roles/a.toml"
echo local >"$roles/c.toml"
rm "$src/c.toml"
activate
grep -qx local "$roles/c.toml"
grep -qx unrelated "$roles/user.toml"
mv "$roles" "$root/outside"
ln -s "$root/outside" "$roles"
if activate; then exit 1; fi
echo 'Codex role migration passed'
