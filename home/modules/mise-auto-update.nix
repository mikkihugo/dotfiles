{
  pkgs,
  lib,
  toolchain,
  ...
}: let
  # The nixpkgs mise is the bootstrap, not the thing that runs day to day.
  #
  # nixpkgs' mise build writes $out/lib/mise/.disable-self-update, so
  # `mise self-update` refuses to replace the binary, and the Nix store is
  # read-only anyway. Day-to-day currency is operator `mise install` /
  # `mise upgrade` against config/mise/config.toml (mise listed under [tools]
  # via packslip:github.com/jdx/mise). No user timer auto-upgrades tools —
  # the previous mise-auto-update.timer failed on signed-release verification
  # and was removed.
  #
  # The packslip backend is the upstream-preferred one for signed releases: it
  # verifies the publisher's signature against the project identity the name
  # implies and pins the signer it accepted, so a later release from another
  # signer is refused instead of silently trusted.
  #
  # mise's own shim cannot do this job. Every entry in
  # ~/.local/share/mise/shims is a symlink to the mise dispatcher that mise
  # found on PATH, and that dispatcher runs itself rather than dispatching to
  # the `mise` tool — so a `mise` shim never yields the managed binary.
  #
  # The managed binary therefore needs its own PATH entry ahead of the nixpkgs
  # copy: ~/.local/bin precedes the shim farm and
  # ~/.nix-profile/bin. The entry must be a symlink to the managed ELF, not a
  # wrapper script: mise resolves the dispatcher for its shim farm from PATH,
  # and a script there would leave every shim pointing at a bash wrapper that
  # drops the tool name, breaking argv[0] dispatch for droid, node and the
  # rest. The symlink target is the mutable `latest` alias, so `mise upgrade`
  # moves the underlying install without the symlink going stale.
  #
  # The nixpkgs copy stays reachable at ~/.nix-profile/bin/mise and remains the
  # bootstrap that installs the first managed copy.
  managedMisePath = "$HOME/.local/share/mise/installs/mise/latest/bin/mise";

  # Point ~/.local/bin/mise at the managed binary and re-point the shim farm
  # at it. Idempotent: a no-op when the symlink already resolves correctly.
  linkManagedMise = pkgs.writeShellScript "link-managed-mise" ''
    set -euo pipefail

    managed="${managedMisePath}"
    if [ ! -x "$managed" ]; then
      # No managed install yet: the nixpkgs bootstrap installs the first one.
      echo "link-managed-mise: no managed mise at $managed" >&2
      exit 0
    fi

    mkdir -p "$HOME/.local/bin"
    if [ ! -L "$HOME/.local/bin/mise" ] ||
       [ "$(${pkgs.coreutils}/bin/readlink "$HOME/.local/bin/mise")" != "$managed" ]; then
      ${pkgs.coreutils}/bin/rm -f "$HOME/.local/bin/mise"
      ${pkgs.coreutils}/bin/ln -s "$managed" "$HOME/.local/bin/mise"
    fi

    # The shim farm points at whichever mise is on PATH. Re-point it now that
    # ~/.local/bin/mise is the managed binary, so the shims keep argv[0]
    # dispatch against the same mise the shell runs.
    PATH="$HOME/.local/bin:$PATH" ${pkgs.coreutils}/bin/timeout -k 1 5 \
      "$managed" reshim --force >/dev/null 2>&1 || true
  '';
  agentCli = import ../lib/agent-cli.nix;
  agentBackends = lib.escapeShellArgs (builtins.attrValues agentCli.tools);
  # droid has no mise backend; its path check still runs.
  agentPathCheckTools = lib.escapeShellArgs (builtins.attrNames agentCli.tools ++ ["droid"]);
  refreshAgentClis = pkgs.writeShellScript "refresh-agent-clis" ''
    set -e
    cd "$HOME"
    export MISE_YES=1
    export PATH="${toolchain.nodejs_26}/bin:${pkgs.git}/bin:${pkgs.coreutils}/bin:$PATH"
    "$1" install ${agentBackends}
    "$1" upgrade --global --no-prune ${agentBackends}
    ${pkgs.bash}/bin/bash ${../../scripts/prune-agent-cli-versions.sh} "$1" ${lib.escapeShellArgs (builtins.attrNames agentCli.tools)}
  '';
