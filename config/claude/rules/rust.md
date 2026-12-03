---
paths:
  - "**/*.rs"
---

# Rust rules

- Rust API Guidelines. snake_case / UpperCamelCase.
- rustdoc on every public item, with `# Errors` / `# Panics` sections where relevant.
- `thiserror` in libraries, `anyhow` only in binaries. No `unwrap`/`expect` outside tests.
- Newtypes/enums over stringly types.
- New crates build with crate2nix; existing crane builds move over as each repo's pilot proves out — do not hand-convert a working build in an unrelated change.
- Quality: `rustfmt`, `clippy -D warnings`, `RUSTDOCFLAGS="-D missing_docs" cargo doc`, run in Hydra. All warnings are errors.
- APIs: Google AIP for resource-oriented APIs (AIP-122 names, AIP-131–136 standard methods, AIP-193 errors, AIP-203 field behavior, AIP-180 compatibility).
