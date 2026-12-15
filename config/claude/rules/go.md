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
- Build Go packages with the shared Infra go2nix plugin, using the fleet patched Nix 2.36 defined in Infra. All evaluators use the same plugin and Nix derivation. Hydra must verify packages and tests.
- Quality: `gofmt`, `go vet`, `golangci-lint` (repo config/baseline), run in Hydra, not by hand on hosts. All warnings are errors.
- APIs: Google AIP for resource-oriented APIs (AIP-122 names, AIP-131–136 standard methods, AIP-193 errors, AIP-203 field behavior, AIP-180 compatibility).
