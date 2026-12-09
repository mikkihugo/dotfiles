# NixOS VM test: agent-run + agents.slice kill detached trees.
{
  pkgs,
  lib,
}:
let
  inherit (import ../../home/lib/agent-run.nix {inherit pkgs lib;}) agentRun;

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

in
  pkgs.testers.runNixOSTest {
    name = "agent-run-kill-tree";

    nodes.machine = {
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
        pkgs.procps
      ];

      system.activationScripts.agentRunVm = ''
        install -Dm0755 ${agentRun}/bin/agent-run /usr/local/bin/agent-run
        install -Dm0755 ${orphanTree} /usr/local/bin/orphan-tree
      '';
    };

    testScript = ''
      import re
      import time

      machine.start()
      machine.wait_for_unit("multi-user.target")
      machine.succeed("loginctl enable-linger alice")

      uid = machine.succeed("id -u alice").strip()
      runtime = f"/run/user/{uid}"
      machine.wait_for_file(runtime)

      def u(cmd):
          machine.succeed(
              "runuser -u alice -- "
              + f"env XDG_RUNTIME_DIR={runtime} "
              + f"DBUS_SESSION_BUS_ADDRESS=unix:path={runtime}/bus "
              + cmd
          )

      marker = f"{runtime}/agent-run-test.marker"
      u(f"rm -f {marker}")

      u(
          "bash -lc "
          + repr(
              f"agent-run --name vmtest -- /usr/local/bin/orphan-tree {marker} "
              f">/tmp/agent-run.out 2>&1 &"
          )
      )
      time.sleep(3)
      log = machine.succeed(f"runuser -u alice -- cat /tmp/agent-run.out")
      m = re.search(r"Running as unit: (agent-vmtest-[0-9]+-[0-9]+-[a-f0-9]+)", log)
      assert m, log
      unit = m.group(1)
      u(f"systemctl --user is-active {unit}")
      u(f"test -f {marker}")

      u(f"systemctl --user stop {unit}")
      time.sleep(2)
      u(f"! kill -0 $(cat {marker}) 2>/dev/null")

      u(
          "bash -lc 'agent-run --name slice-a -- /usr/local/bin/orphan-tree "
          f"{runtime}/marker-a >/dev/null 2>&1 &'"
      )
      time.sleep(2)
      u("systemctl --user stop agents.slice")
      time.sleep(2)
      u("! pgrep -af orphan-tree || true")

      # Forced falsifier: KillMode=process leaves the grandchild alive.
      u(f"rm -f {marker}")
      u(
          "systemd-run --user --unit=agent-killmode-process-fail "
          "--slice=agents.slice -p KillMode=process -- "
          f"/usr/local/bin/orphan-tree {marker}"
      )
      time.sleep(2)
      u("systemctl --user stop agent-killmode-process-fail")
      time.sleep 1)
      u(f"test -f {marker} && kill -0 $(cat {marker})")
    '';
  }