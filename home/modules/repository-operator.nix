# home/modules/repository-operator.nix — the host entry point for the
# repository command surface.
#
# The Engine repository operator is ONE Rust binary, built once in Engine and
# consumed by every enrolled repository from that derivation. A repository
# declares how to consume it in `.purpose/repository-operator-target.v1.json`
# and projects it into its own flake output.
#
# `~/.local/bin/ergo` is the Engine ergo package itself
# (`singularity-engine.packages.<system>.ergo`, the Hydra job
# `x86_64-linux.ergo`), installed by Home Manager with no launcher or wrapper
# in between (Mikael 2026-12-10 00:09 CET: "WE DONT USE LAUNCHER"). The
# Engine input is pinned in flake.lock; moving that pin moves the ergo that
# every host runs. The manifest digest
# (`.purpose/repository-operator-target.v1.json`) must move in the same
# change as that pin.
#
# Why there was a launcher: an earlier revision resolved the delegate with
# `nix eval --raw path:$root#packages.<system>` followed by
# `nix build path:$root#<attr>`, on every call. The Go launcher replaced it
# and still built the operator on a lane's first call. Both are retired.
{
  config,
  lib,
  ergo,
  ...
}: {
  # The operator binary, correct in EVERY repository shell on this host:
  # the Engine ergo package, re-exported by this flake as `packages.ergo`.
  #
  # It is in the home activation closure, so the Hydra jobs
  # `homeConfigurations-*-activationPackage` (flake.nix hydraJobs) build it
  # into the fleet cache, and `hms` substitutes it instead of building.
  #
  # A shell that pins a specific operator (infra's .envrc, from its pinned
  # Engine input) still shadows this with its own concrete store path; that is
  # the more specific setting and it stays correct.
  #
  # `ergo` is the operator's name and the host entry's name. There is no
  # `repo` host entry: the operator renamed the surface, and a second name
  # for the same binary is a second thing to keep in sync.
  home = {
    sessionVariables.REPOSITORY_OPERATOR_BIN = "${ergo}/bin/ergo";

    file.".local/bin/ergo" = {
      source = "${ergo}/bin/ergo";
      executable = true;
      force = true;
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
  };
}
