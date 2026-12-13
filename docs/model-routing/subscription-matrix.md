# Subscription matrix

Last updated: 2026-12-10 (agent read of the live meters and the 9Router
connection table). Living file — update numbers from each console.
Operator rules: all subscriptions are usable by towers/automated TUIs (kimi, jcode, qoder, codex, claude);
no ToS gating in routing. Value multiple = list-price cost of usable tokens ÷ monthly price.
"Blend" = 90% input (80% cached) / 10% output at list price. d = doubt 0–4; shared falsifier:
the vendor console or official page shows a different number.

## How the numbers below were read

One command reads all four headless meters:

```bash
python3 docs/model-routing/probe-usage.py
```

It reads each credential from the 9Router connection table
(`~/.9router/db/data.sqlite`, table `providerConnections`), passes it straight
into the request, and never prints it. The old script read
`~/.kimi-code/config.toml`, which no longer carries these keys.

| Provider | Endpoint | Credential field | Windows |
|---|---|---|---|
| minimax | `https://api.minimax.io/v1/token_plan/remains` | `$.apiKey` | 5h interval, week |
| ollama | `https://ollama.com/api/balance` | `$.apiKey` | session, week |
| opencode-go | `https://opencode.ai/inference/go/v1/usage` | `$.apiKey` | rolling, week, month |
| kimi | `https://api.kimi.com/coding/v1/usages` | `$.accessToken` | week, 5h window |

API-key providers store `$.apiKey`; OAuth providers store `$.accessToken`. A
provider read with the wrong field returns nothing, so the field matters.

ChatGPT Pro and Claude Max have no headless meter. Their numbers are console
reads and are marked as such below.

## What is actually wired

`providerConnections` holds 20 rows, 18 active, across 19 distinct provider
names. The two inactive rows are `cloudflare-ai` and `kimchi`. Read with:

```bash
sqlite3 ~/.9router/db/data.sqlite \
  "select provider, name, authType, priority
   from providerConnections where isActive=1
   order by provider, priority;"
```

| Provider | Connection | Auth | Priority |
|---|---|---|---|
| claude | Account 1 | oauth | 1 |
| clinepass | <mikael@dndnordic.se> | oauth | 1 |
| codex | <mikael@dndnordic.se> | oauth | 1 |
| gemini | mhugo | apikey | 1 |
| github | mikkihugo | oauth | 1 |
| grok-cli | <mikki@hugo.dk> | oauth | 1 |
| kilo-gateway | mhugo | apikey | 1 |
| kilocode | <mikki@hugo.dk> | oauth | 1 |
| kimi | Account 2 | oauth | 1 |
| kiro | Account 1 | oauth | 1 |
| minimax | MiniMax API Coding Plan | apikey | 1 |
| minimax | MiniMax API Backup | apikey | 2 |
| nvidia | mhugo | apikey | 1 |
| ollama | Ollama1 | apikey | 1 |
| opencode-go | OpenCode Go | apikey | 1 |
| openrouter | Production | apikey | 1 |
| qoder | <mikael@dndnordic.se> | oauth | 1 |
| xai | <mikki@hugo.dk> | oauth | 1 |

## Seven-day provider spend

Source: `~/.9router/db/data.sqlite`, table `usageHistory`, window
`timestamp > datetime('now','-7 days')`. Read with:

```bash
sqlite3 ~/.9router/db/data.sqlite \
  "select provider, count(*), round(sum(cost),2)
   from usageHistory
   where timestamp > datetime('now','-7 days')
   group by provider order by 2 desc;"
```

Read 2026-12-10, cutoff `2026-12-03 21:10:13`. Counts drift between reads, so
compare only against the same window and command.

| Provider | Calls | Cost |
|---|---|---|
| minimax | 18,511 | $757.26 |
| openai-compatible-chat-de8e794a… | 5,244 | $175.96 |
| claude | 4,505 | $567.41 |
| codex | 4,071 | $6.80 |
| github | 891 | $76.31 |
| opencode-go | 699 | $60.46 |
| ollama | 526 | $8.52 |
| grok-cli | 134 | $0.07 |
| kimi | 93 | $0.28 |
| openai-compatible-chat-e31d6f56… | 49 | $2.43 |
| xai | 27 | $0.18 |
| minimax-code-global | 9 | $0.01 |
| kiro | 4 | $0.06 |
| nvidia | 1 | $0.00 |

The two `openai-compatible-chat-<uuid>` rows are per-combo proxy routes, not
subscriptions. They are listed so the row count reconciles with the table
above.

## Index — value per $ and live use (read 2026-12-10 ~21:10Z)

