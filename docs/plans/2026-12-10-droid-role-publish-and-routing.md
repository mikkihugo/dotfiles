# Plan: publish the droid roles and route the subscriptions

Status: implemented
Owner: factory agent on cc-fr-lau-devbox-01
Last verified: 2026-12-10
Source: operator request "plan all", following commit 860cda2
Canonical issue/ADR/spec: none

Repository for every path below: `/home/mhugo/.dotfiles`. Plan file lives at
`docs/plans/2026-12-10-droid-role-publish-and-routing.md`.

## Goal

Three things, in dependency order:

1. Get the six new specialty droids and the droid model pins onto `main`,
   which today they cannot reach: `860cda2` is local-only and the branch
   conflicts.
2. Repair the droid pins that name model ids the shared catalog no longer
   serves, so those droids stop silently running on a fallback.
3. Route each paid subscription to the role its quota shape actually suits,
   using the live meter readings instead of the 2026-10-11 matrix.

Purpose: the droid role set is only useful if it reaches `main` and if the
quota each subscription spends is matched to the work it is good at.

Consumer: the operator driving Droid on cc-fr-lau-devbox-01, and every
later agent that dispatches a droid and inherits its model pin.

## Evidence, read 2026-12-10

### Publication state (Forgejo, `mhugo/dotfiles`)

- PR #136 is closed and merged. Its head was `17ace7de`, not `6adeef5`.
  The handoff instruction "keep #136 on tip 6adeef5" is stale.
- Local branch `unify-sync-direnv-20261208` is at `860cda2`, 6 ahead and
  0 behind `origin/unify-sync-direnv-20261208` (`17ace7de`).
- `860cda2` is not on the remote. `forgejo__repo_list_commits` with
  `sha=860cda2` returned 404.
- `origin/main` is `ad8a6b9d`, moved on 2026-12-10.
- `git cherry origin/main HEAD` marks `ec28630` as already applied through
  #146. The other five droid commits are not on `main`.

### No CI in this repository

`origin/main` contains no `.forgejo/workflows` and no `.github/workflows`.
The Forgejo Actions API answers, but no workflow exists, and PR #136's
combined commit status was empty. The real gates are the flake checks, the
alejandra and statix linters, the lefthook pre-commit chain, and the Hydra
jobs. No plan step may depend on a CI run being green.

### Live defect on `main`

`origin/main:config/factory/droids/scrutiny-feature-reviewer.md` and
`origin/main:config/factory/droids/user-testing-flow-validator.md` both pin
`custom:Ollama-Cloud:-deepseek-v4-pro-18`. No id in that family exists in
the shared catalog; the whole `custom:Ollama-Cloud:*` prefix is gone. A
droid naming an undefined id does not error, it falls back.

`origin/main:config/factory/droids/worker.md` has no `model:` field at all,
so the volume worker runs on whatever the session default is.

### Portability defect on this branch

Six of the fourteen droid files pin `custom:chatgpt-gpt-6-2-sol` or
`custom:chatgpt-gpt-6-1-terra`. Both live in this host's personal
`~/.factory/settings.json`, not in the shared org catalog, which instead
carries `custom:9router-chatgpt-6-2-sol` and
`custom:9router-chatgpt-6-1-terra`.

Home Manager installs `config/factory/droids/*.md` into `~/.factory/droids/`
on every host that uses this flake. On any host without the personal
entries, those six droids silently fall back. On `main` today they pin
shared ids, so this branch would regress portability for them.

### Live quota state (read 2026-12-10, d=0)

- MiniMax coding plan, `token_plan/remains`, general entry: 5h interval
  72% remaining, weekly 100%.
- MiniMax backup, same endpoint: interval 100%, weekly 87%.
- OpenCode Go, `inference/go/v1/usage`: rolling 3%, weekly 49%, monthly 27%.
  All three meters report status `ok`.
- Ollama Cloud, `api/balance`: session 99.99%, weekly 89.47%.
- Kimi, `coding/v1/usages`: weekly limit 100, used 4, remaining 96.
- ChatGPT Pro and Claude Max have no headless meter. Their quota is read
  from the vendor console and must be recorded as a console read, with the
  date and the tier shown.

### Provider connections actually wired

