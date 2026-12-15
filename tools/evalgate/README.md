# evalgate

`evalgate` serializes a critical section with a bounded, attributed file lock.

```text
evalgate [-lock PATH] [-wait 15m] [-hold 15m] [-shared] run -- CMD ARGS...
```

- Exclusive mode is the default. `-shared` permits concurrent readers and
  blocks behind an exclusive holder.
- `-wait` bounds lock acquisition. Timeout prints the holder PID, age, and
  command when available and exits `75` (`gate-timeout`).
- `-hold` bounds child lifetime. `systemd-run` enforces the limit when present;
  otherwise evalgate kills the child process group through Go's command context.
- A completed child returns its exit code. Invalid invocation or child start
  failure exits `64`.

This prevents the 2026-11-13 fleet lock incident, where a stuck holder kept
nix evaluation and garbage collection serialized for 1h51m. Kernel-owned flock
release also handles abrupt gate-process termination.

## Packaging

evalgate uses the fleet go2nix plugin and patched Nix 2.36 from Infra's
shared toolchain. After changing dependencies, run `go2nix generate` in this
directory and check the lock with `go2nix check`. Hydra must verify the package
and its tests.
