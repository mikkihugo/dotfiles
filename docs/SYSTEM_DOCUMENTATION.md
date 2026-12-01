# System Documentation

## Overview

This repository implements the declarative home and machine configuration for the personal infrastructure used by `mhugo`.

The system architecture is centered on:

- `home-manager` for user environment management and dotfiles activation.
- `SOPS + age` for declarative, git-tracked secret encryption.
- `Headscale` as the central self-hosted Tailscale control plane.
- `Tailscale` clients on every machine for private overlay networking.
- `OpenBao` at `kv.centralcloud.net` for runtime secrets and machine/service auth.
- `Authentik` for human identity and passkey-based login to admin surfaces.

## Host Inventory

### Declared home configurations

The flake defines the following home profiles in `flake.nix`:

- `mikki-bunker` — x86_64 WSL2 desktop.
- `mikki-laptop` — aarch64 portable laptop.
- `mhugo` — hostname alias to the current machine, evaluated at runtime.

### Machine roles

`bootstrap/steps/05-machine-setup.sh` asks for a machine role and whether to
validate sudo, checks sudo right away when asked, and stores the answers in
`~/.config/dotfiles/machine-role.json` and `~/.config/dotfiles/machine-role.env`.
The JSON marks the step as done (a rerun exits early unless
`DOTFILES_BOOTSTRAP_RECONFIGURE=1`); the env file holds the values a rerun
prints. Home Manager does not read either file: `hms` and Hydra evaluate the
flake purely, and pure evaluation cannot see host files.

Home Manager machine options (`home/modules/machine-role.nix`):

- `dotfiles.machine.enableTailscale` — install the Tailscale client (default
  `false`). No host sets it today; to enable it on one, set it in Nix keyed by
  hostname (home/home.nix receives `hostname`).

## Network Overlay

### Headscale / Tailscale

This repo uses Headscale as the central coordination server and Tailscale as the overlay VPN client.

Primary configuration lives in:

- `home/modules/tailscale.nix` — Home Manager owns the Tailscale CLIENT package only.

What `home/modules/tailscale.nix` actually does (verified 2026-11-18):

1. Reads the gate `config.dotfiles.machine.enableTailscale` (default `false`;
   no host sets it today; see Machine roles).
2. When that gate is true, adds `pkgs.tailscale` to `home.packages`.

What it does NOT do: it never installs or starts `tailscaled`, never reads
`tailscale/login_server` or `tailscale/authkey` from SOPS, and never runs
`tailscale up`. The host daemon, its persistent state, and tailnet enrolment
are system-owned (host OS layer) and are deliberately not user activation
hooks — see the module header. The `tailscale:` key in
`secrets/api-keys.yaml` is not read by any module in this repository.

The Headscale control plane URL (`vpn.hugo.dk`) is configured in the host
layer, not here.

### Known Tailnet pattern

- `headscale` appears in docs as the control plane.
- `vpn.hugo.dk` is the expected login server address.
- Tailnet-only admin services are accessed over the Tailscale overlay.

## Secrets Model

### Declarative secrets

Declarative secrets are stored in this repo under `secrets/*.yaml` and encrypted with SOPS + age.

- `.sops.yaml` contains recipient metadata.
- `secrets/api-keys.yaml` stores long-lived secrets, authkeys, and service credentials.

This data is used during bootstrap and activation and is not treated as runtime-rotating secrets.

### Runtime secrets

Runtime secrets are handled by OpenBao KV v2 via `BAO_ADDR`.

- `home/home.nix` exports `BAO_ADDR="http://vault-active.vault.svc.cluster.local:8200"` (in-cluster service; the devbox runs inside k3s). The public `kv.centralcloud.net` is Authentik forward-auth gated (browser UI), so the CLI uses the direct service.
- `home/modules/packages.nix` installs the `openbao` CLI.
- Runtime secrets policy is to fetch with `bao kv get kv/<path>` and to use AppRole/OIDC for auth.

## OpenBao / Vault Integration

The current system is designed around OpenBao as the shared secrets plane.

Key integration points:

- `BAO_ADDR` is exported globally for user shells.
- The `openbao` CLI is installed in every user profile.
- The OpenBao UI is served at `kv.admin.centralcloud.net/ui` (Authentik forward-auth).

The repo currently favors:

- `bao login -method=oidc` for human auth.
- AppRole SecretIDs for machine/service auth.
- `bao kv get` for dynamic runtime secret retrieval.

## Bootstrap Flow

The main installation path is:

1. `./install.sh`
2. `bootstrap/steps/*.sh`
3. `home-manager` activation via `hms`

Bootstrap responsibilities include:

- granting passwordless sudo via `02-sudoers.sh`
- machine role setup via `05-machine-setup.sh`
- home-manager activation; the Tailscale client package via `home/modules/tailscale.nix` (daemon and tailnet join are system-owned)

## Current System State

Current repository structure supporting system configuration:

- `home/home.nix` — root home-manager entrypoint.
- `home/modules/packages.nix` — packages installed for every host.
- `home/modules/tailscale.nix` — Tailscale client package (join is system-owned).
- `home/modules/machine-role.nix` — Home Manager machine options (`enableTailscale`).
- `bootstrap/steps/05-machine-setup.sh` — interactive machine role bootstrap.
- `secrets/api-keys.yaml` — SOPS-encrypted keys and service credentials.
- `README.md` / `NEW_MACHINE_SETUP.md` — user-facing onboarding and setup guidance.

This repo does not currently contain Flux GitOps manifests, `flux-system` resources, or a declarative kubeconfig for a Flow k3s cluster. References to `flow` and `k3s` are limited to module comments and documentation notes, not to a self-managed Flux deployment pipeline.

## Operational Notes

- The repo preserves Docker for Mailcow and explicitly avoids moving Mailcow to k3s yet.
- Host-specific names are `mikki-bunker` and `mikki-laptop` with `mhugo` alias support.
- The system is intentionally built to avoid custom control-plane services and keep runtime auth on established products.

## Recommended Next Steps

- Confirm that laptop and bunker both join the Headscale tailnet successfully.
- Verify `bao login -method=oidc` and `bao kv get` on each machine.
- Document any additional server hostnames or services as they are brought under the repo.

---

This document is intended to capture the current system architecture and inventory for the dotfiles repo and the underlying networking/auth stack.
