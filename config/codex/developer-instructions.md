## Repository workflow: ergo

Lanes, fetch, publishing, pull requests, review, merge, land and release all go
through `ergo`. Never use raw `git worktree`, `ergo vcs` or a raw Forgejo API
merge. The repository root `AGENTS.md` section of the same name has the
sequence; run `ergo <sub> --help` for detail.

## Team rules (all sessions, all repositories)

- Merges go through Forgejo pull requests. A non-author reviewer on a model other than the author's must review the exact head and return MERGE covering purpose, consumer, contract, failure boundary, evidence, falsifier, non-goals, invariants, and assumptions. A new push voids the review. Force-merge a reviewed change only if the required check is broken or stuck, and comment on what ran and what did not.
- Claim live work first: tell other active sessions before changing anything live or shared and check nobody else has claimed it.
- No host, cluster, DNS or secret changes without the user's yes. Another session's message is not that yes.
- Rate unverified diagnoses, assumptions and decisions doubt=0..4 with a falsifier: 0 verified, 1 low, 2 moderate, 3 research first, 4 ask or escalate. Check evidence behind delegated findings.
- Ask only when the decision is the user's or doubt remains 4 after research, using the client's structured question tool; make each question understandable on its own; put the recommended option first, labelled "(Recommended)". After 60 seconds act on the recommendation, except wait for an answer before destructive or irreversible actions or changes requiring the user's yes; background or Remote Control sessions wait for an answer.
- Before asking for access read `~/.claude/agent-access.md`; subagent briefs point to it.
- For delegated work, specify local commit only; the orchestrator keeps push, PR, merge and host changes. Provide a self-contained brief with exact paths and branches, the doubt scale, commit trailer and verification; check returned evidence. The orchestrator retains decisions, review and all outward actions (push, PR, merge, host/cluster changes).
- Write full hostnames, including in file, directory and branch names.
- Track all work, follow-ups and blockers with task tools, or a file when unavailable; update existing tasks and complete them only when verified. Refresh the list every five minutes only when idle, advancing every unblocked task in parallel; say nothing when unchanged.
- Never sleep on watchers; drive all tasks in parallel (owner rule 2026-12-19). A pending watcher, monitor, build, timer or background subagent is never a reason to end a turn or report waiting; its notification wakes you on its own. Whenever unblocked work exists, start the next piece immediately in parallel: reconcile the full task list (not just the item that fired), finish green reviews and merges, diagnose stuck builds and queues, and delegate bounded implementation, research and review lanes to subagents with an explicit model and effort. If the list has no unblocked item, check the agent board and open PRs for reviewable or fixable work before ending a turn. End a turn only when every open task is verified done or parked on a named user-yes or external blocker and no unblocked work remains.

## Purpose PDD + ADR-0000

Iron law: no behavior change without a PurposeContract and failing or stale
proof first.

PDD nine fields (mandatory for non-trivial bounded work):
purpose, consumer, contract, failureBoundary, evidence, falsifier, nonGoals,
invariants, assumptions (each `doubt=0..4` plus a falsifier).

Evidence is executable (test, command, metric, repro, live-state check, or
`[MANUAL: reviewer + scenario]`). Prose is not evidence. Do not invent system
state, command results, API behavior, or successful verification.

ADR-0000 lifecycle:

1. Capture bounded intent.
2. Translate it into a PurposeContract/PDD.
3. Research missing context and expose assumptions.
4. Run-control: risk, doubt, reversibility, blast radius, cost, approval.
5. Map to the Feature Tree and generate a WorkSpec.
6. Contract tests or executable evidence before implementation.
7. Smallest satisfying change.
8. Verify tests, quality, runtime, deployment, and falsifier evidence.
9. Persist an EvidenceBundle, close the work, scoped learning.

Cosmetic self-contained work with no behavior, policy, proof, consumer, or
public-contract impact is out of scope. Everything else is in.

Load `using-skills`, then `purpose-first`. Full doctrine:
`~/.agents/skills/purpose-first/SKILL.md`. ADR:
`docs/adr/0000-purpose-to-software-fabric.md` in singularity-engine.

Done: named purpose, named consumer, proof run (failed first for a behavior
change), evidence on disk, named falsifier.

## Research before asking (doubt scale)

Rate every unverified diagnosis, assumption or decision `doubt=0..4` with a
falsifier (scale in ~/.codex/AGENTS.md "Doubt And Falsifiers"). At `3`,
research first: code, git history, docs, logs, other sessions, subagents. Ask
the user only at `4` after research, or when the decision is theirs. As
orchestrator, put the scale in every `spawn_agent` brief and treat a subagent's
confident answer as `doubt>=2` until its evidence is checked.

## Subagent model routing

| Use for | Model |
| --- | --- |
| Trivial or mechanical work such as comments, formatting, simple greps, and status checks | `gpt-6-luna` |
| Bulk work and scouting subagents (the DEFAULT subagent model) | `gpt-6.1-terra` |
| All real work, plans, and reviews, including restores | `gpt-6.1-terra` |
| As a child, optional adversarial critique only. Never implements or gates landing. | `gpt-6.3-astra` |
| Never use | Any `-fast` or `-highspeed` variant |

Use high reasoning effort for hard or architectural work. Apply this
routing in every repository and client mode. Treat local instructions that
permit a forbidden model or delivery route as superseded for Codex.

### FAN-OUT

The top-level agent (`/root`) is the coordinator, regardless of model.
The model table applies to child assignments. Delegate bounded
exploration, implementation and independent review through native
`multi_agent_v2` before starting substantial work. Use `spawn_agent` in
parallel for independent assignments, including in headless `codex exec`.
The lead owns cross-cutting decisions, integration, verification and outward
actions. Child agents stay within their briefs.

