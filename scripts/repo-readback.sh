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
# fresh as the last fetch. Read-only: status runs with GIT_OPTIONAL_LOCKS=0, so no
# index.lock is taken in worktrees agents are committing in. Opt in with
# REPO_READBACK_WRITE_INDEX=1 to let status write back its refreshed index (stops
# stale-index worktrees re-hashing every run).
#
# Cost model: ref checks are once per repo (sequential, milliseconds). The
# expensive part is `git status` per linked worktree (index refresh plus an
# untracked walk over a cold filesystem), so worktrees are fanned out over a
# small bounded pool (REPO_READBACK_JOBS). Status is never skipped or cached
# on mtimes: editing a tracked file or adding an untracked file changes neither
# HEAD nor the index mtime, so a skip would report dirty work as clean.
#
# Output: TSV at $REPO_READBACK_OUT (default ~/.local/state/repo-readback/latest.tsv),
# one row per flagged checkout, plus a one-line summary on stdout (the journal).
#
# Env: REPO_READBACK_ROOT (default ~/code), REPO_READBACK_DEPTH (3),
#      REPO_READBACK_DIRTY_HOURS (24), REPO_READBACK_OUT,
#      REPO_READBACK_JOBS (8), REPO_READBACK_GIT_TIMEOUT (120),
#      REPO_READBACK_BUDGET_S (2400; a safety net, not the expected runtime).
set -uo pipefail

ROOT=${REPO_READBACK_ROOT:-$HOME/code}
DEPTH=${REPO_READBACK_DEPTH:-3}
DIRTY_HOURS=${REPO_READBACK_DIRTY_HOURS:-24}
OUT=${REPO_READBACK_OUT:-${XDG_STATE_HOME:-$HOME/.local/state}/repo-readback/latest.tsv}
GIT_TIMEOUT=${REPO_READBACK_GIT_TIMEOUT:-120}
BUDGET=${REPO_READBACK_BUDGET_S:-2400}
JOBS=${REPO_READBACK_JOBS:-8}
[ "$JOBS" -ge 1 ] 2>/dev/null || JOBS=1

export GIT_TERMINAL_PROMPT=0
# Read-only by default: status must not take index.lock in worktrees where agents
# are committing. REPO_READBACK_WRITE_INDEX=1 lets status write back its refreshed
# index (git skips it if locked), so a stale index (e.g. jj-managed worktrees) is
# not re-hashed on every run.
[ "${REPO_READBACK_WRITE_INDEX:-0}" = 1 ] || export GIT_OPTIONAL_LOCKS=0
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

git_() { timeout "$GIT_TIMEOUT" git "$@"; }
tsv() { printf '%s' "$1" | tr '\t\r\n' '   '; }

