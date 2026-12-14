# 9router LLM gateway: one managed user service on the Lausanne devbox.
#
# Purpose: Run the user's 9router gateway (OpenAI-compatible router with
# combos and provider failover) under Home Manager instead of an ad hoc
# process, with the Ollama catalog and MiniMax patches applied at every
# start.
# Consumer: jcode, opencode, crush, droid, openclaw, Copilot wrappers and the
# operator on cc-fr-lau-devbox-01, all via http://127.0.0.1:20128/v1; and
# claude-9router, which runs Claude Code on 9router models (MiniMax-M4 by
# default) with the token read at run time from ~/.config/claude-9router/env.
# Contract: the unit binds loopback only (run.sh passes --host 127.0.0.1) and
# never starts the built-in tunnel; an external address, if wanted, is a
# separate cloudflared service. State lives outside this repo: ~/.9router
# (SQLite: provider logins, API keys, combos) and ~/.config/9router/env
# (0600: JWT_SECRET, INITIAL_PASSWORD, API_KEY_SECRET, MACHINE_ID_SALT).
# Neither is managed or overwritten here; both are covered by the home backup.
# The gateway itself is the npm package, installed by hand and pinned to the
# version below (0.5.116 and 0.5.123 miss a webpack chunk, so settings fail):
#   npm install -g --prefix ~/.npm-global 9router@0.5.119
# What tests should verify: the unit exists only on the devbox, helper scripts
# are installed executable, and the unit has no tunnel start step.
# Runtime checks:
#   systemctl --user status 9router.service
#   curl -s http://127.0.0.1:20128/v1/models | head -c 200
# Retire the Ollama patch when an upstream release carries decolua/9router#5566.
# Retire the MiniMax patch when an upstream release lists MiniMax-M4 with
# its own capabilities, forwards the thinking effort of M4 and M3.1-Flash, and
{
  lib,
  hostname ? "",
  ...
}: let
  onDevbox = lib.toLower hostname == "cc-fr-lau-devbox-01";
  helperScripts = [
    "9router-ollama-cloud-patch"
    "9router-headroom-autostart"
    "9router-minimax-patch"
    "9router-refresh-autostart"
    "9router-refresh-log-patch"
    "9router-refresh-startup-patch"
    "claude-9router"
  ];
  helperFiles = builtins.listToAttrs (map (name: {
      name = ".local/bin/${name}";
      value = {
        source = ../../config/9router/bin + "/${name}";
        executable = true;
        # The patch helpers replace identical hand-installed copies on the first
        # switch; claude-9router has no earlier copy at this path.
        force = true;
      };
    })
    helperScripts);
in {
  config = lib.mkIf onDevbox {
    home.file =
      helperFiles
      // {
        ".local/share/9router/run.sh" = {
          source = ../../config/9router/run.sh;
          executable = true;
          force = true;
        };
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
        WorkingDirectory = "%h/.local/share/9router";
        Environment = [
          "PATH=%h/.local/bin:%h/.npm-global/bin:/usr/local/bin:/usr/bin:/bin"
          "NODE_ENV=production"
        ];
        # run.sh sources ~/.config/9router/env (0600) and starts the gateway on loopback.
        ExecStartPre = [
          "-%h/.local/bin/9router-ollama-cloud-patch"
          "-%h/.local/bin/9router-minimax-patch"
          "-%h/.local/bin/9router-refresh-log-patch %h/.npm-global/lib/node_modules/9router/app/.next-cli-build/server/chunks"
          "-%h/.local/bin/9router-refresh-startup-patch %h/.npm-global/lib/node_modules/9router/app/.next-cli-build/server/app/api/settings/route.js"
        ];
        ExecStart = "/usr/bin/env bash %h/.local/share/9router/run.sh";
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
