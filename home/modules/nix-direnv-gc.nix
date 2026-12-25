# home/modules/nix-direnv-gc.nix — ~/.local/bin/nix-direnv-gc on the devbox
#
# Purpose: install the nix-direnv gc-root pruner that the host's sweep unit
# runs by absolute path.
#
# Consumer: nix-gc-sweep.service, owned by centralcloud/infra
# (hosts/cc-fr-lau-devbox-01/etc/nixos/devbox-user-units.nix), which hardcodes
# /home/mhugo/.local/bin/nix-direnv-gc and aborts when it is missing.
#
# Contract: the binary comes from the flake input pinned in flake.lock (bump it
# with `nix flake update nix-direnv-gc`). `force` replaces whatever is already
# at that path, such as a hand-made link to a local build, which would
# otherwise make `hms` refuse with a collision.
#
# Falsifier: after `hms`, the path does not resolve into the Nix store.
{
  lib,
  hostname,
  nixDirenvGc,
  ...
}: {
  home.file.".local/bin/nix-direnv-gc" = lib.mkIf (hostname == "cc-fr-lau-devbox-01") {
    source = lib.getExe nixDirenvGc;
    force = true;
  };
}
