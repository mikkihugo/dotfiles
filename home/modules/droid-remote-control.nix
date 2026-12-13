# Factory Droid Remote Control: one managed daemon on every host.
#
# Purpose: Manage the Factory Droid Remote Control daemon lifecycle through
# the dotfiles Home Manager profile instead of an ad hoc foreground process.
# Consumer: Factory Remote Control clients and the operator.
# Contract: docs/work/2026-10-27-droid-remote-control/purpose.contract.json
# What tests should verify: the managed Droid command, registration
# conditions, and restart after any daemon exit.
#
# Runtime checks:
#   systemctl --user status droid-remote-control.service
# Registration is machine-local and done by the operator; the unit starts
# only once ~/.factory/computer.json exists. Survive logout with:
#   loginctl enable-linger "$USER"   (home-manager attempts this itself)
# The Lausanne devbox runs the writable standalone Droid installation; every
# other host (including WSL) uses the managed ~/.local/bin/droid entrypoint.
# Restart the unit after a Droid update once active work drains.
{
  lib,
  pkgs,
  hostname ? "",
  ...
}: let
  standaloneDroid = "%h/.local/share/factory-droid/bin/droid";
  droidBin =
    if lib.toLower hostname == "cc-fr-lau-devbox-01"
    then standaloneDroid
    else "%h/.local/bin/droid";
in {
  # Linger keeps the user manager (and this daemon) alive after logout. Home
  # Manager runs unprivileged, so this relies on logind letting a user enable
  # linger for themselves; it is best-effort and never fails activation.
  home.activation.enableDroidLinger = lib.hm.dag.entryAfter ["writeBoundary"] ''
    if [ -z "''${DRY_RUN:-}" ] && [ "$(${pkgs.systemd}/bin/loginctl show-user "$USER" -p Linger --value 2>/dev/null)" != "yes" ]; then
      ${pkgs.systemd}/bin/loginctl enable-linger "$USER" 2>/dev/null \
        || echo "droid: could not enable linger; run: sudo loginctl enable-linger $USER" >&2
    fi
  '';

  systemd.user.services.droid-remote-control = {
    Unit = {
      Description = "Factory Droid Remote Control daemon";
      ConditionFileIsExecutable = droidBin;
      ConditionPathExists = [droidBin "%h/.factory/computer.json"];
      # The start limit makes Restart=always safe: a daemon that cannot start
      # stops after 5 attempts in 5 minutes instead of looping forever.
      StartLimitIntervalSec = 300;
      StartLimitBurst = 5;
      # sd-switch leaves a changed unit running instead of restarting it.
      X-RestartIfChanged = false;
    };
    Service = {
      Type = "simple";
      ExecStart = "${droidBin} daemon --remote-control";
      # Factory never wakes a Remote Control computer whose daemon is offline,
      # so the unit comes back after any exit, not only after a failure
      # (https://docs.factory.com/remote-control.md).
      Restart = "always";
      RestartSec = "5s";
      KillMode = "control-group";
    };
    Install.WantedBy = ["default.target"];
  };
}