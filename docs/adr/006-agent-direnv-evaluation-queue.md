# ADR-006 — Agent direnv evaluation queue

**Updated 2026-12-15:** The historical evalgate preservation scope below is
superseded by the owner's migration to the shared go2nix plugin and patched
Nix 2.36 toolchain. The queue decision remains in effect. The migration is
tracked by [Engine #2164](https://git.centralcloud.net/singularity/singularity-engine/issues/2164)
and [Infra #4802](https://git.centralcloud.net/centralcloud/infra/issues/4802).

Status: Accepted design, rollout pending. The operator selected variant A and
approved the shell-entry exception on 2026-12-01. Infra owns the evaluator and
the exception deadline of 2027-03-01. Dotfiles owns how an agent enters it.

## ADR-0000 fields

| Field | Contract |
| --- | --- |
| Purpose | Give agent shells a usable dev shell during contention without a second evaluation pool. |
| Consumer | Bash `BASH_ENV`, zsh `envExtra`, and the coding clients that start those shells. |
| Contract | A queue-enabled host uses one bounded `direnv export bash` and preserves stderr and the fallback markers. An agent launcher may explicitly use `AGENT_DIRENV_SHELL_ENTRY=1` for one shell entry. Legacy fills reuse only exact-key dumps. |
| Failure boundary | A blocked RC remains blocked on the managed path. A strict noninteractive shell refuses an inherited changed-lock profile. A legacy fallback export is discarded. |
| Evidence | Dotfiles Hydra `x86_64-linux.checks.agent-direnv-queue`. Infra's same-head queue profile and prompt logs cover the other side of the integration. |
| Falsifier | The managed path opens a legacy cache lock or emits more than one export, the opt-in survives shell startup, or a release child accepts an inherited changed-lock profile. |
| Non-goals | Modifying coding-client hooks, enabling the fleet queue on another host, or migrating `tools/evalgate`. |
| Invariants | Preserve the caller's PATH entries and the explicit prebuilt-only policy, keep ordinary `BASH_ENV` and CI strict, and restore `tools/evalgate` byte for byte and mode for mode from `origin/main`. |
| Assumptions | The managed installation supplies the host queue mount and `/etc/direnv`. Agent entry exports `DIRENV_CONFIG=/etc/direnv` and does not use `~/.config/direnv/direnvrc`. `DIRENV_NIX_EVAL_*` values are bare seconds. Each client that needs the exception opts in at its agent-shell entry. |

The opt-in is consumed before running user commands and forwarded only to the
managed direnv export. The infra policy checks the 24-hour age cap and emits the
one-line warning. Ordinary release, build and check entry must use a clean
profile. The legacy path retains per-key publication locks and the existing
nix-direnv admission gate on hosts without the Go queue. Prebuilt consumers
select publisher-validated dumps for the same physical root and inputs. A
worktree without its own matching publication receives no prebuilt profile.

Owner: Mikael Hugo, platform operator. Last verified for runtime purposes:
not verified. Review at the canary and before 2027-03-01. Retain approval,
exact-head reviews, Hydra logs and canary readback off-host in Forgejo and
Hydra. Roll back through the prior Home Manager generation alongside the
matching host generation if necessary.
