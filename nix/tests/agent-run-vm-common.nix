# Shared scripts and helpers for agent-run VM tests.
{pkgs}:

let
  orphanTree = pkgs.writeShellScriptBin "orphan-tree" ''
    set -euo pipefail
    marker="$1"
    setsid ${pkgs.bash}/bin/bash -c 'trap "" TERM INT HUP; sleep 600 & echo $! > "$1"; wait' bash "$marker" &
    wait
  '';

  writeCwd = pkgs.writeShellScriptBin "agent-run-write-cwd" ''
    set -euo pipefail
  # pwd of the service sees --same-dir
    ${pkgs.coreutils}/bin/pwd > "$1"
  '';

  writeDummyEnv = pkgs.writeShellScriptBin "agent-run-write-dummy-env" ''
    set -euo pipefail
    ${pkgs.coreutils}/bin/printf '%s' "''${AGENT_RUN_TEST_DUMMY:-}" > "$1"
  '';

  exit42 = pkgs.writeShellScriptBin "agent-run-exit-42" ''
    exit 42
  '';

  installAgentRun = agentRun: ''
    install -Dm0755 ${agentRun}/bin/agent-run /usr/local/bin/agent-run
    install -Dm0755 ${orphanTree}/bin/orphan-tree /usr/local/bin/orphan-tree
    install -Dm0755 ${writeCwd}/bin/agent-run-write-cwd /usr/local/bin/agent-run-write-cwd
    install -Dm0755 ${writeDummyEnv}/bin/agent-run-write-dummy-env /usr/local/bin/agent-run-write-dummy-env
    install -Dm0755 ${exit42}/bin/agent-run-exit-42 /usr/local/bin/agent-run-exit-42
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
      linger = true;
    };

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