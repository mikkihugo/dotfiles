# Ollama server as a systemd user service on mikki-bunker (RTX 4080 WSL host).
#
# The binary is mise-managed (config/mise/config.toml: ollama = "latest"), so
# the unit runs the mise "latest" install path rather than a Nix package; the
# version follows mise-auto-update. Listens on loopback only. Cloud sign-in
# (`ollama signin`) uses ~/.ollama/id_ed25519 and needs this server running.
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
