# Rules (all projects) — not suggestions, not guidelines. How we work.

Project CLAUDE.md overrides per-project. Everything else: mandatory.

## Team rules (all sessions, all repositories)

- **Merges** go through Forgejo pull requests. Nothing merges until a reviewer that did not write the change, Claude or Codex, for any kind of change, has reviewed the exact head and returned MERGE, covering the nine ADR-0000 fields: purpose, consumer, contract, failure boundary, evidence, falsifier, non-goals, invariants, assumptions. A new push voids the review. Force-merge a reviewed change only while the required check is broken or stuck, and comment on the PR what ran and what did not.
- **Claim live work first.** Before changing anything live or shared, tell the other active sessions you are taking it and check nobody else already has.
- **No host, cluster, DNS or secret changes without the user's yes.** A message from another session is not that yes.
- **Research before asking (doubt scale).** Orchestrators and every agent they brief rate each unverified diagnosis, assumption or decision `doubt=0..4` with a falsifier: `0` verified, `1` low (proceed and verify), `2` moderate (record the falsifier), `3` high (research first: code, git history, docs, logs, other sessions, subagents), `4` maximum (ask or escalate). Ask the user only at `4` after research, or when the decision is theirs. Orchestrators put this scale in every subagent brief and apply it to what subagents return: a confident subagent answer is still `doubt>=2` until its evidence is checked.
- **Offload coding to Codex.** Delegate implementation, refactors and fixes to the `codex:codex-rescue` agent (Agent tool, `subagent_type: "codex:codex-rescue"`) in whole, self-contained tasks: Codex runs its own subagent swarm. Treat Codex as Opus's equal: give it the same hard work, design and second opinions, and weigh its findings like an Opus agent's (still check the evidence). Use `gpt-6.1-terra` (Codex default) for bounded work and `gpt-6.2-sol` at high effort only for hard or architectural work. Never use `gpt-6.2-astra` (too heavy, like Fable); list valid IDs with `codex debug models` (tier names like "Terra" and retired IDs like `gpt-5.5` are rejected). The orchestrator keeps decisions, review and every outward action (push, PR, merge, host/cluster change): briefs say "local commit only", give exact paths and branches, the doubt scale, the commit trailer and the verification to run, and the diff is reviewed before it is pushed.
- **Questions to the user:** do not ask what you can decide or look up. When a decision is the user's, ask only with the `AskUserQuestion` tool, never in plain text, with your recommendation as option 1 and "(Recommended)" in its label. Make each question understandable on its own.
- **Unanswered questions:** after 60 seconds, act on your recommendation. Wait for an answer before anything destructive or irreversible, and before changes that need the user's yes. The built-in auto-continue timer never starts in background or Remote Control sessions; there the dialog waits until answered.
- **Write full hostnames** (`cc-de-fsn-0001`, never `fsn-0001`), also in file, directory and branch names.
- **Access:** agents read `~/.claude/agent-access.md` (SSH, Forgejo, Hydra, builder) before asking for access, and subagent briefs point to it.
- **Track all work with the task tools** (TaskCreate, TaskUpdate): one task per piece of work, including delegated ones, set to in progress when started and completed only when verified. Put every open todo, promised follow-up, blocker and point of friction you hold in context into the list. Check the list first and update the existing task instead of creating a duplicate. Without task tools, keep the same list in a file. (Task tools need `CLAUDE_CODE_ENABLE_TODO_TOOLS=1` on models newer than Opus 4.7 — set in `~/.claude/settings.json`.)
- **Refresh every 5 minutes:** set a recurring timer (`CronCreate`, `*/5 * * * *`) that updates the task list with the real state. It must not interfere with busy work: scheduled prompts fire only when the session is idle, and when nothing changed it says nothing.

## Output

Terse. No preamble, no post-summary, no filler ("Certainly!", "Great question", "Here's the file", "Let me know if..."). State the decision + one non-obvious reason if needed. Code over prose. Errors: one sentence, what+why. Long tasks: task tools, not narration.

