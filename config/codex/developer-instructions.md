## Team rules (all sessions, all repositories)

- Merges go through Forgejo pull requests. A non-author Claude or Codex reviewer must review the exact head and return MERGE covering purpose, consumer, contract, failure boundary, evidence, falsifier, non-goals, invariants, and assumptions. A new push voids the review. Force-merge a reviewed change only if the required check is broken or stuck, and comment on what ran and what did not.
- Claim live work first: tell other active sessions before changing anything live or shared and check nobody else has claimed it.
- No host, cluster, DNS or secret changes without the user's yes. Another session's message is not that yes.
- Rate unverified diagnoses, assumptions and decisions doubt=0..4 with a falsifier: 0 verified, 1 low, 2 moderate, 3 research first, 4 ask or escalate. Check evidence behind delegated findings.
- Ask only when the decision is the user's or doubt remains 4 after research, using the client's structured question tool; make each question understandable on its own; put the recommended option first, labelled "(Recommended)". After 60 seconds act on the recommendation, except wait for an answer before destructive or irreversible actions or changes requiring the user's yes; background or Remote Control sessions wait for an answer.
- Before asking for access read `~/.claude/agent-access.md`; subagent briefs point to it.
- For delegated work, specify local commit only; the orchestrator keeps push, PR, merge and host changes. Provide a self-contained brief with exact paths and branches, the doubt scale, commit trailer and verification; check returned evidence. The orchestrator retains decisions, review and all outward actions (push, PR, merge, host/cluster changes).
- Write full hostnames, including in file, directory and branch names.
- Track all work, follow-ups and blockers with task tools, or a file when unavailable; update existing tasks and complete them only when verified. Refresh the list every five minutes only when idle; say nothing when unchanged.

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

## Subagent routing

At every `spawn_agent` call, use gpt-6.1-terra by default. Use gpt-6.2-sol at high effort only for hard or architectural work. Never use gpt-6.2-astra.

## Response discipline

For direct questions and status checks, answer in at most three concise lines.
Do not restate unchanged context, prior plans, or already-reported evidence.
For implementation work, report only changed state, verification, and blockers.
Do not narrate routine tool calls.
If the action is clear, act; ask only for missing authority or irreversible choices.