Value × = est. list-price worth ÷ price (see table below; d=2–3). Live use is
from each plan's quota endpoint, observed now (d=0) unless marked otherwise.

| Rank | Plan | Value × | Live use now | Fully used? | Action |
|---|---|---|---|---|---|
| 1 | MiniMax Token Plan ×2 keys | ~20× | coding-plan: 5h 85%, week 100% left; backup: 5h 100%, week 87% left | **No** | take volume work, explorers, mission workers. Already the largest consumer at 18,511 calls in seven days |
| 2 | Ollama Cloud | ~3× (d=3) | session 99.5%, weekly 89.4% left | **No, underused** | take the review roles: Ergo specialist review, Mistral security review, GLM Flash quick review. 526 calls in seven days |
| 3 | Kimi Code plan | unknown | week limit 100, used 4, remaining 96; 5h window limit 100, used 2, remaining 98 | **No** | take `bug-hunter`. The device-code session refreshes cleanly |
| 4 | opencode-go (Go $10) | ~30× (caps $1,200 list) | rolling 3%, weekly 49%, monthly 27%, all status ok | **No** | take Qwen hard-case validation and LongCat long-horizon execution. The operator reports the 5h allowance draining fast |
| 5 | ChatGPT Pro | high (frontier, unpublished caps) | console read, no headless meter | unknown | take review, planning, debugging, release and security gates |
| 6 | Claude Max 20× | high | console read, no headless meter | unknown | no droid is pinned here; the operator rejected Opus |
| 7 | GitHub Copilot Pro+ $39 | ? | usage-based since 2026-06-01; 891 calls, $76.31 in seven days | unknown | record the spend; no routing decision yet |
| 8 | Qwen Token Plan | unknown (credits) | console only | unknown | research / review on qwen3.8-max; check credits in console |
| 9 | Z.ai GLM Coding | unknown (credits) | not configured as a provider here | **0% (unused)** | adding the provider is a separate decision |
| 10 | Xiaomi MiMo plan | unknown | plan paid, key previously 401 | **0% (broken)** | fix the key, or MiMo via opencode-go only |
| 11 | Qoder | unknown | not probed | unknown | read tier and usage from qodercli |
| — | DeepInfra PAYG | 1× | balance n/a | n/a | last resort only |

**Summary:** MiniMax carries the volume and Ollama Cloud is the plan carrying
the least. Kimi and opencode-go have room. ChatGPT Pro and Claude Max can only
be read from a console.

### Slicing so every sub is used (fill order)

1. **Volume work on MiniMax:** both keys, the largest consumer and the plan with
   the most quota headroom. The `worker`, `repo-explorer` and mission workers
   live here.
2. **Review work on Ollama Cloud:** the plan is the least used and has a wide
   quota. The `specialist-reviewer`, `security-specialist` and `quick-reviewer`
   roles live here.
3. **Recall work on Kimi:** the weekly and 5h windows are nearly untouched.
   `bug-hunter` lives here.
4. **Contested and long-horizon work on opencode-go:** one shared allowance
   across models, so it takes `hard-case-validator` (Qwen 4 Max) and
   `long-horizon-executor` (LongCat 2.5), not everything.
5. **Frontier plans for the few expensive tokens:** ChatGPT Pro for review and
   planning. No droid is pinned to Claude Max.
6. **Credit plans (Qwen, Z.ai) for diversity:** a second-vendor reviewer and
   research synthesis.
7. **PAYG (DeepInfra) only when every plan in that size class is exhausted.**

Per mission, roughly: scouts + verify + volume coding on MiniMax (~80% of tokens) →
review on Ollama Cloud or Kimi → plan on ChatGPT Pro → escalation on the paid
frontier plans. Re-read this index weekly by re-running the probe.

## Plan details

