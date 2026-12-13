# Windows Terminal extended keys: review 105

Purpose: preserve plain Escape while enabling tmux's extended-key feature for
Windows Terminal SSH clients. Consumers: `TERM=ms-terminal tmux-resume` and
applications in its panes. Contract: use tmux's default extended-key
negotiation and output format; retain the `ms-terminal` feature declaration.
The failure boundary is terminal negotiation and pane key encoding. Other
terminal clients retain their prior output format.

The reviewed head `2d59286029488481a3e9b043dc4ce19fba385523` set an
`ms-terminal` Kitty override and a global `csi-u` format. The configuration
check rejects both changes by loading the generated Home Manager configuration
into the profile's tmux and comparing its output format with a fresh server.
Both devbox activation packages depend on the check. This is the stale proof:
the reviewed configuration conflicts with the two check assertions; it has
not been executed locally because local tests and builds were prohibited.

Evidence permitted locally: `nix-instantiate --parse flake.nix` and
`nix-instantiate --parse home/modules/tmux.nix`. Hydra must execute the check
through both devbox activation jobs. Falsifier for the user-facing purpose:
in a Windows Terminal 1.25 SSH tab, `cat -v` in a pane shows Escape as other
than a single `^[`, or Shift+Enter does not reach an application that requests
extended keys. Neither the live scenario nor network-disconnect recovery has
been verified here. The check does not simulate a terminal or prove key input.

Non-goals: changing the Windows Terminal profile or deploying a home profile.
Assumption (doubt 2): Windows Terminal supports the default modifyOtherKeys
negotiation sufficiently for Shift+Enter; the live scenario above falsifies it.

## Session ownership: `@owner` tag

Why: `tmux-resume` used to attach the oldest detached session of any kind.
Agent and worker processes create sessions on the same default tmux server
(a Cursor worker did so with `HOME` set to its sandbox under
`~/.local/share/grok-worker-jcode/cursor-worker/homes/`), so a Windows
Terminal tab could land in a worker session.

How: sessions that `tmux-resume` creates are named `mikki-N` and carry the
session option `@owner=mikki`. It resumes only detached sessions carrying that
tag, oldest first, and otherwise creates the next free `mikki-N`. A new
session starts with `HOME` set from the passwd entry, not an inherited sandbox
`HOME`. Untagged sessions, including any created before this change, are never
resumed; attach them by name with `tmux attach -t <name>`.

Inspect: `tmux ls -F '#{session_name} #{@owner}'` lists each session with its
owner tag (empty for untagged sessions).
