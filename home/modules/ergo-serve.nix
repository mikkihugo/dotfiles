# Purpose: run the Engine `ergo serve` user daemon (local coordination, land
#   and readback socket at $XDG_RUNTIME_DIR/ergo-serve/serve.sock) on hosts
#   that are not NixOS-managed, with the same explicit environment as the
#   devbox NixOS user unit.
# Consumer: Engine clients of the serve socket (ergo land/readback) on
#   mikki-bunker (WSL) and mikki-laptop.
# Contract: `ergo-serve.service` runs the same Engine ergo derivation that
#   repository-operator.nix installs as ~/.local/bin/ergo, from the Engine
#   checkout, with the environment that checkout's direnv admission would
#   export. That environment mirrors infra
#   hosts/_shared/ergo-serve-environment.nix (infra #4511): the state dir is
#   <state>/singularity-engine/workspaces/<label>-<sha256(checkout)[0:12]>/
#   root-<sha256("root")[0:12]>, so the hashes are computed from the checkout
#   path, never hardcoded. The unit is a no-op when the checkout is missing.
#   Devbox hosts get this unit from infra (NixOS user unit of the same name),
#   so the option defaults to off there; enabling both would clash.
# Falsifier: REPOSITORY_OPERATOR_BUILD_STATE_DIR differs from what
#   `direnv exec <checkout> printenv REPOSITORY_OPERATOR_BUILD_STATE_DIR`
#   prints on the host, or the unit exists on cc-fr-lau-devbox-01 or
#   cc-se-sto-devbox-01.
{
  config,
  lib,
  ergo,
  hostname ? "",
  ...
}: let
  cfg = config.dotfiles.ergoServe;
  home = config.home.homeDirectory;
  short = value: builtins.substring 0 12 (builtins.hashString "sha256" value);
  label = lib.concatMapStrings (c:
    if builtins.match "[A-Za-z0-9._-]" c != null
    then c
    else "-") (lib.stringToCharacters (baseNameOf cfg.engineRoot));
  scope = "root-${short "root"}";
  cacheHome = "${home}/.cache";
  stateHome = "${home}/.local/state";
  # Hosts that run the unit by default: the non-NixOS Home Manager profiles.
  # Devbox hosts are excluded because infra defines ergo-serve there.
  defaultHosts = ["mikki-bunker" "mikki-laptop"];
in {
  options.dotfiles.ergoServe = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = builtins.elem (lib.toLower hostname) defaultHosts;
      defaultText = lib.literalExpression "builtins.elem (lib.toLower hostname) [ \"mikki-bunker\" \"mikki-laptop\" ]";
      description = "Run `ergo serve` as a Home Manager user service. Must stay off where infra defines the NixOS user unit ergo-serve.";
    };
    engineRoot = lib.mkOption {
      type = lib.types.str;
      default = "${home}/code/singularity-engine";
      defaultText = lib.literalExpression "\"\${config.home.homeDirectory}/code/singularity-engine\"";
      description = "Engine checkout the daemon serves. Its path derives the state directory hash, so it must be the path Engine's direnv sees (no symlink resolution). The unit does not start when it does not exist.";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.user.services.ergo-serve = {
      Unit = {
        Description = "Per-user Engine serve daemon (coordination, land, readback)";
        Documentation = "https://git.centralcloud.net/singularity/singularity-engine/tree/main/engine/coordination";
        ConditionPathExists = cfg.engineRoot;
        # hms must never interrupt a land in progress: sd-switch leaves a changed
        # unit running (on the old ergo) instead of restarting it. Pick up a new
        # ergo with an explicit systemctl --user restart ergo-serve when idle.
        X-RestartIfChanged = false;
      };
      Service = {
        Type = "simple";
        WorkingDirectory = cfg.engineRoot;
        ExecStart = "${ergo}/bin/ergo serve";
        Restart = "on-failure";
        RestartSec = 5;
        Environment = [
          "SINGULARITY_ENGINE_ROOT=${cfg.engineRoot}"
          "XDG_CACHE_HOME=${cacheHome}"
          "XDG_STATE_HOME=${stateHome}"
          # Without this, `ergo serve` falls through to the top-level supervisor
          # and spawns daemon/maintenance/prewarm children instead of running
          # the coordination socket daemon directly.
          "REPOSITORY_OPERATOR_SUPERVISOR_ROLE=repository-daemon"
          "REPOSITORY_OPERATOR_BUILD_STATE_DIR=${stateHome}/singularity-engine/workspaces/${label}-${short cfg.engineRoot}/${scope}"
          "REPOSITORY_OPERATOR_BUILD_CACHE_DIR=${cacheHome}/singularity-engine/shared/${scope}/ergo-serve"
          # Same package as ~/.local/bin/ergo, then the Home Manager and Nix
          # profiles, then the host tools the daemon's children use.
          "PATH=${lib.concatStringsSep ":" [
            "${ergo}/bin"
            "${config.home.profileDirectory}/bin"
            "/nix/var/nix/profiles/default/bin"
            "/usr/local/bin"
            "/usr/bin"
            "/bin"
          ]}"
        ];
      };
      Install.WantedBy = ["default.target"];
    };
  };
}
