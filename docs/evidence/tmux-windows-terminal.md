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
