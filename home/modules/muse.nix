# Purpose: manage Muse Code (Meta's terminal coding agent) on the Lausanne
#   devbox: ~/.config/muse/settings.json, the Muse-only swarm rules, and a
#   `muse` wrapper that always runs YOLO and recovers from flaky model streams.
# Consumer: the operator and agents running `muse`, `muse exec` and the TUI on
#   cc-fr-lau-devbox-01.
# Contract:
#   - settings.json and rules/muse-swarm.md are installed as writable regular
#     files (Muse rewrites settings.json for TUI state). Each switch backs up a
#     differing hand-edited copy to ~/scratch/muse-config/backup-<timestamp>/
#     first. auth.json and trust.json are never touched.
#   - ~/.local/share/agent-cli/bin/muse (first on PATH) is the wrapper in
#     config/muse/bin/muse-wrapper. It calls the real self-updating launcher
#     ~/.local/bin/muse by absolute path, so there is no recursion. Bypass with
#     `muse-real ...` or `~/.local/bin/muse ...`.
#   - The wrapper adds --yolo (approval off, sandbox off, workspace trusted)
#     because Muse 1.4.28 does not persist an unrestricted default, so no bwrap
#     is needed. `muse exec` is resumed with `exec --session-id <id>` after
#     transient failures (exp. backoff 5s..300s, 2h budget, MUSE_RETRY_TOTAL_SECS);
#     retries are logged to ~/scratch/muse-retry.log.
#   - Muse speaks only its own Meta provider in this build (openai, anthropic
#     and openrouter are "unavailable in this build"); no custom provider is
#     configured here.
# Falsifier: `muse exec` reports "Approval: on"/"Shell sandbox: on" in its
#   environment context, or settings.json gains a top-level plugins,
#   timezone or runtime_capabilities key (scripts/test-muse-config.sh).
{
  lib,
  pkgs,
  hostname ? "",
  ...
}: let
  onDevbox = lib.toLower hostname == "cc-fr-lau-devbox-01";
  install = pkgs.writeShellScript "muse-config-install" ''
    set -eu
    src=$1 dst=$2
    mkdir -p "$(dirname "$dst")"
    if [ -e "$dst" ] && ! ${pkgs.diffutils}/bin/cmp -s "$src" "$dst"; then
      backup="$HOME/scratch/muse-config/backup-$(date -u +%Y%m%dT%H%M%SZ)"
      mkdir -p "$backup"
      cp -p "$dst" "$backup/$(basename "$dst")"
    fi
    if [ ! -e "$dst" ] || ! ${pkgs.diffutils}/bin/cmp -s "$src" "$dst"; then
      rm -f "$dst"
      install -m 0644 "$src" "$dst"
    fi
  '';
in {
  config = lib.mkIf onDevbox {
    home.file = {
      ".local/share/agent-cli/bin/muse" = {
        source = ../../config/muse/bin/muse-wrapper;
        executable = true;
        force = true;
      };
      ".local/share/agent-cli/bin/muse9" = {
        text = ''
          #!/usr/bin/env bash
          exec "$HOME/.local/share/agent-cli/bin/muse" --9router "$@"
        '';
        executable = true;
        force = true;
      };
      ".local/share/agent-cli/bin/muse-real" = {
        text = ''
          #!/usr/bin/env bash
          exec "$HOME/.local/bin/muse" "$@"
        '';
        executable = true;
        force = true;
      };
    };

    home.activation.museConfig = lib.hm.dag.entryAfter ["writeBoundary"] ''
      run ${install} ${../../config/muse/settings.json} "$HOME/.config/muse/settings.json"
      run ${install} ${../../rules/muse/muse-swarm.md} "$HOME/.config/muse/rules/muse-swarm.md"
      # 9router profile (own XDG dirs: endpoint_transport is global in Muse).
      run ${install} ${../../config/muse/9router/settings.json} "$HOME/.config/muse-9router/muse/settings.json"
      run ${install} ${../../rules/muse/muse-swarm.md} "$HOME/.config/muse-9router/muse/rules/muse-swarm.md"
      run ${install} ${../../config/muse/9router/agents/flash.md} "$HOME/.config/muse-9router/muse/agents/flash.md"
      run ${install} ${../../config/muse/9router/agents/m4.md} "$HOME/.config/muse-9router/muse/agents/m4.md"
    '';
  };
}
