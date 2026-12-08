# Handoff: sync-direnv (dotfiles half)

Date: 2026-12-08  
Branch: `unify-sync-direnv-20261208`  
Checkout: `/home/mhugo/.dotfiles`  
Paired infra: `centralcloud/infra` `unified-direnv-infra-20261204` / PR #4207  
Primary note: `/srv/infra/.worktrees/unified-direnv-infra-20261204/docs/handoff/unified-direnv-infra-20261204.md`

## Goal

Home Manager / agent shell entry uses stock sync direnv (no direnv-instant),
with `DIRENV_CONFIG=/etc/direnv` and renamed agent entry scripts, matching the
infra host projection.

## Links

- PR: https://git.centralcloud.net/mhugo/dotfiles/pulls/136
- Branch tip (sync-direnv work): `6adeef58b18a37b1f54bc4f759314d5bd734a709`
- Infra PR: https://git.centralcloud.net/centralcloud/infra/pulls/4207

## What's done

- Tip `6adeef5` on Forgejo: drop HM direnv-instant; rename agent-shell-env /
  agent-direnv-export; set `DIRENV_CONFIG=/etc/direnv`
- Rebased onto main earlier; previously mergeable=true
- No merge / no `hms` from this handoff

## Unfinished local WIP (not part of #136 tip)

At handoff start the worktree also had uncommitted edits:

1. **cursor-agent uninstall** (operator 2026-12-08) — prefer separate branch
   `handoff/drop-cursor-agent`:
   - `config/mise/config.toml`
   - `home/lib/agent-cli.nix`
   - `home/modules/ai-tools.nix`
   - `scripts/test-nix-tooling.mjs`
   - `tests/test_agent_cli_path.py`
2. **droid model pin** (unrelated):
   - `config/factory/droids/mission-plan-validator.md`
   - `config/factory/droids/security-reviewer.md`
3. **Do not commit** backup junk:
   - `config/copilot/bin/copilot-byok.bak-20261207173107`
   - `shell/bash/bashrc.bak-20261207173149`

## What's left

1. Keep #136 on tip `6adeef5` until infra Hydra/`hydra/pr` story is clear.
2. Land cursor-agent uninstall on `handoff/drop-cursor-agent` (or new PR), not
   mixed into sync-direnv unless operator asks.
3. Do not merge; do not `hms` / nixos-rebuild.

## Exact next commands

```bash
export PATH=/home/mhugo/.nix-profile/bin:/run/current-system/sw/bin:/usr/bin:/bin
export DIRENV_DISABLE=1 FORGEJO_AUTO_PUBLISH_MAIN=0
cd /home/mhugo/.dotfiles
git status -sb
git rev-parse HEAD
git ls-remote origin refs/heads/unify-sync-direnv-20261208
# Optional: open handoff/drop-cursor-agent from main and commit uninstall WIP
```

## Tests / gates not run

- Dotfiles flake checks / Home Manager activation
- Full pairing verification against infra tip `9aefa2e6a` after rebuild
  (rebuild forbidden in this handoff)

## Open questions

- Ship cursor-agent uninstall with #136 or separate PR?
- Confirm #136 still mergeable after main moves.
