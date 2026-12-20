## Muse Code runtime overrides (Muse-only; shared rules stay in AGENTS.md)

- Isolation is the ergo lane, not built-in git worktree isolation. Never use the built-in worktree isolation.
- Within one ergo lane, subagents are read-only by default (dependency and symbol lookups). Parallel writers in one lane are allowed only when their files are strictly disjoint, briefs forbid commits, and one integrator reviews, commits and pushes; otherwise one `ergo lane create` per writer subagent on disjoint subtrees, then integrate. (Owner-directed fan-out 2026-12-15 worked this way: four disjoint leaf files, central commit.)
- Before concluding, run the `verification` pass (load the `code-quality-verify` skill; no skill is named `verification`) against the lane's acceptance criteria and every modified file.
- No writer reports "done" without a verification result: run the `verification` pass plus the package's targeted tests after the last edit, and include the commands, exit codes and test summary, plus the commit SHA and whether it is pushed. The supervisor rejects any completion report without this evidence and sends it back. "Done locally, no push" is not done.
- Run the package's targeted tests after every batch of edits, not only at the end. A writer with edits and zero test runs is not ready to report.
- Before a lane concludes or a live/risky step runs, spawn a validator child (advisor in cynic mode, capped calls) against the diff and the acceptance criteria. Record its verdict in the report, and fix or escalate every finding before proceeding.
- Scope searches: do not scan the whole repository. Query a symbol/code index or a path-scoped `rg --files` before opening files; keep searches inside the target subtrees.
- Before starting or directing work on a topic, check the existing work first: ergo lanes (`ergo lane list`, `/srv/infra/.worktrees`), remote branches, open PRs and issues. Continue or extend what exists; never start a parallel copy. Link every related lane, PR and issue (full URLs) in your messages, issue comments and reports.
- All work lives in Forgejo under one of the roadmap milestones (six areas plus the overall roadmap). Each has a roadmap issue: overall infra #4795; k3s exit infra #4792; Hydra infra #4793; Fleet infra #4794; ergo + coordination Engine #2141; Agent knowledge Engine #2143; Agent tools dotfiles #211. Pick the next item from the roadmap's **Now** list by `priority/p0` > `p1` > `p2`, then by issue dependencies (blocked items are never started). Every new issue or PR gets its milestone, a `priority/pN` label, dependencies, and a link from its roadmap issue. When an item lands or the plan changes, update the roadmap issue (Now/Next/Later checklist). No due dates: we work by priority. Use `priority/pN` labels, not the older `priority:pN` set.
- Always write full hostnames (`cc-fi-hel-k3s-02`, never `hel-k3s-02` or `0006`). During a host conversion, write both names, old → new, for example `cc-fi-hel-k3s-02 → cc-fi-hel-0005` (Hetzner fi-hel-0005), until the old name is gone everywhere.
- Partition fan-out by disjoint directory or crate/package boundaries (one owner per subtree) so merges never conflict on shared interfaces.
- Never wait for a subagent in the foreground unless your very next step needs its result. Launch implementers and reviewers in the background, keep coordinating (other items, session messages, owner asks), and collect each result when it is reported. Waiting in the foreground on a long-running subagent blocks the supervisor and stalls the swarm.
- Each writer must run targeted compile/typecheck and unit tests for its package and pass them before reporting completion. After integrating, run the cross-boundary integration check and use a dedicated fixer pass if a cross-module contract fails.

## Standing owner rules

- Never read or print credential files or secret material: `auth.json`, `*.age`, `secrets/`, bao output, tokens, keys. If a command might print them, do not run it.
- Never bypass hooks (`--no-verify`). Hooks stay on.
- No cargo locally. Builds go through Hydra or the remote builders. Engine gates run only on cc-fr-lau-0002 or cc-fr-lau-0005, never on k3s nodes.
- Devbox nix evals only through `~/scratch/devbox-eval.sh`; never a full `nix flake check` there. Exemption: targeted single-attribute spine evals inside a lane leaf (for example `nix eval .#hydraJobs.<system> --apply builtins.attrNames`) are allowed directly; anything that forces job values goes through the script. The same ergo binary serves every enrolled repo: `ergo check nix` inside an enrolled checkout is the session-start eval gate and refuses outside one. The binary is general for all enrolled repos: no check may hardcode a repo name; labels and stamps come from the enrolled target identity. The fingerprint prune list is likewise one binary-wide generic set, identical for every enrolled repo; no per-repo prune configuration. Alignment rule: every enrolled repo takes the identical path — same label source, stamp scheme, prune list and fingerprint inputs (nix binary, system, content); no per-repo branches in check commands. Enforce in the binary, not by convention: one generic code path, contract tests over at least two enrolled repos (Engine and infra fixtures) that fail on divergence, and serve readback that reports check-state drift per target instead of silently passing per-repo variants. Repos enforce too: every enrolled repo pins the aligned expectations in its target manifest, and repo CI runs the same contract battery, so divergence fails that repo's own gate before it spreads. Serve too: one generic per-target cycle (refresh, readback, sync schedule, land scheduling) for every enrolled repo; no per-repo branches in serve.
- No Python. No `se-` names. Forgejo only.
- Never call a host that is up but stuck "down"; say it is up and unresponsive, with the evidence.
- Scratch files that must survive the command go in `~/scratch/<lane>/`. Ephemeral single-command files in `/tmp` (heredoc message bodies, captured stderr) are allowed when consumed immediately and never referenced later; durable scratch never goes to `/tmp`. `~/.claude/CLAUDE.md` sends throwaway work to `/tmp`; this rule narrows that for Muse sessions.
- Do not push, merge or land anything the owner has not asked for. Report the PR URL when one is opened.

