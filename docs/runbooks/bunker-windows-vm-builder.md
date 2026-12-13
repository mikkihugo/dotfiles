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

## Network path and Hydra entry (owned by infra)

This runbook covers only the host settings. The network path and the Hydra
builder entry are defined in infra and are referenced, not duplicated, here:

- `docs/runbooks/bunker-windows-wsl-builder.md` (infra #4648, draft)
- `docs/runbooks/kilo-bunker-windows.md` (infra #4630)

Summary of the contract this host must satisfy:

- Reachability: cc-fr-lau-0006 joins eu-0001 as a Kilo node after Kilo window A;
  this WSL distro is a Kilo roaming peer at `10.208.3.4`. No tunnel or relay.
- Builder entry on 0006: `ssh-ng://<sshUser>@10.208.3.4:2223`, features `kvm` and
  `nixos-test` (`kvm` mandatory), `maxJobs 1`, `speedFactor 1`. The builder's key
  is `/etc/nix/bunker-wsl-builder-key` and the host key is pinned as
  `[10.208.3.4]:2223`. The authorized key on this host is restricted with `from=`
  set to 0006's kilo0 /32.
- sshd: this distro's sshd listens on 2223. Windows OpenSSH uses 2222 and port 22
  is a Windows portproxy, so they do not conflict.
- Firewall: the only inbound rule is the Hyper-V rule
  `Kilo-eu-0001-WSL-TCP-2223` (inbound TCP 2223 from `10.208.2.0/24`), applied
  with #4630's runbook after window A and with the owner's go. No rule has been
  added on this host yet.
- Later: a Hydra gRPC builder agent on this distro (outbound to 0006 kilo0:50051,
  mTLS) is planned in #4648.

The signing key above (`bunker-windows-vmtests-1`) is the nix store signing key
for outputs built here; it is separate from the builder ssh key
`bunker-wsl-builder-key`.
