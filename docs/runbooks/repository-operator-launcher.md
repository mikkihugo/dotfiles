# The host `ergo` (Engine ergo package)

On `cc-fr-lau-devbox-01`, `ergo` comes from **direnv**: each repository's
`.envrc` puts its locked Engine `ergo` on `PATH` and exports
`REPOSITORY_OPERATOR_BIN` (`/srv/infra/.envrc` through
`scripts/lib/ergo-path.sh`, plus its shadow refusal; the Engine and jcode
`.envrc` files pin their own). Home Manager installs no host-global
`~/.local/bin/ergo` there and removes the link left by earlier generations.

On other hosts `~/.local/bin/ergo` is the Engine ergo package itself
(`singularity-engine.packages.x86_64-linux.ergo`, the Hydra job
`x86_64-linux.ergo`), installed by Home Manager
(`home/modules/repository-operator.nix`) with no launcher or wrapper in
between (Mikael 2026-12-10 00:09 CET: "WE DONT USE LAUNCHER"). The Go
launcher that used to sit here (`tools/ergo-launcher`) is removed. It
evaluated and built the operator on a lane's first call, which jammed the
host.

## What a call runs

The binary at `~/.local/bin/ergo` (or, on `cc-fr-lau-devbox-01`, the store
path direnv puts first on `PATH`) is the Engine package's `bin/ergo`. It
starts no Nix client. `REPOSITORY_OPERATOR_BIN` in the session points at the
same store path.

## Which ergo

The Engine input of `flake.nix` follows Engine's `release` ref and is pinned
in `flake.lock`
(`git+ssh://git@git.centralcloud.net:2222/singularity/singularity-engine?ref=release`).
Moving that pin moves the ergo every host runs. The pin moves in a pull
request.

## Rule: the manifest digest moves when the route table changes

The manifest digest must move in the same change as the ergo pin **only when
the pinned binary's canonical route-table digest changes** — an Engine pin
bump whose clap routes are unchanged keeps the same digest (for example
`038d24a4` → `17bff02f`, both `f17e543c…`). The
repository-operator manifest
(`.purpose/repository-operator-target.v1.json`, field
`command_contract_digest`) holds the route-table digest of the ergo it
admits. When the pin moves to an ergo whose route table differs, a stale
digest makes ergo refuse the checkout
(`target command contract digest mismatch`). Take the value from the exact
release-built ergo being pinned, with `ergo ops contract check` run from an
enrolled repository (engine, infra or jcode); never reuse a lane-built
binary's digest. Never compute it from a file hash.

Manifests that carry the digest: singularity-engine, infra, jcode, dotfiles.

## Where things are built

- The Engine ergo package is built by Hydra (Engine jobset
  `singularity-engine-ergo:main`, job `x86_64-linux.ergo`).
- The home activation closure, which now contains that package, is built by
  the dotfiles Hydra jobs
  `homeConfigurations-cc-fr-lau-devbox-01-activationPackage`,
  `homeConfigurations-cc-se-sto-devbox-01-activationPackage` and
  `homeConfigurations-mikki-bunker-activationPackage` (flake.nix
  `hydraJobs`).
- On a workstation, `hms` substitutes that closure from the fleet cache. It is a live
  home-manager activation and needs Mikael's OK. Servers go through `/srv/infra`.

## Check

`scripts/test-ergo-direct-package.sh` (run by `scripts/repo-check.sh`) fails
when `tools/ergo-launcher` or a launcher reference comes back, when
`~/.local/bin/ergo` is not the Engine package, or when the manifest digest is
not the deployed route-table digest.