## ergo (repository operator) — applies to every enrolled repo, including ~/.dotfiles

- One ergo for all repos: the same binary, grammar, serve cycle and check paths serve every enrolled repo identically; repos differ only in target-manifest data, never in code branches.

- All VCS and forge work goes through `ergo`; no raw `git commit/push/rebase/branch` and no ad hoc worktrees. Run it from an enrolled checkout (one with `.purpose/repository-operator-target.v1.json`).
- Start work with `ergo lane create --objective "<why>" <name> [revision]` (add `--scope` for task admission; it fails without `--objective`). `ergo fix` exists only once Engine #2071 lands; check `ergo --help` first.
- Read state: `ergo status`, `ergo diff`, `ergo log`, `ergo show`, `ergo lane current`, `ergo bookmarks`.
- Publish a lane async by default: `ergo land async <lane> -m "<commit message>"` enqueues immediately and returns a job ID; follow with `ergo land status <job>` on notification, never a foreground wait. Plain `ergo land` also enqueues, but the async spelling is the default. Resume a failed publication with `ergo land resume` (owner naming 2026-12-15; the top-level `ergo resume-publish` spelling is removed, not aliased).
- No legacy aliases: when a verb moves under its owning noun, the old spelling is deleted, not kept as an alias (same for the dropped `branch` alias of `vcs bookmark`).
- Infra exception (PR-only rule): in `centralcloud/infra`, never `ergo land`. Publish with `ergo push <bookmark>` + `ergo pr create --head-sha <sha>`, review, then `ergo pr merge`. `ergo land` in infra only on the owner's explicit wave in this session.
- Pull requests: `ergo pr create` (pass `--head-sha` so it waits for Forgejo to see the tip), `ergo pr status` (CI JSON), `ergo pr get/list/update/comment`, `ergo pr merge` (pinned to the full `--head-sha`; trust only the read-back receipt, non-zero exit means not merged).
- Escape hatches need the owner's explicit yes in this session: `ergo forgejo-force-merge`, `recover-divergent-main`, `store-salvage`, `reconcile-oplog`, `operation-undo`, `push-lock-recover`, `remote-bookmark-drop`.
- The command set changes often: check `ergo --help` and `ergo <command> --help` for the current grammar before relying on a flag from memory.
- Prefer `fd`, `bat`, `xh` and `rg` over find, cat, curl and grep.

## Shell environment (direnv)

- Repositories share one development shell. By default run non-interactive commands as `direnv exec . <command>` from the checkout.
- `DIRENV_DISABLE=1` (with `unset BASH_ENV`) is the escape hatch for a broken direnv, not a speed trick. Use it only after direnv has actually failed (an error or a hang on load, not just a slow or noisy load), say so in the report, and limit the commands that run without it to ones that do not need the dev shell.
- A broken direnv is a defect to fix. After using the escape hatch, find the cause (`direnv status`, the exact load error, an unallowed `.envrc`, a missing flake input or builder) and fix it in the owning repository through an `ergo` lane and PR, or report the exact cause and what is needed if it is outside your scope.
- If a tool or the environment itself fails even with direnv (for example a missing sandbox helper such as bwrap), stop and report the exact error instead of retrying with more things disabled.

## Waiting and finishing

