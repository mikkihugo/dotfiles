#!/usr/bin/env bash
# Codex opens role files with O_NOFOLLOW. Home Manager owns the source
# directory and invokes this after removing the previous generation's links.
set -euo pipefail
umask 077
src=${1:?missing role source directory}
dest=$HOME/.codex/agents
manifest=$dest/.dotfiles-roles.sha256
die() {
	echo "Codex roles: $*" >&2
	exit 1
}
[[ -d $src && ! -L $HOME/.codex && ! -L $dest ]] || die "unsafe source or destination"
[[ ! -L $manifest && (! -e $manifest || -f $manifest) ]] || die "unsafe manifest"
shopt -s nullglob
sources=("$src"/*.toml)
((${#sources[@]})) || die "empty role directory"
for file in "${sources[@]}"; do
	name=${file##*/}
	[[ $name =~ ^[a-zA-Z0-9_-]+\.toml$ && -f $file && ! -L $file ]] || die "invalid role $name"
	target=$dest/$name
	if [[ -L $target ]]; then
		[[ $(readlink -f -- "$target") == /nix/store/* ]] || die "unsafe link $target"
	elif [[ -e $target && ! -f $target ]]; then
		die "unsafe destination $target"
	fi
done

previous=()
if [[ -f $manifest ]]; then
	mapfile -t previous <"$manifest"
	for entry in "${previous[@]}"; do
		[[ $entry =~ ^[0-9a-f]{64}[[:space:]]{2}\./[a-zA-Z0-9_-]+\.toml$ ]] || die "invalid manifest entry"
	done
fi
if [[ ${2:-} == --check ]]; then exit 0; fi

mkdir -p "$dest"
stage=$(mktemp -d "$dest/.install.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
(cd "$src" && sha256sum -- ./*.toml) >"$stage/manifest"
for file in "${sources[@]}"; do
	name=${file##*/}
	target=$dest/$name
	if [[ -f $target && ! -L $target ]]; then
		if ! cmp -s "$file" "$target"; then
			backup=$(mktemp "$target.pre-dotfiles-XXXXXXXX")
			cp -- "$target" "$backup"
		elif [[ $(stat -c %a "$target") == 600 ]]; then
			continue
		fi
	fi
	cat -- "$file" >"$stage/$name"
	mv -Tf -- "$stage/$name" "$target"
done

# Retire only unchanged files from our last successful installation.
for entry in "${previous[@]}"; do
	hash=${entry:0:64}
	path=${entry##*/}
	target=$dest/$path
	if [[ ! -e $src/$path && -f $target && ! -L $target ]]; then
		if [[ $(sha256sum -- "$target" | cut -d' ' -f1) == "$hash" ]]; then
			rm -- "$target"
		else
			echo "Preserving edited retired role $target" >&2
		fi
	fi
done
mv -Tf -- "$stage/manifest" "$manifest"
