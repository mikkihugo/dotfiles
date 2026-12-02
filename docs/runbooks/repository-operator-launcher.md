# Repository operator launcher (`ergo`)

`~/.local/bin/ergo` is the Go launcher in `tools/ergo-launcher`, installed by
`home/modules/repository-operator.nix`. A change here reaches a host only after
`hms` on that host.

## What a call runs

For the enrolled repository at or above the working directory, the first that
exists:

1. the operator the checkout's direnv exported;
2. the store path cached for that checkout and its `flake.lock` (in Engine, also
   the operator source);
3. if the checkout is known to publish no operator, its own `bin/ergo`;
4. one `nix build` of `ergo`, then `repo`, which is cached. If the build fails,
   the checkout's own launcher is used when it ships one.

## First call in a checkout

- It builds. This can take many minutes on a busy host. A short `timeout` around
  it caches nothing, and the next call starts again.
- With `scripts/lib/flake-source.sh` in the checkout, the build uses the
  reference that script prints. Infra and `jcode` have one.
- Without it, the build uses `path:<checkout>`, which copies the whole
  directory, including `.git`, `.jj`, lane pools and build output. Engine and
  this repository had no such script on 2026-11-30.
- A failing script stops the build, and so does a script path that exists but
  is a directory, a dangling link or unreadable. Run
  `bash scripts/lib/flake-source.sh "$PWD"` to see why.
- The script must not call `ergo`. The launcher marks every command it starts
  with `ERGO_LAUNCHER_REALIZING=1` and refuses to run (exit 2) when it sees that
  mark, so a script that calls `ergo` fails at once and does not wait for the
  realization deadline.
- When the cache directory exists but cannot be written, the build runs without
  an out-link and nothing is protected from garbage collection; fix the
  directory's permissions.
- Each lane is its own checkout, so each new lane pays this once. The Nix build
  itself is reused when the source and lock give the same derivation. Switching
  a checkout back to an earlier lock builds again, because the out-link holds one
  package per checkout.

## Cache and garbage collection

- `~/.cache/ergo-launcher/<hash>` holds the path of the cached binary.
- `~/.cache/ergo-launcher/ergo-launcher-<hash>` is the build's out-link. Nix
  registers it as a GC root, one per checkout. Check with
  `nix-store --gc --print-roots | grep ergo-launcher`.
- A cached entry whose out-link is missing or holds another package is not
  used: the next call builds again and roots the result.
- A deleted lane leaves its root behind. Remove the link to release the package.
- Before 2026-11-30 the launcher made its own link under
  `~/.local/share/nix/gcroots/auto`. Nix does not scan that directory, so the
  cached operator was not protected.
- `/nix/var/nix/gcroots/per-user/<user>` is not an alternative on the devbox:
  its parent is writable by root only.

## Scripted calls

Non-interactive bash on the devbox loads direnv through `BASH_ENV`. The launcher
turns that off for its own build commands only. The operator it starts, and the
shells the operator starts, still load it. For automation that needs no project
shell, set `DIRENV_DISABLE=1`. On 2026-11-30 an `ergo lane create` in `jcode`
did not finish within its time limit without it and took under a minute with it.
