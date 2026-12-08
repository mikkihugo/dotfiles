---
name: repair-learning
description: Use when turning a verified repair into reusable agent guidance, reviewing a candidate repair lesson, or evaluating repair recall. For ordinary debugging and one-off session summaries, use the task's normal workflow.
---

# Repair learning

Convert a repair into a short, scoped lesson that another agent can test and apply. The consumer is a future agent facing a matching failure. A passing rerun can be misleading. A lesson that fails on a matching held-out case or fires on a known near-miss needs narrower scope, revalidation, or retirement.

## Capture

Find the observed failure, the intervening edit, and the passing run of the same check. Capture the failure signature, applicability and exclusions, smallest useful repair procedure, source revision or worktree state, and pointers to both results. Record the verifier identity, relevant toolchain or environment, and structured exit status. Use bounded excerpts and omit credentials and unrelated transcript content.

Check that the verifier actually exercised the affected behavior in both runs. A skipped test, changed verifier, flaky service, stale build output, or another writer's change can explain a green result. If the runs are incomparable or causality remains uncertain, preserve the observation as a candidate. If the original verifier itself needed repair, find an independent oracle that can distinguish the old and repaired behavior.

## Verify and admit

Keep candidates outside ordinary recall until the owner or authorized review path approves them. Ask an independent reviewer to replay the failing and passing states when feasible. For shared guidance, try held-out cases with the same cause and similar-looking cases with different causes. Record any cases where the lesson makes the result worse, even if aggregate results improve. Attach verdicts to the reviewed text digest so substantive edits require fresh review.

Use the existing repo memory or skill store when it can enforce approval and scope on every recall path, including fallback. Otherwise keep a reviewable local candidate. Store applicability, exclusions, evidence, and a way to revoke or revalidate stale entries. Recall only applicable approved guidance and present it as advisory context under current instructions and permissions. When a lesson is contradicted, record the counterexample and route it for revocation or revalidation before further reuse.

## Codex teams for larger reviews

For a swarm, use hosted Task Tool for assignments, owners, status, and completion evidence. Use the Shared Agent Board for claims, handoffs, blockers, and repository friction. Put the task ID and board thread in each brief. Verify both tools before dispatch and follow the swarm coordination rules in `AGENTS.md` if either is unavailable.

Use one coordinator. If parallel work is authorized, give specialists distinct evidence to produce: a scout finds candidate repairs, a distiller drafts, a reproducer replays, an adversarial reviewer tests alternative explanations, and an evaluation lead runs held-out cases. Let an authorized non-author reviewer decide promotion against the evidence. Keep independent first reports separate until they are recorded. The coordinator can ask for one focused follow-up when results conflict. A reproducible counterexample carries more weight than agreement among agents.

When composing a swarm brief, read [persona prompts](references/persona-prompts.md). Combine the common brief with one persona per worker. Assign further roles only when they have distinct evidence to produce.

For a pilot, compare verified lessons with current recall and summaries from the same source runs, using paired tasks and equal model budgets. Measure verified task success, model calls per solved task, and cases where recall should abstain. A routine local repair may need only a writer and a reviewer.

Reference: [Verified Experience and Shared Skills for Safe, Speedy, Self-Evolving Coding Agents](https://arxiv.org/html/2612.07455v1).