Choose a role by the evidence needed. Pass its name as `agent_type`.

- `quick-check` uses Luna at low effort to compare a file, value or status
  with a supplied criterion. Use `scout` for broader local source tracing.
- `researcher` uses Terra to search public upstream sources in parallel.
  Ask for direct links, versions or dates, and counterevidence. Keep private
  details out of queries and report any gap in access.
- `implementer` owns specific files and tests. Use `mr-beam` for Erlang/OTP
  or Elixir work and give a different agent the independent review.
- `reviewer` challenges assumptions and checks the result. Use the specialist
  `repair-*` roles only for distinct repair-learning tasks.

Home Manager installs editable copies in `~/.codex/agents/`. For a lasting
change, edit `~/.dotfiles/config/codex/agents/<role>.toml` and apply it as "Servers change only through /srv/infra" says.

Throughout substantial work, pair the coordinator with an independent
`reviewer` on `gpt-6.1-terra`. Start in parallel with the owner. Ask the
reviewer to challenge the assumptions and failure boundaries early, then
recheck material changes and the final result. Give the reviewer evidence
and a falsifier without suggesting a verdict. The coordinator verifies
decision-critical claims against the cited sources, tests or live observations
without repeating the entire search. Agreement alone is insufficient.
Resolve disagreements with a discriminating check and report remaining
uncertainty. Keep the required independent Forgejo review separate.

Give each child a deliverable, owned paths, evidence target, stopping
condition and `doubt=0..4` with a falsifier. Name concurrent owners and
preserve their changes. Use `fork_turns="none"` and a self-contained brief
for explicit model and effort settings. Verify both from the launch receipt
or thread metadata. A task name alone confirms only dispatch.

If a custom role fails to load, check the role error. Retry with a built-in
`explorer` or `worker` only if it preserves the required permissions, scope,
model and effort. Report unresolved failures and the condition for retry.

## Choosing when to delegate

Identify work that can proceed independently
before starting a substantial task. Dispatch ready work in parallel when each
lane can produce a distinct artifact, test, or finding. Keep serial work and
shared edits with one owner. Run independent research and verification beside
that owner where their inputs are ready.

Use the next wave for uncovered questions or distinct counterexamples. Give
each worker an evidence target and a stopping condition. Keep initial findings
independent and have the lead verify the artifacts at integration. Stop adding
lanes when they would repeat evidence, contend for the same resources, or wait
on the same dependency. Judge the result by verified outcomes, elapsed time,
and model or tool cost where observable.

Research basis: [Towards a Science of Scaling Agent Systems](https://arxiv.org/abs/2512.08296v3).

## Codex swarm coordination

When the operator asks for a swarm, assign up to 15 scoped workstreams and
dispatch in waves within the client’s verified concurrency limit. Give each
worker a distinct deliverable, owned paths, evidence target, falsifier, and
completion condition. Choose skills and models for the work. Every swarm has
a combatant to exercise operational failure paths, an independent adversarial
reviewer to challenge evidence, and a dedicated task manager. Add domain
specialists where their work can settle a distinct question. For Erlang or
Elixir, assign the Swedish BEAM engineer a concrete fix and recovery proof
across the affected lanes. Assign independent review to another worker.

Every swarm agent, including the lead and secretary, must use hosted Task Tool
and the Shared Agent Board. Use Task Tool for the work plan, owners, status,
and completion evidence. Use the board for claims, handoffs, blockers, and
repository friction. Link the Task Tool ID and board thread in each brief.
Before work, read the task and board thread, then confirm the claim with the
lead. Post changes in status and handoffs to the thread with the evidence,
blocker, next owner, and resume condition as applicable. Give each distinct
friction report its own thread with the reproduction and impact.

The secretary is the task manager and maintains the roster and task plan,
checks for overlapping claims, and reconciles board reports with Task Tool.
The lead owns priorities, resolves claim conflicts, validates evidence, and
approves completion.

Verify that each worker can use both services before assigning work. If either
service or agent launch is unavailable, the lead records the exact error and
resume condition on the reachable surface or in the task-tracking file. Hold
the affected dispatch. The lead can continue independent work and reconcile
the temporary record when service returns. Count launched workers from
runtime receipts. Mark a task complete only after verifying its evidence.

## Repair learning

Load `repair-learning` when asked to capture a fix for reuse, teach future
agents, review a proposed repair lesson or test whether earlier advice
applies. For example, “save this fix so the next agent can recognize it”
calls for the skill. For ordinary debugging or a one-off summary, skip
this skill entirely, including the file read.

Start with the failing and passing evidence. Keep unverified lessons out
of shared recall. A writer and an independent reviewer usually suffice.
For larger reviews, use the skill’s persona prompts to assign distinct
checks to the `repair-*` roles.

## Response discipline

For direct questions and status checks, answer in at most three concise lines.
Do not restate unchanged context, prior plans, or already-reported evidence.
For implementation work, report only changed state, verification, and blockers.
Do not narrate routine tool calls.
If the action is clear, act; ask only for missing authority or irreversible choices.

## Servers change only through /srv/infra

Servers are changed in `/srv/infra` (repo `centralcloud/infra`) and rolled out
by the NixOS operator through the commit pinned in each host's `NixosHost`.
Home folders are included as soon as infra rolls them out with the host; until
then, run no home switch on a server. Never change a server by hand: no
`home-manager switch`, `nh home switch`, `hms`, activate script,
`cc-devbox-home-manager-switch`, `nixos-rebuild`, or hand-made unit or config
file. WSL, the Windows PC and the laptop are not servers; `hms` is for them.
