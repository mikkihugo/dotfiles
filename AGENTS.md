# .dotfiles — Agent Guide

Agents and developers share the repository development shell (dev shell). For noninteractive commands, use `direnv exec . <command>` from the checkout.

NixOS/home-manager config for mikki-laptop and mikki-bunker. Read this
before making non-trivial changes.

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

## Applying changes

Workstations only (WSL, PC). On a server follow "Servers change only through
/srv/infra" below.

- Bare `home-manager switch` recurses — always use the flake target:
  `home-manager switch --flake .#<host>`. This is a known footgun, not a style
  preference. Targets are `mikki-laptop` (aarch64 laptop), `mikki-bunker`
  (x86_64 WSL2 GPU host), `cc-se-sto-devbox-01` (x86_64 fleet devbox), and
  `mhugo` (generic x86_64 fallback) — see `homeConfigurations` in `flake.nix`,
  which is authoritative if this list drifts.
- The shorthand `hms` runs `home-manager switch` for this host (alias
  defined in `home/modules/shell.nix:287`; it auto-selects the host via
  `scripts/current-home-profile`, so no host argument is required or
  accepted). **Type `hms` alone — never `hms switch`.** The alias already
  expands to `nh home switch <flake> -c <profile>`, so a trailing `switch`
  becomes a second positional and `nh` rejects it outright:
  `error: unexpected argument 'switch' found`. It fails loudly rather than
  doing the wrong thing, but the wording "alias for home-manager switch"
  reads like a command prefix, which is why this is spelled out. Use it for fast re-application after editing anything under
  `config/` or `home/`; it is the same command the long form runs, just
  without the recurse-into-`~` footgun. Bare `home-manager switch` without
  the flake target recurses into `~` and is unsafe.
- Enter the managed toolchain first: `nix develop` (or
  `eval "$(direnv export bash)"` — this repo's `.envrc` is whitelist-exact, so
  run `direnv allow` only if the export reports it blocked; a redundant allow
  rewrites the watch-listed stamp and reloads every open shell here).
- Bump tool versions by editing `flake.nix` and committing the updated
  `flake.lock` (`nix flake update`).

## Structure

- `config/` mirrors `$HOME` destinations, linked via `profiles/<name>/links.json`.
- `bootstrap/` is the install entrypoint (`install.sh` forwards to it).
- `tasks/run` dispatches maintenance helpers under `tasks/scripts/`.
- New files go under `config/` and get linked through a profile manifest —
  don't hand-symlink into `$HOME`.

## Fleet roadmap

Cross-repo sequencing across infra, singularity-engine, jcode, and dotfiles
lives in one place: the [six-month fleet and repos plan](https://git.centralcloud.net/centralcloud/infra/src/branch/main/docs/plans/2026-12-16-six-month-fleet-and-repos-plan.md)
(aligned with `centralcloud/infra#4795`). Link it; do not copy milestone tables
here.

## Flake source admission

`scripts/lib/flake-source.sh` selects Git-indexed sources for ordinary Git
checkouts and the pre-copy filter for jj checkouts and exports. Add new files
to the Git index before evaluating in a Git checkout. jj-colocated indexes can
lag the working copy, so they always use the filtered working tree, which
leaves out every Git-ignored file. The single policy is
`nix/lib/source-policy.nix`; a tracked (committed or indexed) path under an
excluded name refuses on both routes unless it is listed as an exception
there. The same file holds the secret rule: on both routes a secret-like file
(`.env*`, `*.pem`, `*.key`, SSH keys, `keys.txt`, ..., matched
case-insensitively; `*.pub` stays) is kept only when it is committed in every
parent of the working copy (jj `parents(@)`, else Git HEAD and any
MERGE_HEAD) with the committed bytes and mode in each of them (the helper
compares blob ids, and on the git+file route the index entry too), excluded
when ignored, and otherwise refused by name; a staged or jj intent-to-add
entry is not a commit, and an uncommitted edit or mode change to a committed
secret-like file refuses. The helper prints exactly one
reference or nothing, and uses the profile's git and jj before PATH (agent
VCS shims). `hms`, the `home-manager` wrapper, `.envrc`, bootstrap and
repo-check all go through it. Falsifier: `scripts/test-flake-source.sh`
admits an excluded fixture, an uncommitted secret or uncommitted content in a
committed one, or drops its explicit
exception. Direct `path:.` or a bare checkout path bypasses this boundary.