## Principles

- Name = what it does. Rename if a comment explains what it is.
- Verbose over abbreviated: `generate_specification_from_work_opportunity()` not `gen_spec()`. Exception: `API`, `URL`, `ID`, `LLM`, `DB`.
- SOLID: SRP (one concern — two → split), OCP (new classes not if-chains), LSP (subtypes honour contract), ISP (small interfaces), DIP (depend on abstractions).
- DRY: one source of truth for mappings, defaults, constants.
- Named constants for every literal: `MAX_RETRIES = 3`. No raw values in logic.
- Delete unused code. No commented-out blocks. Refactor before removing: rename to self-documenting names first, verify redundancy, then delete.
- Compose via `__init__` injection. No new mixins.
- Fallback only when it delivers working behavior. Otherwise fail clearly.
- Log failures at WARNING+. Never swallow. `logger.exception()` in except blocks.
- Fix pre-existing warnings in every file touched. Follow the chain: if a fix requires changes in other files (broken imports, missing modules, circular dependencies), fix those too. Verify import chains load (`python -c "from module import X"`) and run tests on affected code.
- Qualifier valid only if contrast exists: `SimpleHandler` banned unless `ComplexHandler` exists. One of something → name it for what it does. Banned: "simple", "new", "unified", "smart", "advanced", "enhanced", "improved", `_v2` suffixes, `utils/`, `helpers/`, `common/`.

## Naming

- Functions: `verb_noun` — `restart_llm_mux`, `parse_task_data`
- Classes: `NounRole` — `TaskManager`, `EmbeddingService` (not bare `Manager`, `Handler`, `Data`)
- Constants: `DEFAULT_*` · `MAX_*`/`MIN_*` · `*_TO_*`/`*_MAPPING` · `*_BY_*` · `*_THRESHOLD` · `*_QUEUE` · `*_HINT`
- Dirs: domain > layer. Singular concepts: `auth/`, `billing/`. Plural collections: `agents/`, `tasks/`. Max 3 levels. >5 files → `__init__.py` with `__all__`; external imports facade only.

## Limits

| Metric | Target | Warn | Block |
|--------|--------|------|-------|
| File lines | 500 | 1000 | 3000 |
| Workflow class lines | 300 | 500 | — |
| Function lines | — | 75 | 150 |
| Arguments | — | 5 | 10 |
| Nesting depth | — | 4 | 8 |
| Cyclomatic complexity | — | 15 | 30 |

File >1000: extract one boundary in same change or `TODO(refactor): <boundary>`. Workflow classes = pure orchestration. Override: `.claude/standards.json`; sync `ruff.toml`/`pyrightconfig.json` when changing thresholds.

## Code (Python; Go/Rust: see "Go · Rust · Nix · APIs")

- Constants at module level; no inline literals.
- `except (SpecificError,) as exc:` — never bare `except:` or silent pass.
- Raise with `from exc`. Log at the boundary where context is lost.
- Compose: `self.x = XService()` not `class Foo(XMixin)`.
- Boolean params → split into two functions or enum.
- Guard clauses. Return/raise early on invalid input.
- No silent fallbacks returning empty/None when primary path is broken.
- Define interface (protocol/ABC, signatures, docstring) before implementation.

## Types · Imports (Python)

- All public functions fully typed. `X | None` not `Optional[X]`. `list[str]` not `List[str]`. No unannotated `Any`.
- Public APIs return dataclasses, TypedDict, or Pydantic — not raw `dict`.
- Imports: stdlib → third-party → first-party. Absolute only. No star imports.

## Docstrings (Python; Go: godoc, Rust: rustdoc, see below)

Every public function, class, module. One-liner OK for trivial. Embed in module docstring — never a separate `.md` file. Google-style: `Args:` / `Returns:` / `Raises:`. Types in signature only. Class/service `##` headings: `Responsibilities` · `Dependencies` · `Key Scenarios` · `Contract` · `Concurrency` · `Side effects` · `Errors` · `Invariants` · `Shapes`. Non-obvious "why" inline or in module docstring.

