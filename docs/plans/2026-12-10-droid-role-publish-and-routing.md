# Plan: publish the droid roles and route the subscriptions

Status: planned
Owner: factory agent on cc-fr-lau-devbox-01
Last verified: 2026-12-10
Source: operator request "plan all", following commit 860cda2
Canonical issue/ADR/spec: none

Repository for every path below: `/home/mhugo/.dotfiles`, branch
`unify-sync-direnv-20261208`. Plan file lives at
`docs/plans/2026-12-10-droid-role-publish-and-routing.md`.

## Goal

Three things, in dependency order:

1. Get the six new specialty droids and the droid model pins onto `main`,
   which today they cannot reach: `860cda2` is local-only and the branch
   conflicts.
2. Repair the two droids on `main` that point at a model id the shared
   catalog no longer serves, so they stop silently running on a fallback.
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
- `git merge-tree --write-tree origin/main HEAD` reports content conflicts
  in six files.
- `git cherry origin/main HEAD` marks `ec28630` as already applied through
  #146. The other five droid commits are not on `main`.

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

### Seven-day provider spend

Source: `~/.9router/db/data.sqlite`, table `usageHistory`. One line per
provider, calls then input tokens then cost.

- minimax: 17,321 calls, 3,436,674,729 input tokens, $751.38
- openai-compatible proxy: 5,244 calls, 620,215,378 input, $175.96
- claude: 4,494 calls, 853,398,665 input, $566.38
- codex: 4,071 calls, 849,699,664 input, $6.80
- opencode-go: 699 calls, 129,918,585 input, $60.46
- ollama: 526 calls, 64,031,218 input, $8.52
- kimi: 93 calls, 6,645,390 input, $0.28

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
- `~/.factory/models.md`: this host. Role table already written.
- `~/.factory/settings.json`: this host. Untouched so far.
- Forgejo PR: owner. Branch and PR cut here, merged by the owner.

## Phase gate table

- T1 rebase and branch. Gate: `git merge-tree` reports no conflict and
  `git cherry` shows only intended commits. Fails closed on any conflict in
  a droid file or `flake.nix`.
- T2 pin repair. Gate: `tests/test_factory_droid_roles.py` passes and every
  pin resolves in the shared catalog. Fails closed on any id absent from
  the shared catalog.
- T3 publish. Gate: PR opened, CI green, owner merges. The agent never
  merges.
- T4 routing. Gate: meters re-read and recorded in `docs/model-routing/`.
  Fails closed on any plan reading worse than before the change.
- T5 local install. Gate: `~/.factory/droids/` matches
  `config/factory/droids/` byte for byte. Fails closed on any drift.

### Agent-owned gates, and the owner-owned one

The agent can prove T1, T2, T4 and T5 itself. It cannot prove T3: merging is
the owner's decision, and the agent must not merge.

- Agent-owned completion: branch exists, tests green, PR open against
  `main`, CI green, local install reconciled.
- Owner-owned completion: the owner merges the PR. When the owner does not
  merge within two working days, the agent posts the PR link and the
  branch tip on the coordination board and stops. It does not push again,
  does not rebase repeatedly, and does not open a second PR.

## Tasks

### Task 1: Land the droid pins on main

Status: planned
Proof: `git log origin/main` contains the five droid commits
Blocker: none

Preconditions. Verify each of these before the first edit. If any fails, stop
and re-plan rather than editing on a stale base.

- [ ] Confirm the repository and the base commit:

      ```bash
      cd /home/mhugo/.dotfiles
      git fetch origin
      git rev-parse --abbrev-ref HEAD
      git rev-parse origin/main
      git status --short
      ```

      Expect branch `unify-sync-direnv-20261208`, a clean `git status` for
      the droid paths, and an `origin/main` SHA that matches the one in the
      Evidence section. If `origin/main` moved since 2026-12-10, re-check the
      conflict list before continuing.

- [ ] Confirm the files this plan names exist in the working tree:

      ```bash
      ls config/factory/droids/
      ls tests/test_factory_droid_roles.py
      ls flake.nix home/modules/files.nix
      ```

