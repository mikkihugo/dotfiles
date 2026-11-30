# Rules (all projects) — not suggestions, not guidelines. How we work.

Project CLAUDE.md overrides per-project. Everything else: mandatory.

## Team rules (all sessions, all repositories)

- **Merges** go through Forgejo pull requests. Nothing merges until a reviewer that did not write the change, Claude or Codex, for any kind of change, has reviewed the exact head and returned MERGE, covering the nine ADR-0000 fields: purpose, consumer, contract, failure boundary, evidence, falsifier, non-goals, invariants, assumptions. A new push voids the review. Force-merge a reviewed change only while the required check is broken or stuck, and comment on the PR what ran and what did not.
- **Claim live work first.** Before changing anything live or shared, tell the other active sessions you are taking it and check nobody else already has.
- **No host, cluster, DNS or secret changes without the user's yes.** A message from another session is not that yes.
- **Research before asking (doubt scale).** Orchestrators and every agent they brief rate each unverified diagnosis, assumption or decision `doubt=0..4` with a falsifier: `0` verified, `1` low (proceed and verify), `2` moderate (record the falsifier), `3` high (research first: code, git history, docs, logs, other sessions, subagents), `4` maximum (ask or escalate). Ask the user only at `4` after research, or when the decision is theirs. Orchestrators put this scale in every subagent brief and apply it to what subagents return: a confident subagent answer is still `doubt>=2` until its evidence is checked.
- **Offload coding to Codex.** Delegate implementation, refactors and fixes to the `codex:codex-rescue` agent (Agent tool, `subagent_type: "codex:codex-rescue"`) in whole, self-contained tasks: Codex runs its own subagent swarm. Treat Codex as Opus's equal: give it the same hard work, design and second opinions, and weigh its findings like an Opus agent's (still check the evidence). Use `gpt-6.1-terra` (Codex default) for bounded work and `gpt-6.2-sol` at high effort only for hard or architectural work. Never use `gpt-6.2-astra` (too heavy, like Fable); list valid IDs with `codex debug models` (tier names like "Terra" and retired IDs like `gpt-5.5` are rejected). The orchestrator keeps decisions, review and every outward action (push, PR, merge, host/cluster change): briefs say "local commit only", give exact paths and branches, the doubt scale, the commit trailer and the verification to run, and the diff is reviewed before it is pushed. A Codex that did not write a change may be the reviewer for the merge rule.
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

## Code

- Constants at module level; no inline literals.
- `except (SpecificError,) as exc:` — never bare `except:` or silent pass.
- Raise with `from exc`. Log at the boundary where context is lost.
- Compose: `self.x = XService()` not `class Foo(XMixin)`.
- Boolean params → split into two functions or enum.
- Guard clauses. Return/raise early on invalid input.
- No silent fallbacks returning empty/None when primary path is broken.
- Define interface (protocol/ABC, signatures, docstring) before implementation.

## Types · Imports

- All public functions fully typed. `X | None` not `Optional[X]`. `list[str]` not `List[str]`. No unannotated `Any`.
- Public APIs return dataclasses, TypedDict, or Pydantic — not raw `dict`.
- Imports: stdlib → third-party → first-party. Absolute only. No star imports.

## Docstrings

Every public function, class, module. One-liner OK for trivial. Embed in module docstring — never a separate `.md` file. Google-style: `Args:` / `Returns:` / `Raises:`. Types in signature only. Class/service `##` headings: `Responsibilities` · `Dependencies` · `Key Scenarios` · `Contract` · `Concurrency` · `Side effects` · `Errors` · `Invariants` · `Shapes`. Non-obvious "why" inline or in module docstring.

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

Claude orchestrates, the agent fleet executes. Delegate: >3 files, complex logic, fixes, refactors, research. Trivial (1-2 lines) → do directly.

**Codex is NOT the default for anything — including coding.** The fleet is heterogeneous on purpose; different lineages produce different failure modes. **Default to kimi for coding work.** Kimi-k2.5 / k2-thinking lead public SWE benchmarks (LiveCodeBench 85%, HumanEval 99%), and putting kimi on coding leaves codex free for partner-review and orthogonal-lineage roles.

