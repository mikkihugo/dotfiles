# Copy of agent-run-vm using KillMode=process — building this must FAIL.
# Not in `checks` (would break `nix flake check`). Build manually to verify:
#   nix build .#packages.x86_64-linux.agent-run-vm-killmode-negative
# Expected: build fails on grandchild still alive after unit stop.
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
    name = "agent-run-killmode-negative";

    nodes.machine = common.vmNode agentRunProcess;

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

      marker = f"{runtime}/negative.marker"
      u(f"rm -f {marker}")
      u(
          "bash -lc "
          + repr(
              f"agent-run --name negative -- /usr/local/bin/orphan-tree {marker} "
              f">/tmp/negative.out 2>&1 &"
          )
      )
      time.sleep(3)
      u(f"systemctl --user stop $(grep -oE 'agent-negative-[0-9]+-[0-9]+-[a-f0-9]+' /tmp/negative.out)")
      time.sleep(2)
      u(f"! kill -0 $(cat {marker}) 2>/dev/null")
    '';
  }