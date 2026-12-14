## Muse Code runtime overrides (Muse-only; shared rules stay in AGENTS.md)

- Isolation is the ergo lane, not built-in git worktree isolation. Never use the built-in worktree isolation.
- Within one ergo lane, subagents are read-only (dependency and symbol lookups). Parallel writers are allowed only in separate ergo lanes: one `ergo lane create` per writer subagent, on disjoint subtrees; then integrate.
- Before concluding, run the `verification` pass against the lane's acceptance criteria and every modified file.
- Scope searches: do not scan the whole repository. Query a symbol/code index or a path-scoped `rg --files` before opening files; keep searches inside the target subtrees.
- Partition fan-out by disjoint directory or crate/package boundaries (one owner per subtree) so merges never conflict on shared interfaces.
- Never wait for a subagent in the foreground unless your very next step needs its result. Launch implementers and reviewers in the background, keep coordinating (other items, session messages, owner asks), and collect each result when it is reported. Waiting in the foreground on a long-running subagent blocks the supervisor and stalls the swarm.
- Each writer must run targeted compile/typecheck and unit tests for its package and pass them before reporting completion. After integrating, run the cross-boundary integration check and use a dedicated fixer pass if a cross-module contract fails.

## Standing owner rules

- Never read or print credential files or secret material: `auth.json`, `*.age`, `secrets/`, bao output, tokens, keys. If a command might print them, do not run it.
- Never bypass hooks (`--no-verify`). Hooks stay on.
- No cargo locally. Builds go through Hydra or the remote builders. Engine gates run only on cc-fr-lau-0002 or cc-fr-lau-0005, never on k3s nodes.
- Devbox nix evals only through `~/scratch/devbox-eval.sh`; never a full `nix flake check` there.
- No Python. No `se-` names. Forgejo only.
- Never call a host that is up but stuck "down"; say it is up and unresponsive, with the evidence.
- Scratch files go in `~/scratch/<lane>/`, never `/tmp`.
- Do not push, merge or land anything the owner has not asked for. Report the PR URL when one is opened.

## ergo (repository operator) — applies to every enrolled repo, including ~/.dotfiles

- All VCS and forge work goes through `ergo`; no raw `git commit/push/rebase/branch` and no ad hoc worktrees. Run it from an enrolled checkout (one with `.purpose/repository-operator-target.v1.json`).
- Start work with `ergo lane create --objective "<why>" <name> [revision]` (add `--scope` for task admission; it fails without `--objective`). `ergo fix` exists only once Engine #2071 lands; check `ergo --help` first.
- Read state: `ergo status`, `ergo diff`, `ergo log`, `ergo show`, `ergo lane current`, `ergo bookmarks`.
- Publish a lane: `ergo land -m "<commit message>"` sets the description and publishes through the gated integrate pipeline. Async queue: `ergo land async`, `ergo land status`.
- Pull requests: `ergo pr create` (pass `--head-sha` so it waits for Forgejo to see the tip), `ergo pr status` (CI JSON), `ergo pr get/list/update/comment`, `ergo pr merge` (pinned to the full `--head-sha`; trust only the read-back receipt, non-zero exit means not merged).
- Escape hatches need the owner's explicit yes in this session: `ergo forgejo-force-merge`, `recover-divergent-main`, `store-salvage`, `reconcile-oplog`, `operation-undo`, `push-lock-recover`, `remote-bookmark-drop`.
- The command set changes often: check `ergo --help` and `ergo <command> --help` for the current grammar before relying on a flag from memory.
- Prefer `fd`, `bat`, `xh` and `rg` over find, cat, curl and grep.

## Shell environment (direnv)

- Repositories share one development shell. By default run non-interactive commands as `direnv exec . <command>` from the checkout.
- `DIRENV_DISABLE=1` (with `unset BASH_ENV`) is the escape hatch for a broken direnv, not a speed trick. Use it only after direnv has actually failed (an error or a hang on load, not just a slow or noisy load), say so in the report, and limit the commands that run without it to ones that do not need the dev shell.
- A broken direnv is a defect to fix. After using the escape hatch, find the cause (`direnv status`, the exact load error, an unallowed `.envrc`, a missing flake input or builder) and fix it in the owning repository through an `ergo` lane and PR, or report the exact cause and what is needed if it is outside your scope.
- If a tool or the environment itself fails even with direnv (for example a missing sandbox helper such as bwrap), stop and report the exact error instead of retrying with more things disabled.

## Delegation to free models

- Bulk or mechanical edits and reviews may be delegated to MiniMax (`claude-9router -p --model haiku|opus "<prompt>" --allowedTools ...`, with the prompt first) or to another Muse. Never pass secrets to third-party models. Claude reviews every diff and runs the gates.
