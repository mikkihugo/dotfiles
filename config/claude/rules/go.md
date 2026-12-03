---
paths:
  - "**/*.go"
---

# Go rules

- Google Go Style Guide + Effective Go. MixedCaps, no stutter (`suspend.SuspendThing`).
- godoc comment on every exported identifier, starting with its name.
- Wrap errors with `%w`; never discard returned errors.
- Typed constants/enums for reasons and states; no bare string literals in logic.
- Table tests.
- New packages build with go2nix; existing `buildGoModule` builds move over as each repo's pilot proves out — do not hand-convert a working build in an unrelated change.
- Quality: `gofmt`, `go vet`, `golangci-lint` (repo config/baseline), run in Hydra, not by hand on hosts. All warnings are errors.
- APIs: Google AIP for resource-oriented APIs (AIP-122 names, AIP-131–136 standard methods, AIP-193 errors, AIP-203 field behavior, AIP-180 compatibility).
