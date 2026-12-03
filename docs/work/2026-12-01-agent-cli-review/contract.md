# Agent CLI review fixes

- Purpose: make launcher regressions visible and bound managed release storage.
- Consumer: managed agent shells and devbox droid and grok services.
- Contract: Hydra runs generation and service launcher tests; activation propagates PATH checker failures; successful refresh retains the two newest directories plus the selected release, a verified fallback, and releases held by running processes; Kimi tool subprocesses inherit the caller's PATH.
- Failure boundary: offline refresh stays non-fatal and leaves releases intact; pruning is skipped unless selected and fallback launches succeed; a release is retained if process inspection is incomplete; PATH checker failure stops activation before service reload.
- Evidence: `tests/test_agent_cli_path.py`, `checks.x86_64-linux.agent-cli-path`, and `hydraJobs.x86_64-linux.checks.agent-cli-path`. The original PR recorded Nix parse and diff checks; the current integration records fresh verification separately.
- Falsifier: the Hydra job fails, skips generation/service fixtures, deletes a working fallback or a release held by a running process, or a Kimi child selects a different repository Node.
- Non-goals: deploy or alter host state, change CLI versions, or change gateway configuration.
- Invariants: preserve droid and grok launchers and their service fixtures, and keep a launchable fallback before deleting a release.
- Assumptions: executable `--version` is a safe and useful launch probe (doubt=2; falsifier: a supported agent mutates state or fails the probe despite being usable); mise selected paths use the existing installs/backend/version layout (doubt=2; falsifier: Hydra fixtures or an observed supported backend returns a different layout); Hydra's sandbox exposes the fixture processes through `/proc` and supports the fixture shell paths (doubt=2; falsifier: the named job fails to inspect or execute a fixture). Process inspection is a snapshot, not synchronization with new process launches (doubt=0; falsifier: an atomic exclusion mechanism is present).
