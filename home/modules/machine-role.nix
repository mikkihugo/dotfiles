# Per-host machine settings for Home Manager.
#
# Set values in Nix keyed by hostname (home/home.nix receives `hostname`),
# never by reading the host. Flake evaluation is pure, so a host file such as
# ~/.config/dotfiles/machine-role.json is not readable here: reading it
# silently yielded the defaults on every host, and Hydra and `hms` must
# evaluate the same closure anyway. That file is bootstrap-only metadata
# (bootstrap/steps/05-machine-setup.sh).
#
# Consumer: home/modules/tailscale.nix.
{lib, ...}: {
  options.dotfiles.machine.enableTailscale = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = "Whether this machine should install and join tailscale. Set true on laptops/desktops; leave false on servers where tailscale is not needed.";
  };
}