- [ ] Confirm the catalog file this plan reads exists:

      ```bash
      ls -l ~/.factory/org-managed-settings.cache.json
      ```

- [ ] Confirm the rollback backup exists and holds the pre-change files:

      ```bash
      ls ~/.factory/.bak-droids-20261210T095202Z/
      ```

      Expect the eight original droid files and `models.md`. The six new
      droids are correctly absent: this backup is the state before the
      specialty roles, and rolling back means removing the new files, not
      restoring these.

- [ ] Create the branch from `origin/main` and cherry-pick:

      ```bash
      git branch chore/factory-droid-roles-20261210 origin/main
      git switch chore/factory-droid-roles-20261210
      git cherry-pick 7c3dfca 0e3ddb1 00798bb 7a5eb22 860cda2
      ```

      `ec28630` is skipped: `git cherry origin/main HEAD` marks it as
      already applied through #146.

- [ ] Resolve the six conflicts deliberately, not by taking either side
      whole. Each resolution below is decided by evidence, not convenience.

  - `debugger.md`: `main` pins `custom:9router-minimax-m3-1-flash`, the
    branch pins `custom:chatgpt-gpt-6-2-sol`. Keep the branch pin. GPT-6.2
    Sol is verified live on this host, and `main`'s Flash pin came from the
    same repin series the operator superseded.
  - `mission-plan-validator.md`: `main` pins
    `custom:9router-deepseek-v4-1-flash-1017`, the branch pins
    `custom:chatgpt-gpt-6-1-terra`. Keep the branch pin, same reason.
  - `release-readiness.md`: `main` pins `custom:9router-mimo-v2-6-flash`,
    the branch pins `custom:chatgpt-gpt-6-2-sol`. Keep the branch pin. A
    release gate on the cheapest model is the wrong gate.
  - `repo-explorer.md`: `main` pins `custom:9router-minimax-m4`, the branch
    pins `custom:9router-minimax-m3-1-flash`. Keep the branch pin.
    Exploration is read-heavy volume work.
  - `security-reviewer.md`: `main` pins
    `custom:9router-deepseek-v4-1-flash-1017`, the branch pins
    `custom:chatgpt-gpt-6-2-sol`. Keep the branch pin, same reason.
  - `flake.nix`: keep both sides' additions. The branch's
    `factory-droid-roles` check is new, and `main`'s later check edits stay.

- [ ] Apply the `main` coordination rules to the six new droid files if the
      cherry-pick did not carry them: every droid keeps its `## Coordination`
      section.
- [ ] Run the role test and the flake check:

      ```bash
      python3 tests/test_factory_droid_roles.py
      nix build .#checks.x86_64-linux.factory-droid-roles
      alejandra --check flake.nix home/modules/files.nix
      ```

- [ ] Commit the resolution, then push the branch and open a PR against
      `main`. The owner merges; the agent does not.

### Task 2: Repair the two stale pins on main

Status: planned
Proof: the droid on `main` names an id that exists in the shared catalog
Blocker: none

This task edits the same branch as Task 1 and ships in the same PR. It does
not touch `main` directly. Task 1 opens the PR; Task 2's commits join that
PR before it is merged. Executing Task 2 on `main` would bypass review and
is not what this plan means.

- [ ] In `scrutiny-feature-reviewer.md`, replace
      `custom:Ollama-Cloud:-deepseek-v4-pro-18` with
      `custom:9router-chatgpt-6-2-sol`. That id is in the shared catalog and
      routes GPT-6.2 Sol over the 9Router gateway to the Codex provider, so
      it draws on the same ChatGPT Pro plan. The highest precision measured
      in the Kodus PR-review benchmark was 92.8%, and that figure belongs to
      GPT-6.1 Sol, not to this newer 6.2 tier: the id names the current Sol
      generation, and the precision number is not claimed for it.
- [ ] In `user-testing-flow-validator.md`, replace the same id with
      `custom:9router-chatgpt-6-1-terra`.