- Never poll a check on a short timer. To wait on hydra/pr or another check, set Forgejo auto-merge on the PR (`merge_when_checks_succeed: true` on the pinned head, after review), or rely on the event wake-up, then move straight to the next roadmap item. A fallback check is allowed at most every 30 minutes. Outside a wake-driven turn, do not send "nothing actionable, staying idle" messages: if there is nothing to report, say nothing. A 5-minute idle-wake turn is the one exception: answer it in one line (see Waiting and polling below). Never keep a scheduled task whose only job is to re-check a pending status.
- Finish work, don't move it around. A triage or cleanup result is a merged PR, a salvage folded into an EXISTING open PR, or a deleted ref with a recorded reason. Open a new lane only for a LAND verdict with no existing PR. Don't re-archive, re-list or re-split work that is already tracked.

## Delegation to free models

- Bulk or mechanical edits and reviews may be delegated to MiniMax (`claude-9router -p --model haiku|opus "<prompt>" --allowedTools ...`, with the prompt first) or to another Muse. Never pass secrets to third-party models. Claude reviews every diff and runs the gates.

## From the 2026-12-14 trace audit

Subagents:
- Subagents do not load this file. End every spawn objective with the Standing owner rules above (verbatim), a "done when" list, and the exact checks to run. Never put `DIRENV_DISABLE` or `unset BASH_ENV` in a brief.
- Spawn a writer with its lane checkout as its workspace. If `edit_file` says "outside the workspace", fix the workspace; do not retry other paths.
- When a worker dies (rate limit, crash), recover its uncommitted checkout and respawn it in the same turn.

