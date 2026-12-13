#!/usr/bin/env bash
# Weekly unpushed-work report for a workstation.
#
# Why: Forgejo is the only source of truth and workstations are disposable.
# Anything that exists only in a local checkout (unpushed commits, stashes,
# old uncommitted work, repos with no remote or only a GitHub remote) is lost
# when the machine is rebuilt. This lists exactly that, and nothing else.
#
# Cheap by design: no fetch, no network. "Pushed" means reachable from an
# existing remote-tracking ref of a non-GitHub remote, so the report is only as
# fresh as the last fetch. Read-only (status runs with --no-optional-locks).
#
# Output: TSV at $REPO_READBACK_OUT (default ~/.local/state/repo-readback/latest.tsv),
# one row per flagged checkout, plus a one-line summary on stdout (the journal).
#
# Env: REPO_READBACK_ROOT (default ~/code), REPO_READBACK_DEPTH (3),
#      REPO_READBACK_DIRTY_HOURS (24), REPO_READBACK_OUT.
set -uo pipefail

ROOT=${REPO_READBACK_ROOT:-$HOME/code}
DEPTH=${REPO_READBACK_DEPTH:-3}
DIRTY_HOURS=${REPO_READBACK_DIRTY_HOURS:-24}
OUT=${REPO_READBACK_OUT:-${XDG_STATE_HOME:-$HOME/.local/state}/repo-readback/latest.tsv}
GIT_TIMEOUT=${REPO_READBACK_GIT_TIMEOUT:-120}
BUDGET=${REPO_READBACK_BUDGET_S:-2400}

export GIT_TERMINAL_PROMPT=0 GIT_OPTIONAL_LOCKS=0
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

git_() { timeout "$GIT_TIMEOUT" git "$@"; }
tsv() { printf '%s' "$1" | tr '\t\r\n' '   '; }

work=$(mktemp -d "${TMPDIR:-/tmp}/repo-readback.XXXXXX") || exit 1
trap 'rm -rf "$work"' EXIT
now=$(date +%s)

# Discover checkouts: every .git (dir or file) within DEPTH levels of ROOT,
# plus ~/.dotfiles. Linked worktrees are then enumerated from their repo, so a
# repo and all of its worktrees are examined once per repo, wherever they live.
{
	[ -e "$HOME/.dotfiles/.git" ] && printf '%s\n' "$HOME/.dotfiles"
	if [ -d "$ROOT" ]; then
		find -H "$ROOT" -maxdepth "$DEPTH" \
			\( -name node_modules -o -name target -o -name .direnv -o -name .cache \) -prune -o \
			-name .git -prune -print 2>/dev/null | sed 's#/\.git$##'
	fi
} | sort -u >"$work/candidates"

declare -A seen=()
partial=0
trap 'partial=1' TERM INT
scanned=0 flagged=0
n_unpushed=0 n_stash=0 n_dirty=0 n_noremote=0 n_github=0
rows="$work/rows"
: >"$rows"