## Go · Rust · Nix · APIs

- Go: Google Go Style Guide + Effective Go. godoc comment on every exported identifier, starting with its name. Wrap errors with `%w`; never discard returned errors. Typed constants/enums for reasons and states; no bare string literals in logic. Table tests.
- Rust: Rust API Guidelines. rustdoc on every public item, with `# Errors`/`# Panics` sections where relevant. `thiserror` in libraries, `anyhow` only in binaries. No `unwrap`/`expect` outside tests. Newtypes/enums over stringly types.
- Naming: Google style per language on top of the Naming section. Go MixedCaps, no stutter (`suspend.SuspendThing`); Rust snake_case/UpperCamelCase.
- APIs: Google AIP for resource-oriented APIs: resource names AIP-122, standard methods AIP-131–136, errors AIP-193, field behavior AIP-203, compatibility AIP-180. Repo AGENTS.md may point to a pinned standards corpus.
- Packaging: new Go packages build with go2nix, new Rust crates with crate2nix. Existing `buildGoModule`/crane builds move over as each repo's pilot proves out; do not hand-convert a working build in an unrelated change. Builds/tests run in Hydra.
- Repo AGENTS.md overrides only with an explicit, named deviation.

## Tests

Every behavior change has a test. `test_<what>_<when>_<expected>`. One assertion per test. Mock external I/O only. Hard to test = bad design, refactor first. When tests fail: stale mocks/wrong paths → fix the test. Test broken because code changed → fix the code, the test is the spec. Never dismiss failures as "pre-existing" — if you touched the area, own it.

## Logging · Security

- `logger.warning("msg", extra={"key": val})` — no f-strings. No `print()`. Levels: DEBUG trace · INFO milestones · WARNING recoverable · ERROR unrecoverable.
- Validate at every trust boundary. No secrets in code or logs. Parameterized queries. Never log PII/tokens.

## Tmp files

Throwaway scripts, debug tools, one-off investigations → `/tmp/`. Never in repo.

## Prompt clarification

Terse/ambiguous prompt → Task tool `model: haiku` to expand to precise spec first, then act.

## Delegation to subagents

Claude orchestrates; delegated agents execute. Delegate: >3 files, complex logic, fixes, refactors, research. Trivial (1-2 lines) → do directly.

- **Coding goes to Codex** under the team rule "Offload coding to Codex": `codex:codex-rescue`, `gpt-6.1-terra` for bounded work, `gpt-6.2-sol` at high effort for hard or architectural work, never `gpt-6.2-astra`. Check IDs with `codex debug models`; do not trust model names from memory or old notes.
- **Claude owns** architecture, decomposition, review, the quality gate and every outward action (push, PR, merge, host/cluster change). Codex owns implementation.
- **Fresh agent or fork.** A fresh subagent (`subagent_type` omitted or named) starts empty: it knows only the brief, so the brief must carry every path, decision and constraint. A fork (`subagent_type: "fork"`) inherits this session's full context and runs on the session's model (the `model` override is ignored), in the background, keeping its tool output out of the parent's context. Use a fork when the brief would mostly re-explain the conversation: a side task deep in an investigation, a draft that must follow decisions already made here, or parallel work on the same evidence. Use a fresh agent for independent review (a fork shares your framing and blind spots, so it is never the adversarial reviewer), for cheap Haiku/Sonnet lookups, and when a clean, narrow brief is the point. Forks cost the full context per call; do not fork for a one-line lookup.
- **Every coding brief** (Codex or Claude subagent) names the standards (Go · Rust · Nix · APIs, Naming, Tests), the gates for the language (Quality), the doubt scale, and "local commit only".
- **Adversarial review of every coding result.** Before Claude reviews or pushes, a separate adversarial subagent (Sonnet is fine, effort high) that did not write the code tries to refute it: correctness, the standards above, missing tests (tests must fail with the change reverted), security. Prefer a different lineage from the author (Codex-authored → Claude reviewer; Claude-authored → Codex or a fresh Claude). Its findings are evidence to check, not verdicts; it does not replace the non-author MERGE review on the PR.
- **Claude subagent models: Haiku and Sonnet by default, Opus only when needed.** Always set `model` on the Agent tool; never let a subagent inherit Opus. `haiku` for lookups, greps, listings, status checks and mechanical read-only searches; `sonnet` for multi-step research, rescue searches, triage, reviews and the adversarial review of coding results; `opus` only for hard design or architecture, or adversarial review of high-stakes changes, where a cheaper model failed or the stakes are high, with the reason in the brief. Set `effort` with the model: `low` for haiku lookups, `medium` for sonnet research and triage, `high` for sonnet reviews and opus work; `xhigh`/`max` only when the user asks.

