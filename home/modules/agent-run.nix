# agent-run.nix — transient systemd user units for agent / long command trees.
{
  pkgs,
  lib,
  ...
}: let
  inherit (import ../lib/agent-run.nix {inherit pkgs lib;}) agentRun;
in {
  options.agentRun = {
    wrapLaunchers = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        When true, managed agent CLI wrappers in `ai-tools.nix` route their
        final `exec` through `agent-run` (systemd user unit on `agents.slice`).
        Set to false in one line (`agentRun.wrapLaunchers = false;`) to disable
        all wraps after a home-manager switch if something breaks.
      '';
    };
  };

  config = {
    home.packages = [agentRun];

    systemd.user.slices.agents = {
      Unit = {
        Description = "Agent and long-running command trees (agent-run)";
      };
    };
  };
}