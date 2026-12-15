{
  lib,
  pkgs,
  toolchain,
  hostname ? "",
  ...
}: let
  grok = "${(import ../lib/agent-cli.nix).bin}/grok";
  healthCheck = pkgs.writeShellScript "minimax-responses-compat-health" ''
    set -euo pipefail
    unit=minimax-responses-compat.service
    if ! ${pkgs.systemd}/bin/systemctl --user is-active --quiet "$unit"; then
      ${pkgs.systemd}/bin/systemctl --user restart "$unit"
    fi
    if ! ${lib.getExe pkgs.curl} --silent --show-error --fail --location --max-time 10 \
      --write-out '\n%{http_code}\n' http://127.0.0.1:18787/v1/models-v2 |
      ${lib.getExe pkgs.jq} -es 'length == 2 and .[1] == 200 and
        (.[0].data | type == "array") and
        any(.[0].data[]; .id == "minimax-m3-responses")' >/dev/null; then
      ${pkgs.systemd}/bin/systemctl --user restart "$unit"
    fi
    listing="$(${pkgs.bash}/bin/bash -lc '"$HOME/${grok}" leader list 2>&1' || true)"
    case "$listing" in
      *"(Reachable) -- $HOME/.grok/leader.sock"*) ;;
      *) ${pkgs.systemd}/bin/systemctl --user start grok-leader.service || true ;;
    esac
  '';
in
  lib.mkIf (lib.toLower hostname == "cc-se-sto-devbox-01") {
    home.file.".local/bin/minimax-responses-compat" = {
      source = ./minimax-responses-compat.py;
      executable = true;
    };

    systemd.user = {
      services.minimax-responses-compat = {
        Unit = {
          Description = "MiniMax Responses compatibility proxy for Grok";
          After = ["default.target"];
        };
        Service = {
          ExecStart = "${toolchain.python}/bin/python3 %h/.local/bin/minimax-responses-compat";
          Restart = "on-failure";
          RestartSec = 3;
          Environment = [
            "MINIMAX_RESPONSES_UPSTREAM=https://api.minimax.io/v1"
            "MINIMAX_RESPONSES_LISTEN_HOST=127.0.0.1"
            "MINIMAX_RESPONSES_LISTEN_PORT=18787"
          ];
        };
        Install.WantedBy = ["default.target"];
      };

      services.minimax-responses-compat-health = {
        Unit.Description = "Check MiniMax Responses proxy and Grok leader";
        Service = {
          Type = "oneshot";
          ExecStart = healthCheck;
        };
      };

      timers.minimax-responses-compat-health = {
        Unit.Description = "Periodic MiniMax Responses proxy health check";
        Timer = {
          OnCalendar = "*:0/15";
          Persistent = true;
          Unit = "minimax-responses-compat-health.service";
        };
        Install.WantedBy = ["timers.target"];
      };
    };
  }
