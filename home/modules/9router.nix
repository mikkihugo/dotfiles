# 9router LLM gateway: retired on the Lausanne devbox; gateway now runs on WSL.
# Kept opt-out via devboxGatewayEnabled = false so a future re-enable is explicit.
#
# Purpose: Run the user's 9router gateway (OpenAI-compatible router with
# combos and provider failover) under Home Manager instead of an ad hoc
# process.
# Consumer: jcode, opencode, crush, droid, openclaw, Copilot wrappers and the
# operator on cc-fr-lau-devbox-01, all via http://127.0.0.1:20128/v1; and
# claude-9router, which runs Claude Code on 9router models (MiniMax-M4 by
# default) with the token read at run time from ~/.config/claude-9router/env.
# Contract: the unit binds loopback only (HOSTNAME=127.0.0.1) and Home
# Manager never starts a tunnel. State lives outside this repo: ~/.9router
# (SQLite: provider logins, API keys, combos) and ~/.config/9router/env
# (0600: JWT_SECRET, INITIAL_PASSWORD, API_KEY_SECRET, MACHINE_ID_SALT).
# Neither is managed or overwritten here; both are covered by the home backup.
# The gateway is the standalone package of the fork github.com/mikkihugo/9router
# (flake input `ninerouter`, Hydra-built). That fork carries the local
# Ollama Cloud, MiniMax, subscription-metadata and tunnel fixes in source, so
# the npm-bundle patch scripts that used to run as ExecStartPre are gone.
# The input URL names a commit, so moving the gateway means editing that rev
# in flake.nix and relocking; the unit is not restarted by a switch
# (X-RestartIfChanged = false).
# What tests should verify: the unit exists only on the devbox, helper scripts
# are installed executable, ExecStart runs the pinned package, and the unit
# has no tunnel start step.
# Runtime checks:
#   systemctl --user status 9router.service
#   curl -s http://127.0.0.1:20128/api/health
{
  lib,
  pkgs,
  hostname ? "",
  ninerouter ? null,
  ...
}: let
  devboxGatewayEnabled = false;
  onDevbox = lib.toLower hostname == "cc-fr-lau-devbox-01" && devboxGatewayEnabled;
  helperScripts = [
    "9router-headroom-autostart"
    "9router-refresh-autostart"
    "claude-9router"
  ];
  helperFiles = builtins.listToAttrs (map (name: {
      name = ".local/bin/${name}";
      value = {
        source = ../../config/9router/bin + "/${name}";
        executable = true;
        # The helpers replace identical hand-installed copies on the first
        # switch; claude-9router has no earlier copy at this path.
        force = true;
      };
    })
    helperScripts);
  # ~/.config/9router/env is exported into the gateway environment, as the
  # previous run.sh did; it can override the loopback defaults below.
  launcher = pkgs.writeShellScript "9router-launch" ''
    set -euo pipefail
    set -a
    # shellcheck source=/dev/null
    source "$HOME/.config/9router/env"
    set +a
    exec ${ninerouter}/bin/9router-standalone "$@"
  '';
in {
  config = lib.mkIf onDevbox {
    assertions = [
      {
        assertion = ninerouter != null;
        message = "9router.nix: the ninerouter package is not available for this system.";
      }
    ];

    home.file =
      helperFiles
      // {
        # Declared combos and custom models, applied by 9router-seed.service.
        ".local/bin/9router-seed" = {
          source = ../../scripts/9router-seed;
          executable = true;
        };
        ".config/9router/declared.json".source = ../../config/9router/declared.json;
      };

    # The gateway was enabled by hand (`systemctl --user enable`) before this
    # module managed it, which left an unmanaged default.target.wants link that
    # blocks activation ("would be clobbered"). It points at the same unit file,
    # so taking it over is safe, like the unit file above.
    xdg.configFile."systemd/user/9router.service".force = true;
    xdg.configFile."systemd/user/default.target.wants/9router.service".force = true;

    systemd.user.services."9router" = {
      Unit = {
        Description = "9router LLM gateway (127.0.0.1:20128)";
        After = ["network-online.target"];
        Wants = ["network-online.target"];
        StartLimitIntervalSec = 300;
        StartLimitBurst = 10;
        # sd-switch reads this and leaves a changed unit running on hms
        # instead of restarting the live gateway.
        X-RestartIfChanged = false;
      };
      Service = {
        Type = "simple";
        # "-": a missing directory must not stop the gateway (nothing here is managed).
        WorkingDirectory = "-%h/.local/share/9router";
        Environment = [
          "PATH=%h/.local/bin:%h/.npm-global/bin:/usr/local/bin:/usr/bin:/bin"
          "NODE_ENV=production"
          "HOSTNAME=127.0.0.1"
          "PORT=20128"
        ];
        ExecStart = "${launcher}";
        # The gateway spawns Headroom only on an explicit API call, so start
        # it through the gateway's own API after every start.
        ExecStartPost = [
          "%h/.local/bin/9router-headroom-autostart"
          "-%h/.local/bin/9router-refresh-autostart"
        ];
        Restart = "always";
        RestartSec = 5;
        NoNewPrivileges = true;
        PrivateTmp = true;
      };
      Install.WantedBy = ["default.target"];
    };

    # Applies config/9router/declared.json (combos, custom models) through the
    # gateway API once 9router is up. Oneshot, not ExecStartPost: it waits for
    # the API and must not hold up or fail the gateway unit. WantedBy pulls it
    # in whenever 9router starts; PartOf re-runs it when 9router restarts; the
    # restart trigger re-runs it when declared.json changes. 9router-seed never
    # deletes and only PUTs real diffs (a PUT resets combo rotation).
    systemd.user.services."9router-seed" = {
      Unit = {
        Description = "Apply declared 9router combos and custom models";
        After = ["9router.service"];
        Wants = ["9router.service"];
        PartOf = ["9router.service"];
        X-Restart-Triggers = ["${../../config/9router/declared.json}"];
      };
      Service = {
        Type = "oneshot";
        RemainAfterExit = true;
        Environment = ["PATH=%h/.nix-profile/bin:/run/current-system/sw/bin:/usr/bin:/bin"];
        ExecStart = "%h/.local/bin/9router-seed --declared %h/.config/9router/declared.json";
        NoNewPrivileges = true;
        PrivateTmp = true;
      };
      Install.WantedBy = ["9router.service"];
    };
  };
}