`~/.9router/db/data.sqlite`, table `providerConnections`: 20 rows, 18
active, across 19 distinct provider names. The 18 active ones are claude,
clinepass, codex, gemini, github, grok-cli, kilo-gateway, kilocode, kimi,
kiro, minimax (two keys), nvidia, ollama, opencode-go, openrouter, qoder,
and xai. `cloudflare-ai` and `kimchi` are inactive.

### Seven-day provider spend

Source: `~/.9router/db/data.sqlite`, table `usageHistory`, window
`timestamp > datetime('now','-7 days')`. Calls, then input tokens, then cost.

- minimax: 18,295 calls, $755.70
- openai-compatible proxy: 5,244 calls, $175.96
- claude: 4,505 calls, $567.41
- codex: 4,071 calls, $6.80
- github: 891 calls, $76.31
- opencode-go: 699 calls, $60.46
- ollama: 526 calls, $8.52
- grok-cli: 134 calls, $0.07
- kimi: 93 calls, $0.28

Input-token counts are in the ledger too and are recorded in the matrix
rather than here, since they drift between reads. Any number in this plan
is only comparable with the command that produced it, so the matrix must
carry the command and the window next to each figure.

### Role assignments already live on this host

Committed as `860cda2`, installed to `~/.factory/droids/`, verified by
dispatching each droid and reading back the model it ran on.

- `bug-hunter` uses `custom:9router-kimi-k3-1-pro`
- `specialist-reviewer` uses `custom:9router-ergo`
- `security-specialist` uses `custom:9router-mistral-large-4`
- `hard-case-validator` uses `custom:9router-qwen4-max`
- `quick-reviewer` uses `custom:9router-glm-5-3-flash`
- `long-horizon-executor` uses `custom:9router-longcat-2-5`

All six ids answer on the local gateway at
`http://127.0.0.1:20128/v1/models` (333 ids) and on the shared Factory
catalog (`droid doctor --checks custom-models`, 2026-12-10).

## Assumptions and doubt

- Claim: `main`'s stale `custom:Ollama-Cloud:-deepseek-v4-pro-18` pin
  degrades to a fallback rather than erroring. Doubt 2. Falsifier: a dispatch
  of `scrutiny-feature-reviewer` from a session holding `main`'s file reports
  its running model. If it errors instead, the fix differs.
- Claim: the five local droid commits are wanted on `main` as one change.
  Doubt 1. Falsifier: the owner says otherwise. The operator asked for the
  roles; this is only the delivery path.
- Claim: the operator wants the 24/7 sweep moved off MiniMax Flash. Doubt 3.
  Falsifier: the operator says the sweep should stay cheap. MiniMax weekly
  quota is at 100% now, so there is no pressure today.
- Claim: cutting a branch from `origin/main` rather than pushing the merged
  branch is acceptable. Doubt 1. Falsifier: the owner wants the commits on
  the existing branch line. Pushing to a merged branch opens no reviewable
  PR, which is the point of the branch.

## Ownership matrix

- `config/factory/droids/*.md`, `home/modules/files.nix`, `flake.nix`,
  `tests/`: this repo. New files and pins.
- `~/.factory/droids/*.md`: this host, Home Manager. Already updated by
  direct copy; `hms` deferred.
- `~/.factory/models.md`: this host. Role table already written, but it
  lists the personal-only ids and Task 4 updates it.
- `~/.factory/settings.json`: this host. Untouched so far.
- Forgejo PR: owner. Branch and PR cut here, merged by the owner.

## Phase gate table

- T1 branch and cherry-pick. Gate: the five commits apply, every droid
  carries the intended final pin, `flake.nix` keeps both the
  `shared-agent-board` and `factory-droid-roles` checks, and
  `git cherry -v origin/main <branch>` marks all five `-`. Fails closed on
  any conflict left unresolved or any check lost from `flake.nix`.
- T2 pin repair. Gate: `tests/test_factory_droid_roles.py` passes and every
  pin resolves in the shared catalog. Fails closed on any id absent from
  the shared catalog.
- T3 publish. Gate: PR opened against `main` and the repository's own gates
  pass. The agent never merges.
- T4 routing. Gate: meters re-read and recorded in `docs/model-routing/`.
  Fails closed on any plan reading worse than before the change.
- T5 local install. Gate: `~/.factory/droids/` matches
  `config/factory/droids/` in both directions. Fails closed on any drift.

### Agent-owned gates, and the owner-owned one

The agent can prove T1, T2, T4 and T5 itself. It cannot prove T3: merging is
the owner's decision, and the agent must not merge.

