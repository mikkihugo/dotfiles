# Shared scripts and helpers for agent-run VM tests.
{pkgs}:

let
  orphanTree = pkgs.writeShellScript "orphan-tree" ''
    set -euo pipefail
    marker="$1"
    bash -c "
      trap '' TERM INT HUP
      setsid bash -c 'trap \"\" TERM INT HUP; sleep 600 & echo \$! > \"'$marker'\"; wait' &
      wait
    " &
    wait
  '';

  writeCwd = pkgs.writeShellScript "agent-run-write-cwd" ''
    set -euo pipefail
  # pwd of the service sees --same-dir
    ${pkgs.coreutils}/bin/pwd > "$1"
  '';

  writeDummyEnv = pkgs.writeShellScript "agent-run-write-dummy-env" ''
    set -euo pipefail
    ${pkgs.coreutils}/bin/printf '%s' "''${AGENT_RUN_TEST_DUMMY:-}" > "$1"
  '';

  exit42 = pkgs.writeShellScript "agent-run-exit-42" ''
    exit 42
  '';

  installAgentRun = agentRun: ''
    install -Dm0755 ${agentRun}/bin/agent-run /usr/local/bin/agent-run
    install -Dm0755 ${orphanTree} /usr/local/bin/orphan-tree
    install -Dm0755 ${writeCwd} /usr/local/bin/agent-run-write-cwd
    install -Dm0755 ${writeDummyEnv} /usr/local/bin/agent-run-write-dummy-env
    install -Dm0755 ${exit42} /usr/local/bin/agent-run-exit-42
  '';

  vmNode = agentRun: {
    pkgs,
    modulesPath,
    lib,
    ...
  }: {
    imports = ["${modulesPath}/profiles/minimal.nix"];

    boot.loader.grub.enable = false;

    users.users.alice = {
      isNormalUser = true;
      description = "Alice Agent";
      extraGroups = ["wheel"];
    };

    systemd.users.users.alice.linger = true;

    environment.systemPackages = [
      agentRun
      orphanTree
      writeCwd
      writeDummyEnv
      exit42
      pkgs.procps
      pkgs.coreutils
    ];

    system.activationScripts.agentRunVm = installAgentRun agentRun;
  };

  aliceEnv = runtime: ''
      runuser -u alice -- env XDG_RUNTIME_DIR=${runtime} DBUS_SESSION_BUS_ADDRESS=unix:path=${runtime}/bus
  '';
in {
  inherit orphanTree writeCwd writeDummyEnv exit42 installAgentRun vmNode aliceEnv;
}