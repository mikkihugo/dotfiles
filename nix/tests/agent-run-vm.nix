# NixOS VM test: agent-run kill tree, cwd/env/exit, agents.slice.
{
  pkgs,
  lib,
}:
let
  inherit (import ../../home/lib/agent-run.nix {inherit pkgs lib;}) agentRun;
  common = import ./agent-run-vm-common.nix {inherit pkgs;};
in
  pkgs.testers.runNixOSTest {
    name = "agent-run-kill-tree";

    nodes.machine = common.vmNode agentRun;

    testScript = ''
      import os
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

      marker_b = f"{runtime}/marker-b"
      u(f"rm -f {marker_b}")
      u(
          "bash -lc "
          + repr(
              f"agent-run --name slice-b -- /usr/local/bin/orphan-tree {marker_b} "
              f">/dev/null 2>&1 &"
          )
      )
      time.sleep(3)
      u(f"test -f {marker_b}")
      u("systemctl --user stop agents.slice")
      time.sleep(2)
      u(f"! kill -0 $(cat {marker_b}) 2>/dev/null")

      # (a) Working directory: --same-dir
      cwd_file = f"{runtime}/agent-run-cwd.txt"
      u(f"rm -f {cwd_file}")
      u(
          f"bash -lc 'mkdir -p /tmp/agent-run-cwd-test && cd /tmp/agent-run-cwd-test && "
          f"agent-run --name cwd-test --wait -- /usr/local/bin/agent-run-write-cwd {cwd_file}'"
      )
      cwd = machine.succeed(f"runuser -u alice -- cat {cwd_file}").strip()
      assert cwd == "/tmp/agent-run-cwd-test", cwd

      # (b) Environment: systemd-run -E forwards caller env
      env_file = f"{runtime}/agent-run-env.txt"
      u(f"rm -f {env_file}")
      u(
          f"env AGENT_RUN_TEST_DUMMY=vm-dummy-marker "
          f"bash -lc 'agent-run --name env-test --wait -- "
          f"/usr/local/bin/agent-run-write-dummy-env {env_file}'"
      )
      env_val = machine.succeed(f"runuser -u alice -- cat {env_file}").strip()
      assert env_val == "vm-dummy-marker", env_val

      # (c) Exit code propagation: --wait
      status, _out = machine.execute(
          "runuser -u alice -- "
          + f"env XDG_RUNTIME_DIR={runtime} "
          + f"DBUS_SESSION_BUS_ADDRESS=unix:path={runtime}/bus "
          + "bash -lc 'agent-run --name exit-test --wait -- /usr/local/bin/agent-run-exit-42'"
      )
      assert status == 42, status
    '';
  }