# --- per-worktree worker -----------------------------------------------------
# Invoked as `repo-readback --worktree <job-line>` by the pool below. A job line
# is US (0x1f) separated: path kind repo_reasons unpushed stashes origin keep_remotes.
# Appends at most one row file under $RRB_WORK/out. Needs RRB_WORK, RRB_NOW,
# RRB_DEADLINE (epoch seconds) from the parent.
worktree_job() {
	local wt kind repo_reasons unpushed stashes origin keep
	IFS=$'\037' read -r wt kind repo_reasons unpushed stashes origin keep <<<"$1"
	local reasons=() branch det dirty=0 untracked=0 age_h=0 oldest src rs staged_done=0
	local tmp marker row
	tmp=$(mktemp -d "$RRB_WORK/job.XXXXXX") || return 0
	marker=$(mktemp "$RRB_WORK/run/job.XXXXXX") || {
		: >"$RRB_WORK/partial"
		return 0
	}
	# shellcheck disable=SC2064
	trap "rm -rf '$tmp' '$marker'" RETURN
	[ -z "$repo_reasons" ] || IFS=, read -r -a reasons <<<"$repo_reasons"

	if [ "$(date +%s)" -ge "$RRB_DEADLINE" ]; then
		# Budget spent: do not start git; the row says so (never reads as clean).
		: >"$RRB_WORK/partial"
		reasons+=(status-skipped)
	else
		local keep_args=() r
		for r in $keep; do keep_args+=("--remotes=$r"); done

		branch=$(git_ -C "$wt" symbolic-ref --short -q HEAD 2>/dev/null) || branch=DETACHED
		if [ "$branch" = DETACHED ]; then
			if [ "${#keep_args[@]}" -gt 0 ]; then
				det=$(git_ -C "$wt" rev-list --count HEAD --not "${keep_args[@]}" 2>/dev/null || echo 0)
			else
				det=$(git_ -C "$wt" rev-list --count HEAD 2>/dev/null || echo 0)
			fi
			# Commits only a detached HEAD points at are invisible to --branches.
			if [ "${det:-0}" -gt 0 ] && [ -z "$(git_ -C "$wt" for-each-ref --contains HEAD --count=1 --format=x refs/heads 2>/dev/null)" ]; then
				reasons+=(detached-unpushed)
			fi
		fi

		# Staged changes are visible from the index and HEAD alone (no worktree
		# walk). If the oldest staged file is already old enough the checkout is
		# dirty-old whatever else the tree holds (a superset can only be older),
		# so the expensive status walk is skipped; dirty is then a lower bound.
		# Anything else (no staged change, young staged change, error) falls
		# through to the full status below.
		if git_ -C "$wt" diff-index --cached --name-only -z HEAD >"$tmp/staged" 2>/dev/null && [ -s "$tmp/staged" ]; then
			oldest=$( (cd "$wt" && xargs -0 -r stat -c %Y -- <"$tmp/staged" 2>/dev/null) | sort -n | head -n 1)
			if [ -n "$oldest" ] && [ $(((RRB_NOW - oldest) / 3600)) -ge "$DIRTY_HOURS" ]; then
				age_h=$(((RRB_NOW - oldest) / 3600))
				dirty=$(tr -cd '\0' <"$tmp/staged" | wc -c)
				reasons+=(dirty-old)
				staged_done=1
			fi
		fi
		# Stat the index before status: status may rewrite it (now), and it is
		# the only timestamp available for deletion-only changes.
		idx_m=$(stat -c %Y -- "$(git_ -C "$wt" rev-parse --path-format=absolute --git-path index 2>/dev/null)" 2>/dev/null || echo "$RRB_NOW")
		if [ "$staged_done" -eq 0 ]; then
			git_ -C "$wt" status --porcelain=v1 -z --untracked-files=normal >"$tmp/status" 2>/dev/null
			src=$?
			# A timeout or failure must not read as "clean".
			[ "$src" -eq 0 ] || reasons+=(status-failed)
			if [ -s "$tmp/status" ]; then
				# NUL records; a rename/copy is followed by an extra record (old path) to skip.
				awk -v RS='\0' 'skip{skip=0;next} {print; if (substr($0,1,1) ~ /[RC]/) skip=1}' <"$tmp/status" | grep -E '^.. ' >"$tmp/lines" || true
				untracked=$(grep -c '^??' "$tmp/lines" || true)
				dirty=$(($(grep -c . "$tmp/lines" || true) - untracked))
				oldest=$(cut -c4- "$tmp/lines" | tr '\n' '\0' |
					(cd "$wt" && xargs -0 -r stat -c %Y -- 2>/dev/null) | sort -n | head -n 1)
				if [ -z "$oldest" ]; then
					# Only deletions: use the index as the best available timestamp.
					oldest=$idx_m
				fi
				age_h=$(((RRB_NOW - oldest) / 3600))
				[ "$age_h" -lt "$DIRTY_HOURS" ] || reasons+=(dirty-old)
			fi
		fi
	fi

	[ "${#reasons[@]}" -gt 0 ] || return 0
	rs=$(
		IFS=,
		printf '%s' "${reasons[*]}"
	)
	row=$(mktemp "$RRB_WORK/out/row.XXXXXX") || {
		: >"$RRB_WORK/partial"
		return 0
	}
	printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
		"$(tsv "$wt")" "$kind" "$rs" "$(tsv "${branch:--}")" \
		"${unpushed:-0}" "${stashes:-0}" "$dirty" "$untracked" "$age_h" "$(tsv "$origin")" \
		>"$row"
	rm -f -- "$marker"
}

if [ "${1:-}" = --worktree ]; then
	worktree_job "$2"
	exit 0
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/repo-readback.XXXXXX") || exit 1
mkdir "$work/out" "$work/run"
pool_pid=""
aborted=0
trap 'rm -rf "$work"' EXIT
now=$(date +%s)
deadline=$((now + BUDGET))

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

# A repo we could not even inspect (timeout, ownership, corruption) must not
# vanish from the report.
unreadable() {
	partial=1
	printf '%s\trepo\trepo-unreadable\t-\t0\t0\t0\t0\t0\t-\n' "$(tsv "$1")" >"$(mktemp "$work/out/row.XXXXXX")"
}
declare -A seen=()
partial=0
# SIGTERM/INT: stop the pool, keep what was gathered.
trap 'partial=1; aborted=1; [ -z "$pool_pid" ] || kill "$pool_pid" 2>/dev/null' TERM INT
scanned=0
n_unpushed=0 n_stash=0 n_noremote=0 n_github=0
jobs_file="$work/jobs"
: >"$jobs_file"

