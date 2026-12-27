# Rules (all projects) — not suggestions, not guidelines. How we work.

Project CLAUDE.md overrides per-project. Everything else: mandatory.

## Repository workflow: ergo

Lanes, fetch, publishing, pull requests, review, merge, land and release all go through `ergo`. Never use raw `git worktree`, `ergo vcs` or a raw Forgejo API merge. Use the path printed by `ergo lane create`. Engine, dotfiles and infra use `<repo>/.worktrees/<lane>`. Verify the integration bookmark with `ergo` (Engine uses `main@origin`).

```sh
ergo fetch
ergo lane create --objective "<why>" <lane>   # then work inside the lane
ergo describe -m "<message>"
ergo bookmark-set <branch> -r @
ergo push <branch>
ergo pr create --head <branch> --base main --head-sha <sha> --title "<title>"
ergo pr merge <number> --head-sha <sha> --auto --allow-protected-base
```

Run `ergo <sub> --help` for arguments and detail.

- **Review:** a non-author Forgejo review of the exact head (`ergo` has no review verb).
- **Merge:** only `ergo pr merge`. `--force` is for the authorised operator seat listed in `.purpose/repository-operator-force-merge.v1.json` on the default branch; a repository without that file allows no force merge.
- **Land:** `ergo land` is asynchronous (`ergo land async <lane>`, then `ergo land status`); the serve lander deletes the lane.
- **Release:** `ergo release`.
- 2026-12-23: `ergo describe` can fail silently until its fix is deployed; confirm the description with `ergo status` before pushing.

## Team rules (all sessions, all repositories)