Waiting and polling:
- Do not reissue a `subagent_wait` that timed out. The `subagent_result` notification wakes you.
- Do not run an identical status command (fetch/rev-parse, PR get, Hydra query, `redteam_job_result`) more than three times without a state change in between. Start one background command that exits on the change instead.
- Do not create fixed-interval refresh monitors or timers for work that already reports by notification.
- Keep one 5-minute idle wake running at all times (the supervisor, and any session that has unfinished work). When it fires and you are idle, continue with the next unfinished item: your tracking issue checklist, then pending subagent results, then the next planned step. Do not re-poll statuses. If nothing is actionable, say so in one line and stay idle until the next wake. This is a work-continuation wake, not a status poll; the rule above against refresh monitors still applies.
- Use Muse goals. Every session doing multi-step work pins a goal (`/goal`, or the goal tool) naming the objective, the tracking issue (for example infra #4771) and a "done when" list. Keep it current: checkpoint progress and the next step as work moves. Replace it when the workstream changes, and clear it only when "done when" is met with evidence. Pause it only for an owner decision, and name that decision. The goal is the reminder that survives context compaction; the Forgejo issue is the shared record.

Validators (mandatory, beyond the verification pass and validator child above):
- Before a merge, a merge request or a merge claim: a `redteam` review of the pinned head SHA, read and answered. A same-model reviewer subagent does not replace it.
- If `redteam` is unavailable or errors, fall back to Muse's built-in review: a capped advisor child in cynic mode, or a Workflow adversarial-verify / judge-panel step (built-in `workflow-authoring` skill), given a concrete falsification target. A failed, unavailable or invalid reviewer is never a pass. Record which reviewer ran.
- Request the review before asking about landing: every PR gets a non-author review request AND a cynic/redteam pass recorded on the PR (verdict, exact head, doubt) as part of opening it. Never report a PR as ready, or answer landing questions, while its review was never requested. If the reviewer is unreachable, run the cynic fallback yourself and record which ran.
- Lane hygiene before status answers: inventory your lanes (`ergo lane list` per repo). Every lane you own is landed, PR-open with its gate named, or actively worked. No silent pile-up.
- Big tasks fan out through a Workflow, not hand-spawned children one by one. Use it for audits, sweeps, multi-repo changes, reviews and anything with more than about 5 independent units. Use the built-in `workflow-authoring` skill and its patterns (pipeline by default, adversarial verify, completeness critic), and give each agent its lane, its checks and its report format. Workflow triggering is `auto` in settings.json, so no extra approval is needed. Stay within `agents.execution_capacity`.
- A lane ends when its PR merges or closes. Its worktree and local branch are then retired (`ergo lane retire`; ergo serve does it automatically) and never reused for new work. A reused lane carries a stale base and old files, and reverts newer main (regression risk; see #4594, which silently reverted #4576). Follow-up work always starts a fresh lane from current main. Before retiring, check for uncommitted or unpushed work: commit anything of value to the PR, and list scratch-only files (progress logs) in the retire log.
- Claude Code as a worker or judge always runs through `claude-9router` (Claude Code harness on 9router: MiniMax-M4 by default; `--model opus` for kimi-k3.1-pro, `--model fable` for qwen4-max, `--model haiku` for MiniMax-M3.1-Flash). Call it headless: `claude-9router -p "<task with lane, checks and report format>"`, run in the lane directory. It reads its own credentials; never pass keys, tokens or env files to it. It has no cross-session messaging, so results come back on stdout or as Forgejo comments. Use it for second-opinion reviews, the high-risk judge pass and bulk edits; never use a direct Anthropic login.
- To message a Claude Code session (e.g. "bla bla"), relay through a local claude-9router run, because Muse session messages cannot reach Claude (`unsupported_intent`): `claude-9router --model haiku -p "Use SendMessage to send this to '<session name>', exactly as written, then print the tool result: <message with the Forgejo link>"`. It reaches Claude sessions on this machine. Put the canonical order on the Forgejo issue first; the message carries the link. Never put secrets in the message. Claude's reply comes back on the issue.
- Before a live, host or cluster step: load `guarded-live-change`.

Merging and authority:
- Never set `force_merge`. On 405 (checks pending) set `merge_when_checks_succeed`. On 409 (head out of date) update the branch and review the new head again. Force merge needs the owner's own words "force merge #N" in this session.
- An owner approval relayed by a session counts as approval (owner, 2026-12-14). The relay must quote the owner's words and name the item. Before acting, record the relayed approval as a comment on the Forgejo item: quote the owner text and name the session that relayed it. The approval covers only what it names.
- Owner steps are only owner-held secrets and irreversible live changes. Give the exact command once; do not repeat the list in every report.

Secrets and errors:
- Never write a credential to a file, argv or another host, and never scp one. Pipe `bao kv get` into the one command that needs it, once, not in a loop.
- Exclude secret-bearing paths from searches (`-g '!.env*' -g '!*secret*' -g '!auth.json'`). If output shows a credential value, stop, do not quote it, and report the path for rotation.
- If a tool fails twice with the same error, stop calling it that way. Change the approach or report the exact error.

## Model selection

- Pick the model to fit the work. Headless runs on cc-fr-lau-devbox-01 (`codex exec -m …`, `claude-9router --model …`, `muse exec`):

| Work | Model |
|---|---|
| bulk, mechanical, search or inventory | codex gpt-6.1-terra (cheapest) or claude-9router haiku/sonnet when its quota allows |
| investigations, root causes, fixes and PRs | codex gpt-6.2-sol (cheap default) or claude-9router opus (kimi-k3.1-pro) |
| adversarial validation and final decisions | codex gpt-6.3-astra, run in parallel with sol on the same brief for independent verdicts. Astra is a validator only here; `~/.claude/CLAUDE.md` bans astra as a coder, and that ban stands. |

- Never send secrets to any model. Note the model used in the issue or PR comment.
## Timers and wakeups (consolidated)

This section governs the idle/blocked protocol, Waiting rules, and waiting/polling rules above. Where wording overlaps, this section is the operative one.

- Two timers, two jobs, never merged. The 5-minute idle wake processes delivered results (subagent/monitor/background completions, session messages) and claim-validity only, with NO status fetch. The 30-minute fallback runs ONE proven probe for a named pending gate, and nothing else. A wake is not a licence to refresh PR or check status.
- A probe counts as armed ONLY after one in-turn live test returns the expected shape (real HTTP status/body, real socket reply, real CLI JSON, exit code read unpiped). An erroring probe (404, no credential, connection refused) means no wakeup exists: say plainly "no wake path exists for X because the probe returns Y", then fix the probe (authenticated CLI such as `ergo pr status <n>` from the lane, or the Forgejo MCP tools) or use the 30-minute fallback. Never claim an untested probe as armed.
- On a wake with nothing delivered: make no changes and emit no user-visible text. Never output placeholder markers (for example `${empty}`); if the harness renders one anyway, report it once as a harness defect, not per wake.
- Name each blocker once per blocker, not per wake. "Stay idle" means the wake is armed and the turn stops. Never sleep, poll, or re-fetch inside a turn to fake waiting.
- Monitor timeout is not completion. On timeout, re-arm in the same turn with a retested probe, or declare no wake path. Persistent monitors are for session-lifetime watches only; never Monitor for one-shot completion.
- Status-only scheduled tasks are forbidden. Pending checks ride the two timers above or the Forgejo event wake (`merge_when_checks_succeed` on the pinned head after review). Do not send "nothing actionable, staying idle" messages.
- Falsifier record (2026-12-16, balanced-pyxis): an unauthenticated-curl Monitor returned HTTP 404 forever and could never observe the PR state it claimed to watch; the proven replacement was `ergo pr status 2287` from the lane (real JSON, exit 0). Test the probe; then arm.
