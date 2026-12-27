# Claude-specific notes for .dotfiles

See [AGENTS.md](./AGENTS.md) for the canonical repo guide. This file is
short — Claude-specific reminders only.

Global cross-cutting behavior (codex-rescue policy, model tiering,
working style) lives in `~/.claude/CLAUDE.md`, not here — don't duplicate
it in this file.

## `hms` shorthand

Workstations only (WSL, PC). On a server follow "Servers change only through
/srv/infra" below.

See AGENTS.md § "Applying changes" for the canonical description of the
`hms` alias (`home-manager switch` for this host, no host argument).
Type `hms` alone: it already contains the `switch` subcommand, so
`hms switch` passes a second positional and `nh` refuses it with
`error: unexpected argument 'switch' found`.
Run it after editing anything under `config/` or `home/`; bare
`home-manager switch` recurses into `~` and is unsafe.

## Servers change only through /srv/infra

Servers are changed in `/srv/infra` (repo `centralcloud/infra`) and rolled out
by the NixOS operator through the commit pinned in each host's `NixosHost`.
Home folders are included as soon as infra rolls them out with the host; until
then, run no home switch on a server. Never change a server by hand: no
`home-manager switch`, `nh home switch`, `hms`, activate script,
`cc-devbox-home-manager-switch`, `nixos-rebuild`, or hand-made unit or config
file. WSL, the Windows PC and the laptop are not servers; `hms` is for them.
