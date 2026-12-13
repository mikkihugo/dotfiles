#!/usr/bin/env bash
# Fail on the retired singularity-engine abbreviation (the two-letter prefix
# followed by _ or -, lower or upper case). Use engine_/engine-/ENGINE_ instead.
# Allowed: cc-se-sto-* (Stockholm site code) and the digest-bound historical
# evidence under docs/work/.
set -euo pipefail
root=${1:-.}
cd "$root"
# Bracket tricks keep this file from matching its own pattern.
pattern='(^|[^A-Za-z0-9])([s][e]|[S][E])[_-]'
status=0
while IFS= read -r -d "" f; do
	case "$f" in
	./docs/work/* | ./.git/* | ./flake.lock) continue ;;
	esac
	if hits=$(sed "s/cc-se-sto//g" "$f" | grep -nE "$pattern"); then
		printf "%s:\n%s\n" "$f" "$hits" >&2
		status=1
	fi
	case "$(basename "$f")" in
	[s][e][_-]* | [S][E][_-]*)
		printf "%s: file name uses the retired prefix\n" "$f" >&2
		status=1
		;;
	esac
done < <(find . -path ./.git -prune -o -type f -print0)
exit "$status"
