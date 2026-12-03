# Agent CLI migration

- Purpose: migrate agent CLIs to mise while preserving launcher behavior on current main.
- Consumer: interactive shells and agent services using these commands.
- Contract: PR #103 behavior and applicable newer saved checkout changes work on main; managed versions precede older installations.
- Failure boundary: offline updates retain working releases; failed launcher checks do not silently succeed; no host configuration is applied.
- Evidence: PR regression tests, Nix evaluation, Bash syntax and TOML parsing; results recorded below.
- Falsifier: a managed command resolves to an older installation, launcher tests fail, or evaluation fails.
- Non-goals: deployment, secrets, new features, or modifying other checkouts.
- Invariants: preserve main's newer unrelated behavior and running release protection.
- Assumptions: PR regression fixtures represent intended compatibility (doubt=2; falsifier: they contradict current main or saved newer intent); saved diff is the requested newer intent (doubt=1; falsifier: it reverses an explicitly newer main change).
- Work: integrate PR commits and saved diff; verify; commit locally.

## Integration evidence

- Baseline: the TOML contract check exited 1, reporting all seven requested agent tool entries absent.
- `TMPDIR="$PWD/.test-tmp" python3 tests/test_agent_cli_path.py`: 21 tests, OK, 15 skipped because activation/service generations were not built. Restricted host `/proc` exercises fail-closed release retention.
- `bash -n shell/bash/bashrc` and Python `tomllib` parsing plus assertions for seven managed tools and the 24-hour cache: passed.
- `alejandra --check` on the nine changed Nix files and `git diff --cached --check`: passed.
- Main's `docs/evidence/tmux-windows-terminal.md` rejects the saved global `csi-u` format because it breaks plain Escape; main's scoped Windows Terminal support is retained.
- `nix eval --no-write-lock-file --raw .#homeConfigurations.mikki-bunker.activationPackage.drvPath`: passed, yielding `/nix/store/lv6gim5i9257chbrjs3x7d3dr7z1hsdw-home-manager-generation.drv`. This evaluates the host activation package; it does not build or activate it.
- `nix flake check --no-build --no-write-lock-file` was interrupted after the narrower host evaluation was started; it did not finish.
