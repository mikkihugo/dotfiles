# Shared 9Router models in Factory

## Current shared Droid models

Read back on devbox on 2026-12-10 from Factory revision 46 using the Factory API key in OpenBao (see [API verification and credentials](#api-verification-and-credentials)). All 32 shared models use an exact unprefixed 9Router combo name as `model` and a `<Product> · 9Router` display name. The org allows only `auto` among Factory models, requires BYOK for Auto, and has 3 router rules.

`droid doctor --checks custom-models --json --timeout 60000` from `/home/mhugo` on 2026-12-08, measured at revision 44: **all 66 configured models answered** (60 pass, 6 warn, 0 fail). A warn means the provider answered but Droid has no built-in model to borrow prompts and tools from. Time is the doctor probe time for one call.

### ID rename, six of seven landed

Seven IDs did not carry the model name: `custom:9Router-1` to `custom:9Router-6` and `custom:9router-kimi-for-coding`. Six of the seven were saved in Enterprise Controls → Raw Configuration and are live at revision 46; the Kimi one is still on its old ID.

| Old ID | New ID |
|---|---|
| `custom:9Router-1` | `custom:9router-minimax-m3-1-flash` (also the org default model) |
| `custom:9Router-2` | `custom:9router-minimax-m4` |
| `custom:9Router-3` | `custom:9router-minimax-m3` |
| `custom:9Router-4` | `custom:9router-glm-5-3-flash` |
| `custom:9Router-5` | `custom:9router-mimo-v2-6-flash` |
| `custom:9Router-6` | `custom:9router-deepseek-v4-1-flash` |
| `custom:9router-kimi-for-coding` | `custom:9router-kimi-k2-8` |

The table below uses the live IDs. `custom:9router-kimi-for-coding` is the one rename still outstanding.

| Display name | Droid ID | 9Router combo (`model`) | Protocol | `baseModelId` | Auto | Upstreams (in order) | Doctor |
|---|---|---|---|---|---|---|---|
| Composer 2.5 · 9Router | `custom:9router-composer-2-5` | `composer-2.5` | Messages | `kimi-k3` | — | `gcli/composer-2.5` | Pass (1.8 s) |
| MiniMax M3.1 Flash · 9Router | `custom:9router-minimax-m3-1-flash` | `MiniMax-M3.1-Flash` | Messages | `minimax-m3.1-flash` | Yes | `minimax/MiniMax-M3.1-Flash` | Pass (9.1 s) |
| MiniMax M4 · 9Router | `custom:9router-minimax-m4` | `MiniMax-M4` | Messages | — | — | `minimax/MiniMax-M4` | Warn, no built-in (1.2 s) |
| MiniMax M3 · 9Router | `custom:9router-minimax-m3` | `MiniMax-M3` | Messages | `minimax-m3` | Yes | `minimax/MiniMax-M3` | Pass (1.1 s) |
| GLM-5.3 Flash · 9Router | `custom:9router-glm-5-3-flash` | `glm-5.3-flash` | Messages | `glm-5.3-flash` | Yes | `ollama-openai/glm-5.3-flash` → `opencode-go/glm-5.3-flash` | Pass (1.5 s) |
| MiMo V2.6 Flash · 9Router | `custom:9router-mimo-v2-6-flash` | `mimo-v2.6-flash` | Responses | — | — | `ollama-openai/mimo-v2.6-flash` → `ocg/mimo-v2.6-flash` | Warn, no built-in (3.1 s) |
| DeepSeek V4.1 Flash · 9Router | `custom:9router-deepseek-v4-1-flash` | `deepseek-v4.1-flash` | Messages | `deepseek-v4.1-flash-1017` | Yes | `ollama-openai/deepseek-v4.1-flash:1017` → `opencode-go/deepseek-v4.1-flash` | Pass (2.1 s) |
| Claude Opus 5.5 · 9Router | `custom:9router-claude-opus-5-5` | `claude-opus-5-5` | Messages | `claude-opus-5-5` | Yes | `cc/claude-opus-5-5` | Pass (1.5 s) |
| Claude Fable 5.2 · 9Router | `custom:9router-claude-fable-5-2` | `claude-fable-5-2` | Messages | `claude-fable-5.2` | Yes | `cc/claude-fable-5-2` | Pass (1.3 s) |
| GPT-6.2 Sol · 9Router | `custom:9router-chatgpt-6-2-sol` | `gpt-6.2-sol` | Responses | `gpt-6.2-sol` | Yes | `cx/gpt-6.2-sol` | Pass (2.7 s) |
| Claude Haiku 5.5 · 9Router | `custom:9router-claude-haiku-5-5` | `claude-haiku-5-5` | Messages | `claude-haiku-5-5` | Yes | `cc/claude-haiku-5-5` | Pass (1.5 s) |
| Claude Sonnet 5.5 · 9Router | `custom:9router-claude-sonnet-5-5` | `claude-sonnet-5-5` | Messages | `claude-sonnet-5-5` | Yes | `cc/claude-sonnet-5-5` | Pass (1.1 s) |
| GPT-6.1 Terra · 9Router | `custom:9router-chatgpt-6-1-terra` | `gpt-6.1-terra` | Responses | `gpt-6.1-terra` | Yes | `cx/gpt-6.1-terra` | Pass (2.1 s) |
| GPT-6.2 Astra · 9Router | `custom:9router-chatgpt-6-2-astra` | `gpt-6.2-astra` | Responses | `gpt-6.2-astra` | No | `cx/gpt-6.2-astra` | Pass (2.8 s) |
| GPT-6 Luna · 9Router | `custom:9router-chatgpt-6-luna` | `gpt-6-luna` | Responses | `gpt-6-luna` | Yes | `cx/gpt-6-luna` | Pass (2.9 s) |
| Kimi K3.1 Pro · 9Router | `custom:9router-kimi-k3-1-pro` | `kimi-k3.1-pro` | Messages | `kimi-k3.1-pro` | Yes | `kimi/k3.1-pro` | Pass (5.7 s) |
| Kimi K2.8 · 9Router | `custom:9router-kimi-for-coding` | `kimi-k2.8` | Responses | — | — | `kimi/kimi-for-coding` | Warn, no built-in (2.9 s) |
| GLM-5.4 · 9Router | `custom:9router-glm-5-4` | `glm-5.4` | Messages | — | — | `opencode-go/glm-5.4` → `ollama/glm-5.4` | Pass (41.0 s before reorder; gateway 2–3 s after) |
| DeepSeek V4.1 Flash 1017 · 9Router | `custom:9router-deepseek-v4-1-flash-1017` | `deepseek-v4.1-flash-1017` | Messages | `deepseek-v4.1-flash-1017` | — | `ollama/deepseek-v4.1-flash:1017` | Pass (1.3 s) |
| Beam · 9Router | `custom:9router-beam` | `beam` | Messages | `beam-1.0` | — | `ollama/beam` | Pass (1.1 s) |
| Amazon Ergo · 9Router | `custom:9router-ergo` | `ergo` | Messages | `ergo-1.0` | — | `ollama/ergo` | Pass (2.7 s) |
| LongCat 2.5 · 9Router | `custom:9router-longcat-2-5` | `longcat-2.5` | Messages | — | — | `ocg/longcat-2.5` | Warn, no built-in (6.9 s) |
| Kimi K3 · 9Router | `custom:9router-kimi-k3` | `kimi-k3` | Messages | `kimi-k3` | Yes | `kimi/kimi-k3` | Pass (3.4 s) |
| GLM-5.3 · 9Router | `custom:9router-glm-5-3` | `glm-5.3` | Messages | `glm-5.3` | — | `ollama-openai/glm-5.3` → `opencode-go/glm-5.3` | Pass (2.6 s) |
| DeepSeek V4 Pro · 9Router | `custom:9router-deepseek-v4-pro` | `deepseek-v4-pro` | Messages | `deepseek-v4-pro` | — | `ollama-openai/deepseek-v4-pro` → `opencode-go/deepseek-v4-pro` | Pass (1.9 s) |
| Gemini 4 Argon · 9Router | `custom:9router-gemini-4-argon` | `gemini-4-argon` | Messages | `gemini-4-argon` | — | `gh/gemini-4-argon` → `ocg/gemini-4-argon` | Pass (4.4 s) |
| MiMo V2.6 Pro · 9Router | `custom:9router-mimo-v2-6-pro` | `mimo-v2.6-pro` | Messages | — | — | `ollama-openai/mimo-v2.6-pro` → `ocg/mimo-v2.6-pro` | Warn, no built-in (3.5 s) |
| Grok 4.7 · 9Router | `custom:9router-grok-4-7` | `grok-4.7` | Responses | `grok-4.7` | Yes | `gcli/grok-4.7` | Pass (1.9 s) |
| Qwen 4 Max · 9Router | `custom:9router-qwen4-max` | `qwen4-max` | Messages | `qwen3.8-max` | — | `ocg/qwen4-max` | Pass (2.0 s) |
| Nemotron 3 Super · 9Router | `custom:9router-nemotron-3-super` | `nemotron-3-super` | Messages | `nemotron-3.5-super` | — | `ollama/nemotron-3-super` | Pass (1.5 s) |
| Nemotron 3 Ultra · 9Router | `custom:9router-nemotron-3-ultra` | `nemotron-3-ultra` | Messages | `nemotron-3-ultra` | — | `ollama/nemotron-3-ultra` | Pass (1.6 s) |
| Mistral Large 4 · 9Router | `custom:9router-mistral-large-4` | `mistral-large-4` | Messages | `mistral-large-4` | — | `ollama/mistral-large-4` | Pass (9.9 s) |

On 2026-12-10 the `glm-5.4` combo was reordered to `opencode-go/glm-5.4` → `ollama/glm-5.4` (was Ollama first). `ocg` is the short alias of the `opencode-go` provider. Direct gateway calls now answer in 2–3 s, against 41–48 s with Ollama first. Rollback: `PUT /api/combos/1f22ce4c-0348-4e78-a3d2-03a7820c2323` with `{"models":["ollama/glm-5.4","ocg/glm-5.4"]}`; snapshot in `/tmp/combo-glm-5.4-before.json`. `droid exec` adds about 25 s of its own startup on this host (Claude Haiku 5.5 took 26 s), so end-to-end `droid exec` timings are not gateway latency.

The `search` combo serves web search at `POST /v1/search` in this order: `ollama-search` → `kimi` → `xai` → `minimax`. It is not a chat model.

### Devbox personal model entries

These live in `~/.factory/settings.json` on this host only. All passed doctor on 2026-12-08.

| Droid ID | Model | Route |
|---|---|---|
| `custom:chatgpt-gpt-6-2-sol` | `gpt-6.2-sol` | ChatGPT Plan, OpenAI Responses |
| `custom:chatgpt-gpt-6-1-sol` | `gpt-6.1-sol` | ChatGPT Plan, OpenAI Responses |
| `custom:chatgpt-gpt-6-2-astra` | `gpt-6.2-astra` | ChatGPT Plan, OpenAI Responses |
| `custom:chatgpt-gpt-6-1-terra` | `gpt-6.1-terra` | ChatGPT Plan, OpenAI Responses |
| `custom:chatgpt-gpt-5-6-sol` | `gpt-5.6-sol` | ChatGPT Plan, OpenAI Responses |
| `custom:chatgpt-gpt-5-6-terra` | `gpt-5.6-terra` | ChatGPT Plan, OpenAI Responses |
| `custom:chatgpt-gpt-6-sol` | `gpt-6-sol` | ChatGPT Plan, OpenAI Responses |
| `custom:chatgpt-gpt-6-luna` | `gpt-6-luna` | ChatGPT Plan, OpenAI Responses |
| `custom:chatgpt/gpt-6-astra` | `gpt-6-astra` | Native `chatgpt` provider |
| `custom:chatgpt/gpt-5.6-luna` | `gpt-5.6-luna` | Native `chatgpt` provider |

The `chatgpt` provider in `~/.factory/settings.json` excludes six native ChatGPT models the account cannot serve: `gpt-5.5`, `gpt-5.5-pro`, `gpt-5.4`, `gpt-5.4-mini`, `gpt-5.3-codex`, `gpt-5.2`. They returned HTTP 400 `model_not_found` on 2026-12-08. The explicit ChatGPT Plan entries above stay available.

MiniMax is served by the MiniMax provider only. The 9Router combos `MiniMax-M3`, `MiniMax-M3.1-Flash`, and `MiniMax-M4` each target a single `minimax/...` upstream, and the active MiniMax connections are MiniMax API Coding Plan (priority 1) and MiniMax API Backup (priority 2). No MiniMax model routes through Ollama or OpenCode. `mimo-v2.6-flash` and `mimo-v2.6-pro` are Xiaomi MiMo, not MiniMax, and they use `ollama-openai` then `ocg` because no Xiaomi-native provider is connected.

### Upstream provider selection per family

| Family | Upstream prefix used | Rule |
|---|---|---|
| MiniMax | `minimax/` | MiniMax provider only. Never `ollama/`, `ocg/`, `nvidia/`, `kr/`, or `clinepass/` copies of the same models. |
| Kimi | `kimi/` | Kimi provider only. |
| Claude | `cc/` | Claude provider only. |
| GPT | `cx/` | Codex provider only. |
| Grok | `gcli/` | Grok CLI provider only. `xai/grok-4.7` also answers but is not used. |
| Gemini | `gh/`, then `ocg/` | Do not use `gemini/*`. A live probe on 2026-12-08 returned HTTP 503 with upstream message `models/gemini-4-argon is no longer available to new users`. The `gemini` provider connection stays unused. |
| GLM, DeepSeek, Qwen, Nemotron, Mistral, Beam, Ergo, MiMo | `ollama` / `opencode-go` (alias `ocg`) | No native vendor provider is connected, so these stay on the gateway routes. |

### Upstream probe entries

`~/.factory/settings.json` holds 24 `custom:bmtest-NN` entries whose `model` is a direct upstream ID, so each provider route can be tested without a combo. All 24 answered in doctor on 2026-12-08. `bmtest-14` warns only because Droid has no built-in Nemotron 3 Super.

| Probe | Upstream ID |
|---|---|
| `custom:bmtest-00` | `minimax/MiniMax-M3` |
| `custom:bmtest-01` | `minimax/MiniMax-M3.1-Flash` |
| `custom:bmtest-02` | `minimax/MiniMax-M2.7` |
| `custom:bmtest-03` | `ollama/glm-5.3` |
| `custom:bmtest-04` | `ollama/glm-5.3-flash` |
| `custom:bmtest-05` | `ollama/glm-5.2` |
| `custom:bmtest-06` | `kimi/kimi-k3` |
| `custom:bmtest-07` | `kimi/k3.1-pro` |
| `custom:bmtest-08` | `kimi/kimi-k2.7-code` |
| `custom:bmtest-09` | `ollama/kimi-k2.6` |
| `custom:bmtest-10` | `ollama/deepseek-v4-pro:0813` |
| `custom:bmtest-11` | `cx/gpt-5.6-sol` |
| `custom:bmtest-12` | `cx/gpt-6.2-sol` |
| `custom:bmtest-13` | `ocg/qwen3.8-max` |
| `custom:bmtest-14` | `ollama/nemotron-3-super` |
| `custom:bmtest-15` | `ollama/nemotron-3-ultra` |
| `custom:bmtest-16` | `ollama/mistral-large-4` |
| `custom:bmtest-17` | `gh/gemini-4-argon` |
| `custom:bmtest-18` | `gh/gemini-3.8-flash` |
| `custom:bmtest-19` | `gcli/grok-4.7` |
| `custom:bmtest-20` | `ollama/beam` |
| `custom:bmtest-21` | `ollama/ergo` |
| `custom:bmtest-22` | `cc/claude-fable-5-2` |
| `custom:bmtest-23` | `ollama/deepseek-v4.1-flash:1017` |

`ollama-openai/*` cannot be called directly ("No active credentials for provider: ollama-openai"); it resolves only inside combos, so probes use `ollama/*`. `ocg/glm-5.2` does not exist, `nvidia/z-ai/glm-5.2` returns HTTP 410, and `clinepass/*` returns HTTP 401. The original probe results are in `~/.factory/upstream-matrix.json`.

### Retries for failed model requests

Droid retries failed model requests itself; no user-facing retry-count setting exists.

- SDK clients are created with `maxRetries: 0`, so retries come from Droid's own layer, not the provider SDK.
- Base attempts: `interactive` 4, `non_interactive` 5, `no_retry` 1.
- Interactive throttling raises the limit to 6; overload without provider rotation raises it to 10.
- Retryable reasons: `throttling`, `overloaded`, `networkError`, `streamError`, `invalidResponseData`, `llmInternalError`, `unknown`. HTTP 5xx maps to `llmInternalError`, so Cloudflare 502/530 tunnel failures are retried. HTTP 429 is retried. Most 4xx are not.
- A response carrying `x-should-retry: false` disables retry for that call.
- `modelFallbacks` switches models for availability or policy; it is not a transient-retry knob.

Log evidence in `~/.factory/logs/`: `LLM error` followed by `Retry wait scheduled` with a delay, including `failureReason: "networkError"` and `"overloaded"` with `statusCode: 503` on attempt 2 and 3.

### First-pass DeepSeek and pinned judges

Factory revision 46 still maps the date-free `deepseek-v4.1-flash` combo to the DeepSeek Flash 1017 base model and adds first-pass rescue and review guidance. Devbox read back BYOK-only Auto with 11 marked models. The existing dated combo remains selectable under its compatibility ID.

Both devbox Auto trials used the Claude Opus 5.5 BYOK route at medium effort. The explicitly selected DeepSeek route completed the rescue control with the expected ref-loss and freeze findings. GLM 5.4 and LongCat 2.5 passed the short pinned review check. Their full review runs timed out at 92 seconds. Use `custom:9router-deepseek-v4-1-flash` when the first pass must run on DeepSeek.

<!-- End current model inventory -->

## Droid role assignments

Source of truth: `~/.dotfiles/config/factory/droids/*.md`, installed to
`~/.factory/droids/` by Home Manager (`home/modules/files.nix`) and, on this
host, by direct copy because the active handoff forbids `hms`.
`tests/test_factory_droid_roles.py` in the dotfiles repo fails the build when
a droid names a model id that is not in
`tests/factory_model_catalog.json`, is not linked by Home Manager, or drops
the shared Coordination rules. The catalog fixture carries the catalog
revision and the date it was read, so an old list is visible rather than
silent.

Role files were added on 2026-12-10. Every model id below was confirmed live
on that date by `droid doctor --checks custom-models` (all passed).

| Droid | Model id | Upstream | Specialty and evidence |
|---|---|---|---|
| `worker` | `custom:9router-minimax-m3-1-flash` | `minimax/` | Volume work and mission workers. M3.1 Flash is the cheapest tier with an acceptable pass rate. |
| `repo-explorer` | `custom:9router-minimax-m3-1-flash` | `minimax/` | Read-only location work, same volume tier. |
| `debugger` | `custom:9router-chatgpt-6-2-sol` | `cx/` | Diagnosis where a wrong cause is expensive. |
| `release-readiness` | `custom:9router-chatgpt-6-2-sol` | `cx/` | Final gate before land; misses here ship. |
| `scrutiny-feature-reviewer` | `custom:9router-chatgpt-6-2-sol` | `cx/` | Feature review. GPT-6.1 Sol had the highest precision in the Kodus PR-review benchmark (92.8%). |
| `security-reviewer` | `custom:9router-chatgpt-6-2-sol` | `cx/` | Boundary, secret, and routing review. |
| `mission-plan-validator` | `custom:9router-chatgpt-6-1-terra` | `cx/` | Plan contract check; cheaper Sol-tier sibling. |
| `user-testing-flow-validator` | `custom:9router-chatgpt-6-1-terra` | `cx/` | User-surface flow assertions. |
| `bug-hunter` | `custom:9router-kimi-k3-1-pro` | `kimi/` | Recall-first bug finder. Kimi K3.1 Pro found 53.8% of confirmed bugs in the Kodus benchmark, the only lead holding up inside the confidence interval. Expect more false positives than the Sol reviewers. |
| `specialist-reviewer` | `custom:9router-ergo` | `ollama/` | Multi-angle review. Amazon Ergo gained the most recall from specialist lenses (31.8% to 47.0%) of any model in that benchmark, at the highest cost per PR. |
| `security-specialist` | `custom:9router-mistral-large-4` | `ollama/` | Exploitability and patching. Mistral reports 82% on vulnerability reproduce-and-patch and 93% on Cybench, and does not refuse the task the way Opus 5.5 and GPT-6 Astra do. |
| `hard-case-validator` | `custom:9router-qwen4-max` | `ocg/` | Contested cases. Qwen 4 Max scored 75.7 on DeepSWE and 45.2 on Terminal-Bench 4.1, and reasons in visible steps. |
| `quick-reviewer` | `custom:9router-glm-5-3-flash` | `ollama-openai/` then `ocg/` | Cheap second pass over many files. Lowest cost per confirmed bug in the Kodus benchmark at $0.039. |
| `long-horizon-executor` | `custom:9router-longcat-2-5` | `ocg/` | Long multi-step execution inside an existing repo. LongCat-2.5 leads AutomationBench by 10.3 points and is near-top on Terminal-Bench 2.1 (88.4), but trails on greenfield spec-to-repo work, so it is not the validator. |

### Models deliberately left without a role

| Model | Why no role |
|---|---|
| Beam 1.0 | DeepSWE 42.0 and Terminal-Bench Science 0.1 at 1.0. Beam 2 is a base-model report with no agent or validator evidence. |
| Meta Muse Spark 1.2 | Lowest precision of the 14 models in the Kodus review benchmark (48.5%). Useful as a second opinion, not as a gate. |
| Claude Opus 5.5, Fable 5.2 | Not assigned on request. Both beat the open models on long-horizon coding; Fable 5.2 leads FrontierMath and MirrorCode. |
| Grok 4.7 | Verbose at xhigh and the gateway route timed out in protocol checks. |
| Gemini 4 Argon | The `gemini` provider returns 503 for new users; only the `gh`/`ocg` routes answer. |
| Composer 2.5 | The gateway route returned 503 in the 2026-12-10 doctor run. |
| DeepSeek V4.1 Flash | Strong on terminal tasks, weak on general reasoning. The existing `custom:9router-deepseek-v4-1-flash` route stays available for explicit use. |

This runbook is for **organization-wide Enterprise Controls → Raw Configuration**. It is not a personal `settings.json` change or a session-default change.

## Desired mapping

Keep the provider-specific model IDs inside 9Router. In Factory, `model` is the exact, unprefixed 9Router combo name.

| 9Router combo / Factory `model` | Upstream inside 9Router | Factory custom model `id` |
|---|---|---|
| `grok-4.7` | `gcli/grok-4.7` | `custom:9router-grok-4-7` |
| `composer-2.5` | `gcli/composer-2.5` | `custom:9router-composer-2-5` |
| `qwen4-max` | `ocg/qwen4-max` | `custom:9router-qwen-4-max` |

Use `"provider": "anthropic"` for all three. Reuse the gateway base URL and credential helper from the existing managed Anthropic 9Router entry (`custom:9router-minimax-m3-1-flash`). Its base URL has **no `/v1` suffix**. Do not copy model-specific settings such as the MiniMax context limit. Keep the existing Composer ID and edit that entry in place.

Current state at revision 46 differs where later testing decided otherwise: `custom:9router-grok-4-7` uses `"provider": "openai"` over the Responses base URL ending in `/v1`, and `custom:9router-qwen-4-max` was never created under that ID (the live entry is `custom:9router-qwen4-max`).

## Protocol by combo

The benchmark covers the original 16 chat combos inventoried on 2026-12-07. Each received the same default-effort streaming reasoning prompt over both protocols. The independently checked answer was `490`. A pass requires the correct visible answer and a completion event. Times are one concurrent-run observation, not stable latency rankings. `Timeout` means no result within the 18-second socket timeout. The four Claude additions below were smoke-tested separately.

| Exact combo name | Responses | Anthropic Messages | Recommended Droid transport |
|---|---:|---:|---|
| `MiniMax-M3` | Wrong, 1.6 s | Wrong, 1.4 s | No winner. Keep existing Messages if needed; prefer the newer MiniMax combo for reasoning. |
| `MiniMax-M3.1-Flash` | Pass, 3.9 s | Pass, 2.4 s | Messages |
| `MiniMax-M4` | Pass, 3.5 s | Pass, 4.9 s | Messages for the existing shared entry; Responses also passed. |
| `kimi-k3` | Timeout | Pass, 8.9 s | Messages |
| `kimi-k2.8` | Pass, 8.5 s | Pass, 10.6 s | Responses; this combo points to `kimi/kimi-for-coding`, not a separately verified K2.8 upstream ID. |
| `kimi-k3.1-pro` | Timeout | Pass, 9.9 s | Messages |
| `glm-5.3` | Pass, 1.9 s | Pass, 1.4 s | Messages |
| `glm-5.3-flash` | Pass, 1.5 s | Pass, 1.6 s | Responses; both worked. |
| `deepseek-v4.1-flash` | Pass, 1.5 s | Pass, 2.8 s | Responses |
| `deepseek-v4-pro` | Pass, 3.4 s | Pass, 1.9 s | Messages |
| `gemini-4-argon` | Pass, 3.8 s | Pass, 2.7 s | Messages |
| `mimo-v2.6-flash` | Pass, 3.1 s | Pass, 3.0 s | Responses for the existing shared entry; both worked. |
| `mimo-v2.6-pro` | Pass, 1.4 s | Pass, 0.9 s | Messages |
| `grok-4.7` | Timeout | Timeout | Messages for basic use; both passed an earlier basic smoke test. No reasoning winner. |
| `composer-2.5` | Timeout | Timeout | Messages: a separate run returned the correct answer in 25 s. An earlier Responses smoke test completed without the expected visible text. |
| `qwen4-max` | Pass, 3.6 s | Pass, 3.5 s | Messages: high effort also passed there; high-effort Responses returned HTTP 400. |

Messages maps to Factory `provider: "anthropic"` with the existing Anthropic gateway base URL. Responses maps to `provider: "openai"` with the existing Responses gateway base URL ending in `/v1`. These are **Droid-to-9Router** protocols. 9Router may use a different protocol upstream. The `search` combo is `webSearch`, not a chat model, and was not sent chat requests.

## Lineage protocol retest, 2026-12-07

One default-effort reasoning prompt per protocol per alias, on the devbox 9Router gateway. The independently calculated marker was `CHECK_4`. A pass requires the correct visible marker and the stream's completion event. The times are one concurrent-run observation. Grok and GPT used Responses only.

| Exact 9Router alias | OpenAI Responses | Anthropic Messages |
|---|---|---|
| `beam` | Pass (1.1 s) | Pass (1.1 s) |
| `claude-fable-5-2` | Pass (1.3 s) | Pass (1.4 s) |
| `claude-haiku-5-5` | Pass (0.9 s) | Pass (1.1 s) |
| `claude-opus-5-5` | Pass (1 s) | Pass (1.3 s) |
| `claude-sonnet-5-5` | Wrong answer (1.1 s) | Pass (1 s) |
| `composer-2.5` | Pass (3.7 s) | Pass (3.7 s) |
| `deepseek-v4-pro` | Pass (2.1 s) | Pass (1.5 s) |
| `deepseek-v4.1-flash` | Pass (1.6 s) | Pass (1.6 s) |
| `ergo` | Pass (2.4 s) | Pass (2.6 s) |
| `gemini-4-argon` | Pass (3.7 s) | Pass (2.4 s) |
| `glm-5.3` | Pass (0.9 s) | Pass (0.8 s) |
| `glm-5.3-flash` | Wrong answer (1.5 s) | Pass (1.3 s) |
| `glm-5.4` | Pass (3.5 s) | Pass (1.1 s) |
| `gpt-6.1-terra` | Pass (1.7 s) | Skipped by request |
| `gpt-6.2-sol` | Pass (3 s) | Skipped by request |
| `grok-4.7` | Timed out (32 s) | Skipped by request |
| `kimi-k2.8` | Pass (3.3 s) | Pass (2 s) |
| `kimi-k3` | Pass (2.9 s) | Pass (2.4 s) |
| `kimi-k3.1-pro` | Pass (3.3 s) | Pass (3.6 s) |
| `mimo-v2.6-flash` | Pass (1.9 s) | Pass (2.6 s) |
| `mimo-v2.6-pro` | Pass (2.7 s) | Pass (3.3 s) |
| `MiniMax-M3` | Wrong answer (0.8 s) | Wrong answer (0.9 s) |
| `MiniMax-M3.1-Flash` | Pass (6.8 s) | Pass (3.1 s) |
| `MiniMax-M4` | Pass (2.3 s) | Pass (1.7 s) |
| `mistral-large-4` | Pass (9.7 s) | Pass (1.7 s) |
| `nemotron-3-super` | Pass (0.8 s) | Pass (0.9 s) |
| `nemotron-3-ultra` | Pass (6.7 s) | Pass (3.8 s) |
| `qwen4-max` | Pass (2.2 s) | Pass (1.9 s) |

Both MiMo V2.6 models also passed in the Droid CLI over both protocols using temporary runtime settings. The Grok Responses retry reached the 45-second timeout. The protocol checks did not measure token savings from dynamic thinking or change managed settings.

## Factory Auto BYOK verification, 2026-12-07

Devbox read back managed settings revision 29. The Factory model allowlist is `["auto"]`, Require BYOK is on, and Allow All Factory Models is off. The routing pool contains GPT-6.2 Astra, GPT-6.2 Sol, GPT-6.1 Terra, GPT-6 Luna, Claude Fable 5.2, Opus 5.5, Sonnet 5.5, Haiku 5.5, MiniMax M3.1 Flash, GLM-5.3 Flash, and Kimi K3.1 Pro. Claude and Kimi K3.1 Pro use Anthropic Messages. GPT uses OpenAI Responses. Kimi for Coding K2.8 has a separate selectable custom route.

| Probe | Routed custom model | Reasoning effort |
|---|---|---|
| Easy, exact acknowledgement | GPT-6 Luna | `xhigh` |
| Easy, time conversion | MiniMax M3.1 Flash | `max` |
| Hard, constrained path count | GPT-6 Luna | `xhigh` |
| Hard, ledger reconciliation design | GPT-6 Luna | `xhigh` |

All four turns completed. The selected model and effort are from Droid's per-message session metadata. The first three matched their expected answers, and the ledger response passed the completion and keyword check. These are sample selections. The persisted BYOK policy and custom model IDs verify the inference path used here.

### Auto tuning retest, revision 30

The saved Factory Auto guidance asks for GPT-6 Luna or MiniMax M3.1 Flash at low effort on easy tasks, and GPT-6.2 Sol, Claude Opus 5.5, or Claude Fable 5.2 at high effort on hard tasks. Astra was removed from Auto and remains available as a pinned BYOK model.

Devbox repeated the same four prompts from revision 29. All four completed through the GPT-6 Luna BYOK route at `xhigh`, confirmed in per-message metadata with `routerId: "auto"`. The easy prompts completed correctly, the constrained path answer was correct, and the ledger response passed the completion and keyword check. These results did not meet the intended model and effort split.

GLM 5.3 Flash is enabled for Auto. GLM 5.4, Beam, and Ergo have tested 9Router aliases. The devbox catalog advertised `ollama/deepseek-v4.1-flash:1017`. The current shared DeepSeek Flash alias has no Auto mapping.

## Shared combo names published, revision 32

Factory's shared catalog now has 22 entries whose `model` value is exactly an unprefixed 9Router combo name. Provider prefixes belong in the 9Router combo targets. Composer uses the `composer-2.5` combo over Messages, while GPT-6.2 Sol and GPT-6.1 Terra use their exact-name combos over Responses.

The benchmark routes for GLM 5.4, DeepSeek V4.1 Flash 1017, Beam, Ergo, and LongCat 2.5 are individually selectable in Droid. DeepSeek 1017 points only to `ollama/deepseek-v4.1-flash:1017`, and LongCat 2.5 only to `ocg/longcat-2.5`. The org still requires BYOK for Auto. The Auto rules and ten eligible mappings were preserved.

## Shared catalog coverage, revision 33

Devbox read back all 32 live 9Router chat combos as shared Factory custom models. Each `model` value is the exact unprefixed combo name. The `search` combo is a web-search route and is outside the chat catalog. Grok 4.7 uses OpenAI Responses. The other nine additions use Anthropic Messages. BYOK-only Auto still has ten eligible models and its two routing rules.

## Latest per lineage

Use the newest verified option for each model line you actually use. Treat base, Pro, Max, and Flash as distinct tiers when they serve a purpose. Keep fast and ultrafast **variants** disabled; models whose product name is `Flash` are separate tiers, not those variants. Do not delete older routes or change defaults just to shorten the shared list.

| Lineage or tier | Preferred selection | Availability and protocol evidence |
|---|---|---|
| GPT Sol | **GPT-6.2 Sol** only | `cx/gpt-6.2-sol` is already shared as a direct Responses route; both gateway protocols passed a basic smoke test. Do not add older Sol versions; no exact-name 9Router combo was verified. |
| GPT Terra | **GPT-6.1 Terra** | Existing shared Droid ID `custom:9router-chatgpt-6-1-terra` points directly to `cx/gpt-6.1-terra`. Keep Responses; both gateway protocols returned `TERRA_OK` with a completion event. No exact-name combo was verified. |
| GLM base | **GLM 5.4** | `ocg/glm-5.4` is live and passed a basic smoke test over both gateway protocols. It was not a named combo in the inventory. No winner on reasoning was measured. |
| GLM Flash | **GLM 5.3 Flash** | Existing `glm-5.3-flash` combo; prefer Responses. This is separate from GLM 5.4 base. |
| MiniMax flagship | **MiniMax M4** | Existing `MiniMax-M4` combo; use Messages for the current shared entry. |
| MiniMax Flash | **MiniMax M3.1 Flash** | Existing `MiniMax-M3.1-Flash` combo; prefer Messages. |
| Kimi Pro | **Kimi K3.1 Pro** | Existing `kimi-k3.1-pro` combo; prefer Messages. |
| DeepSeek | **V4.1 Flash** and **V4 Pro** | Existing combos; Responses for Flash and Messages for Pro. |
| MiMo | **V2.6 Flash** and **V2.6 Pro** | Existing combos; Responses for Flash and Messages for Pro. |
| Qwen Max | **Qwen 4 Max** | Existing `qwen4-max` combo; prefer Messages. Qwen 3.8 27B is a separate model, not an older Max entry. |
| Grok | **Grok 4.7** | Existing `grok-4.7` combo; Messages passed basic smoke testing. |
| Composer | **Composer 2.5** | Existing `composer-2.5` combo; prefer Messages. |
| Gemini Argon | **Gemini 4 Argon** | Existing `gemini-4-argon` combo; prefer Messages. |

### Mistral and Beam

[Factory's built-in catalog](https://docs.factory.com/models) lists **Mistral Large 4** (`mistral-large-4`), **Mistral Medium 3.5** (`mistral-medium-3.5`), and **Beam 1.0** (`beam-1.0`). None appeared in the current Droid model picker. The 9Router catalog separately advertised `ollama/mistral-large-4`, `cf/@cf/mistralai/mistral-small-3.1-24b-instruct`, `ocg/beam-contributor`, and `ollama/beam`. None was a chat combo in this inventory. Their protocols and the equivalence of the Beam route names to Factory's Beam 1.0 were not tested. No access-policy change is implied.

### Additional devbox combos verified 2026-12-07

The saved combo names below appeared in `/v1/models` with `owned_by: "combo"`. Each returned `ROUTE_OK` and `message_stop` on the Anthropic Messages endpoint.

| Exact combo name | Upstream order |
|---|---|
| `gpt-6.2-sol` | `cx/gpt-6.2-sol` |
| `gpt-6.1-terra` | `cx/gpt-6.1-terra` |
| `glm-5.4` | `ollama/glm-5.4` → `ocg/glm-5.4` |
| `beam` | `ollama/beam` |
| `ergo` | `ollama/ergo` |
| `nemotron-3-super` | `ollama/nemotron-3-super` |
| `nemotron-3-ultra` | `ollama/nemotron-3-ultra` |
| `mistral-large-4` | `ollama/mistral-large-4` |

Both GLM 5.4 upstreams passed separately. The gateway uses ordered fallback. This check did not force an upstream failure. The Beam and Ergo names identify the Ollama routes tested here.

Existing `kimi-k2.8` (`kimi/kimi-for-coding`), `kimi-k3.1-pro` (`kimi/k3.1-pro`), and both Xiaomi MiMo V2.6 combos also passed streaming Messages. The two MiMo combos use Ollama Cloud first and OpenCode Go second. Use Kimi for Coding as a distinct route from K3.1 Pro.

To register one in Droid, use its exact combo name as the API model with provider `anthropic`, reusing the existing managed 9Router Messages base URL and credential helper. These checks verified the gateway, while Factory catalog publication is tracked separately.

### Claude additions

These four exact-name combos were saved in 9Router and all returned `COMBO_OK` with a completion event over streaming Anthropic Messages. Messages is the verified choice for a new mapping, not a head-to-head protocol winner. The existing shared Factory entries still have the older direct-route configuration.

| Exact combo name | Upstream inside 9Router |
|---|---|
| `claude-opus-5-5` | `cc/claude-opus-5-5` |
| `claude-fable-5-2` | `cc/claude-fable-5-2` |
| `claude-haiku-5-5` | `cc/claude-haiku-5-5` |
| `claude-sonnet-5-5` | `cc/claude-sonnet-5-5` |

Do not use Cloudflare routes in combos. The existing `Qwen3.8-27B` Droid entry was left unchanged; Cloudflare was the only advertised route for that exact model at the time of this check, so no new Qwen 3.8 27B combo was created.

### MiniMax discovery in the 9Router source

The change queries MiniMax's OpenAI and Anthropic model-list endpoints, merges exact IDs, and retains the static fallback. Neither upstream list returns token limits. The existing Models.dev sync supplies missing limits using the MiniMax provider key, including for newly discovered IDs. Both discovery endpoints returned HTTP 200 in a live source-level check.

Landed on 2026-12-10 as commit `f4eef65` on branch `feat/minimax-live-model-discovery-cc-fr-lau-devbox-01-20261210`, based on upstream `v0.5.131` (`4dc4d3d`), pushed to the fork `github.com/mikkihugo/9router` and opened as upstream PR <https://github.com/decolua/9router/pull/6045>. It was re-applied by intent onto the upstream base, because upstream moved the model catalog to version 3 for per-provider list prices while the local change had bumped it to 3 for MiniMax limits. On the upstream base the change is: the live resolver, the registry entry for `MiniMax-M3.1-Flash`, `passthroughModels`, MiniMax's own output limit per model, and MiniMax-only limits for a discovered model.

Verification on that branch: `npx vitest run unit/minimax-live-models.test.js unit/model-catalog-scope.test.js` gives 17 passed, and `npx eslint` is clean on the touched files. A full-suite comparison against the same base without the change shows the same 63 failures in both runs, so the change adds none.

Upstream merged it as `bf0ad380`. Since 2026-12-13 the gateway runs the fork's standalone Nix package: flake input `ninerouter`, commit `16000fef` on branch `sync/upstream-v0.6.3-fix-merge-20261218` (upstream v0.6.3 plus the fork commits, among them the Ollama server API, MiniMax M Plan search and plan-limit lock, live model lists for Agnes, keyed providers and Muse; 2026-12-20, dotfiles #191; previously `sync/upstream-master-20261214` at 0.6.2), started by `home/modules/9router.nix`. That branch also routes a discovered MiniMax model to an endpoint that advertises it. The npm bundle, `run.sh` and the four npm patch scripts (`9router-minimax-patch`, `9router-ollama-cloud-patch`, `9router-refresh-log-patch`, `9router-refresh-startup-patch`) are retired; their fixes are in the fork source or upstream. Moving the gateway means changing the commit in the `ninerouter` input URL in `flake.nix` and relocking.

The local [Models.dev](https://models.dev/api.json) cache lists `MiniMax-M3.1-Flash` under `minimax` and `minimax-coding-plan` with **1,000,000 context tokens** and **524,288 max output tokens**. The context agrees with [MiniMax's published model specs](https://platform.minimax.io/docs/guides/models-intro); the output cap is catalog metadata, not a live generation test. Use the exact provider and model ID when filling in limits; do not borrow limits from another gateway. Discovery endpoints determine which models exist, not what their token limits are.

## Procedure

1. In 9Router, create one combo per model with the exact name and single upstream shown above. The dashboard's **Combos** page or the installed local 9Router CLI can manage combos. A gateway inference key is not a dashboard admin credential.
2. Verify each exact ID in the gateway's `GET /v1/models`. Combo entries are labeled `owned_by: "combo"`. Test the selected protocol with a small streaming request, and confirm visible text plus `message_stop` (Messages) or `response.completed` (Responses).
3. Open the organization’s **Enterprise Controls → Raw Configuration**. Edit only the relevant entries in `customModels`: add Grok and Qwen if absent, and update Composer in place. Preserve unrelated models, Factory model limits, and fast/ultrafast restrictions.
4. Review the diff, then select **Review Changes → Save**. A staged settings card only opens the editor; it does not submit changes.
5. Verify the newest server revision, then start a fresh Droid session on the target client. Confirm each shared entry appears and can answer a prompt using the intended combo.

## API verification and credentials

The [documented Factory public API](https://docs.factory.com/api-reference/organization#get-api-v0-organization-enterprise-controls-history) exposes revision history:

```text
GET https://api.factory.ai/api/v0/organization/enterprise-controls/history?limit=1
```

The Factory API key is stored in OpenBao at `kv/factory`, field `api_key` (KV v2, mount `kv`, `BAO_ADDR=https://kv.centralcloud.net`). Version 2 was written on 2026-12-08. Read it into the one process that needs it and never print it:

```bash
FACTORY_API_KEY=$(bao kv get -field=api_key kv/factory) some-command
```

On 2026-12-08 this key returned HTTP 200 from both `GET /api/organization/managed-settings` and the history endpoint above. The history endpoint is read-only.

**Observed Factory app API, not public OpenAPI:** a historical `POST /api/organization/managed-settings` with a settings object and the current revision returned HTTP 200; a follow-up read verified revision 23. The trace is `.factory/sessions/-home-mhugo/23fcf555-2e54-43dc-a07e-de9abeaf1a5e.jsonl:131-135`. This confirms that the app write route exists; it does not establish support for personal API keys, a stable public contract, or that the model changes in this runbook are saved.

Do not copy, decrypt, or paste Droid's `auth.v2` credential store into a runbook or script. Do not edit `org-managed-settings.cache.json`; it is a client cache, not the shared policy.

The [shared model editor](https://app.factory.ai/settings/enterprise-controls/models) is the Factory App page, not a public API endpoint.

The current key lives in OpenBao (above). If you rotate it, write the replacement to the same path with `bao kv put kv/factory api_key=-` reading from stdin. Other approved stores:

- **SOPS + age:** use the dotfiles repository's existing `sops secrets/api-keys.yaml` workflow and the `factory_api_key` field. Add the field only through the SOPS editor.
- **OpenBao:** `kv/factory`, field `api_key` (current source of truth).

OpenBao is the source of truth. If a local integration needs an environment variable, inject it as `FACTORY_API_KEY` only into the process that needs it. Storing a key does not grant organization-admin rights or enable an undocumented API. Rotate any key pasted into chat. Do not record secret values in Git, command arguments, or this runbook.

## Last verified in this session

- On 2026-12-10 the shared org settings were read back at revision 46 with the OpenBao-stored Factory API key: 32 custom models, all with exact unprefixed 9Router combo names and `· 9Router` display names. MiniMax M3 (`custom:9router-minimax-m3`) is back in Auto.
- Doctor with a 60 s timeout: all 66 configured models answered (60 pass, 6 warn, 0 fail). The full per-model table is at the top of this file.
- Grok is `custom:9router-grok-4-7` with Factory `model: "grok-4.7"`, provider `openai`, base URL `https://rv7p6xi.abc-tunnel.us/v1`. The 9Router combo `grok-4.7` targets `gcli/grok-4.7`. No fast variant exists in the 9Router catalog and none was created.
- `droid-remote-control.service` is enabled and active with `Linger=yes`.
- The three exact-name combos were saved in 9Router and read back with the expected upstreams.
- All three returned the smoke-test marker through Anthropic Messages. Qwen 4 Max was verified in streaming mode.
- On one reasoning question, Anthropic returned the correct answer for Qwen 4 Max at high effort and Composer at default effort. Grok at high effort timed out over both tested protocols. This was a smoke test, not a model-quality benchmark.

### Token limits from Models.dev, 2026-12-10

The org managed settings had no `maxContextLimit` on 29 of the 32 custom models and no `maxOutputTokens` on 19. Six entries allowed 131,072 output tokens for models whose maker limit is 128,000, and the three MiniMax entries capped output at 131,072 where the maker allows 524,288 (M3.1 Flash, M3) or 262,144 (M4).

Limits were taken from the [Models.dev](https://models.dev/api.json) catalog, using the model maker's own entry where it exists and the reseller consensus where it does not. Reseller entries often list larger limits than the maker, so a first-party lookup is the rule.

| Model | Context | Max output | Source in Models.dev |
|---|---|---|---|
| MiniMax M3.1 Flash | 1,000,000 | 524,288 | `minimax` |
| MiniMax M4 | 1,000,000 | 262,144 | `minimax` |
| MiniMax M3 | 1,000,000 | 524,288 | `minimax` |
| Kimi K3.1 Pro | 1,048,576 | 1,048,576 | `moonshotai` |
| Kimi K3 | 1,048,576 | 1,048,576 | `moonshotai` |
| Kimi K2.8 | 262,144 | 262,144 | `moonshotai` (`kimi-k2.7-code`, the `baseModelId`) |
| GLM-5.3 Flash | 1,000,000 | 131,072 | `zai` |
| GLM-5.4 | 1,000,000 | 131,072 | `zai` |
| GLM-5.3 | 1,000,000 | 131,072 | `zai` |
| DeepSeek V4.1 Flash | 1,048,576 | 384,000 | reseller consensus, no first-party entry |
| DeepSeek V4.1 Flash 1017 | 1,048,576 | 384,000 | reseller consensus, no first-party entry |
| DeepSeek V4 Pro | 1,048,576 | 393,216 | `deepseek` |
| MiMo V2.6 Flash | 1,048,576 | 131,072 | `xiaomi` |
| MiMo V2.6 Pro | 1,048,576 | 131,072 | `xiaomi` |
| LongCat 2.5 | 1,048,576 | 262,144 | `longcat` |
| Claude Opus 5.5 | 1,000,000 | 128,000 | `anthropic` |
| Claude Fable 5.2 | 1,000,000 | 128,000 | `anthropic` |
| Claude Sonnet 5.5 | 1,000,000 | 128,000 | `anthropic` |
| Claude Haiku 5.5 | 1,000,000 | 128,000 | `anthropic` |
| GPT-6.2 Sol | 1,050,000 | 128,000 | `openai` |
| GPT-6.1 Terra | 1,050,000 | 128,000 | `openai` |
| GPT-6.2 Astra | 1,050,000 | 128,000 | `openai` |
| GPT-6 Luna | 1,050,000 | 128,000 | `openai` |
| Grok 4.7 | 500,000 | 500,000 | `xai` |
| Qwen 4 Max | 1,000,000 | 262,144 | `alibaba` |
| Gemini 4 Argon | 1,048,576 | 32,768 | `google` |
| Nemotron 3 Super | 262,144 | 65,536 | `ollama-cloud` |
| Nemotron 3 Ultra | 262,144 | 128,000 | `ollama-cloud` |
| Beam | 1,048,576 | 131,072 | `ollama-cloud` |
| Ergo | 1,048,576 | 131,072 | `ollama-cloud` |
| Mistral Large 4 | 1,048,576 | 262,144 | `mistral` |

Composer 2.5 keeps its 8,192-token output cap and no context limit. It is not in Models.dev, and its `baseModelId` is `kimi-k2.7-code`, so any limit would be borrowed rather than measured. Grok 4.7 is the one to watch: at 500,000 tokens its context is half that of the other 1M models, so it compacts sooner.

### Writing org managed settings

The org write contract is `POST https://api.factory.ai/api/organization/managed-settings` with the complete `settings` object and the current `revision`. Read the revision first, preserve every unrelated field, POST, then read back and verify.

The server validates `baseModelId` against the set of supported built-in model IDs and rejects unknown values with HTTP 400 (`settings.customModels.<i>.baseModelId: Must be a supported built-in model ID`). Not every ID in the Droid binary catalog is accepted there. When a combo name already equals a built-in model name, Droid auto-detects the built-in behavior, so an explicit `baseModelId` is optional and adding a rejected value blocks the whole write.
