{
  pkgs,
  lib,
  ...
}: let
  # Minimal explicit PATH: user units do not inherit an interactive PATH.
  binPath = lib.makeBinPath [
    pkgs.git
    pkgs.coreutils
    pkgs.findutils
    pkgs.gawk
    pkgs.gnugrep
    pkgs.gnused
    pkgs.bash
  ];
in {
  # Weekly unpushed-work report. Forgejo is the only source of truth and
  # workstations are disposable: this lists what exists only on this machine
  # (unpushed commits, stashes, old uncommitted work, repos with no remote or a
  # GitHub remote) so it can be pushed before a rebuild. No network; the only side effect is git status writing back a refreshed index.
  # Report: ~/.local/state/repo-readback/latest.tsv; one summary line in the
  # journal (`journalctl --user -u repo-readback`). See scripts/repo-readback.sh.
  home.file.".local/bin/repo-readback" = {
    source = ../../scripts/repo-readback.sh;
    executable = true;
  };

  systemd.user.services.repo-readback = {
    Unit.Description = "Report repositories under ~/code with work that is not on Forgejo";
    Service = {
      Type = "oneshot";
      ExecStart = "%h/.local/bin/repo-readback";
      Environment = [
        "PATH=${binPath}"
        "BASH_ENV=/dev/null"
        "DIRENV_DISABLE=1"
      ];
      # Never contend with interactive work or builds.
      IOSchedulingClass = "idle";
      Nice = 19;
      CPUWeight = 10;
      TimeoutStartSec = "1h";
      WorkingDirectory = "/tmp";
    };
  };

  systemd.user.timers.repo-readback = {
    Unit.Description = "Weekly unpushed-work report";
    Timer = {
      OnCalendar = "Mon *-*-* 09:00:00";
      RandomizedDelaySec = "1h";
      # Wall-clock timer: catch up after a laptop or WSL instance was off.
      Persistent = true;
      Unit = "repo-readback.service";
    };
    Install.WantedBy = ["timers.target"];
  };
}