in {
  home = {
    activation = {
      # A fresh activation must converge on the managed mise too: the symlink
      # target is a mutable path, so it cannot be a declarative home.file link.
      #
      # Upgrades the managed mise on every activation (`hms`), then re-links,
      # instead of adding a dedicated upgrade timer. Scoped to the
      # packslip-verified `mise` entry, so a release packslip has not accepted yet
      # is skipped and picked up on a later activation. Bounded and non-fatal
      # (SIGTERM at 20s, SIGKILL 2s later): an offline or slow upgrade warns and
      # activation continues on the current managed mise.
      #
      # Rollback note: the managed mise lives outside the Nix store
      # (~/.local/share/mise/installs/mise/latest), so `home-manager` generation
      # rollback does NOT downgrade it -- the newer mise stays. `latest` resolves
      # to the highest installed version, so to downgrade: pin the wanted version
      # for `mise` under [tools] in config/mise/config.toml (it is "latest"),
      # `mise uninstall mise@<newer>`, then re-run activation.
      #
      # Link the selected mise before refreshing the agents so both operations
      # use the same dispatcher.
      linkManagedMise =
        lib.hm.dag.entryAfter [
          "installPackages"
          "retireMisePython"
          "linkMutableMiseConfig"
        ] ''
          if [ -z "''${DRY_RUN:-}" ]; then
            mise_bin="$HOME/.local/bin/mise"
            [ -x "$mise_bin" ] || mise_bin="${pkgs.mise}/bin/mise"
            if ! MISE_YES=1 ${pkgs.coreutils}/bin/timeout -k 2 20 "$mise_bin" upgrade --no-prune mise; then
              echo "linkManagedMise: mise upgrade mise failed or timed out; keeping current managed mise" >&2
            fi
            unset mise_bin
            ${linkManagedMise}
          fi
        '';

      # One timeout covers install and upgrade. Keep previous versions if the
      # refresh fails, and allow activation to proceed to the service reload.
      refreshAgentClis = lib.hm.dag.entryBetween ["reloadSystemd"] ["linkMutableMiseConfig" "linkManagedMise" "linkGeneration"] ''
        if [ -z "''${DRY_RUN:-}" ]; then
          agent_mise="$HOME/.local/bin/mise"
          [ -x "$agent_mise" ] || agent_mise="${pkgs.mise}/bin/mise"
          if ! ${pkgs.coreutils}/bin/timeout -k 2 45 ${refreshAgentClis} "$agent_mise"; then
            echo "WARNING: agent CLI mise refresh failed or timed out; run mise install and mise upgrade --global manually" >&2
          fi
          unset agent_mise
        fi
      '';

      checkAgentCliPath = lib.hm.dag.entryBetween ["reloadSystemd"] ["refreshAgentClis"] ''
        if [ -z "''${DRY_RUN:-}" ]; then
          (
            export AGENT_CLI_BIN_FILE=${../../shell/bash/agent-cli-bin}
            export PATH="$HOME/.npm-global/bin:$HOME/.nix-profile/bin:$HOME/.local/share/pnpm/bin:$PATH"
            source ${../../shell/bash/agent-cli-path.sh}
            _agent_cli_path
            # Each tool costs one `mise which`; on a loaded host that took 40s for six tools.
            ${pkgs.coreutils}/bin/timeout -k 1 60 ${pkgs.bash}/bin/bash ${../../scripts/check-agent-cli-path.sh} \
              ${agentPathCheckTools}
          )
        fi
      '';
    };
  };
}
