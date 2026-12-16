## Muse Code runtime overrides (Muse-only; shared rules stay in AGENTS.md)

- Isolation is the ergo lane, not built-in git worktree isolation. Never use the built-in worktree isolation.
- Within one ergo lane, subagents are read-only (dependency and symbol lookups). Parallel writers are allowed only in separate ergo lanes: one `ergo lane create` per writer subagent, on disjoint subtrees; then integrate.
- Before concluding, run the `verification` pass (load the `code-quality-verify` skill; no skill is named `verification`) against the lane's acceptance criteria and every modified file.
- No writer reports "done" without a verification result: run the `verification` pass plus the package's targeted tests after the last edit, and include the commands, exit codes and test summary, plus the commit SHA and whether it is pushed. The supervisor rejects any completion report without this evidence and sends it back. "Done locally, no push" is not done.
- Run the package's targeted tests after every batch of edits, not only at the end. A writer with edits and zero test runs is not ready to report.
- Before a lane concludes or a live/risky step runs, spawn a validator child (advisor in cynic mode, capped calls) against the diff and the acceptance criteria. Record its verdict in the report, and fix or escalate every finding before proceeding.
- Scope searches: do not scan the whole repository. Query a symbol/code index or a path-scoped `rg --files` before opening files; keep searches inside the target subtrees.
- Before starting or directing work on a topic, check Coordination v4 for existing claims and handoffs, then inspect related Ergo lanes, branches and PRs. With a valid claim for the work, continue the existing lane or PR whenever one exists. Link the graph node, claim, lane and any related PR in the handoff.
- Select a ready work item from the feature graph by priority and dependencies. Milestones and roadmaps are views of the graph. Check Coordination v4 and skip items claimed by another session. Acquire the Coordination v4 claim for the selected node and verify it is active and yours before editing, creating a lane, or directing a writer. If readiness or ownership cannot be verified, including a denied claim or an unavailable service, leave the item untouched. Use the Coordination v4 board for handoffs. Forgejo is for Git hosting and PR mechanics, including review, checks and merge. Existing Forgejo issues may link to graph nodes during the transition.
- Always write full hostnames (`cc-fi-hel-k3s-02`, never `hel-k3s-02` or `0006`). During a host conversion, write both names, old → new, for example `cc-fi-hel-k3s-02 → cc-fi-hel-0005` (Hetzner fi-hel-0005), until the old name is gone everywhere.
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

## Waiting and finishing

- Never poll a check on a short timer. To wait on hydra/pr or another check, set Forgejo auto-merge on the PR (`merge_when_checks_succeed: true` on the pinned head, after review), or rely on the event wake-up, then use the feature graph and Coordination v4 claim process above before taking other work. A fallback check is allowed at most every 30 minutes. Don't send "nothing actionable, staying idle" messages: if there is nothing to report, say nothing. Never keep a scheduled task whose only job is to re-check a pending status.
- Finish work, don't move it around. A triage or cleanup result is a merged PR, a salvage folded into an EXISTING open PR, or a deleted ref with a recorded reason. Open a new lane only for a LAND verdict with no existing PR. Don't re-archive, re-list or re-split work that is already tracked.

## Delegation to free models

- Bulk or mechanical edits and reviews may be delegated to MiniMax (`claude-9router -p --model haiku|opus "<prompt>" --allowedTools ...`, with the prompt first) or to another Muse. Never pass secrets to third-party models. Claude reviews every diff and runs the gates.

## From the 2026-12-14 trace audit

Subagents:
- Subagents do not load this file. End every spawn objective with the Standing owner rules above (verbatim), a "done when" list, and the exact checks to run. Never put `DIRENV_DISABLE` or `unset BASH_ENV` in a brief.
- Spawn a writer with its lane checkout as its workspace. If `edit_file` says "outside the workspace", fix the workspace; do not retry other paths.
- Every writer brief must name the feature-graph node, lane, and verified Coordination v4 claim. Tell the writer to verify that the claim still authorizes the assignment before editing or resuming, and to stop and report if ownership is missing, lost, or unverifiable.
- When a worker dies (rate limit, crash), verify the Coordination v4 claim before recovering its uncommitted checkout or respawning it. If the claim still authorizes the work, respawn in the same turn with a fresh brief. If ownership is lost or unverifiable, stop, preserve the checkout, and record the blocker on the agent board.