- [ ] Give `worker.md` an explicit `model:` field:
      `custom:9router-minimax-m3-1-flash`. MiniMax carries 3.4B input tokens
      over seven days at $751, and the 5h interval is at 72% remaining, so
      volume work belongs there.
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
- [ ] Commit these repairs to the Task 1 branch before opening the PR.

### Task 3: Make the droid pins portable

Status: planned
Proof: every droid pin resolves in the shared org catalog
Blocker: none

Six droid files pin ids that exist only in this host's personal settings.
Home Manager installs those files on every host using this flake, so the
other hosts would silently fall back.

- [ ] List which pins are shared and which are personal-only:

      ```bash
      python3 - <<'PY'
      import json, re, glob
      shared = {m['id'] for m in json.load(open(
          '/home/mhugo/.factory/org-managed-settings.cache.json'
      ))['managedSettings']['customModels']}
      personal = {m['id'] for m in json.load(open(
          '/home/mhugo/.factory/settings.json'
      ))['customModels']}
      for f in sorted(glob.glob('config/factory/droids/*.md')):
          mid = re.search(r'^model: (\S+)', open(f).read(), re.M).group(1)
          where = 'SHARED' if mid in shared else (
              'PERSONAL-ONLY' if mid in personal else 'UNKNOWN')
          print(f'{f:48} {mid:38} {where}')
      PY
      ```

- [ ] Decide the replacement for each personal-only pin. The shared catalog
      carries `custom:9router-chatgpt-6-2-sol` and
      `custom:9router-chatgpt-6-1-terra`, both routing the same GPT models
      through the 9Router gateway. Use those, and keep the personal
      `custom:chatgpt-*` ids only in this host's own
      `~/.factory/settings.json`, which is where the operator put them
      deliberately.
- [ ] Apply the replacement to the four files Task 2 did not already
      change: `debugger.md`, `release-readiness.md`, `security-reviewer.md`,
      and `mission-plan-validator.md`. Task 2 already moves
      `scrutiny-feature-reviewer.md` and `user-testing-flow-validator.md`
      onto shared ids.
- [ ] Extend `tests/test_factory_droid_roles.py` so a personal-only or
      unknown id fails the check. Read the shared catalog through a committed
      fixture rather than the host cache, so the check also runs in CI:

      ```python
      CATALOG = ROOT / "tests" / "factory_model_catalog.json"
      ```

      Commit that fixture as the shared catalog's id list. Refresh it with a
      script that reads the catalog and prints only the sorted ids, then
      redirect that output into the file:

      ```bash
      python3 - <<'PY' > tests/factory_model_catalog.json
      import json
      path = '/home/mhugo/.factory/org-managed-settings.cache.json'
      d = json.load(open(path))
      ids = sorted(m['id'] for m in d['managedSettings']['customModels'])
      print(json.dumps(ids, indent=2))
      PY
      ```

      Then the test fails closed when an id is absent from the fixture,
      instead of falling back to a hardcoded list that can silently go
      stale.
- [ ] Run the test and the flake check:

      ```bash
      python3 tests/test_factory_droid_roles.py
      nix build .#checks.x86_64-linux.factory-droid-roles
      ```

### Task 4: Record the live routing

Status: planned
Proof: the two routing docs carry 2026-12-10 readings with doubt tags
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
- [ ] Add the ten active provider connections as the authoritative list of
      what is wired, so the matrix describes the machine and not a plan for
      it. Read the names only, never the credentials:

      ```bash
      sqlite3 ~/.9router/db/data.sqlite \
        "select provider, name, authType, priority, isActive
         from providerConnections order by provider, priority;"
      ```

- [ ] Update the role table in `docs/model-routing/model-matrix.md` to the
      fourteen droids that now exist, matching `~/.factory/models.md`.
- [ ] Record the reading commands so the next update is one command per
      provider. Extract the key by JSON path and pass it straight to the
      request, so it is never printed:

      ```bash
      sqlite3 ~/.9router/db/data.sqlite \
        "select json_extract(data,'\$.apiKey')
         from providerConnections
         where provider='opencode-go' limit 1;"
      ```

      Feed that value into `curl -H "Authorization: Bearer $KEY"` on the
      same command line, so the key stays in a shell variable. Never echo
      it, never paste it into a document, and never commit it.