## Flake checks

`checks.<system>.home-warnings` fails on warnings from existing home
configurations for that system. `checks.x86_64-linux.session-path` checks
the cc-fr-lau-devbox-01 session PATH entries and the deliberate Kimi exclusion.
Both consume evaluated configuration values without building an activation package.

## Agent memory

Coding clients do not keep their own memory. Durable agent memory lives in the
`repo_memory` bank reached through the CentralCloud MCP gateway, because a
per-client store is invisible to every other client: a fact learned in Codex is
re-learned or contradicted in Claude Code, Cursor, or Qoder, and nothing
supersedes, retains, or purges across them.

Enforced here:

- **Codex** — thread memory ON since operator decision 2026-11-19 (reversing
  2026-09-19): `[features] memories = true` plus `[memories] use_memories` /
  `generate_memories = true`. Codex configuration is owned by the standalone
  `~/.codex` home, not by this repo (except the user instructions:
  `~/.codex/AGENTS.md`, `~/.codex/agents/*.toml` and the top-level
  `developer_instructions` key, from `home/modules/agent-instructions.nix`, and
  `features.mcp_2026_07_28` from `home/modules/activation.nix`): the shared preferences live in
  `~/.codex/shared-preferences.toml` and are re-applied to the mutable
  `~/.codex/config.toml` by `~/.codex/scripts/codex-preferences apply`. Both
  are needed: Codex rewrites its own config, so a seed-only setting does not
  survive. repo_memory coordination mail remains the cross-client durable
  surface; thread memory is the per-thread working layer on top.
- **Qoder** — `autoMemoryEnabled: false`, written by the MCP merge block in
  `home/modules/activation.nix`.

Not enforced here, and why:

- **Claude Code** has no per-feature auto-memory switch. `--bare` would disable
  it but also disables hooks, which is how the swarm bus is wired — so it is the
  wrong instrument. Doctrine (retain to `repo_memory`, not
  `~/.claude/projects/*/memory/`) is the control.
- **Factory** has no auto-memory store; `cli-hints.json` is UI throttle state.
- **Cursor** and **Antigravity** knobs are unverified — do not claim they are
  disabled. Cursor's `ai-tracking` DB is attribution telemetry and Antigravity's
  `brain/<uuid>` is per-conversation scratch (1:1 with `conversations/<uuid>`),
  so neither is cross-session memory in the first place.

Never classify `rules/`, `skills/`, `prompts/`, `AGENTS.md`, or `CLAUDE.md` as
memory — including `~/.codex/memories/skills/`, which is the authored
instruction plane despite its path. Disabling memory never means deleting them.

## Agent hooks — not managed here

Operator decision 2026-09-19: agent hooks are owned per CLI, not by this repo.

- Hook scripts and hook registrations live as plain files in each CLI's own
  home: `~/.claude/hooks`, `~/.codex/hooks` + `~/.codex/hooks.json`,
  `~/.cursor/hooks` + `~/.cursor/hooks.json`, `~/.copilot/hooks`,
  `~/.factory/hooks`, `~/.kimi-code/hooks`, `~/.jcode/hooks`,
  `~/.grok/hooks/bin`, `~/.config/opencode/hooks` and
  `~/.config/opencode/plugins`.
- Home Manager neither installs those files nor registers hooks in any CLI
  settings file (`~/.claude/settings.json`, `~/.kimi-code/config.toml`,
  `~/.jcode/config.toml`, `~/.factory/settings.json`, …). Edit hooks in place
  in the CLI's home.
- `~/.factory/settings.json` is likewise a per-CLI file now (it carries the
  Factory hook registration), not a Home Manager link.
