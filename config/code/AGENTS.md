# Code Workspace

Purpose: local working tree root for live first-party repos and scratch
worktrees. Donor trees are not here.

Consumer: agents starting from `/home/mhugo/code` before choosing a concrete
repository.

## Layout

| Role | Path | Rule |
|---|---|---|
| Delivery | `singularity-engine`; `infra` → `/srv/infra` | land only in an owned task lane |
| First-party tool | `jcode`; `hightower` | edit and land; not a ship authority |
| Research corpus | `prior-art` | `singularity/prior-art`. Important. Do not archive, quarry, or treat as a stray clone |
| Satellite checkout | `centralcloud-postgres` | only local checkout of that forge repo |
| Quarry | `/home/mhugo/quarries/<name>` | read-only harvest; never under `code/` |
| Vendor reference | `/home/mhugo/vendors/` | third-party code; not a quarry; read-only reference — never edit or push from it |
| Upstream contribution | `code/<repo>-upstream` | editable checkout of a third-party repo with your fork as a second remote; PR work only, never a delivery source. (Vendors/ is read-only reference; quarries/ are harvest-only donors — neither is for contributing.) Example: `9router-upstream` → PRs against `decolua/9router`. |
| Detached copies | `/home/mhugo/resting/checkouts` | extra infra and jcode working copies. Not a lane pool |
| Retired ext4 git objects | `/home/mhugo/resting/ext4-git-stores` | old `code/store`. Live stores are btrfs under `/var/lib/git-stores` |
| Scratch | `worktrees/`, `.worktrees/`, `<repo>/.worktrees/` | lane lifecycle only; the lane path comes from `ergo lane create` and varies by repo (infra: `/srv/infra/.worktrees/…`) |

Do not infer “product” from a `code/` sibling name. `ls ~/code` is live
first-party only.

## Ownership

- First-party repositories own their local rules in their nearest `AGENTS.md`.
  Read the target repo's scoped file before changing files there.
- **singularity-engine:** [AGENTS.md](singularity-engine/AGENTS.md) (workflow) and
  [STYLEGUIDE.md](singularity-engine/STYLEGUIDE.md) (purpose doctrine, RAG doc
  comments, polyglot standards).
  - **This checkout is a READ-ONLY nix mount** (`engine-checkout-readonly`):
    `touch` fails with "Read-only file system". No in-place edits, commits, or
    jj mutations here.
  - It **is** jj-backed (`.jj/` present, `ergo` operator). `git` commands fail
    because it is a non-colocated jj repo (no `.git`) — this is **not** "not a
    repo" and not "no VCS surface". Do not claim that.
  - Canonical forge: **Forgejo** `singularity/singularity-engine` (default
    `main`). GitHub is a mirror. `singularity-ng/singularity-engine` is stale.
  - To change files: create a **writable** lane
    (`ergo lane create --objective "<why>" <lane>`). Never a
    client-local worktree dir. If no writable lane is reachable, stop and say so.
- `/home/mhugo/quarries/` holds read-only donor checkouts. Harvest into Engine
  or infra; do not spawn a workspace, commit, or run Renovate/CI there.
- `/home/mhugo/vendors/` is third-party reference source, not product source
  and not a quarry. Use it to inspect external implementations and compare
  patterns.
- `/home/mhugo/code/worktrees/` and `/home/mhugo/code/.worktrees/` are isolated
  work areas. Do not clean them up unless the task explicitly targets worktree
  lifecycle.
- `/home/mhugo/code/infra` is a symlink to `/srv/infra`; treat `/srv/infra` as
  the source of truth and read its scoped instructions.
- `/home/mhugo/code/prior-art` is the research corpus. Keep it. Detached
  infra and jcode copies live under `/home/mhugo/resting/`, not beside it.

## Rules

- Do not infer repo ownership from path name alone. Check the nearest scoped
  instruction file and Git root first.
- Do not edit vendor source while doing architecture research. Record findings
  in the consuming first-party repo, a plan, or a local note instead.
- Do not mix reference clones into first-party indexes, scans, tests, or build
  inputs unless the task explicitly says to use them as a corpus.
- For cross-repo design work, cite local source paths from both the reference
  repo and the target first-party implementation.

## Repository workflow: ergo

Lanes, fetch, publishing, pull requests, review, merge, land and release all go
through `ergo`. Never use raw `git worktree`, `ergo vcs` or a raw Forgejo API
merge. Use the path printed by `ergo lane create`. Engine, dotfiles and infra use `<repo>/.worktrees/<lane>`. Verify the integration bookmark with `ergo` (Engine uses `main@origin`). Each repository's root
`AGENTS.md` section of the same name has the sequence; run `ergo <sub> --help`
for detail.

## Verification

- Before edits: `find <target> -name AGENTS.md -print`.
- Before broad repo work: `git -C <target> rev-parse --show-toplevel`. Note
  jj-backed repos (e.g. singularity-engine) have no `.git`; check `.jj/` and use
  `ergo status` there instead of assuming git failure means "not a repo".
- Before claiming a vendor comparison: list the vendor files read and the local
  first-party files they map to.

## Swarm Land-Before-New Rule

A swarm must integrate and land all completed work (commit → push → PR) before
picking new tasks. When a worker finishes a fix, the coordinator must commit,
push, and open a PR for that fix before dispatching new work. This prevents
fix pile-up in worktrees and ensures no completed work is lost when the swarm
moves on to unrelated tasks. If a swarm dies mid-work, the operator revives it
by healing + re-seeding the remaining plan — not by dispatching a fresh swarm
that duplicates in-flight lanes.

## Servers change only through /srv/infra

Servers are changed in `/srv/infra` (repo `centralcloud/infra`) and rolled out
by the NixOS operator through the commit pinned in each host's `NixosHost`.
Home folders are included as soon as infra rolls them out with the host; until
then, run no home switch on a server. Never change a server by hand: no
`home-manager switch`, `nh home switch`, `hms`, activate script,
`cc-devbox-home-manager-switch`, `nixos-rebuild`, or hand-made unit or config
file. WSL, the Windows PC and the laptop are not servers; `hms` is for them.