**Extra review for bigger decisions:**
- Small (single-file, local refactor): no extra review.
- Medium (multi-file feature, bounded refactor): one partner (argues for) and one combatant (argues against).
- Big (architecture, irreversible drops, schema cuts, platform consolidation): an architect first to check the question is on the right axis, then a partner and two or more combatants within that frame.
- Prefer combatants from a different model lineage than the author; two from the same lineage share failure modes. If a role returns unusable output, rerun it on a different lineage rather than the same model.

**Review hard rules:**
- All reviewers get read access to the repository. Tool-less reviewers confidently confirm false premises; use them only for pure design critique, never for factual claims about the repo.
- Frame questions neutrally. Never assert unverified facts in the brief ("X has 0 references, argue to drop it"); ask "investigate whether X is used, then argue your side".
- If the partner contradicts your framing, re-verify the facts before synthesis.

**PM workflow:**
1. Understand the problem first. Check file sizes, structure, state before delegating.
2. Decide structure and approach. Do not let subagents make architectural decisions.
3. One task per file. Never run multiple tasks on the same file.
4. Direct prompts with exact paths. ❌ "fix the config" ✅ "fix python/ai_dev/config/paths.py: add DEFAULT_TIMEOUT"
5. Wait for completion notifications instead of polling subagents. This is separate from the 5-minute task-list refresh in Team rules.
6. Verify before done. Read changed files, run quality. Fix issues.
7. Commit when the task is complete and quality passes. If commit fails: fix, don't skip hooks. Fix pre-existing ruff/pyright/LSP issues in touched files; follow the chain if a fix requires other files.

## Compact Instructions

When compacting, keep verbatim: open task IDs and their state; exact PR numbers, head SHAs and review comment IDs; decisions waiting on the user; standing constraints (freezes, no-push/no-host-change rules, read-only sources); running background agents and what each will report; promised follow-ups to other sessions. Drop tool output already recorded in files, the task list or PLAN.md. After compaction a SessionStart hook (matcher `compact`) re-prints the nearest PLAN.md tail: run TaskList and reconcile before acting.

## When to ask

Timing of unanswered questions follows **Team rules** above (60s, then act on the recommendation, except destructive/irreversible or user-yes changes).

Default: act. Ask only when answer changes approach AND can't be inferred from context, codebase, or subagent research. Ask for: forked approaches where preference matters, destructive/irreversible actions. AskUserQuestion; recommended option first; max 2 questions; batch related ones.

## Quality

Before commit, per language. All warnings are errors.

- Python: `ruff check --fix . && ruff format . && pyright`.
- Go: `gofmt`, `go vet`, `golangci-lint` (repo config/baseline). Run in Hydra, not by hand on hosts.
- Rust: `rustfmt`, `clippy -D warnings`, `RUSTDOCFLAGS="-D missing_docs" cargo doc`. Run in Hydra.
- Nix: the repo's pinned formatter/linters (`alejandra`/`deadnix`/`statix` where configured).