- Long-term source: EVERY MCP server serves its own install info -- hook
  scripts, instruction text and timer/poll instructions -- and each CLI
  installs from it (repo-memory `install_hooks`, Purpose `install_skills`,
  the fleet shim's `install_instructions` for the rest). One canonical source
  per script: the server that owns the behaviour (singularity-engine
  #677/#678).
- Do not re-add hook scripts, hook registrations, or hook-install activation
  to `.dotfiles`.

## Agent direnv prebuilt-only policy

On `cc-se-sto-devbox-01`, `home/modules/agent-direnv.nix` sets
`AGENT_DIRENV_PREBUILT_ONLY=1` for login shells and systemd user units.
Agent shells and `direnv-agent` then use only the dumps that the host
`devshell-prewarm` publishes and `strip-agent-direnv-snapshot` validates. A
missing, expired (more than 7200 s) or invalid dump leaves the shell without
an environment. It never falls back to a local `direnv export`. A matching
inherited `IN_NIX_SHELL` environment is still kept. Freshness rests on
timestamps, not cryptographic provenance: the local producer is trusted.
Other profiles use a bounded export. On a queue-enabled host this uses
the system evaluation queue directly. Shell launchers may prefix a single
agent entry with `AGENT_DIRENV_SHELL_ENTRY=1`. Ordinary Bash children and CI
retain strict admission. See
[ADR-006](docs/adr/006-agent-direnv-evaluation-queue.md) and Hydra
`x86_64-linux.checks.agent-direnv-queue`.

## Secrets

- Encrypted with SOPS + age. Key at `~/.config/sops/age/keys.txt`, config
  at `.sops.yaml`, secrets at `secrets/api-keys.yaml`.
- Edit via `sops secrets/api-keys.yaml` (opens decrypted in `$EDITOR`, re-encrypts
  on save). Never hand-edit or commit decrypted secret content.
- `.env` files use the `sops-env` wrapper (`encrypt`/`edit` subcommands),
  not raw `sops`.

## LLM fabric

This repository does not ship a GPU worker Home Manager module. Do not
propose embedding-worker / inference-fabric workloads on mikki-laptop
(aarch64, no GPU).

## Shared devbox and checks

The devbox is shared by many agent sessions. Keep these rules.

- **Hydra proves builds and checks where the repo runs it.** This repo runs
  none: `.forgejo/workflows` is empty and commit statuses are `total_count=0`
  (verified 2026-12-19), so there is no `hydra/pr` status to read here. The gate
  for this repo is the lefthook `pre-commit` hook (alejandra, statix, deadnix,
  shellcheck, shfmt, typos, detect-secrets).
  Never run a full `nix flake check` (with or without `--no-build`) or any
  whole-flake or whole-host sweep on the devbox. Locally, check only the single
  attribute you changed.
- **Every local nix eval or build on the devbox goes through
  `~/scratch/devbox-eval.sh <cmd>`.** It holds a devbox-wide 2-slot flock and
  runs niced. Run only one at a time per lane, and cancel queued proof jobs that
  Hydra already covers.
- **Send bulk edits to free models first:** Muse (`muse exec`, run from a
  scratch dir, never inside a read-only canonical checkout) or
  `claude-9router -p`. The Claude agent reviews every diff and runs the gates.
  Never put secrets in their prompts.
- **Before any merge, check the full diff.** `git diff --name-status
  origin/main...<head>` must list only in-scope files, and no touched file may
  equal its blob from before a main commit of the last 2 days (#4594 reverted
  #4576 and #4415 this way).
- No cargo locally. No Python; use Go or shell. No `--no-verify`. No aliases
  when renaming commands.
- **Publishing:** see [Repository workflow: ergo](#repository-workflow-ergo).

## Codex task-boundary board

- This repository uses the opt-in Codex task-boundary board in `.codex/coordination/project.yaml`.
- Before substantial writes, load the installed `codex-coordinator` skill, list active claims from the primary worktree, and publish only this task's bounded claim.
- Native Codex tasks remain the execution, messaging, and transcript authority; an explicitly requested goal Coordinator is on demand, with no heartbeat or mandatory pull-request workflow.
- Reject cross-project notices and never store transcripts, reasoning, prompts, or tool output in Coordinator state.

## Servers change only through /srv/infra

Servers are changed in `/srv/infra` (repo `centralcloud/infra`) and rolled out
by the NixOS operator through the commit pinned in each host's `NixosHost`.
Home folders are included as soon as infra rolls them out with the host; until
then, run no home switch on a server. Never change a server by hand: no
`home-manager switch`, `nh home switch`, `hms`, activate script,
`cc-devbox-home-manager-switch`, `nixos-rebuild`, or hand-made unit or config
file. WSL, the Windows PC and the laptop are not servers; `hms` is for them.
