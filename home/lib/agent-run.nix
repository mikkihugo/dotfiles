# Shared `agent-run` launcher helpers for Home Manager modules.
{
  pkgs,
  lib,
  killMode ? "control-group",
}:
let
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

  mkAgentRun =
    {
      killMode ? "control-group",
    }:
    pkgs.writeShellApplication {
      name =
        if killMode == "control-group"
        then "agent-run"
        else "agent-run-${killMode}";
      inherit runtimeInputs;
      text = ''
        set -euo pipefail

        usage() {
          cat <<'EOF' >&2
        usage: agent-run [--name NAME] [--max SEC] [--pty|--pipe|--no-tty] [--wait] [--remote-ssh USER@HOST] -- COMMAND [ARGS...]

          Runs COMMAND in a transient systemd user unit on agents.slice.
          KillMode=${killMode}. Stopping the unit or agents.slice kills the tree when
          KillMode=control-group.

          Environment: caller env is forwarded with systemd-run -E (one per variable).
          Working directory: systemd-run --same-dir (caller cwd).
          TTY: --pty when stdin is a terminal (signals e.g. Ctrl-C go to the unit);
          otherwise systemd-run --pipe when supported.
        EOF
          exit 64
        }

        name="agent"
        max_sec=14400
        tty_mode="auto"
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
            --pty) tty_mode="pty" ;;
            --pipe) tty_mode="pipe" ;;
            --no-tty) tty_mode="none" ;;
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

        case "$tty_mode" in
          auto)
            if [ -t 0 ]; then
              tty_mode="pty"
              wait_mode=1
            else
              tty_mode="pipe"
              wait_mode=1
            fi
            ;;
          pty) wait_mode=1 ;;
        esac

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
          --same-dir
          --unit="$unit"
          --slice=agents.slice
          -p "RuntimeMaxSec=$max_sec"
          -p "KillMode=${killMode}"
        )

        while IFS= read -r -d $'\0' entry; do
          [ -n "''$entry" ] || continue
          run_args+=(-E "''$entry")
        done < <(env -0)

        if [ -n "''$remote_ssh" ]; then
          run_args+=(
            -p "ExecStopPost=${remoteKillScript} ''$unit"
          )
          export AGENT_RUN_REMOTE_HOST="''$remote_ssh"
        fi

        case "$tty_mode" in
          pty) run_args+=(--pty) ;;
          pipe)
            if ${pkgs.systemd}/bin/systemd-run --help 2>&1 | ${pkgs.gnugrep}/bin/grep -q -- '--pipe'; then
              run_args+=(--pipe)
            fi
            ;;
        esac

        if [ "$wait_mode" = 1 ]; then
          run_args+=(--wait)
        else
          run_args+=(--collect)
        fi

        run_args+=(-- "$@")
        exec "''${run_args[@]}"
      '';
    };

  agentRun = mkAgentRun {inherit killMode;};

  agentRunCli =
    if killMode == "control-group"
    then "${agentRun}/bin/agent-run"
    else "${agentRun}/bin/agent-run-${killMode}";

  skipGuardExec = binExpr: ''
    if [ -n "''${AGENT_RUN_SKIP:-}" ]; then
      exec ${binExpr} "$@"
    fi
  '';

  mkWrapAgentRun =
    enabled:
    {
      tool,
      wait ? true,
      maxSec ? "14400",
    }:
    if !enabled then
      ''
        exec "$agent_bin" "$@"
      ''
    else
      ''
        ${skipGuardExec ''"$agent_bin"''}
        exec ${agentRunCli} \
          --name ${lib.escapeShellArg tool} \
          --max ${maxSec} \
          ${lib.optionalString wait "--wait"} \
          -- "$agent_bin" "$@"
      '';

  wrapAgentRun = args: mkWrapAgentRun true args;

  mkWrapCommand =
    enabled:
    {
      name,
      cmd,
      wait ? true,
      maxSec ? "14400",
    }:
    if !enabled then
      ''
        exec ${cmd} "$@"
      ''
    else
      ''
        if [ -n "''${AGENT_RUN_SKIP:-}" ]; then
          exec ${cmd} "$@"
        fi
        exec ${agentRunCli} \
          --name ${lib.escapeShellArg name} \
          --max ${maxSec} \
          ${lib.optionalString wait "--wait"} \
          -- ${cmd} "$@"
      '';

  wrapCommand = args: mkWrapCommand true args;

  mkWrapExecVar =
    enabled:
    {
      name,
      varName,
      wait ? true,
      maxSec ? "14400",
    }:
    if !enabled then
      ''
        exec ''${${varName}} "$@"
      ''
    else
      ''
        if [ -n "''${AGENT_RUN_SKIP:-}" ]; then
          exec ''${${varName}} "$@"
        fi
        exec ${agentRunCli} \
          --name ${lib.escapeShellArg name} \
          --max ${maxSec} \
          ${lib.optionalString wait "--wait"} \
          -- ''${${varName}} "$@"
      '';

  wrapExecVar = args: mkWrapExecVar true args;
in {
  inherit agentRun agentRunCli mkAgentRun remoteKillScript skipGuardExec;
  inherit mkWrapAgentRun mkWrapCommand mkWrapExecVar wrapAgentRun wrapCommand wrapExecVar;
}