# Factory Droid instructions

## Build dispatch

For all repositories, submit ordinary Nix builds through Ergo Serve. Prefer
the declared Hydra job for the exact revision and derivation. Use authorized
Hydra ad hoc only when no applicable declared job exists. On DEVBOX, this
applies to local builds and remote builds sent directly to Nix SSH builders.
A cache lookup or local queue slot does not count as Hydra dispatch. Verify
the Hydra project, jobset, evaluation or ad hoc build ID, and derivation.

When Hydra is busy or unavailable, leave ordinary work queued or report the
blocker. Consumers may evaluate without building and substitute signed
artifacts with local and direct remote builders disabled. Local realization
is only for the requesting host's own NixOS system when Hydra is unavailable
and an authorized, audited override binds the host, revision, derivation,
reason, and expiry.