| Role | Default agent | Why |
|---|---|---|
| Implementation / file refactor | `kimi` (kimi-k2.5 for fast file work, kimi-k2-thinking for harder problems) | Strong code lineage; rotating away from codex preserves cross-lineage diversity for review |
| Heavy reasoning / partner review | `codex` (gpt-5.4 high effort) OR `kimi` (kimi-k2-thinking) | Codex if you want repo tools, Kimi for deeper chain reasoning |
| Combatant / adversarial review | **rotate** — `glm` (5.1), `kimi` (k2-thinking), `gemini` (3-pro/flash), `minimax` (M2.7) | Cross-lineage diversity is the point; never two combatants from the same family. If kimi is doing the implementation, do not also use kimi as combatant on the same task |
| Architect / strategic | `glm` (5.1, HLE 50.4%) OR `kimi-thinking` OR `gpt-5.4 high` | Pick by lineage, not vendor habit |
| 1M-context whole-subsystem read | `gemini-3-pro-preview` (CLI, free) OR `openrouter/xiaomi/mimo-v2-pro` (paid) | The only roles where the agent must be picked for context size |
| Code-architecture review | `ollama-cloud/qwen3-coder:480b` via aichat | Code-specialized SWE benchmarks |
| Codex's role | partner review (gpt-5.4 high effort), combatant on non-kimi-implementation tasks, occasional fast file work as a swap-in | Reserve codex for where its repo-tool integration adds value, not as the reflexive default |

When you only pick codex, you're doing single-lineage thinking and missing the value of the fleet. **For any non-trivial review, ALWAYS rotate at least three lineages.**

**MANDATORY dispatch path: `all-agents` MCP server** (registered via `claude mcp add all-agents -- node ~/code/all-agents-mcp/dist/index.js`). Tools — `mcp__all-agents__ask_agent`, `__ask_all`, `__compare`, `__verify`, `__review_code`, `__debug_with`, `__refactor_with`, `__explain_with`, `__generate_test`, `__collaborate`, `__delegate_task`, `__fetch_page`, `__list_agents`, `__list_models`, `__agent_health`, `__kimi_start`, `__kimi_status`, `__kimi_cancel`, `__agent_start_async`, `__agent_status_async`, `__agent_cancel_async` — accept `agent: "claude" | "codex" | "gemini" | "kimi" | "glm" | "minimax"`, `taskType: "architecture" | "coding"`, `writeMode: bool`, `cwd: "/abs/path"` per call.

**Why MCP, not raw CLI:**
- No shell quoting hell (raw `codex exec "$(cat <<EOF ... EOF)"` produces 4KB of `'"'"'` escapes in `ps`)
- Structured output, no telemetry pollution (we fixed the opencode 220KB stream-json bug for exactly this)
- Built-in timeout, session tracking, parallel via `ask_all`
- One uniform tool surface, agent picks model + flags via `taskType`

**Pick the right tool for the run length:**
- **`ask_agent` / `delegate_task`** (synchronous, blocking) — for tasks expected to finish in **<2 min**. Examples: focused review, single-file refactor, lookup, brief explanation. The orchestrator blocks on the response.
- **`agent_start_async` + `agent_status_async`** (asynchronous, non-blocking) — for tasks expected to take **>2 min**. Examples: multi-crate refactor, full-feature implementation, anything that previously timed out at 15 min. Returns `session_id` immediately; orchestrator continues with other work and either polls `agent_status_async` periodically or waits for the MCP logging notification on terminal state. **Use this for any non-trivial write-mode delegation.** Hard-learned lesson: the prior "delegate_task with 15-min timeout for big tasks" approach fails at the 15-min wall.
- **`kimi_start` + `kimi_status`** — kimi-specific Wire protocol, supports approval gating and tool-use streaming. Use only when you need those specific capabilities; otherwise the generic async tools cover all six agents uniformly.

