# Runbook: bunker-windows WSL as a VM-tests-only Hydra builder

Host: WSL distro `coder` on bunker-windows (Intel i7-8700K, 12 threads, WSL
memory 24 GB, `.wslconfig` with `vmIdleTimeout=-1` and
`instanceIdleTimeout=-1`). These settings live in host configuration, not in
Home Manager: the nix daemon reads `system-features` and the build-user
environment only from `/etc/nix/nix.conf` and `/dev`.

## Host settings (applied 2026-12-13, owner-approved)

| Setting | Where | Why |
| --- | --- | --- |
| `system-features = benchmark big-parallel kvm nixos-test uid-range` | `/etc/nix/nix.conf` (backup `nix.conf.bak-20261213`) | Advertise `kvm` and `nixos-test` so VM tests schedule here. |
| `cores = 4` | `/etc/nix/nix.conf` | Keep a nested VM from starving the WSL interop channel or the Windows runner. |
| `z /dev/kvm 0666 root kvm -` | `/etc/tmpfiles.d/kvm.conf` | Nix build users do not keep supplementary groups, so group `kvm` is not enough; NixOS makes `/dev/kvm` mode 0666 for the same reason. |
| `mhugo` and `nixbld*` in group `kvm` | `/etc/group` | Harmless and matches the intent; the 0666 rule is what makes builds work. |
| Signing key `bunker-windows-vmtests-1` | `/etc/nix/bunker-windows-vmtests-secret.key`, root 0600 | The private key never leaves the host; only the public key is shared. |

Public key: `bunker-windows-vmtests-1:RL6QkUdxA3miB/XaWdy2dYYHwPYjjXXg57vgmCUubEk=`

## Measured

`nixosTests.login` (nixpkgs `f45c6f04c2f013f004bf94e284e95d72898d9393`),
local, `--max-jobs 1`:

- Without KVM access for the build user: 498 s (VM boot 234 s). qemu logged
  `Could not access KVM kernel module: Permission denied` and fell back to tcg.
- With `/dev/kvm` mode 0666: 53.9 s (VM boot about 18 s).

`nix build --rebuild` reports `may not be deterministic` for VM-test outputs;
that is expected and the test itself passes.

## Operating rules

- One VM-test job at a time on this host.
- A nested VM can stall `wsl.exe` command channels (WSAETIMEDOUT) while it runs.
  Do not `wsl --terminate` mid-run; wait for the build to finish.
- Local builds are disabled for interactive users by the dotfiles
  `max-jobs = 0`; pass `--max-jobs 1` for a deliberate local run.

## Revert

Remove `/etc/tmpfiles.d/kvm.conf` and `chmod 660 /dev/kvm`; restore
`/etc/nix/nix.conf` from the backup and `sudo systemctl restart nix-daemon`.
