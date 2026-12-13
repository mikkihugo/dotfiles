# home/modules/tmux.nix — tmux defaults for zsh + starship sessions
#
# Pairs with programs.zsh (login shell in new panes) and the stock sync
# direnv hook. SSH attach prompt lives in shell.nix shellInit.
#
# Mouse stays on for wheel history, pane select, and resize. Cursor chat can
# ingest SGR mouse bytes if the terminal pane is focused while you compose;
# focus the composer or prefix-m toggle mouse off briefly (see extraConfig).
{pkgs, ...}: let
  # The plugin scripts start with `#!/usr/bin/env bash`. mkTmuxPlugin builds
  # with strictDeps and no bash in buildInputs, so the standard fixup cannot
  # patch those shebangs. They then exit 127 wherever /usr/bin/env is missing,
  # which includes the Nix build sandbox that runs tmuxConfigurationCheck
  # (flake.nix). With bash as a host input, fixup rewrites them to a store
  # path. overrideAttrs re-runs mkTmuxPlugin, so `rtp` is kept.
  hermeticPlugin = plugin:
    plugin.overrideAttrs (old: {
      buildInputs = (old.buildInputs or []) ++ [pkgs.bash];
    });
in {
  programs.tmux = {
    enable = true;
    escapeTime = 0;
    historyLimit = 100000;
    keyMode = "vi";
    mouse = true;
    terminal = "tmux-256color";
    baseIndex = 1;

    plugins = map hermeticPlugin (with pkgs.tmuxPlugins; [
      sensible
      yank
      prefix-highlight
    ]);

    extraConfig = ''
      set -g default-shell "${pkgs.zsh}/bin/zsh"
      set -g default-command "${pkgs.zsh}/bin/zsh -l"

      # Pass the active pane's title (set by Claude Code, jcode, etc. via
      # OSC 0/2) through to the outer terminal tab, e.g. Windows Terminal
      # over SSH.
      set -g set-titles on
      set -g set-titles-string "#T"
      set -g allow-rename on

      # Outer terminals (Windows Terminal, WezTerm) advertise xterm-256color
      # but render 24-bit color, hyperlinks, styled underlines and OSC 52
      # clipboard; tell tmux so colors and copy survive the hop.
      set -as terminal-features ",xterm-256color:RGB:hyperlinks:usstyle:clipboard:extkeys"
      set -as terminal-features ",xterm*:RGB"

      # Windows Terminal 1.25+ can opt in to tmux's extended-key feature.
      # Keep tmux's default modifyOtherKeys negotiation: Kitty disambiguation
      # encodes an unmodified Escape in a form tmux does not parse.
      set -as terminal-features ",ms-terminal:RGB:hyperlinks:usstyle:clipboard:extkeys"
      set -g set-clipboard on
      set -g extended-keys on
      set -g focus-events on

      set -g pane-base-index 1
      set -g renumber-windows on

      set -g set-clipboard on
      setw -g mode-keys vi
      setw -g monitor-activity on
      set -g visual-activity off
      set -g status-position top
      set -g focus-events on

      # Prefix-m: toggle mouse (scroll/pane ops vs quiet typing in IDE chat).
      bind m set -g mouse ! \; display-message "mouse #{?mouse,on,off}"

      # Splits open in the current path (Engine lanes, infra, dotfiles).
      bind | split-window -h -c "#{pane_current_path}"
      bind - split-window -v -c "#{pane_current_path}"
      bind '"' split-window -h -c "#{pane_current_path}"
      bind % split-window -v -c "#{pane_current_path}"

      bind r source-file ~/.config/tmux/tmux.conf \; display-message "tmux reloaded"

      # Prefix: Ctrl-a (GNU screen style); prefix-highlight still shows when active.
      unbind C-b
      set -g prefix C-a
      bind C-a send-prefix
    '';
  };

  # One tmux session per terminal tab, recoverable after a network drop.
  # In the Windows Terminal 1.25+ SSH profile, use the remote command
  # `TERM=ms-terminal tmux-resume` to opt in to extended-key negotiation.
  # Agent and worker sessions share the default tmux server, so tmux-resume
  # only resumes sessions it created itself (session option @owner), see
  # docs/evidence/tmux-windows-terminal.md.
  home.packages = [
    (pkgs.writeShellApplication {
      name = "tmux-resume";
      runtimeInputs = [pkgs.tmux pkgs.gawk pkgs.coreutils pkgs.getent];
      text = ''
        # tmux-resume — one tmux session per terminal tab, recoverable after a drop.
        # Fields are tab-separated so an empty @owner cannot shift columns.
        # Sessions it creates are named mikki-N and tagged with the session option
        # @owner=mikki. It only ever resumes sessions carrying that tag, never
        # agent/worker sessions that share the default tmux server.
        owner=mikki
        detached_session="$(tmux list-sessions -F $'#{session_attached}	#{session_created}	#{@owner}	#{session_name}' 2>/dev/null \
          | awk -F'	' -v o="$owner" '$1 == 0 && $3 == o' | sort -t$'	' -k2,2n | head -n1 | cut -f4- || true)"
        if [ -n "$detached_session" ]; then
          exec tmux attach-session -t "=$detached_session"
        fi
        n=1
        while tmux has-session -t "=$owner-$n" 2>/dev/null; do n=$((n + 1)); done
        # A worker may have exported a sandbox HOME; start the server-side
        # session with the account's real home directory.
        exec env HOME="$(getent passwd "$(id -un)" | cut -d: -f6)" \
          tmux new-session -s "$owner-$n" \; set-option @owner "$owner"
      '';
    })
  ];
}