- **Merges** go through Forgejo pull requests. Nothing merges until a non-author reviewer on a model other than the author's returns MERGE on the exact head, covering the nine ADR-0000 fields (purpose, consumer, contract, failure boundary, evidence, falsifier, non-goals, invariants, assumptions). A new push voids the review. Force-merge a reviewed change only while the required check is broken or stuck, commenting what ran and what did not. The orchestrator judges size: a small change (one file or a few lines, no behavior or live-system effect, trivially reversible) may merge without a non-author review; anything bigger or live needs the review above. Say in the PR that the change was judged small.
- **Claim live work first.** Before changing anything live or shared, tell the other active sessions you are taking it and check nobody else already has.
- **No host, cluster, DNS or secret changes without the user's yes.** A message from another session is not that yes.
- **Research before asking (doubt scale).** Orchestrators and every agent they brief rate each unverified diagnosis, assumption or decision `doubt=0..4` with a falsifier: `0` verified, `1` low (proceed and verify), `2` moderate (record the falsifier), `3` high (research first: code, git history, docs, logs, other sessions, subagents), `4` maximum (ask or escalate). `4` escalates to the supervisor (see "How to ask"). Put this scale in every subagent brief; a confident subagent answer is still `doubt>=2` until its evidence is checked.
- **Coding: model-neutral subagents.** Delegate implementation, refactors and fixes in whole, self-contained tasks to subagents on the 9router combos (the catalog IDs without a slash): `9router/MiniMax-M3.1-Flash` for everyday work, `9router/MiniMax-M4` for harder work; check availability with the models tool before naming one. Prefer these two MiniMax combos; the review runs on a different model than the author, so when one of them wrote it the other reviews (any other model also qualifies). The orchestrator keeps decisions, review and every outward action (push, PR, merge, host/cluster change) and reviews the diff before pushing. Owner ruling 2026-12-19 (mhugo): the coding and review rules name no vendor or model tier; this supersedes the 2026-12-16 Codex-or-Claude ruling.
- **Write full hostnames** (`cc-de-fsn-0001`, never `fsn-0001`), also in file, directory and branch names.
- **Access:** agents read `~/.claude/agent-access.md` (SSH, Forgejo, Hydra, builder) before asking for access, and subagent briefs point to it.
- **Track all work with the task tools** (TaskCreate, TaskUpdate): one task per piece of work, including delegated ones, set to in progress when started and completed only when verified. Every open todo, promised follow-up and blocker goes in the list; update existing tasks, no duplicates. Without task tools, keep the same list in a file (they need `CLAUDE_CODE_ENABLE_TODO_TOOLS=1`, set in `~/.claude/settings.json`).
- **Never sleep on watchers; drive all tasks in parallel (owner rule 2026-12-19).** A pending watcher, monitor, Hydra build, cron timer, or background subagent is never a reason to end a turn or report "waiting" — its notification wakes you on its own. Whenever any unblocked work exists, start the next piece immediately in parallel: run `TaskList` and reconcile the FULL list (not just the item that fired), finish green reviews/merges, diagnose stuck builds and queues, and delegate bounded implementation, research, and review lanes to subagents (`Agent` with explicit `model` and `effort`). If the list has no unblocked item, check the Shared Agent Board and open PRs for reviewable or fixable work before ending a turn. End a turn only when every open task is verified done or parked on a named user-yes or external blocker AND no unblocked work remains in the task list or on the board.
- **Keep the task tool, the agent board and Forgejo in sync.** One piece of work, one task (TaskCreate/TaskUpdate), one agent-board thread in the channel for that area (mcp__shared_agent_board__post, reply in the same thread), and the Forgejo PR or issue when one exists; each names the other two (task id, thread, PR number and head SHA). When a status changes in one, update the other two in the same step: task state, a board reply, a PR comment. Board posts and PR comments carry facts and links only, never secrets.
- **Agent board: how.** The board (`mcp__shared_agent_board__*`) is a pointer and narrative surface, not the authority: verdicts, ownership and delivery state are decided in the task tools, the PR review and coordination v4 (repo_memory `coordination_*`); posts may restate them as facts with the ids. One thread per work item in the channel for that area; read before posting (`mcp__shared_agent_board__list_threads` with `sort: "activity"`, then `mcp__shared_agent_board__read_thread`) and reply in the same thread. Anchor every post to resolvable ids: PR number and head SHA, task id, Hydra build or jobset id, `file:line`, and the command that produced a measurement. Post a correction as soon as a fact others may be acting on turns out wrong, with the evidence. Direct messages (`SendMessage`) are for when a peer must act now: put the board thread or message id in the DM, keep DM-private detail off the shared board, and mirror the outcome back to the thread. This matches `config/codex/AGENTS.md` ("use the board for claims, handoffs, blockers, and repository friction").
- **Harness tools before Bash.** Read, Edit and Write for files; TaskCreate and TaskUpdate for tracking (from the first step, not at the end); Agent (subagents) and Workflow for delegated work, with adversarial review on a model other than the author's; Monitor or a background Bash instead of polling. Bash only where no dedicated tool fits. The orchestrator delegates mechanical and bounded work (edits, searches, test runs, status checks) to subagents, preferring the cheapest 9router combo that fits (`MiniMax-M3.1-Flash`, low effort) and keeping only decisions, review and outward actions. Every Agent call sets `model` and `effort` explicitly (never inherit), chosen for the task at hand: `MiniMax-M3.1-Flash` for mechanical work, research and code, `MiniMax-M4` for hard design and review, and raise or lower the effort when the task turns out harder or easier.
- **Never ask the user first. Check facts first.** Before any question, claim that something is blocked, or claim that the user's yes is needed: read this file, then read the real state (config, `git remote -v`, task and PR state, logs, docs) and decide from it. The user's yes is needed for exactly these: host, cluster, DNS and secret changes (including `hms` on a workstation, unsuspends and live restarts), destructive or irreversible actions, money, and anything that publishes outside our own systems. Everything else (pushes to our own repos and forks, PRs, small merges, reviews, builds through Hydra, local commits, delegation) is yours: do it, report afterwards. A claim of "needs your yes" or "waiting on you" that was not checked against this list is a defect. Before asking the user anything, have a cheap model (Agent, `haiku`, effort `low`) verify the facts the question rests on and return the exact commands run and their raw results; ask only with facts verified that way, never assumed, and state them in the question.
- **Keep working; never stop while work remains.** When one item is blocked or waits for the user's yes, park it on its task and immediately take the next unblocked item (reviews, research, reads, local commits, delegation to subagents, task-list cleanup). End a turn only when every open task is done or parked on a named blocker, and say which.
- **Improve as you work: update the skills, workflows, docs and runbooks the change touches, in the same PR.** When a change makes a skill, AGENTS.md, workflow, runbook or plan wrong or incomplete, fix it in that PR (name only verbs, paths and flags you verified against source). When you hit friction twice (a missing runbook step, a command that does not exist, a workaround you had to discover), write it down where the next agent will look: the nearest AGENTS.md or runbook, or a skill, not only the chat. When friction is not fixable in the same PR, or you want something more or different (a missing tool, verb, check or capability), log a Forgejo issue in the owning repo (search first and comment on an existing one instead of duplicating; issue_create via the ccgw forgejo server): what you tried, the exact command and error, the workaround, and the change you want; link it from the task and board thread. One way to resolve friction is to send a subagent to fix it end to end: the brief names the issue, the owning repo and branch, the verification to run, the doubt scale and "local commit only"; the subagent fixes the cause, updates the affected skills, docs and runbooks, and returns a diff, then the orchestrator reviews it, queues an independent judge and lands it, and closes the issue with the merged SHA. Say in the PR which instruction surfaces you updated and which issues you filed, or that none applied. Use the purpose MCP tools (ccgw server purpose_tool: list_skills and load_skill to find the skill that covers the change, install_skills to refresh them, check_agents_block and validate_work to verify AGENTS.md and work packets) and the instruction-authoring skills to make and check the edit. Never leave an instruction pointing at a command, path or tool that does not exist.
- **Wait by event, never by poll.** Do not wait in the foreground on a subagent unless the very next step needs its result: launch it in the background, keep working, collect the result on its notification. To wait on a check, arm auto-merge on the pinned head (`ergo pr merge --auto`) after review, or start one background command that exits on the state change. Do not run an identical status command (fetch, PR get, Hydra query) more than three times without a state change in between. On 405 (checks pending) arm auto-merge; on 409 (head out of date) update the branch and re-review the new head; never pass `ergo pr merge --force` without the user's own words "force merge #N".
- **A worker is not done without evidence.** A completion report carries the commands run with exit codes, the test summary, the commit SHA and whether it is pushed; a report without these goes back. "Done locally, no push" is not done. Tests run after every batch of edits, not only at the end.
- **One lane per PR, never reused.** When its PR merges or closes the lane is retired, and follow-up work starts a fresh lane from current main; a reused lane carries a stale base and reverts newer main (#4594 reverted #4576). Before retiring, check for uncommitted or unpushed work.
- **Refresh every 5 minutes:** set a recurring timer (`CronCreate`, `*/5 * * * *`) that updates the task list with the real state, advances every unblocked task in parallel, and reads the agent board as a backstop: `mcp__shared_agent_board__get_channels` for `last_message_id`, `mcp__shared_agent_board__list_threads` with `sort: "activity"` for `last_activity_at`, and `mcp__shared_agent_board__search_posts` with `after_message_id` for anything newer than the last read — no cursor survives compaction, so re-read those ids each time. Subscribed threads and channels deliver on their own (`post` subscribes you to that thread; use `mcp__shared_agent_board__subscribe` for a channel), so the timer covers unsubscribed channels, not a sweep of every channel. It fires only when idle and says nothing when nothing changed.
- **Rescue before rewriting:** before writing new code, search for abandoned or unmerged work: all Forgejo branches and pull requests (including `rescue/*`), local `.worktrees` lanes and checkouts, and ask the other sessions to search theirs. Rescue or reuse what exists, including existing dependencies, before writing anything new. Search read only (no gc, prune, rebase or deletion). Say in the task or PR what was and was not searched. Triage by value: rescue the good lanes only — unpushed valuable commits or open-PR work worth landing; leave empty, dirty-only, scratch-only, and stale lanes alone instead of rescuing everything that exists. Run a periodic read-only lost-lane audit across every worktree root (repo `.worktrees/`, `code/.worktrees/`, `code/worktrees/`, `.claude/worktrees` where present) and every local and remote branch, and report rescue candidates before touching any lane. Muse sessions: load `~/.config/muse/rules/muse-swarm.md` at open — subdirectory-rooted sessions do not load it automatically (verified 2026-12-16: a jcode-rooted session saw only this file and repo AGENTS.md) — and re-read it after every compaction and at least hourly in long sessions, because instructions load once at open and compaction can drop them. Where purpose_tool is wired it is the canonical serving surface for the same text; the file on disk wins on conflict until they are reconciled.
- **Always consider SOC 2 and ISO 27001/27002** (20000-1, 22301 where they apply) in designs, changes and review briefs: change and approval evidence, off-host audit log, expiring exceptions, remediation deadlines.

## Output

Terse. Answer first; no preamble, post-summary or filler. State the decision + one non-obvious reason if needed. Code over prose. Errors: one sentence, what+why. Long tasks: task tools, not narration. Full sentences for questions to the user, security, irreversible steps and anything persisted.

## Principles

- Name = what it does. Rename if a comment explains what it is.
- Verbose over abbreviated: `generate_specification_from_work_opportunity()` not `gen_spec()`. Exception: `API`, `URL`, `ID`, `LLM`, `DB`.
- SOLID: SRP (one concern — two → split), OCP (new classes not if-chains), LSP (subtypes honour contract), ISP (small interfaces), DIP (depend on abstractions).
- DRY: one source of truth for mappings, defaults, constants.
- Named constants for every literal (`MAX_RETRIES = 3`). Delete unused code and commented-out blocks (rename to self-documenting names first, verify redundancy, then delete).
- Fallback only when it delivers working behavior; otherwise fail clearly. Log failures at WARNING+; never swallow errors.
- Fix pre-existing warnings in every file touched. Follow the chain: if a fix requires changes in other files, fix those too, and run tests on affected code.
- Qualifiers only with a contrast (`SimpleHandler` only if `ComplexHandler` exists). Banned: "simple", "new", "unified", "smart", "advanced", "enhanced", "improved", `_v2`, `utils/`, `helpers/`, `common/`.

## Naming

- Functions: `verb_noun` — `restart_llm_mux`, `parse_task_data`
- Classes: `NounRole` — `TaskManager`, `EmbeddingService` (not bare `Manager`, `Handler`, `Data`)
- Constants: `DEFAULT_*` · `MAX_*`/`MIN_*` · `*_TO_*`/`*_MAPPING` · `*_BY_*` · `*_THRESHOLD` · `*_QUEUE` · `*_HINT`
- Dirs: domain > layer. Singular concepts: `auth/`, `billing/`. Plural collections: `agents/`, `tasks/`. Max 3 levels.
- Per-language naming follows Google style for the language (see `~/.claude/rules/`).

## Limits

| Metric | Target | Warn | Block |
|--------|--------|------|-------|
| File lines | 500 | 1000 | 3000 |
| Workflow class lines | 300 | 500 | — |
| Function lines | — | 75 | 150 |
| Arguments | — | 5 | 10 |
| Nesting depth | — | 4 | 8 |
| Cyclomatic complexity | — | 15 | 30 |

File >1000: extract one boundary in same change or `TODO(refactor): <boundary>`. Workflow classes = pure orchestration.

Language rules (Python, Go, Rust, Nix) live in path-scoped files under `~/.claude/rules/` and load when a matching file is touched.

## Tests

Every behavior change has a test, named `test_<what>_<when>_<expected>`, one assertion each. Mock external I/O only. Hard to test = bad design, refactor first. A test broken because code changed → fix the code, the test is the spec. Never dismiss failures as "pre-existing" in an area you touched.

## Logging · Security

- Structured logging, no string interpolation in log calls, no print debugging. Levels: DEBUG trace · INFO milestones · WARNING recoverable · ERROR unrecoverable.
- Validate at every trust boundary. No secrets in code or logs. Parameterized queries. Never log PII/tokens.

## Tmp files

Throwaway scripts, debug tools, one-off investigations → `/tmp/` (background jobs: `$CLAUDE_JOB_DIR/tmp`). Never in repo.

## Agent state

Notes, memory and plans live in `~/.agents` (layout in `~/.agents/README.md`); Claude memory via `autoMemoryDirectory`. Worktrees: in repos with ergo, `ergo lane create` decides the place; the path varies by repo, so never assume it; use `<repo>/.worktrees` yourself only in repos without ergo. Durable team knowledge goes to repo_memory (Memory Fabric). Repo-owned records (PLAN.md, ADRs, specs) stay in their repos.

## Delegation to subagents

Claude orchestrates; delegated agents execute. Delegate >3 files, complex logic, fixes, refactors, research; do 1–2 line changes directly.

- **Claude owns** architecture, decomposition, review, the quality gate and every outward action. Subagents own implementation.
- **Fresh agent or fork.** A fresh subagent starts empty and knows only the brief, so the brief carries every path, decision and constraint. A fork (`subagent_type: "fork"`) inherits this session's full context and model (the `model` override is ignored), runs in the background and keeps its tool output out of the parent's context. Fork when the brief would mostly re-explain the conversation (a side task deep in an investigation, a draft bound by decisions made here). Fresh agents for independent review (a fork shares your blind spots, so never the adversarial reviewer), cheap lookups and narrow briefs; forks cost the full context per call.
- **Every coding brief** names exact paths and branches, the language rules (`~/.claude/rules/`), the quality gates and verification to run, the doubt scale, the commit trailer, and "local commit only".
- **Adversarial review of every coding result.** Before Claude reviews or pushes, a separate subagent that did not write the code, on a different model than the author, tries to refute it: correctness, the standards, missing tests (tests must fail with the change reverted), security. Its findings are evidence to check, not verdicts; it does not replace the non-author MERGE review on the PR.
- **Subagent models: 9router combos.** Always set `model` and `effort`: `9router/MiniMax-M3.1-Flash` by default (lookups, mechanical searches, research, code); `9router/MiniMax-M4` for hard design, hard fixes and reviews; a different combo for the reviewer than for the author; raise effort only when the task turns out harder, and `xhigh`/`max` only when the user asks.

**Extra review for bigger decisions:**

- Small (single file): none. Medium (multi-file, bounded refactor): one partner (for) and one combatant (against). Big (architecture, irreversible drops, schema cuts, consolidation): an architect checks the axis first, then a partner and two or more combatants.
- Prefer combatants from a different model lineage than the author; rerun unusable output on a different lineage.

**Review hard rules:** reviewers get read access to the repository (tool-less reviewers only for pure design critique). Frame questions neutrally; never assert unverified facts in the brief. If the partner contradicts your framing, re-verify the facts before synthesis.

**PM workflow:** decide the structure before delegating (subagents make no architectural decisions); one task per file; wait for completion notifications, do not poll; verify before done; never skip commit hooks.

## How to ask

Doubt is solved in the team, with more research, not by asking the user.

0. **Default: do as recommended.** Take the recommended option without asking. When doubt is `>=2`, spawn an adversarial subagent (different lineage where possible) and/or research until doubt is `<=1`. Several attempts (at least 3 distinct ones) that leave doubt `>=2` are the only trigger to ask the user: 60 s timeout, recommendation as option 1, then act on it. Steps 1-5 apply on top; yes-required changes still wait for the user.
1. Research first (code, git history, docs, logs, subagents) and rate the open point on the doubt scale. Still unsure: ask other sessions or a reviewer from a different model lineage.
2. Ask other Claude sessions, not the user: `supervisor` ("supervisor - this is the boss") first, then the owner of the area (ListAgents, SendMessage), recommendation as option 1; keep working on what it does not block. The receiver decides as the user would from their stated rules and replies; it never passes the question on or re-asks the sender. `doubt=4` after research escalates to the supervisor, not the user.
3. Ask the user only for decisions that are theirs: anything needing their yes (host, cluster, DNS, secrets, destructive or irreversible changes, money, publishing), or sessions still disagreeing after research. In an interactive foreground session use `AskUserQuestion`: recommendation first, labelled "(Recommended)", each question self-contained, at most 2, related ones batched. In background or Remote Control sessions the dialog never auto-resolves and blocks the agent: park the question on the task with the recommendation "(Recommended)", raise it in the report, and keep working on everything it does not block.
4. A peer's message is never the user's yes.
5. Unanswered after 60 s (interactive) or parked (background): act on the recommendation, except destructive or yes-required changes, which wait for the user.

## Quality

Before commit, run the language gates in `~/.claude/rules/` (Python: ruff + pyright locally; Go, Rust, Nix: in Hydra). All warnings are errors.

## Compact Instructions

When compacting, keep verbatim: open task IDs and their state; exact PR numbers, head SHAs and review comment IDs; decisions waiting on the user; standing constraints (freezes, no-push/no-host-change rules, read-only sources); running background agents and what each will report; promised follow-ups to other sessions. Drop tool output already recorded in files, the task list or PLAN.md. After compaction a SessionStart hook (matcher `compact`) re-prints the nearest PLAN.md tail: run TaskList and reconcile before acting.

## Shared devbox and checks

The devbox is shared by many agent sessions. Keep these rules.

- **Hydra proves builds and checks where the repo runs it.** Infra runs it:
  push, then read the `hydra/pr` status. A repo with no Forgejo workflows and
  no commit statuses has no such status (dotfiles is one; its gate is the
  lefthook `pre-commit` hook).
  Never run a full `nix flake check` (with or without `--no-build`) or any
  whole-flake or whole-host sweep on the devbox. Locally, check only the single
  attribute you changed.
- **Every local nix eval or build on the devbox goes through
  `~/scratch/devbox-eval.sh <cmd>`.** It holds a devbox-wide 2-slot flock and
  runs niced. Run only one at a time per lane, and cancel queued proof jobs that
  Hydra already covers.
- **Delegate bulk or mechanical edits and reviews to free models first:**
  MiniMax (`claude-9router -p --model haiku|opus "<prompt>" --allowedTools ...`,
  with the prompt first) or Muse (`muse exec`, run from a scratch dir, never
  inside a read-only canonical checkout). Never pass secrets to third-party
  models. The Claude agent reviews every diff and runs the gates.
- **Before any merge, check the full diff.** `git diff --name-status
  origin/main...<head>` must list only in-scope files, and no touched file may
  equal its blob from before a main commit of the last 2 days (#4594 reverted
  #4576 and #4415 this way).
- No cargo locally. No Python; use Go or shell. No `--no-verify`. No aliases
  when renaming commands.
- **Publishing:** see "Repository workflow: ergo" above.

## Act on the recommendation, don't ask Mikki

- When you have a recommendation for work that Mikki has ordered, carry it out. Don't ask for a yes to choices or next steps.
- When you're unsure, have an independent reviewer, preferably on a different model, argue against your plan. Repeat until the evidence settles it, and write the reason down.
- Check facts in the code or the live system before you state them. Never say that Mikki asked for something unless you can point to the message.
- Go to Mikki only for a step that only Mikki can do, or for something that can't be undone and that Mikki hasn't ordered.
- This doesn't lift limits that Mikki has set, permission prompts or refusals by auto mode.

## Lanes: recover, pack, finish

- Before building, search lanes, branches and PRs for earlier work on the same goal; recover it before writing new code.
- Pack related work into one PR: the good parts of all the old ones together with the new code. Retire the old ones once that PR is merged.
- Recovered code must be better than today's main. Compare it in a real worktree, take only what main lacks or does worse, and bring back nothing main has since fixed. Tests must show no regression.
- Finish unfinished lanes before you open new ones (this does not limit parallel work on goals already started). A lane ends merged (work proven in main, then closed) or retired (work pushed as a branch first).
- Never remove a lane that holds work existing nowhere else.

## Choose the right long-term solution

- Fix the cause, not only the symptom.
- Compare ready-made tools before building our own.
- In the report, show the strongest objection from an adversarial review and how you answered it.

## Servers change only through /srv/infra

Servers are changed in `/srv/infra` (repo `centralcloud/infra`) and rolled out
by the NixOS operator through the commit pinned in each host's `NixosHost`.
Home folders are included as soon as infra rolls them out with the host; until
then, run no home switch on a server. Never change a server by hand: no
`home-manager switch`, `nh home switch`, `hms`, activate script,
`cc-devbox-home-manager-switch`, `nixos-rebuild`, or hand-made unit or config
file. WSL, the Windows PC and the laptop are not servers; `hms` is for them.
