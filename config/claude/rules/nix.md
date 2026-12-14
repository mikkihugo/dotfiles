---
paths:
  - "**/*.nix"
---

# Nix rules

- Format and lint with the repo's pinned tools (`alejandra`, `deadnix`, `statix` where configured). All warnings are errors.
- Go packages via go2nix, Rust crates via crate2nix (committed `Cargo.nix`, gated against `Cargo.lock`).
- Source inputs go through the repo's source policy (filtered sources, no whole-repo `self` for checks).
- Build and test with plain `nix build .#<attr>` (Hydra ad hoc on enrolled hosts); the PR gate is Hydra jobs. Never run gates by hand on builders over SSH. See "Build and test: nix build + Hydra" in `~/.dotfiles/AGENTS.md`.
