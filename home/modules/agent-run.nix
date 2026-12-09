# agent-run.nix — transient systemd user units for agent / long command trees.
{
  pkgs,
  lib,
  ...
}: let
  inherit (import ../lib/agent-run.nix {inherit pkgs lib;}) agentRun;
in {
  home.packages = [agentRun];

  systemd.user.slices.agents = {
    Unit = {
      Description = "Agent and long-running command trees (agent-run)";
    };
  };
}