- Agent-owned completion: branch exists, tests green, PR open against
  `main`, repository gates green on the branch, local install reconciled.
- Owner-owned completion: the owner merges the PR. When the owner does not
  merge within two working days, the agent posts the PR link and the
  branch tip on the coordination board and stops. It does not push again,
  does not rebase repeatedly, and does not open a second PR.

## Tasks

### Task 1: Land the droid pins on main

Status: implemented
Proof: branch `chore/factory-droid-roles-20261210`, PR
[156](https://git.centralcloud.net/mhugo/dotfiles/pulls/156). `git cherry -v
origin/main HEAD` marks all ten commits `+` (none already on `main`). The
six specialty droid files are on the branch. `flake.nix` keeps both
checks: `grep -c shared-agent-board` and `grep -c factory-droid-roles`
both print 2.
Blocker: none

Preconditions. Verify each before the first edit. If any fails, stop and
re-plan rather than editing on a stale base.

- [ ] Confirm the repository and the base commit:

      ```bash
      cd /home/mhugo/.dotfiles
      git fetch origin
      git rev-parse --abbrev-ref HEAD
      git rev-parse origin/main
      git status --short
      ```

      Expect branch `unify-sync-direnv-20261208` and an `origin/main` SHA
      that matches the one in the Evidence section. If `origin/main` moved
      since 2026-12-10, re-check the ledger and the conflict set before
      continuing.

- [ ] Confirm the files this plan names exist:

      ```bash
      ls config/factory/droids/
      ls tests/test_factory_droid_roles.py
      ls flake.nix home/modules/files.nix
      ```

- [ ] Confirm the catalog file and the rollback backup:

      ```bash
      ls -l ~/.factory/org-managed-settings.cache.json
      ls ~/.factory/.bak-droids-20261210T095202Z/
      ```

      The backup holds the eight original droid files and `models.md`. The
      six new droids are correctly absent: it is the state before the
      specialty roles, so rolling back means removing the new files, not
      restoring these.

- [ ] Work in a dedicated clone, not the primary checkout. The primary
      carries unrelated WIP that differs between `HEAD` and `origin/main`,
      so `git switch` there aborts with "local changes would be
      overwritten". A separate clone leaves that WIP untouched:

      ```bash
      rm -rf /tmp/droid-roles-delivery
      git clone --shared /home/mhugo/.dotfiles /tmp/droid-roles-delivery
      cd /tmp/droid-roles-delivery
      git checkout -b chore/factory-droid-roles-20261210 origin/main
      ```

- [ ] Cherry-pick the five commits, letting the branch side win the droid
      file conflicts:

      ```bash
      git cherry-pick -X theirs 7c3dfca 0e3ddb1 00798bb 7a5eb22 860cda2
      ```

      Verified on 2026-12-10 in a clean clone: all five apply, with no
      empty commit and no stall. The `-X theirs` strategy takes the tip's
      version of each conflicting droid file, which is exactly the intended
      final pin.

- [ ] Repair `flake.nix` by hand. `-X theirs` also takes the tip's
      `flake.nix`, and that drops `main`'s `shared-agent-board` check, so
      the check must be put back:

      ```bash
      grep -c shared-agent-board flake.nix
      ```

      Expect `0` right after the cherry-pick. Restore the
      `shared-agent-board` block from `origin/main` and keep it beside the
      `factory-droid-roles` block. Then confirm both are present:

      ```bash
      grep -c shared-agent-board flake.nix
      grep -c factory-droid-roles flake.nix
      ```

      Expect `2` and `2`. A `0` on either means a check was lost.

- [ ] Confirm the droid pins are the intended ones:

      ```bash
      for f in config/factory/droids/*.md; do
        printf '%-34s %s\n' "$(basename "$f")" \
          "$(sed -n 's/^model: //p' "$f" | head -1)"
      done
      ```

- [ ] Run the repository's own gates:

      ```bash
      python3 tests/test_factory_droid_roles.py
      nix build .#checks.x86_64-linux.factory-droid-roles
      nix build .#checks.x86_64-linux.shared-agent-board
      alejandra --check flake.nix home/modules/files.nix
      ```

- [ ] Confirm patch equivalence against `main`:

      ```bash
      git cherry -v origin/main HEAD
      ```

      All five commits must be marked `-`. A `+` means the patch is not on
      `main` yet. The original SHAs will not appear in `git log
      origin/main`, because a cherry-pick mints new ones.
- [ ] Push the branch and open a PR against `main`. The owner merges; the
      agent does not.

### Task 2: Repair the pins that name missing ids

Status: implemented
Proof: no droid names a model id absent from the shared catalog. All
fourteen pins were read back through the catalog and the live 9Router
gateway: every id is in revision 46 and every combo answers on
`http://127.0.0.1:20128/v1/models`.
Blocker: none

Task 1's cherry-pick already replaces `main`'s stale
`custom:Ollama-Cloud:-deepseek-v4-pro-18` with the branch's
`custom:chatgpt-gpt-6-2-sol` and `custom:chatgpt-gpt-6-1-terra`, and
already gives `worker.md` its `model:` field. Task 2 therefore does not
rewrite those lines. It moves them onto shared ids, which is the remaining
defect.

- [ ] Confirm the current state before editing, so the edit is not a no-op:

      ```bash
      grep -rn "custom:chatgpt-" config/factory/droids/
      ```

- [ ] Replace the personal-only ids with the shared catalog's equivalents
      in these six files: `debugger.md`, `release-readiness.md`,
      `scrutiny-feature-reviewer.md`, `security-reviewer.md`,
      `mission-plan-validator.md`, `user-testing-flow-validator.md`.

      - `custom:chatgpt-gpt-6-2-sol` becomes
        `custom:9router-chatgpt-6-2-sol`
      - `custom:chatgpt-gpt-6-1-terra` becomes
        `custom:9router-chatgpt-6-1-terra`

      The shared ids route the same GPT models over the 9Router gateway to
      the Codex provider, so they draw on the same ChatGPT Pro plan. The
      personal ids stay in this host's own `~/.factory/settings.json`, which
      is where the operator put them deliberately.

      For the review droids, the Kodus PR-review benchmark measured 92.8%
      precision for GPT-6.1 Sol. That figure belongs to that model and is
      not claimed for the newer 6.2 tier, which is what these ids name.
- [ ] Confirm the new pins resolve. Parse the JSON rather than grepping it,
      and read only the id field:

      ```bash
      python3 - <<'PY'
      import json
      path = '/home/mhugo/.factory/org-managed-settings.cache.json'
      d = json.load(open(path))
      ids = {m['id'] for m in d['managedSettings']['customModels']}
      for i in ('custom:9router-chatgpt-6-2-sol',
                'custom:9router-chatgpt-6-1-terra',
                'custom:9router-minimax-m3-1-flash'):
          print(i, 'OK' if i in ids else 'MISSING')
      PY
      ```

      All three must print `OK`. A `MISSING` line means the id is not in the
      shared catalog and the droid would fall back on other hosts.
- [ ] Commit these repairs to the Task 1 branch, before the PR is opened.

### Task 3: Make the test fail closed on an unknown id

Status: implemented
Proof: `python3 tests/test_factory_droid_roles.py` runs 6 tests, pass.
Fail-closed was proved by setting `worker.md` to
`custom:9router-nonexistent-xyz`: the test failed naming that id, and the
correct pin was restored. The fixture carries `catalogRevision: 46` and
`refreshed: 2026-12-10`.
Blocker: none

The current test keeps a hardcoded `ALLOWED_MODELS` set that includes the
two personal-only ids, so it passes a branch that still has the
portability defect. Replace that set; do not extend it.

- [ ] Commit a source-stamped catalog fixture:

      ```bash
      python3 - <<'PY' > tests/factory_model_catalog.json
      import json
      path = '/home/mhugo/.factory/org-managed-settings.cache.json'
      d = json.load(open(path))
      ids = sorted(m['id'] for m in d['managedSettings']['customModels'])
      print(json.dumps({
          'catalogRevision': d['revision'],
          'refreshed': '2026-12-10',
          'ids': ids,
      }, indent=2))
      PY
      ```

      The revision and refresh date travel with the ids, so a later reader
      can tell how old the list is.
- [ ] Change the test to load that fixture, delete the `ALLOWED_MODELS`
      set, and fail when an id is absent from the fixture. Use `json.load`
      rather than grepping, and fail closed when the fixture is missing
      rather than falling back to a default list.
- [ ] Prove the test now catches the defect. Temporarily set one droid's
      pin to an id that is not in the fixture, run the test, and confirm it
      fails with that id named. Then restore the correct pin and confirm it
      passes:

      ```bash
      python3 tests/test_factory_droid_roles.py
      ```

- [ ] Run the repository's gates:

      ```bash
      python3 tests/test_factory_droid_roles.py
      nix build .#checks.x86_64-linux.factory-droid-roles
      nix build .#checks.x86_64-linux.shared-agent-board
      ```

### Task 4: Record the live routing

Status: implemented
Proof: `docs/model-routing/subscription-matrix.md` and
`docs/model-routing/model-matrix.md` carry 2026-12-10 readings, the
doubt tags, the 18 active provider connections, the seven-day spend with
its command, and the fourteen-droid role table with the shared ids.
`~/.factory/models.md` carries the same role table.
Blocker: none

Both files are dated 2026-10-11 and describe a different fleet: MiniMax as
"nearly idle" when it now carries the volume, OpenCode Go as "maxed" when its
monthly meter reads 27%, Kimi as "probe failed, both stored tokens return
401" when the device-code session refreshes cleanly, and no mention of
LongCat, Amazon Ergo, Mistral Large 4, or Qwen 4 Max.

- [ ] Rewrite the index table in
      `docs/model-routing/subscription-matrix.md` from the live readings
      above. Keep a dated "Last verified" line and doubt tags on anything
      not directly observed.
- [ ] Record the eighteen active provider connections as the authoritative
      list of what is wired, so the matrix describes the machine and not a
      plan for it. Filter to active rows and read names only, never
      credentials:

      ```bash
      sqlite3 ~/.9router/db/data.sqlite \
        "select provider, name, authType, priority
         from providerConnections where isActive=1
         order by provider, priority;"
      ```

- [ ] Update the role table in `docs/model-routing/model-matrix.md` to the
      fourteen droids that now exist. Use the shared ids that Task 2
      settles, so the repo document does not contradict the pins.
- [ ] Update `~/.factory/models.md` in the same pass. Its role table still
      lists the personal-only ids, which would contradict the pins Task 2
      changes.
- [ ] Record the reading commands so the next update is one command per
      provider, with the window and cutoff next to each number. Two
      credential shapes exist, so two commands:

      ```bash
      # apikey providers: minimax, ollama, opencode-go, openrouter, nvidia
      sqlite3 ~/.9router/db/data.sqlite \
        "select json_extract(data,'\$.apiKey')
         from providerConnections
         where provider='opencode-go' limit 1;"
      ```

      ```bash
      # oauth providers: claude, codex, kimi, github, xai, grok-cli, qoder
      sqlite3 ~/.9router/db/data.sqlite \
        "select json_extract(data,'\$.accessToken')
         from providerConnections
         where provider='kimi' limit 1;"
      ```

      Pass the value straight into `curl -H "Authorization: Bearer $KEY"` on
      the same command line, so it stays in a shell variable. Never echo
      it, never paste it into a document, never commit it. Note that
      `docs/model-routing/probe-usage.py` already covers minimax, ollama
      and opencode-go; extend it for Kimi rather than writing a second
      script.

### Task 5: Route the subscriptions to their quota shapes

Status: implemented
Proof: the four headless meters were re-read after the routing change with
`python3 docs/model-routing/probe-usage.py`: minimax coding plan 5h 85% /
week 100%, minimax backup 5h 100% / week 87%, ollama session 99.5% / week
89.4%, opencode-go rolling 3% / week 49% / month 27% (all status ok), kimi
week 100 limit with 4 used and 96 remaining, 5h window 100 limit with 2
used. The two console-read plans are recorded as console reads.
Blocker: none. The sweep automation stays on MiniMax M3.1 Flash by
default; the owner was asked on the coordination board and the choice does
not gate completion.

Reading the meters against the roles each plan is good at:

- MiniMax, both keys. Quota shape: 5h interval plus weekly, 72% and 87%
  weekly remaining. Should take volume work and mission workers. Already the
  largest consumer at 18,295 calls over seven days.
- ChatGPT Pro $500. Quota shape: weekly only, no 5h limit. Should take
  review and plan. The `debugger`, `release-readiness`,
  `scrutiny-feature-reviewer`, `security-reviewer`, `mission-plan-validator`,
  and `user-testing-flow-validator` pins live here, plus the two Terra pins.
  No headless meter: read the tier from the console and mark it as such.
- Claude Max 20x. Quota shape: weekly only. No droid is pinned here: the
  operator rejected Opus. Its 4,505 calls and $567 came from other clients,
  not from Droid droids. No headless meter either.
- Kimi. Quota shape: legacy, weekly plus 5h window, 4 of 100 used. Should
  take `bug-hunter`. Kimi had the highest bug-finding recall of the 14 models
  benchmarked.
- OpenCode Go. Quota shape: rolling 5h at 20% of the monthly allowance,
  weekly 50%, one shared allowance across models. `hard-case-validator` on
  Qwen 4 Max and `long-horizon-executor` on LongCat 2.5 draw here. The
  operator reported the 5h allowance draining fast, which matches Qwen 4
  Max's long reasoning.
- Ollama Cloud. Quota shape: session plus weekly, 89.47% weekly remaining.
  Should take `specialist-reviewer` on Ergo, `security-specialist` on
  Mistral Large 4, and `quick-reviewer` on GLM-5.3 Flash. 526 calls and
  $8.52 over seven days: heavily underused.
- GitHub Copilot Pro+ $39. Quota shape: usage-based since 2026-06-01.
  891 calls and $76.31 over seven days. No droid is pinned here and no
  routing decision is made in this plan; the matrix records the spend so
  the plan does not keep missing a paid plan.
- GLM via Z.ai. Not configured as a provider here.
  `quick-reviewer` reads `ollama-openai` then `ocg`, so the Z.ai plan stays
  unused. Adding the provider is a separate decision, not a change to make
  here.

- [ ] Default action on the 24/7 sweep automation
      `6c9538a8-54af-4023-b604-3a74d66653cc`: leave it on
      `custom:9router-minimax-m3-1-flash`. Its job is read-only board and
      Infra health checking, where a cheap model is correct, and MiniMax
      weekly quota is at 100% today, so there is no pressure. Ask the owner
      on the coordination board whether to move it, and proceed with the
      default either way. Do not let this choice gate completion.
- [ ] Add the Ollama-hosted roles to the documented fill order so the
      underused plan carries the review work the seven-day ledger shows it
      is not carrying.
- [ ] Re-read the four headless meters after the routing change and update
      the matrix. Record the two console-read plans as console reads, with
      the tier and the date.

### Task 6: Reconcile the local install with the repo

Status: implemented
Proof: the forward diff loop and the reverse missing-file loop both print
nothing; `~/.factory/droids/` and `config/factory/droids/` each hold
fourteen files. The pins were also read back from the installed files.
Blocker: `hms` is forbidden by the active handoff, so the files were
installed by direct copy. The next `hms` reconciles them.

`~/.factory/droids/` was updated by direct copy because
`docs/handoff/unify-sync-direnv-20261208.md` forbids `hms`. Home Manager
`force = true` will overwrite those files at the next activation, so the
repo copy must be authoritative.

- [ ] After Tasks 1 to 3 land, copy the repo droids over the local ones and
      verify in both directions. The forward direction checks that every
      local file matches the repo; the reverse direction checks that no repo
      droid is missing locally:

      ```bash
      install -m 0644 config/factory/droids/*.md ~/.factory/droids/
      for f in ~/.factory/droids/*.md; do
        diff -q "$f" "config/factory/droids/$(basename "$f")"
      done
      for f in config/factory/droids/*.md; do
        b=$(basename "$f")
        test -f "$HOME/.factory/droids/$b" || echo "MISSING $b"
      done
      ```

      Both loops must print nothing.

- [ ] Leave `hms` alone. Record in the handoff that the next `hms` will
      reconcile the droids and needs no manual copy.

## Negative proof

Ways this could look done while it is not:

- The agent merges its own PR. It must not. `main` is owner-merged.
- The agent pushes to `unify-sync-direnv-20261208`, which is a merged branch,
  and calls that published. A PR must exist against `main`.
- The agent applies `-X theirs` to `flake.nix` and never checks. That drops
  `main`'s `shared-agent-board` check, and the gate looks green anyway
  because the droid check still passes.
- The agent cherry-picks without `-X theirs` and stalls on an empty commit
  at `7a5eb22`, then never reaches `860cda2`, so the six specialty droids
  never land.
- The agent switches branches in the primary checkout, which aborts on the
  unrelated WIP there.
- The agent expects the original five SHAs in `git log origin/main`. A
  cherry-pick mints new ones; patch equivalence is the check.
- The agent waits for CI to go green. This repository has no CI workflow.
- The agent keeps the personal-only `custom:chatgpt-*` pins in the repo
  files and calls the other hosts covered.
- The agent extends `ALLOWED_MODELS` instead of replacing it, so the test
  still accepts the personal-only ids.
- The agent applies `hms` and an unrelated activation failure gets attributed
  to this change. The handoff forbids it.
- The agent edits `~/.factory/settings.json` to move the session default and
  calls the routing done, without re-reading the meters.
- The agent updates `docs/model-routing/` from the 2026-10-11 numbers instead
  of the live readings.
- The agent commits the Task 2 pin repairs to `main` instead of the Task 1
  branch, or opens a second PR for them.
- The agent pastes a provider key into the routing document while recording
  the reading commands.
- The agent records a token path that is null for the provider's auth type,
  so the next reader gets nothing.

## Rollback

- T1: `git branch -D chore/factory-droid-roles-20261210` and delete
  `/tmp/droid-roles-delivery`. Nothing reaches `main` until the owner
  merges.
- T2: revert the pin commit. The droids return to the personal-only ids,
  which is a portability regression on other hosts but no behaviour change
  on this one.
- T3: revert the test commit and delete the fixture. The old allow list
  returns.
- T4: `git revert` the matrix commit. The files are documentation.
- T5: re-point the automation with `EditAutomation`. Provider changes revert
  the same way.
- T6: restore the eight original droids and `models.md` from
  `~/.factory/.bak-droids-20261210T095202Z` and remove the six new droid
  files.

## Done when

Agent-owned, the agent proves each:

- [ ] The five droid commits and the six specialty droids reach `main`.
      Blocked on the owner's merge: until then the branch carries them and
      `git cherry -v origin/main HEAD` marks every commit `+`. After the
      merge, the same command marks them `-`.
- [x] `flake.nix` on the branch keeps both the `shared-agent-board` and the
      `factory-droid-roles` checks. Both greps print 2.
- [x] No droid names a model id absent from the shared catalog, and
      `tests/test_factory_droid_roles.py` fails when one does. Fail-closed
      was proved on an injected unknown id.
- [x] Every droid in `~/.factory/droids/` matches `config/factory/droids/`
      in both directions. Both loops print nothing.
- [x] `docs/model-routing/subscription-matrix.md`, `model-matrix.md` and
      `~/.factory/models.md` carry 2026-12-10 readings with doubt tags.
- [x] The four headless meters are re-read after the routing change, and the
      two console-read plans are recorded as console reads.
- [x] A PR is open against `main`:
      [156](https://git.centralcloud.net/mhugo/dotfiles/pulls/156).
      The repository's own gates pass on the branch: the flake checks,
      alejandra, statix, deadnix, typos, detect-secrets.

Owner-owned, the agent cannot prove it and must not force it:

- [ ] The owner merges PR #156. If the owner has not merged within two
      working days, the agent posts the PR link and branch tip on the
      coordination board and stops.

## Follow-ups, 2026-12-11

Two later pull requests came out of this workstream and are not part of it:

- [157](https://git.centralcloud.net/mhugo/dotfiles/pulls/157)
  (`chore/markdownlint-gate-20261211`, stacked on this branch) adds the
  Markdown structure gate: `.markdownlint-cli2.jsonc`, a `markdownlint` flake
  check, a lefthook job, `markdownlint-cli2` in `home/modules/packages.nix`,
  and the structural debt cleared repo-wide. `markdownlint-cli2 "**/*.md"`
  reports zero issues over 109 files; lefthook pre-commit is green.
- [158](https://git.centralcloud.net/mhugo/dotfiles/pulls/158)
  (`fix/ergo-target-digest-20261211`) moves the dotfiles target manifest's
  `command_contract_digest` to `9f0bdf2c…`, the value the served operator
  reports through `ops contract check`. Before it, every operator route
  refused the dotfiles target with a digest mismatch.

Remaining blocker, Engine-side and owner-gated: operator routes still refuse
dotfiles because `ENROLLED_OPERATOR_TARGETS` in
`tools/repository-operator/src/operator_floor.rs` lists only
`singularity-engine`, `infra` and `jcode`. There is no runtime override and
no open Engine pull request that adds `dotfiles`.