while IFS= read -r d; do
	[ -d "$d" ] || continue
	# Submodules are owned by their superproject.
	[ -z "$(git_ -C "$d" rev-parse --show-superproject-working-tree 2>/dev/null)" ] || continue
	common=$(git_ -C "$d" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || continue
	[ -n "$common" ] || continue
	common=$(realpath -e -- "$common" 2>/dev/null) || continue
	[ -z "${seen[$common]:-}" ] || continue
	seen[$common]=1
	scanned=$((scanned + 1))

	# Worktree list: first entry is the main checkout (or the bare repo).
	mapfile -t wts < <(git_ -C "$d" worktree list --porcelain 2>/dev/null |
		awk '/^worktree /{p=substr($0,10)} /^bare$/{p=""} /^prunable/{p=""} /^$/{if(p!=""){print p;p=""}} END{if(p!="")print p}')
	[ "${#wts[@]}" -gt 0 ] || wts=("$d")
	primary=${wts[0]}
	[ -d "$primary" ] || primary=$d

	# --- repo-level facts (shared by all worktrees) ---
	declare -a keep_remotes=()
	has_github=0 first_url="" origin_url="" nremotes=0
	while read -r key url; do
		name=${key#remote.}
		name=${name%.url}
		nremotes=$((nremotes + 1))
		clean=$(printf '%s' "$url" | sed -E 's#(https?://)[^/]*@#\1#')
		[ -n "$first_url" ] || first_url=$clean
		[ "$name" != origin ] || origin_url=$clean
		if printf '%s' "$url" | grep -Eqi 'github\.com[:/]'; then
			has_github=1
		else
			keep_remotes+=("--remotes=$name")
		fi
	done < <(git_ -C "$primary" config --get-regexp '^remote\..*\.url$' 2>/dev/null)
	[ -n "$origin_url" ] || origin_url=${first_url:-NONE}

	if [ "${#keep_remotes[@]}" -gt 0 ]; then
		unpushed=$(git_ -C "$primary" rev-list --count --branches --not "${keep_remotes[@]}" 2>/dev/null || echo 0)
	else
		unpushed=$(git_ -C "$primary" rev-list --count --branches 2>/dev/null || echo 0)
	fi
	stashes=$(git_ -C "$primary" stash list 2>/dev/null | grep -c . || true)

	repo_reasons=()
	[ "$nremotes" -gt 0 ] || {
		repo_reasons+=(no-remote)
		n_noremote=$((n_noremote + 1))
	}
	if [ "$has_github" -eq 1 ]; then
		repo_reasons+=(github-remote)
		n_github=$((n_github + 1))
	fi
	if [ "${unpushed:-0}" -gt 0 ]; then
		repo_reasons+=(unpushed)
		n_unpushed=$((n_unpushed + 1))
	fi
	if [ "${stashes:-0}" -gt 0 ]; then
		repo_reasons+=(stash)
		n_stash=$((n_stash + 1))
	fi

	# --- per-worktree facts ---
	first=1
	for wt in "${wts[@]}"; do
		[ -d "$wt" ] || continue
		# Budget or SIGTERM: stop and report what was gathered.
		if [ "$partial" -eq 1 ] || [ "$SECONDS" -ge "$BUDGET" ]; then
			partial=1
			break
		fi
		[ "$(git_ -C "$wt" rev-parse --is-bare-repository 2>/dev/null)" != true ] || continue
		reasons=()
		if [ "$first" -eq 1 ]; then
			reasons=("${repo_reasons[@]}")
		fi
		kind=repo
		[ "$first" -eq 1 ] || kind=worktree
		first=0

		branch=$(git_ -C "$wt" symbolic-ref --short -q HEAD 2>/dev/null) || branch=DETACHED
		if [ "$branch" = DETACHED ]; then
			if [ "${#keep_remotes[@]}" -gt 0 ]; then
				det=$(git_ -C "$wt" rev-list --count HEAD --not "${keep_remotes[@]}" 2>/dev/null || echo 0)
			else
				det=$(git_ -C "$wt" rev-list --count HEAD 2>/dev/null || echo 0)
			fi
			# Commits only a detached HEAD points at are invisible to --branches.
			if [ "${det:-0}" -gt 0 ] && [ -z "$(git_ -C "$wt" for-each-ref --contains HEAD --count=1 --format=x refs/heads 2>/dev/null)" ]; then
				reasons+=(detached-unpushed)
			fi
		fi

		dirty=0 untracked=0 age_h=0
		git_ -C "$wt" status --porcelain=v1 -z --untracked-files=normal >"$work/status" 2>/dev/null
		src=$?
		# A timeout or failure must not read as "clean".
		[ "$src" -eq 0 ] || reasons+=(status-failed)
		if [ -s "$work/status" ]; then
			# NUL records; a rename/copy is followed by an extra record (old path) to skip.
			awk -v RS='\0' 'skip{skip=0;next} {print; if (substr($0,1,1) ~ /[RC]/) skip=1}' <"$work/status" | grep -E '^.. ' >"$work/lines" || true
			untracked=$(grep -c '^??' "$work/lines" || true)
			dirty=$(($(grep -c . "$work/lines" || true) - untracked))
			oldest=$(cut -c4- "$work/lines" | head -n 200 | tr '\n' '\0' |
				(cd "$wt" && xargs -0 -r stat -c %Y -- 2>/dev/null) | sort -n | head -n 1)
			if [ -z "$oldest" ]; then
				# Only deletions: use the index as the best available timestamp.
				oldest=$(stat -c %Y -- "$(git_ -C "$wt" rev-parse --path-format=absolute --git-path index 2>/dev/null)" 2>/dev/null || echo "$now")
			fi
			age_h=$(((now - oldest) / 3600))
			if [ "$age_h" -ge "$DIRTY_HOURS" ]; then
				reasons+=(dirty-old)
				n_dirty=$((n_dirty + 1))
			fi
		fi

		[ "${#reasons[@]}" -gt 0 ] || continue
		flagged=$((flagged + 1))
		rs=$(
			IFS=,
			printf '%s' "${reasons[*]}"
		)
		printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
			"$(tsv "$wt")" "$kind" "$rs" "$(tsv "$branch")" \
			"${unpushed:-0}" "${stashes:-0}" "$dirty" "$untracked" "$age_h" "$(tsv "$origin_url")" >>"$rows"
	done
	unset keep_remotes
	[ "$partial" -eq 0 ] || break
done <"$work/candidates"

mkdir -p "$(dirname "$OUT")" || exit 1
{
	printf 'path\tkind\treasons\tbranch\tunpushed\tstashes\tdirty\tuntracked\toldest_change_age_h\torigin\n'
	sort -t "$(printf '\t')" -k1,1 "$rows"
} >"$OUT.tmp.$$" && mv -f -- "$OUT.tmp.$$" "$OUT" || exit 1

printf 'repo-readback: partial=%s repos=%s flagged=%s repos_with(unpushed=%s stash=%s no-remote=%s github=%s) checkouts_dirty_old=%s report=%s\n' \
	"$partial" "$scanned" "$flagged" "$n_unpushed" "$n_stash" "$n_noremote" "$n_github" "$n_dirty" "$OUT"