### Task 5: Route the subscriptions to their quota shapes

Status: planned
Proof: each meter re-read after the change, recorded in the matrix
Blocker: none. The owner decision below has a default, so this task is
not blocked on it.

Reading the meters against the roles each plan is good at:

- MiniMax, both keys. Quota shape: 5h interval plus weekly, 72% and 87%
  weekly remaining. Should take volume work and mission workers. Already the
  largest consumer at 3.4B input tokens in seven days.
- ChatGPT Pro $500. Quota shape: weekly only, no 5h limit. Should take
  review and plan. The `debugger`, `release-readiness`,
  `scrutiny-feature-reviewer`, `security-reviewer`, `mission-plan-validator`,
  and `user-testing-flow-validator` pins live here, plus the two Terra pins.
- Claude Max 20x. Quota shape: weekly only. No droid is pinned here: the
  operator rejected Opus. The 4,494 calls and $566 in the seven-day ledger
  came from other clients, not from Droid droids.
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
  $8.52 in seven days: heavily underused.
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
- [ ] Re-read all six meters after the routing change and update the
      matrix.

### Task 6: Reconcile the local install with the repo

Status: planned
Proof: `diff -r ~/.factory/droids <repo>/config/factory/droids` is empty
Blocker: `hms` is forbidden by the active handoff

`~/.factory/droids/` was updated by direct copy because
`docs/handoff/unify-sync-direnv-20261208.md` forbids `hms`. Home Manager
`force = true` will overwrite those files at the next activation, so the
repo copy must be authoritative.

- [ ] After Tasks 1 to 3 land, copy the repo droids over the local ones and
      verify:

      ```bash
      install -m 0644 config/factory/droids/*.md ~/.factory/droids/
      for f in ~/.factory/droids/*.md; do
        diff -q "$f" "config/factory/droids/$(basename "$f")"
      done
      ```

- [ ] Leave `hms` alone. Record in the handoff that the next `hms` will
      reconcile the droids and needs no manual copy.

## Negative proof

Ways this could look done while it is not:

- The agent merges its own PR. It must not. `main` is owner-merged.
- The agent pushes to `unify-sync-direnv-20261208`, which is a merged branch,
  and calls that published. A PR must exist against `main`.
- The agent resolves the six conflicts by taking `main`'s side wholesale and
  calls it done. That reintroduces the two stale pins and drops the specialty
  roles.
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
- The agent keeps the personal-only `custom:chatgpt-*` pins in the repo
  files and calls the other hosts covered.

## Rollback

- T1: `git branch -D chore/factory-droid-roles-20261210`. Nothing reaches
  `main` until the owner merges.
- T2: revert the pin commit. The two droids return to the `main` pins, which
  are equally wrong but no worse.
- T3: revert the portability commit. The personal-only pins return, which
  restores the portability regression but changes no behaviour on this host.
- T4: `git revert` the matrix commit. The files are documentation.
- T5: re-point the automation with `EditAutomation`. Provider changes revert
  the same way.
- T6: restore the eight original droids and `models.md` from
  `~/.factory/.bak-droids-20261210T095202Z` and remove the six new droid
  files.

## Done when

Agent-owned, the agent proves each:

- [ ] The five droid commits and the six specialty droids are on
      `origin/main`.
- [ ] No droid names a model id absent from the shared catalog, and
      `tests/test_factory_droid_roles.py` fails when one does.
- [ ] Every droid in `~/.factory/droids/` matches `config/factory/droids/`
      byte for byte.
- [ ] `docs/model-routing/subscription-matrix.md` and `model-matrix.md` carry
      2026-12-10 readings with doubt tags.
- [ ] All six subscription meters are re-read after the routing change.
- [ ] A PR is open against `main`, and CI is green on it.

Owner-owned, the agent cannot prove it and must not force it:

- [ ] The owner merges the PR. If the owner has not merged within two
      working days, the agent posts the PR link and branch tip on the
      coordination board and stops.