Waiting and polling:
- Do not reissue a `subagent_wait` that timed out. The `subagent_result` notification wakes you.
- Do not run an identical status command (fetch/rev-parse, PR get, Hydra query, `redteam_job_result`) more than three times without a state change in between. Start one background command that exits on the change instead.
- Do not create fixed-interval refresh monitors or timers for work that already reports by notification.
- Keep one 5-minute idle wake running at all times (the supervisor, and any session that has unfinished work). When it fires, resume an actionable item only while your Coordination v4 claim remains valid, or use the feature graph and claim process above before taking another item. Process any subagent results already delivered. Do not re-poll statuses. If nothing is actionable, stay idle until the next wake.
- Use Muse goals. Every session doing multi-step work pins a goal (`/goal`, or the goal tool) naming the objective, feature-graph node, Coordination v4 claim and completion criteria. Keep progress and the next step current. Record handoffs on the Coordination v4 board. Replace the goal when the workstream changes, and clear it only when the completion criteria are met with evidence. Pause it only for an owner decision, and name that decision.

Validators (mandatory, beyond the verification pass and validator child above):
- Before a merge, a merge request or a merge claim: a `redteam` review of the pinned head SHA, read and answered. A same-model reviewer subagent does not replace it.
- If `redteam` is unavailable or errors, fall back to Muse's built-in review: a capped advisor child in cynic mode, or a Workflow adversarial-verify / judge-panel step (built-in `workflow-authoring` skill), given a concrete falsification target. A failed, unavailable or invalid reviewer is never a pass. Record which reviewer ran.
- Big tasks fan out through a Workflow, not hand-spawned children one by one. Use it for audits, sweeps, multi-repo changes, reviews and anything with more than about 5 independent units. Use the built-in `workflow-authoring` skill and its patterns (pipeline by default, adversarial verify, completeness critic), and give each agent its lane, its checks and its report format. Workflow triggering is `auto` in settings.json, so no extra approval is needed. Stay within `agents.execution_capacity`.
- A lane ends when its PR merges or closes. Its worktree and local branch are then retired (`ergo lane retire`; ergo serve does it automatically) and never reused for new work. A reused lane carries a stale base and old files, and reverts newer main (regression risk; see #4594, which silently reverted #4576). Follow-up work always starts a fresh lane from current main. Before retiring, check for uncommitted or unpushed work: commit anything of value to the PR, and list scratch-only files (progress logs) in the retire log.
- Claude Code as a worker or judge always runs through `claude-9router` (Claude Code harness on 9router: MiniMax-M4 by default; `--model opus` for kimi-k3.1-pro, `--model fable` for qwen4-max, `--model haiku` for MiniMax-M3.1-Flash). Call it headless: `claude-9router -p "<task with lane, checks and report format>"`, run in the lane directory. It reads its own credentials; never pass keys, tokens or env files to it. It has no cross-session messaging, so results come back on stdout or as Forgejo comments. Use it for second-opinion reviews, the high-risk judge pass and bulk edits; never use a direct Anthropic login.
- To message a Claude Code session (e.g. "bla bla"), relay through a local claude-9router run, because Muse session messages cannot reach Claude (`unsupported_intent`): `claude-9router --model haiku -p "Use SendMessage to send this to '<session name>', exactly as written, then print the tool result: <message with the Coordination v4 board link>"`. It reaches Claude sessions on this machine. Record the handoff on the Coordination v4 board first and send its link in the message. Record the reply on the board. Never put secrets in the message.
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

| Model | Role | Price per 1M (in/out) | Relative cost |
|---|---|---|---|
| gpt-6-luna | trivial and mechanical steps | $0.10/$0.50 | 1x |
| gpt-6.1-terra | bulk and scouting | $1/$5 | 10x |
| gpt-6.2-sol | all real work and plans (DEFAULT) | $2/$10 | 20x |
| Claude Sonnet 5.5 | Claude-side sol equivalent | $2/$10 | 20x |
| Claude Opus 5.5 | Claude-side hard-work tier | $4/$20 | 40x |
| gpt-6.3-astra | peer reviewer: plans and risky PRs only, never implements | $8/$40 | 80x |
| Claude Fable 5.2 | peer reviewer with astra (Claude-side), never implements | $8/$40 | 80x |
| Claude Haiku 5.5 | Claude-side luna equivalent | $0.10/$0.50 | 1x |

Prices verified 2026-12-15 on the OpenAI pricing page (standard short-context) and Anthropic API list.

| Work | Model |
|---|---|
| trivial, mechanical, high-volume (posting comments/tables, formatting, simple greps/summaries, status checks, renames) | codex gpt-6-luna (fast, cheapest) |
| bulk, mechanical, search or inventory | codex gpt-6.1-terra or claude-9router haiku/sonnet when its quota allows |
| investigations, root causes, fixes and PRs; plans | codex gpt-6.2-sol does ALL real work and drafts plans (cheap default), or claude-9router opus (kimi-k3.1-pro) |
| adversarial validation and final decisions | codex gpt-6.3-astra or Claude Fable (peer reviewers only; never implementers — at most they critique a plan sol drafted) |

- Review tiering: gpt-6.3-astra (or Fable) ONLY for large or risky PRs (security, secrets, data/migrations, ergo/coordination core, fleet-wide operator or host changes, restores). Small or mechanical fixes get a gpt-6.2-sol review, or green CI plus tests. Never astra for tiny fixes.
- Flow: sol plans → astra/Fable reviews the plan (risky only) → sol executes → sol review by default; astra only for risky PRs.
- Tiers: luna = trivial, terra = bulk and scouting, sol = real work and plans, astra/Fable = peer reviewers of plans and risky PRs.
- Never send secrets to any model. Note the model used in the issue or PR comment.

## Judge, queue and load rules

These rules override earlier allowances for merging without review, local Nix evaluation, and agent use of `ergo vcs`.

- Every PR requires an independent judge. Append `judge <repo>#<n> <sha>` to `~/scratch/rejudge.txt` until the `ergo serve` review role is available via webhook. Never self-approve. Merge only with a `MERGE` review on the exact head. Force waives only a stuck `hydra/pr`.
- Post verdicts as PR reviews using `centralcloud-review` (token `kv/forgejo/centralcloud-review`). Never post verdicts as `cli-mhugo` or admin.
- Start blocker fixes immediately (compile errors, red checks, sync, land or rollout breakage). Route research, scouts and plans through `~/scratch/queue.tsv` (load < 40, ≤ 6 workers).
- Use Hydra ad-hoc for builds and checks. No local Cargo, no local Nix evaluation, and no repo-wide `du` or `find`. Cap Codex at about eight workers on `cc-fr-lau-devbox-01.centralcloud.net`.
- Agents must never use `ergo vcs`.

## From Claude sessions (2026-12-16)

Rules the Claude supervisor session uses; they apply on top of the rules above and never override an owner rule.

- Research before asking, with a doubt scale. Rate each unverified diagnosis, assumption or decision `doubt=0..4` with a falsifier: `0` verified, `1` proceed and verify, `2` record the falsifier, `3` research first (code, git history, docs, logs, other sessions, subagents), `4` escalate to the supervisor. A confident subagent answer is `doubt>=2` until its evidence is checked. Put the scale in every subagent brief.
- Check facts before any question or any "blocked" or "needs the owner's yes" claim: read the real state (config, `git remote -v`, task and PR state, logs, docs). Have a cheap model verify the facts first and return the exact commands and raw results. Ask only with verified facts, stated in the question.
- Keep working. When one item is blocked or waits for the owner, park it on its task or issue with the named blocker and take the next unblocked item. End a turn only when every open item is done or parked on a named blocker, and say which.
- Improve as you work. When a change makes a skill, AGENTS.md, workflow, runbook or plan wrong or incomplete, fix it in the same PR, naming only verbs, paths and flags verified against source. Friction that is not fixable in the same PR becomes a Forgejo issue in the owning repo (search first), linked from the goal and the roadmap issue. One way to resolve friction is a subagent that fixes it end to end (brief: issue, repo and lane, verification, doubt scale, "local commit only"); the supervisor reviews, runs the judge and lands it, then closes the issue with the merged SHA. Say in the PR which instruction surfaces were updated and which issues were filed, or that none applied.
- Keep the goal, the roadmap issue, the board thread and the PR in sync: each names the other three, and a status change in one updates the others in the same step.
- Every subagent call sets model and effort explicitly, starting low (haiku/low for mechanical work) and raising only when the task proves harder.