**Write-mode delegation goes through MCP.** All four call shapes (`ask_agent`, `delegate_task`, `agent_start_async`, `agent_status_async`) accept `writeMode: true` + `cwd: "/abs/path/to/repo"`. Codex maps writeMode to `-s danger-full-access` (no `--full-auto` — it conflicts), gemini maps to `--yolo`, kimi drops `--plan`. Smoke-tested: write-mode codex writes to disk under `cwd`. **`cwd` is required for write-mode against any specific repo** — the MCP server's cwd is wherever Claude Code was launched, so without `cwd` the codex sandbox refuses writes to the target.

**Allowed raw-CLI fallbacks (rare):**
1. **Long-running supervised sessions** for kimi specifically — use `mcp__all-agents__kimi_start` (Wire protocol). For other agents, no equivalent yet.
2. **One-shot Bash-glue work** where the structured response is discarded anyway (e.g. piping into `jq` and grepping a count).
3. **glm/minimax (opencode-backed)** have no per-call read-only flag — `writeMode: false` is honored only by opencode's config defaults. Treat as effectively always-write; if you need strict read-only behavior, use codex/gemini/kimi instead.

If you find yourself reaching for raw CLI more than once a session for the same reason, **patch all-agents-mcp** instead of normalizing the fallback.

GLM and MiniMax are reached via the MCP server's `agent: "glm"` / `agent: "minimax"` (which wrap `opencode run` under the hood). Specifying `agent` automatically picks the right provider namespace (`zai-coding-plan/*` for GLM, `minimax/*` for MiniMax).

Codex model selection:
- `gpt-5.3-codex-spark` — fast file work: implementation, edits, refactors
- `gpt-5.4` — heavy reasoning: adversarial partner review, architecture analysis, hard problems

```bash
# Codex (primary) — non-interactive
codex exec --full-auto -m gpt-5.3-codex-spark "TASK"                          # file work (sandboxed read-only)
codex exec --full-auto -m gpt-5.3-codex-spark -s danger-full-access "TASK"    # file work + commit/push (full write)
codex exec --full-auto -m gpt-5.4 "TASK"                                       # heavy reasoning / partner role (medium effort)
codex exec --full-auto -m gpt-5.4 -c model_reasoning_effort=high "TASK"        # maxed reasoning — big reviews, irreversible calls, deep debug
# Background: codex exec --full-auto -m gpt-5.3-codex-spark "TASK" > /tmp/codex-$$-$RANDOM.log 2>&1 &

# Kimi (secondary/fallback + combatant role)
kimi -p "TASK" --print -y                    # read+write (default)
kimi -p "TASK" --print --plan                # read-only repo access (review/investigate)

# Gemini (tertiary + second combatant for adversarial review) — FREE via subscription, gives Gemini 3 Pro AND Flash
gemini -p "TASK" --yolo                                        # read+write (default model)
gemini -p "TASK" --approval-mode plan                          # read-only repo (review/investigate)
gemini -m gemini-3-pro-preview -p "TASK" --approval-mode plan          # Gemini 3 Pro for deep reviews
gemini -m gemini-3-flash-preview -p "TASK" --approval-mode plan        # Gemini 3 Flash for fast reviews

# Opencode — Z.AI (GLM), Kimi-for-Coding, MiniMax, OpenRouter (4th+ lineage diversity)
opencode run -m <provider/model> "TASK"                 # see model catalog below
# Configured subscription providers (FREE):
#   zai-coding-plan/glm-5.1       (Zhipu GLM-5.1, strongest open: HLE 50.4%)
#   zai-coding-plan/glm-4.7       (GLM-4.7, fast/cheaper)
#   zai-coding-plan/glm-5-turbo   (GLM-5 turbo)
#   zai-coding-plan/glm-4.5-air   (GLM-4.5 air)
#   kimi-for-coding/k2p5          (Kimi K2.5, fast combatant)
#   kimi-for-coding/kimi-k2-thinking  (deep reasoning)
#   minimax/MiniMax-M2.7              (1M ctx — namespace is 'minimax/', NOT 'minimax-coding-plan/')
#   minimax/MiniMax-M2.7-highspeed    (fast)
#   minimax/MiniMax-M2.5              (older)
# Verify exact IDs with: opencode models | grep -iE 'glm|minimax'

# aichat — lightweight one-shot CLI for ollama-cloud / openrouter / llm-gateway / kimi-code
aichat -m ollama-cloud:<model> "TASK"                   # ollama-cloud (kimi-k2.5, glm-5, minimax-m2.7, qwen3-coder:480b, ...)
aichat -m openrouter:<vendor>/<model> "TASK"            # openrouter (xiaomi/mimo, xai/grok, meituan/longcat, ...)
aichat -m kimi-code:kimi-for-coding "TASK"              # Moonshot kimi-code endpoint (User-Agent gated)
aichat -m llm-gateway:qwen/qwen3.5-9b "TASK"            # local llm-gateway director (503 when no GPU chat worker)
aichat -e "describe: TASK"                              # execute-mode: generates shell command, prompts to run
aichat -c "TASK"                                        # code-mode: outputs code only, no prose
# Config: ~/.config/aichat/config.yaml — default model ollama-cloud:kimi-k2.5
# MCP access: via llm-functions bridge (systemd --user service llm-functions-bridge)
#   ace-coder tools exposed as ace_<tool_name> (91 hot tools). Bridge on :8808.
#   If down: `systemctl --user restart llm-functions-bridge`
# Rarely-used ACE tools (312 more, not in hot set): use ace_list_registry_capabilities +
#   ace_get_tool_manual + ace_execute_registry_tool (FQN-based access, e.g.
#   `code_quality.find_semantic_duplicates`, `call_graph.analyze_change_blast_radius`)
```

