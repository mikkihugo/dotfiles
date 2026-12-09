# Falsifier: with KillMode=process the grandchild stays alive (inverse of agent-run-vm).
# In checks → hydraJobs.x86_64-linux.checks.agent-run-vm-killmode-falsifier (flake.nix:512-513).
# Proves the main VM test would fail if control-group kill regressed to process-only kill.
{
  pkgs,
  lib,
}:
let
  inherit (import ../../home/lib/agent-run.nix {inherit pkgs lib;}) mkAgentRun;
  agentRunProcess = mkAgentRun {killMode = "process";};
  common = import ./agent-run-vm-common.nix {inherit pkgs;};
in
  pkgs.testers.runNixOSTest {
    name = "agent-run-killmode-process-falsifier";

    nodes.machine = common.vmNode agentRunProcess;

    testScript = ''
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

      marker = f"{runtime}/falsifier.marker"
      u(f"rm -f {marker}")

      u(
          "bash -lc "
          + repr(
              f"agent-run --name falsifier -- /usr/local/bin/orphan-tree {marker} "
              f">/tmp/falsifier.out 2>&1 &"
          )
      )
      time.sleep(3)
      unit = machine.succeed(
          "runuser -u alice -- grep -oE 'agent-falsifier-[0-9]+-[0-9]+-[a-f0-9]+' /tmp/falsifier.out | head -n1"
      ).strip()
      assert unit, "unit name not found in falsifier output"
      u(f"systemctl --user stop {unit}")
      time.sleep(2)

      # With KillMode=process the detached grandchild must still be alive.
      # (The main agent-run-vm check uses control-group and asserts the opposite.)
      u(f"test -f {marker}")
      u(f"kill -0 $(cat {marker})")
    '';
  }