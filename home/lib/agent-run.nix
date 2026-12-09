# Shared `agent-run` launcher helpers for Home Manager modules.
{
  pkgs,
  lib,
}: let
  runtimeInputs = with pkgs; [
    coreutils
    systemd
  ];

  remoteKillScript = pkgs.writeShellScript "agent-run-remote-kill" ''
    set -euo pipefail
    unit="''${1:-}"
    marker_dir="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/agent-run"
    marker_file="$marker_dir/''${unit}.remote"
    [ -f "$marker_file" ] || exit 0
    # shellcheck disable=SC1090
    . "$marker_file"
    remote_host="''${AGENT_RUN_REMOTE_HOST:-}"
    remote_pid="''${AGENT_RUN_REMOTE_PID:-}"
    [ -n "$remote_host" ] && [ -n "$remote_pid" ] || exit 0
    ssh -o BatchMode=yes -o ConnectTimeout=10 "$remote_host" \
      "kill -TERM -- -''${remote_pid} 2>/dev/null || kill -TERM ''${remote_pid} 2>/dev/null || true"
    rm -f "$marker_file"
  '';

  agentRun = pkgs.writeShellApplication {
    name = "agent-run";
    inherit runtimeInputs;
    text = ''
      set -euo pipefail

      usage() {
        cat <<'EOF' >&2
      usage: agent-run [--name NAME] [--max SEC] [--pty] [--wait] [--remote-ssh USER@HOST] -- COMMAND [ARGS...]

        Runs COMMAND in a transient systemd user unit on agents.slice with
        KillMode=control-group. Stopping the unit or agents.slice kills the full tree.

        --name   Logical name (default: agent). Used in the unit name.
        --max    RuntimeMaxSec (default: 14400).
        --pty    Allocate a TTY (for interactive CLIs).
        --wait   Wait for the unit to finish (default for --pty).
        --remote-ssh USER@HOST
               Record remote PID from AGENT_RUN_REMOTE_PID in the child env and
               kill that PID (or its session) via ExecStopPost when the unit stops.
      EOF
        exit 64
      }

      name="agent"
      max_sec=14400
      pty=0
      wait_mode=0
      remote_ssh=""

      while [ "$#" -gt 0 ]; do
        case "$1" in
          --name)
            shift
            [ "$#" -gt 0 ] || usage
            name="$1"
            ;;
          --max)
            shift
            [ "$#" -gt 0 ] || usage
            max_sec="$1"
            ;;
          --pty) pty=1 ;;
          --wait) wait_mode=1 ;;
          --remote-ssh)
            shift
            [ "$#" -gt 0 ] || usage
            remote_ssh="$1"
            ;;
          --) shift; break ;;
          -h|--help) usage ;;
          *)
            echo "agent-run: unknown option: $1" >&2
            usage
            ;;
        esac
        shift
      done

      [ "$#" -gt 0 ] || usage

      if [ "$pty" = 1 ] && [ "$wait_mode" = 0 ]; then
        wait_mode=1
      fi

      safe_name=$(${pkgs.coreutils}/bin/printf '%s' "$name" | ${pkgs.gnused}/bin/sed 's/[^a-zA-Z0-9_-]/-/g' | cut -c1-40)
      id=$(${pkgs.coreutils}/bin/date +%s)-$$-$(
        ${pkgs.coreutils}/bin/printf '%s' "$safe_name" | ${pkgs.coreutils}/bin/sha256sum | cut -c1-8
      )
      unit="agent-''${safe_name}-''${id}"

      marker_dir="''${XDG_RUNTIME_DIR:-/run/user/$(${pkgs.coreutils}/bin/id -u)}/agent-run"
      mkdir -p "$marker_dir"
      export AGENT_RUN_UNIT="$unit"
      export AGENT_RUN_MARKER="agent-run:$unit:$$"

      run_args=(
        ${pkgs.systemd}/bin/systemd-run
        --user
        --unit="$unit"
        --slice=agents.slice
        -p "RuntimeMaxSec=$max_sec"
        -p KillMode=control-group
      )

      if [ -n "$remote_ssh" ]; then
        run_args+=(
          -p "ExecStopPost=${remoteKillScript} $unit"
        )
        export AGENT_RUN_REMOTE_HOST="$remote_ssh"
      fi

      if [ "$pty" = 1 ]; then
        run_args+=(--pty)
      fi
      if [ "$wait_mode" = 1 ]; then
        run_args+=(--wait)
      else
        run_args+=(--collect)
      fi

      run_args+=(-- "$@")
      exec "''${run_args[@]}"
    '';
  };

  skipGuardExec = binExpr: ''
    if [ -n "''${AGENT_RUN_SKIP:-}" ]; then
      exec ${binExpr} "$@"
    fi
  '';

  # Emit a shell fragment that runs argv through agent-run (interactive default).
  wrapAgentRun = {
    tool,
    pty ? true,
    wait ? true,
    maxSec ? "14400",
  }: ''
    ${skipGuardExec ''"$agent_bin"''}
    exec ${agentRun}/bin/agent-run \
      --name ${lib.escapeShellArg tool} \
      --max ${maxSec} \
      ${lib.optionalString pty "--pty"} \
      ${lib.optionalString wait "--wait"} \
      -- "$agent_bin" "$@"
  '';

  wrapCommand = {
    name,
    cmd,
    pty ? true,
    wait ? true,
    maxSec ? "14400",
  }: ''
    if [ -n "''${AGENT_RUN_SKIP:-}" ]; then
      exec ${cmd} "$@"
    fi
    exec ${agentRun}/bin/agent-run \
      --name ${lib.escapeShellArg name} \
      --max ${maxSec} \
      ${lib.optionalString pty "--pty"} \
      ${lib.optionalString wait "--wait"} \
      -- ${cmd} "$@"
  '';

  wrapExecVar = {
    name,
    varName,
    pty ? true,
    wait ? true,
    maxSec ? "14400",
  }: ''
    ${skipGuardExec ''${${varName}}''}
    exec ${agentRun}/bin/agent-run \
      --name ${lib.escapeShellArg name} \
      --max ${maxSec} \
      ${lib.optionalString pty "--pty"} \
      ${lib.optionalString wait "--wait"} \
      -- ''${${varName}} "$@"
  '';
in {
  inherit agentRun remoteKillScript wrapAgentRun wrapCommand wrapExecVar skipGuardExec;
}