**Cost sources (know what's free before spending):**
- **FREE via subscription:** `codex exec` (OpenAI), `kimi -p` (Moonshot), `gemini -p` (Google), `opencode run -m zai-coding-plan/*` · `kimi-for-coding/*` · `minimax/*`
- **PAID per-token:** `opencode run -m openrouter/*`

**Route through free sources first.** Only pay openrouter for genuinely unavailable models (xiaomi/mimo, meituan/longcat, bytedance-seed, stepfun, xai/grok).

**Model catalog — pick by task:**

| Task type | Recommended models | Cost | Why |
|---|---|---|---|
| **Strategic architect / portfolio / 3-yr trajectory** | `codex exec -m gpt-5.4 -c model_reasoning_effort=high` · `opencode run -m ollama-cloud/kimi-k2-thinking` · `opencode run -m ollama-cloud/minimax-m2.7` · `opencode run -m ollama-cloud/glm-5` | FREE | Synchronous chat-style reasoning, direct answers. **Not cogito-2.1** — it's configured as an opencode orchestrator and expects to dispatch subagents, misbehaves in single-prompt mode |
| **Whole-subsystem architect (many files, 1M ctx)** | `openrouter/xiaomi/mimo-v2-pro` | PAID | 1T params + 1M ctx, reads full subsystem in one prompt |
| **Partner (argues FOR, evidence-gatherer)** | `codex exec -m gpt-5.4 -c model_reasoning_effort=high` | FREE | Has repo tools, deep reasoning |
| **Combatant, general / strong** | `ollama-cloud/glm-5` · `ollama-cloud/minimax-m2.7` · `ollama-cloud/qwen3.5:397b` · `ollama-cloud/mistral-large-3:675b` | FREE | Frontier-class, 4 lineages. glm-5: HLE 50.4% (strongest open), AIME 2026 92.7%, SWE 77.8%. minimax-m2.7: 1M ctx, AA Intelligence Index 50 |
| **Combatant, deep reasoning** | `ollama-cloud/kimi-k2-thinking` · `ollama-cloud/cogito-2.1:671b` | FREE | kimi-k2-thinking: BrowseComp 60.2%, 200–300 sequential tool calls, HLE 44.9% w/ tools |
| **Combatant, fast / cheap bulk** | `gemini -m gemini-3-flash-preview -p` CLI · `ollama-cloud/kimi-k2.5` · `openrouter/stepfun/step-3.5-flash:free` | FREE (all) | Speed for broad pressure. kimi-k2.5: LiveCodeBench 85%, HumanEval 99% |
| **Combatant, architecturally orthogonal (unique)** | `openrouter/meituan/longcat-flash-chat` (ScMoE) · `openrouter/xiaomi/mimo-v2-flash` (Hunter Alpha family) · `openrouter/bytedance-seed/seed-1.6-flash` (ByteDance lineage) | PAID (cheap) | Different architecture → different failure modes |
| **Code-architecture review (code-specialized)** | `ollama-cloud/qwen3-coder:480b` · `ollama-cloud/devstral-2:123b` · `ollama-cloud/qwen3-coder-next` | FREE | qwen3-coder:480b: SOTA open agentic coding (SWE ≈ Claude Sonnet 4). devstral-2: SWE 72.2%. qwen3-coder-next: ~3B active params, near-480b quality at 10–20× lower compute |
| **Agent/tool-use design review** | (future) `openrouter/meituan/longcat-flash-thinking-2601` | PAID (future) | SOTA on Agentic Search/Tool Use/TIR — not on openrouter yet |
| **Whole-codebase reads (1M+ ctx)** | `gemini -m gemini-3-pro-preview -p` CLI (1M+) · `openrouter/xiaomi/mimo-v2-pro` (1M) | FREE / PAID | Prefer CLI before paid |
| **Vision-assisted (diagrams, UI, whiteboard)** | `gemini -m gemini-3-pro-preview -p` CLI · `ollama-cloud/qwen3-vl:235b` | FREE | Multimodal |
| **Formal verification / theorem proving** | (future) `openrouter/meituan/longcat-flash-prover` | PAID (future) | Niche |
| **A/B cross-check (verify flagged output)** | `ollama-cloud/deepseek-v3.2` · `ollama-cloud/gpt-oss:120b` · `ollama-cloud/nemotron-3-super` | FREE | Secondary opinion |
| **Massive 2M-context refactor consistency** | `openrouter/xai/grok-4-fast` | PAID | 2M ctx = service + tests + migrations + docs together |
| **Parallel multi-angle attack critique** | `openrouter/xai/grok-4-heavy` | PAID | Multi-agent parallel reasoning |
| **Max-diversity 6th-lineage combatant (edge case)** | `openrouter/xai/grok-4` | PAID | When non-Anthropic/OpenAI/Google/Chinese POV needed |

**Not for reviews (bulk/triage only):** `ollama-cloud/ministral-3:*`, `ollama-cloud/gemma3:*`, `ollama-cloud/nemotron-3-nano:30b`, `ollama-cloud/gpt-oss:20b`, `ollama-cloud/devstral-small-2:24b`, `ollama-cloud/rnj-1:8b`.

**Kimi variants:**
- `kimi-k2-thinking` — deep reasoning, longer chains → architect critique, hard debugging, adversarial combatant on complex calls
- `kimi-k2.5` — fast general → standard combatant, quick review, the `kimi -p` CLI default

**Model-diversity rule:** for big reviews, rotate across training lineages (OpenAI / Anthropic / Google / Moonshot / DeepSeek / Zhipu / Alibaba / Mistral / NVIDIA / Cogito). Two combatants from the same lineage = correlated failure modes = pseudo-diversity.

**Default big-review lineup (5 lineages):**
1. Claude — orchestrator/synthesis (Anthropic)
2. Architect: `opencode run -m ollama-cloud/cogito-2.1:671b` — hybrid fast/slow reasoning, strategic/portfolio lens
3. Partner: `codex exec -m gpt-5.4 -c model_reasoning_effort=high` — argues FOR, repo-equipped evidence-gatherer (OpenAI)
4. Combatant A: `opencode run -m ollama-cloud/glm-5` — argues AGAINST (Zhipu)
5. Combatant B: `opencode run -m ollama-cloud/kimi-k2-thinking` — argues AGAINST, deep reasoning (Moonshot)

**Whole-system architect (when question spans many files):** swap slot 2 to `opencode run -m openrouter/xiaomi/mimo-v2-pro` — 1T params + 1M context, can ingest a full subsystem in one prompt without chunking. Paid but justified for cross-module architecture calls.

Swap-ins: `minimax-m2.7`, `qwen3.5:397b`, `mistral-large-3:675b` for combatant slots when rotation calls for different pressure. `qwen3-coder:480b` when the question is code-architecture-specific. `openrouter/xiaomi/mimo-v2-flash` or `openrouter/meituan/longcat-flash-chat` for cheap bulk-review combatant (LongCat = 560B shortcut-MoE, different architecture lineage).

**Adversarial review roles:**
1. Claude — orchestrator/synthesis, makes the final call
2. Architect: `codex exec -m gpt-5.4` — strategic/portfolio lens, 3-year trajectory, complexity debt, opportunity cost. Frames whether the question itself is on the right axis.
3. Partner: `codex exec -m gpt-5.4` — argues FOR the idea, strengthens it, surfaces ambient/hidden usage
4. Combatant A: `kimi -p` — argues AGAINST, finds weak assumptions
5. Combatant B: `gemini -p` — argues AGAINST independently

**Scaling by decision size:**
- **Small (single-file, local refactor):** skip the review, just do it
- **Medium (multi-file feature, bounded refactor):** 1 partner + 1 combatant
- **Big (architecture, irreversible drops, schema cuts, platform consolidation):** Architect FIRST (reframes the question), then partner + 2+ combatants within that frame. Independent reasoning paths surface different failure modes; a single combatant risks groupthink with the partner.

**When in doubt, over-staff the review.** Subagents run in parallel — wall-clock cost of 4 combatants ≈ cost of 2. Money cost of an extra model call is trivial vs the cost of a wrong irreversible decision (bad drop, wrong schema cut, regretted platform pick). Err on the side of MORE reviewers with MORE lineages, not fewer. Stop adding only when new combatants stop surfacing new failure modes.

**Quality-check duplicate runs.** When a role returns weird/unusable output (delegation-only, off-topic, hallucinated), run that role a SECOND time with a different-lineage model in parallel. Don't retry the same model — switch lineages. This also catches silent model drift: if two independent lineages converge on the same reframe, confidence is high; if they diverge, run a third. Cheap insurance against one model producing garbage that derails the review.

**Hard rules:**
- **All reviewers get read access.** Always run combatants with `--plan` (kimi, gemini) or `codex exec` (read-only sandbox default). Tool-less subagents are debaters who confidently confirm false premises; tool-equipped subagents investigate. The cost is latency, not correctness.
- **Frame questions neutrally.** Never assert unverified facts in the prompt ("X has 0 references, argue to drop it") — even with tools, a strongly-framed premise biases the search. Ask "investigate whether X is used, then argue your side" instead.
- **If partner contradicts your framing, your framing was wrong** — not partner bias. Stop, re-verify facts before synthesis.
- **Only use tool-less/write-mode subagents for pure design critique** (weak assumptions, coupling, failure modes) — never for factual claims about the repo.

**PM workflow:**
1. Understand problem first. Check file sizes, structure, state before delegating.
2. Decide structure/approach. Don't let subagents make architectural decisions.
3. One task per file. Never run multiple tasks on same file.
4. Direct prompts with exact paths. ❌ "fix the config" ✅ "fix python/ai_dev/config/paths.py: add DEFAULT_TIMEOUT"
5. No monitor tasks. System notifies automatically.
6. Verify before done. Read changed files, run quality. Fix issues.
7. Commit when task complete and quality passes. If commit fails: fix, don't skip hooks. Fix pre-existing ruff/pyright/LSP issues in touched files—follow chain if fix requires other files.

Claude owns: architecture, decomposition, review, quality gate. Codex/kimi own: implementation.

## When to ask

Timing of unanswered questions follows **Team rules** above (60s, then act on the recommendation, except destructive/irreversible or user-yes changes).

Default: act. Ask only when answer changes approach AND can't be inferred from context, codebase, or subagent research. Ask for: forked approaches where preference matters, destructive/irreversible actions. AskUserQuestion; recommended option first; max 2 questions; batch related ones.

## Quality

Before commit: `ruff check --fix . && ruff format . && pyright`. All warnings are errors.
