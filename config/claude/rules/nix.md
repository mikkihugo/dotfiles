---
paths:
  - "**/*.nix"
---

# Nix rules

- Format and lint with the repo's pinned tools (`alejandra`, `deadnix`, `statix` where configured). All warnings are errors.
- Go packages use go2nix. Rust crates use one repository-wide crate2nix IFD graph and the shared Engine plugin, checked against the root `Cargo.lock`. The owner chose IFD on 2026-12-03 and 2026-12-15. Hydra evaluator capacity and warm caches handle evaluation cost.
- Source inputs go through the repo's source policy (filtered sources, no whole-repo `self` for checks).
- Builds, tests and evals run in Hydra, never by hand on the devbox or over SSH.