| Plan ($/mo) | Quota mechanism → usable tokens | Eff. $/1M | Value × | Models unlocked | Probe |
|---|---|---|---|---|---|
| MiniMax Token Plan — coding-plan + backup keys (Plus $22 / Max $55 / Ultra $132) | 5h rolling + weekly bar; est. Plus ~1.7B, Max ~5.1B, Ultra ~12.5B tok/mo (d=3) | ~0.011 (Max, d=3) | ~20× (d=3) | MiniMax-M3, M3.1-Flash-Preview, M2.7 | `GET api.minimax.io/v1/token_plan/remains` (live) |
| opencode-go (Go $10 / Go Plus $40) | per-model $ cap: 20%/5h, 50%/week, 100%/month. Go: DS V4.1-Flash $60≈674M tok, GLM-5.3-Flash $60≈606M, M3 $60≈276M, GPT-6 Luna $15≈200M, GLM-5.3 $15≈17M, Qwen3.8-Max $15≈13M, Grok 4.7 $15≈11M, K3 $15≈6.6M (Go Plus ≈2–8× per model) | ~0.01–0.03 | 30–120× (caps total $1,200 list on Go; realistic ~30×, d=2) | ~30 models incl. Grok 4.7, GPT-6 Luna, Qwen3.8 Max/Flash, K3, GLM-5.3(-Flash), DS V4.x, M3 | `/zen/go/v1/usage` (needs `x-opencode-session`) |
| Ollama Cloud (Pro $20 / Max $100) | session + weekly %; metering unclear (GPU-time vs $60/$300 credits, d=3) | ? | ~3× if credits (d=3) | glm-5.3(-flash), kimi-k3, deepseek-v4-pro, minimax-m3, nemotron-3-ultra | `/api/balance` (live) |
| Kimi Code ($19 / $39 / $99 / $199; tier TBD) | weekly + 5h windows, unpublished | ? (d=4) | ? | **K3 (1M), K3-256k, K2.8 (kimi-for-coding), K2.7 highspeed** | `api.kimi.com/coding/v1/usages` (live) |
| Qwen Token Plan / qwencloud (Lite ~$6–8 … Pro ~$68–80; tier TBD) | monthly credits (Pro 180k); weekly window removed 2026-09-22 | ? (d=4) | ? | qwen3.8-max/flash, glm-5.3, deepseek-v4-pro, deepseek-v4.1-flash | console only |
| Xiaomi MiMo plan (price TBD) | lowest tier ≈500M tok after 2026-05-27 raise (d=3) | ? | ~ $84 list per 500M (MiMo-V2.6-Pro blend) | mimo-v2.5/2.6 (pro/flash) | console only; key currently 401 |
| Z.ai GLM Coding (Lite $18; Pro ~$72–80, Max ~$160–168, d=2) | credits per 5h/week: 2k/10k, 12k/60k, 28k/140k; token multiplier unpublished | ? (d=4) | ? (GLM-5.3 API blend $0.879) | GLM-5.3, GLM-5.3-Flash (= "Express") | TBD |
| Qoder (tier/price TBD, d=3) | TBD — read from qodercli/console | ? | ? | TBD (qodercli at `~/.local/bin/qodercli`) | TBD |
| ChatGPT Pro $200 / $500 | no 5h window; weekly unpublished; $200 ≈ 10–20× Plus, $500 ≈ 25× (d=3); rough 92M / 230M counted tok/week (d=3) | ? | high (GPT-6 Sol blend $1.50, Astra $7.52) | GPT-6.1 Sol, Astra, Luna via codex; Ultrafast on $500 | console read, no headless meter |
| Claude Max 20× $200 | 5h + weekly, Opus counted separately, unpublished (d=3) | ? | high (Opus 5.5 blend $2.86) | Opus 5.5, Sonnet 5.5, Fable 5.1 | console read, no headless meter |
| SuperGrok Heavy $300 | app limits; no API credits included | n/a | — | Grok in app; for automation use xAI API ($2/$6) or opencode-go/grok-4.7 | — |
| GitHub Copilot Pro+ $39 | usage-based since 2026-06-01 (legacy 1,500 premium requests) | ? | ? | Copilot clients | — |
| DeepInfra (PAYG) | balance | = list | 1× (often cheapest list) | GLM-5.3 $0.9/$4, M3 $0.28/$1.10, DS V4-Flash, Qwen3.8-27B, K3, gpt-oss | `/v1/me` (no balance) |

## Open gaps

- Operator's actual tier on MiniMax, Kimi, Qwen, Z.ai, Ollama, Qoder — fill from consoles.
- ChatGPT Pro and Claude Max usage: console read only, no headless meter.
- Xiaomi key 401; opencode Zen 403 on model access.
- The 24/7 board sweep automation `6c9538a8-54af-4023-b604-3a74d66653cc` stays on
  `custom:9router-minimax-m3-1-flash`: its job is read-only board and Infra
  health checking, where a cheap model is correct, and the MiniMax weekly quota
  reads 100%. Ask the owner on the coordination board whether to move it; the
  choice does not gate the routing work.

Sources: platform.minimax.io token-plan pricing; codingplan.org/en/plans/minimax; opencode.ai/docs/go;
devtoolhub Ollama; codeagentswarm Kimi; alibabacloud token-plan overview; 36kr MiMo; docs.z.ai/devpack;
aipricing.guru GLM; developersdigest Codex limits; claudelog limits; ai-toolbox Grok; docs.github.com Copilot requests;
models.dev cache `~/.cache/opencode/models.json` (2026-09-27).
