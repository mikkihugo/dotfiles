# Ollama server as a systemd user service on mikki-bunker (RTX 4080 WSL host).
#
# The binary is mise-managed (config/mise/config.toml: ollama = "latest"), so
# the unit runs the mise "latest" install path rather than a Nix package. It
# updates only on `mise upgrade` (mise-auto-update upgrades mise itself, not
# tools). Listens on loopback only. Cloud sign-in (`ollama signin`) uses
# ~/.ollama/id_ed25519 and needs this server running.
#
# WSL mirrored networking delivers 127.0.0.1 traffic on `loopback0`, not `lo`;
# ufw must allow that interface or every local client times out.
{
  lib,
  hostname ? "",
  ...
}: let
  ollamaServerHost = "mikki-bunker";
  ollamaListenAddress = "127.0.0.1:11434";
  ollamaBinaryPath = "%h/.local/share/mise/installs/ollama/latest/bin/ollama";
in
  lib.mkIf (lib.toLower hostname == ollamaServerHost) {
    systemd.user.services.ollama = {
      Unit = {
        Description = "Ollama model server (loopback)";
        After = ["default.target"];
      };
      Service = {
        ExecStart = "${ollamaBinaryPath} serve";
        Restart = "on-failure";
        RestartSec = 5;
        Environment = ["OLLAMA_HOST=${ollamaListenAddress}"];
      };
      Install.WantedBy = ["default.target"];
    };
  }
