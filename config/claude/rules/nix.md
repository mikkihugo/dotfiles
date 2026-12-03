---
paths:
  - "**/*.nix"
---

# Nix rules

- Format and lint with the repo's pinned tools (`alejandra`, `deadnix`, `statix` where configured). All warnings are errors.
- Go packages via go2nix, Rust crates via crate2nix (committed `Cargo.nix`, gated against `Cargo.lock`).
- Source inputs go through the repo's source policy (filtered sources, no whole-repo `self` for checks).
- Builds, tests and evals run in Hydra, never by hand on the devbox or over SSH.
