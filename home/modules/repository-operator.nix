# home/modules/repository-operator.nix — the host entry point for the
# repository command surface.
#
# The Engine repository operator is ONE Rust binary, built once in Engine and
# consumed by every enrolled repository from that derivation. A repository
# declares how to consume it in `.purpose/repository-operator-target.v1.json`
# and projects it into its own flake output.
#
# On the fleet devbox (`cc-fr-lau-devbox-01`) the operator comes from direnv:
# each repository's `.envrc` puts its locked Engine `ergo` on PATH and exports
# `REPOSITORY_OPERATOR_BIN` (`/srv/infra/.envrc` via `scripts/lib/ergo-path.sh`
# and its shadow refusal; the Engine and jcode `.envrc` files pin their own).
# Home Manager installs no host-global `~/.local/bin/ergo` there, so a shell
# cannot quietly run an operator older than the repository's lock.
#
# On other hosts Home Manager installs the Engine ergo package itself
# (`singularity-engine.packages.<system>.ergo`, the Hydra job
# `x86_64-linux.ergo`) as `~/.local/bin/ergo` with no launcher or wrapper in
# between (Mikael 2026-12-10 00:09 CET: "WE DONT USE LAUNCHER"). The Engine
# input is pinned in flake.lock; moving that pin moves the ergo every host
# runs. The manifest digest (`.purpose/repository-operator-target.v1.json`)
# must move in the same change as that pin.
#
# Why there was a launcher: an earlier revision resolved the delegate with
# `nix eval --raw path:$root#packages.<system>` followed by
# `nix build path:$root#<attr>`, on every call. The Go launcher replaced it
# and still built the operator on a lane's first call. Both are retired.
{
  config,
  lib,
  ergo,
  hostname ? "",
  ...
}: let
  # The devbox pins ergo per repository through direnv; a host-global copy in
  # ~/.local/bin would shadow nothing inside direnv but would be the wrong
  # (stale) binary everywhere else on PATH and in BASH_ENV shells.
  direnvOwned = hostname == "cc-fr-lau-devbox-01";
  maxLanesPerOwner = "8";
in {
  # User services (not login shells) read the same cap.
  systemd.user.sessionVariables.REPOSITORY_OPERATOR_WORKSPACE_MAX_TASKS_PER_OWNER = maxLanesPerOwner;

  # On hosts without the devbox direnv setup the operator binary is correct in
  # every repository shell: the Engine ergo package, re-exported by this flake
  # as `packages.ergo`.
  #
  # It is in the home activation closure, so the Hydra jobs
  # `homeConfigurations-*-activationPackage` (flake.nix hydraJobs) build it
  # into the fleet cache, and `hms` substitutes it instead of building.
  #
  # `ergo` is the operator's name and the host entry's name. There is no
  # `repo` host entry: the operator renamed the surface, and a second name
  # for the same binary is a second thing to keep in sync.
  home = {
    # Select Engine's published Ergo channel for every repository shell on
    # this host. With this set, each repo .envrc routes through
    # `use_ergo_release "$ERGO_RELEASE_CHANNEL"` (tools/direnv/ergo-release.sh)
    # instead of inheriting the Home Manager copy, so the shell's ergo always
    # matches the repository's command contract. `release` is the selector's
    # own default channel and tracks the Engine `release` branch, which
    # Presubmit fast-forwards only to Hydra-built commits.
    #
    # One owner may hold at most 8 live lanes (Mikki 2026-12-27; the operator
    # default is 3). Set on every host so agents' shells get it by inheritance.
    sessionVariables =
      {
        REPOSITORY_OPERATOR_WORKSPACE_MAX_TASKS_PER_OWNER = maxLanesPerOwner;
      }
      // lib.optionalAttrs (!direnvOwned) {
        REPOSITORY_OPERATOR_BIN = "${ergo}/bin/ergo";
      }
      // {
        ERGO_RELEASE_CHANNEL = "release";
      };

    file = lib.mkIf (!direnvOwned) {
      ".local/bin/ergo" = {
        source = "${ergo}/bin/ergo";
        executable = true;
        force = true;
      };
    };

    # Retired 2026-11-24: host surface is `ergo` only. Drop the old HM `repo` shim.
    activation.retireRepoHostShim = lib.hm.dag.entryAfter ["home-manager-files"] ''
      repo_shim="${config.home.homeDirectory}/.local/bin/repo"
      if [ -L "$repo_shim" ]; then
        case "$(readlink "$repo_shim")" in
          *home-manager-files*)
            rm -f "$repo_shim"
            ;;
        esac
      fi
    '';

    # Drop the host-global link written by earlier generations; direnv owns
    # ergo on this host now.
    activation.retireDevboxErgoLink = lib.mkIf direnvOwned (lib.hm.dag.entryAfter ["home-manager-files"] ''
      ergo_link="${config.home.homeDirectory}/.local/bin/ergo"
      if [ -L "$ergo_link" ]; then
        case "$(readlink "$ergo_link")" in
          *home-manager-files*)
            rm -f "$ergo_link"
            ;;
        esac
      fi
    '');
  };
}