# --- phase 1: repo-level facts (sequential, cheap), emit one job per worktree ---
while IFS= read -r d; do
	[ "$partial" -eq 0 ] && [ "$SECONDS" -lt "$BUDGET" ] || {
		partial=1
		break
	}
	[ -d "$d" ] || continue
	# Submodules are owned by their superproject.
	[ -z "$(git_ -C "$d" rev-parse --show-superproject-working-tree 2>/dev/null)" ] || continue
	# shellcheck disable=SC2015 # C is the failure path for any of A, B, C
	common=$(git_ -C "$d" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && [ -n "$common" ] && common=$(realpath -e -- "$common" 2>/dev/null) || {
		unreadable "$d"
		continue
	}
	[ -z "${seen[$common]:-}" ] || continue
	seen[$common]=1
	scanned=$((scanned + 1))

	# Worktree list: first entry is the main checkout (or the bare repo, which
	# the awk drops, so bare repos never reach the worker).
	wl=$(git_ -C "$d" worktree list --porcelain 2>/dev/null) || {
		unreadable "$d"
		continue
	}
	mapfile -t wts < <(printf '%s\n' "$wl" |
		awk '/^worktree /{p=substr($0,10)} /^bare$/{p=""} /^prunable/{p=""} /^$/{if(p!=""){print p;p=""}} END{if(p!="")print p}')
	if [ "${#wts[@]}" -eq 0 ]; then
		[ "$(git_ -C "$d" rev-parse --is-bare-repository 2>/dev/null)" != true ] || continue
		wts=("$d")
	fi
	primary=${wts[0]}
	[ -d "$primary" ] || primary=$d

	# --- repo-level facts (shared by all worktrees) ---
	keep_remotes=()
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
			keep_remotes+=("$name")
		fi
	done < <(git_ -C "$primary" config --get-regexp '^remote\..*\.url$' 2>/dev/null)
	[ -n "$origin_url" ] || origin_url=${first_url:-NONE}

	refs_failed=0
	if [ "${#keep_remotes[@]}" -gt 0 ]; then
		kr_args=()
		for r in "${keep_remotes[@]}"; do kr_args+=("--remotes=$r"); done
		unpushed=$(git_ -C "$primary" rev-list --count --branches --not "${kr_args[@]}" 2>/dev/null) || refs_failed=1
	else
		unpushed=$(git_ -C "$primary" rev-list --count --branches 2>/dev/null) || refs_failed=1
	fi
	stashes=$(git_ -C "$primary" stash list 2>/dev/null) || refs_failed=1
	stashes=$(printf '%s' "$stashes" | grep -c . || true)
	: "${unpushed:=0}"

	repo_reasons=()
	[ "$refs_failed" -eq 0 ] || repo_reasons+=(refs-failed)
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
	rr=$(
		IFS=,
		printf '%s' "${repo_reasons[*]}"
	)
	kr=${keep_remotes[*]:-}

	first=1
	for wt in "${wts[@]}"; do
		[ -d "$wt" ] || continue
		kind=worktree
		reasons_for=""
		if [ "$first" -eq 1 ]; then
			kind=repo
			reasons_for=$rr
		fi
		first=0
		printf '%s\037%s\037%s\037%s\037%s\037%s\037%s\n' "$wt" "$kind" "$reasons_for" \
			"${unpushed:-0}" "${stashes:-0}" "$origin_url" "$kr" >>"$jobs_file"
	done
done <"$work/candidates"

# --- phase 2: bounded pool over worktrees ---
export RRB_WORK="$work" RRB_NOW="$now" RRB_DEADLINE="$deadline" \
	REPO_READBACK_DIRTY_HOURS="$DIRTY_HOURS" REPO_READBACK_GIT_TIMEOUT="$GIT_TIMEOUT"
self=$(realpath -e -- "$0" 2>/dev/null || printf '%s' "$0")
# A signal during phase 1 must not start the pool.
[ "$aborted" -eq 0 ] || : >"$jobs_file"
tr '\n' '\0' <"$jobs_file" | xargs -0 -r -n 1 -P "$JOBS" "$self" --worktree &
pool_pid=$!
wait "$pool_pid"
pool_rc=$?
# A trapped signal interrupts the first wait; reap the pool before reading rows.
[ -z "$pool_pid" ] || wait "$pool_pid" 2>/dev/null
# xargs aborts (125/126/127) without starting the remaining jobs if a worker is
# killed (e.g. OOM): never let unscanned worktrees read as clean.
[ "$pool_rc" -eq 0 ] || [ "$partial" -eq 1 ] || partial=1
# A worker that started and never finished leaves its marker behind.
compgen -G "$work/run/*" >/dev/null && partial=1
[ ! -e "$work/partial" ] || partial=1

mkdir -p "$(dirname "$OUT")" || exit 1
cat "$work"/out/row.* >"$work/rows" 2>/dev/null || : >"$work/rows"
[ "$partial" -eq 0 ] || printf '(scan incomplete)\tmeta\tpartial\t-\t0\t0\t0\t0\t0\t-\n' >>"$work/rows"
flagged=$(grep -c . "$work/rows" || true)
n_dirty=$(awk -F'\t' 'index(","$3",", ",dirty-old,")' "$work/rows" | grep -c . || true)
{
	printf 'path\tkind\treasons\tbranch\tunpushed\tstashes\tdirty\tuntracked\toldest_change_age_h\torigin\n'
	sort -t "$(printf '\t')" -k1,1 "$work/rows"
} >"$OUT.tmp.$$" && mv -f -- "$OUT.tmp.$$" "$OUT" || exit 1

printf 'repo-readback: partial=%s repos=%s flagged=%s repos_with(unpushed=%s stash=%s no-remote=%s github=%s) checkouts_dirty_old=%s report=%s\n' \
	"$partial" "$scanned" "$flagged" "$n_unpushed" "$n_stash" "$n_noremote" "$n_github" "$n_dirty" "$OUT"
