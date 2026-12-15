# home/modules/activation.nix — home-manager activation hooks
#
# Runs shell commands during `hms`. Only things that cannot be declared
# statically belong here: conflict cleanup, external tool installs, binary
# extraction. Order is managed via lib.hm.dag (DAG = dependency-aware graph).
{
  config,
  pkgs,
  lib,
  toolchain,
  purposeTool,
  hostname,
  ...
}: let
  onBoardHost = hostname == "cc-fr-lau-devbox-01";
  # The bridge is built straight from the committed Cargo.lock. crate2nix IFD
  # would need allow-import-from-derivation, which `nix flake check` disables
  # while it evaluates the flake, so the gate could never run.
  boardBridge = pkgs.rustPlatform.buildRustPackage {
    pname = "board-rmcp-bridge";
    version = "0.1.0";
    src = ./shared-agent-board;
    cargoLock.lockFile = ./shared-agent-board/Cargo.lock;
  };
  boardHook = pkgs.writeShellScript "agent-board-job-event" ''
    ${pkgs.coreutils}/bin/timeout 4s ${boardBridge}/bin/board-rmcp-bridge \
      --client "$1" --lifecycle "$2" </dev/null >/dev/null 2>&1 || true
  '';
  purposeCommand =
    if purposeTool == null
    then null
    else "${purposeTool}/bin/purpose";
  mcp = import ./mcp-client-fragments.nix {
    inherit lib purposeCommand;
    inherit (config.home) homeDirectory;
    boardCommand =
      if onBoardHost
      then "${boardBridge}/bin/board-rmcp-bridge"
      else null;
  };
  json = pkgs.formats.json {};
  clientFragments = lib.mapAttrs (destination: spec:
    json.generate "mcp-${builtins.baseNameOf destination}" spec)
  mcp.clients;
  mergeClientJson = pkgs.writeShellApplication {
    name = "merge-client-json";
    runtimeInputs = [pkgs.coreutils pkgs.jq pkgs.nodejs_26];
    text = ''
      export CLIENT_JSON_VALIDATOR=${./validate-client-json.mjs}
      ${builtins.readFile ./merge-client-json.sh}
    '';
  };
  configureBoardJson = pkgs.writeShellApplication {
    name = "configure-shared-agent-board-json";
    runtimeInputs = [pkgs.coreutils pkgs.jq pkgs.nodejs_26 pkgs.util-linux];
    text = ''
      export CLIENT_JSON_VALIDATOR=${./validate-client-json.mjs}
      ${builtins.readFile ./shared-agent-board/configure-json.sh}
    '';
  };
  boardFragments = let
    hookCommand = client: stage:
      lib.escapeShellArg "${config.home.homeDirectory}/.local/bin/agent-board-job-event"
      + " ${client} ${stage}";
    handler = client: stage: {
      hooks = [
        {
          type = "command";
          command = hookCommand client stage;
          timeout = 5;
        }
      ];
    };
    clientHooks = client: {
      UserPromptSubmit = handler client "started";
      Stop = handler client "finished";
    };
  in
    json.generate "shared-agent-board-clients.json" [
      {
        path = ".claude/settings.json";
        hooks = clientHooks "claude";
      }
      {
        path = ".factory/settings.json";
        hooks = clientHooks "factory";
      }
      {
        path = ".cursor/hooks.json";
        version = 1;
        hooks = {
          beforeSubmitPrompt.command = hookCommand "cursor" "started";
          stop.command = hookCommand "cursor" "finished";
        };
      }
      {
        path = ".config/muse/settings.json";
        existingOnly = true;
        servers.shared_agent_board = mcp.boardServer "muse";
      }
    ];
  normalizeCodexMcp = pkgs.writeShellApplication {
    name = "normalize-codex-mcp";
    runtimeInputs = [pkgs.coreutils pkgs.jq pkgs.taplo (import ./toml-cli-with-literals.nix {inherit pkgs;})];
    text = builtins.readFile ./normalize-client-toml.sh;
  };
  normalizeGoose = pkgs.writeShellApplication {
    name = "normalize-goose";
    runtimeInputs = [pkgs.coreutils pkgs.gnugrep pkgs.jq pkgs.yq-go];
    text = builtins.readFile ./normalize-goose.sh;
  };
  renderSshKey = pkgs.writeShellApplication {
    name = "render-sops-ssh-key";
    runtimeInputs = [pkgs.coreutils pkgs.sops pkgs.age pkgs.jq];
    text = builtins.readFile ./render-sops-ssh-key.sh;
  };
  sshKeyActivation = filename: path: destination: label:
    lib.hm.dag.entryAfter ["installPackages"] ''
      run ${lib.getExe renderSshKey} \
        "$HOME/.dotfiles/secrets/${filename}" \
        ${lib.escapeShellArg (builtins.toJSON path)} \
        "$HOME/.ssh/${destination}" ${lib.escapeShellArg label}
    '';
  gooseFragment = json.generate "goose-config.json" {
    settings = {
      active_provider = "openai";
      OPENAI_HOST = "http://llm-gateway.svc";
      GOOSE_DISABLE_KEYRING = true;
      GOOSE_CONTEXT_LIMIT = 1048576;
      GOOSE_FAST_MODEL = "auto-flash";
      GOOSE_PLANNER_PROVIDER = "openai";
      GOOSE_PLANNER_MODEL = "minimax-coding-plan/MiniMax-M3";
      GOOSE_PLANNER_CONTEXT_LIMIT = 1000000;
      GOOSE_CLI_THEME = "dark";
      GOOSE_CLI_MIN_PRIORITY = 0.3;
      GOOSE_DISABLE_TOOL_CALL_SUMMARY = true;
      GOOSE_DISABLE_SESSION_NAMING = true;
      GOOSE_MAX_BACKGROUND_TASKS = 10;
      GOOSE_CLI_SHOW_COST = true;
      GOOSE_MAX_CODE_BLOCK_LINES = 100;
      GOOSE_MODE = "auto";
      claude-acp_configured = false;
      mistral_configured = false;
    };
    providers = {
      openai = {
        enabled = true;
        configured = true;
        model = "kimi-code/k3";
      };
      claude-acp = {
        enabled = false;
        configured = false;
        model = "current";
      };
      mistral = {
        enabled = false;
        configured = false;
        model = "mistral-medium-latest";
      };
    };
    extensions =
      {
        ccgw = {
          name = "ccgw";
          type = "streamable_http";
          description = "CentralCloud MCP gateway";
          uri = mcp.gatewayUrl;
          enabled = true;
          timeout = 300;
        };
        summon = {
          name = "summon";
          type = "platform";
          description = "Load knowledge and delegate tasks to subagents";
          enabled = true;
          bundled = true;
          display_name = "Summon";
        };
      }
      // lib.optionalAttrs (purposeCommand != null) {
        purpose_tool = {
          name = "purpose_tool";
          type = "stdio";
          cmd = purposeCommand;
          args = [];
          enabled = true;
        };
      };
  };
  vtcodeFragment = json.generate "vtcode-defaults.json" {
    inherit (mcp) gatewayUrl;
    agent = {
      provider = "openai";
      api_key_env = "OPENAI_API_KEY";
      default_model = "auto-glm";
    };
    mcpProvider = ''

      [[mcp.providers]]
      name = "ccgw"
      endpoint = "${mcp.gatewayUrl}"
      protocol_version = "2024-11-05"
      enabled = true
      max_concurrent_requests = 3
    '';
  };
  USER_TOOL_PATH = "${config.home.homeDirectory}/.local/bin:${config.home.homeDirectory}/.npm-global/bin";
in {
  home.file = lib.mkIf onBoardHost {
    ".local/bin/agent-board-job-event".source = boardHook;
    ".config/opencode/plugins/shared-agent-board.js".source = ./shared-agent-board/opencode.js;
  };

  home.activation = {
    configureSharedAgentBoard = lib.mkIf onBoardHost (
      lib.hm.dag.entryBetween ["normalizeGlobalMcpConfigs"] ["installPackages"] ''
        run ${lib.getExe configureBoardJson} ${boardFragments} \
          ${pkgs.python3}/bin/python3 ${./shared-agent-board/configure.py} \
          ${./shared-agent-board/enroll-cursor.py} ${boardBridge}/bin/board-rmcp-bridge
      ''
    );
    # Retire the old host-local sweeper. It blindly recovered old Engine lanes
    # before attempting closure; dirty lanes then held a fresh lease until TTL.
    # JCode terminal cleanup owns normal lease release, so activation must only
    # remove this legacy timer and never mutate a workspace itself.
    # Python is nixpkgs (packages.nix + flake). Drop leftover mise python so
    # shims cannot keep winning PATH after this generation.
    #
    # Prefer the mise-managed binary when one exists: mise points its shim farm
    # at whichever mise it finds on PATH, so running the nixpkgs copy here would
    # re-point every shim at the nixpkgs binary and undo the managed-mise
    # wiring that modules/mise-auto-update.nix establishes.
    retireMisePython = lib.hm.dag.entryAfter ["installPackages"] ''
      managed_mise="$HOME/.local/share/mise/installs/mise/latest/bin/mise"
      if [ -x "$managed_mise" ]; then
        "$managed_mise" uninstall python --all --yes >/dev/null 2>&1 || true
      elif [ -x ${pkgs.mise}/bin/mise ]; then
        ${pkgs.mise}/bin/mise uninstall python --all --yes >/dev/null 2>&1 || true
      fi
      ${pkgs.coreutils}/bin/rm -f \
        "$HOME/.local/share/mise/shims/python" \
        "$HOME/.local/share/mise/shims/python3"
    '';

    # Fleet runtimes are nixpkgs-owned (nodejs_26, pnpm_12, python314, go_1_27, bun).
    # Retire leftover mise installs and shims after linkManagedMise so reshim
    # does not recreate them on the same activation.
    retireMiseFleetRuntimes = lib.hm.dag.entryAfter ["installPackages" "linkMutableMiseConfig" "linkManagedMise"] ''
      managed_mise="$HOME/.local/share/mise/installs/mise/latest/bin/mise"
      for tool in node pnpm go bun; do
        if [ -x "$managed_mise" ]; then
          "$managed_mise" uninstall "$tool" --all --yes >/dev/null 2>&1 || true
        elif [ -x ${pkgs.mise}/bin/mise ]; then
          ${pkgs.mise}/bin/mise uninstall "$tool" --all --yes >/dev/null 2>&1 || true
        fi
      done
      ${pkgs.coreutils}/bin/rm -f \
        "$HOME/.local/share/mise/shims/node" \
        "$HOME/.local/share/mise/shims/npm" \
        "$HOME/.local/share/mise/shims/npx" \
        "$HOME/.local/share/mise/shims/pnpm" \
        "$HOME/.local/share/mise/shims/pnpx" \
        "$HOME/.local/share/mise/shims/go" \
        "$HOME/.local/share/mise/shims/gofmt" \
        "$HOME/.local/share/mise/shims/bun" \
        "$HOME/.local/share/mise/shims/bunx"
    '';

    # claude-squad dropped from config/mise/config.toml — purge stale install.
    retireMiseClaudeSquad = lib.hm.dag.entryAfter ["installPackages" "linkMutableMiseConfig" "linkManagedMise"] ''
      managed_mise="$HOME/.local/share/mise/installs/mise/latest/bin/mise"
      if [ -x "$managed_mise" ]; then
        "$managed_mise" uninstall claude-squad --all --yes >/dev/null 2>&1 || true
      elif [ -x ${pkgs.mise}/bin/mise ]; then
        ${pkgs.mise}/bin/mise uninstall claude-squad --all --yes >/dev/null 2>&1 || true
      fi
      ${pkgs.coreutils}/bin/rm -f "$HOME/.local/share/mise/shims/claude-squad"
    '';

    retireUnsafeJcodeLaneSettle = lib.hm.dag.entryBefore ["reloadSystemd"] ''
      timer_load_state="$(${pkgs.systemd}/bin/systemctl --user show --property=LoadState --value jcode-lane-settle.timer)"
      if [ "$timer_load_state" != "not-found" ]; then
        ${pkgs.systemd}/bin/systemctl --user disable --now jcode-lane-settle.timer
      fi
      # A timer stop does not stop a currently running oneshot service. Stop it
      # explicitly before removing its unit file so it cannot recover a lease
      # concurrently with this activation.
      service_load_state="$(${pkgs.systemd}/bin/systemctl --user show --property=LoadState --value jcode-lane-settle.service)"
      if [ "$service_load_state" != "not-found" ]; then
        ${pkgs.systemd}/bin/systemctl --user stop jcode-lane-settle.service
      fi
      ${pkgs.coreutils}/bin/rm -f \
        "$HOME/.config/systemd/user/jcode-lane-settle.timer" \
        "$HOME/.config/systemd/user/jcode-lane-settle.service" \
        "$HOME/.local/bin/jcode-lane-settle.sh"
    '';

    retireBudgetAutofixWatchdog = lib.hm.dag.entryBefore ["reloadSystemd"] ''
      for unit in budget-autofix-watchdog.timer budget-autofix-watchdog.service; do
        load_state="$(${pkgs.systemd}/bin/systemctl --user show --property=LoadState --value "$unit")"
        if [ "$load_state" != "not-found" ]; then
          ${pkgs.systemd}/bin/systemctl --user disable --now "$unit" 2>/dev/null || true
        fi
      done
      ${pkgs.coreutils}/bin/rm -f \
        "$HOME/.config/systemd/user/budget-autofix-watchdog.timer" \
        "$HOME/.config/systemd/user/budget-autofix-watchdog.service" \
        "$HOME/.config/jcode/budget-autofix.env"
    '';

    # A previous transient user-unit failure makes home-manager report the whole
    # user manager as degraded before it reloads services. Clear stale failed
    # states first; real failures during this activation will still be reported.
    # engine-worktree-cleanup was an unmanaged plain script plus hand-written
    # units until 2026-08-08, when a pipefail/SIGPIPE bug in that copy deleted 7
    # REGISTERED jj workspaces (see home/modules/engine-worktree-cleanup.nix).
    # Home Manager now owns both units, and a plain file in the way of a store
    # symlink aborts activation with "would be clobbered" — so the old copies
    # must go before checkLinkTargets. Stop the timer and any in-flight run
    # FIRST, or the destructive version can fire while this activation replaces
    # it.
    #
    # One-shot by construction: guarded on the plain (non-symlink) unit file, so
    # later switches leave the managed timer alone. Unconditional would be a
    # trap — reloadSystemd uses sd-switch, which diffs old-units against
    # new-units and does nothing when a unit is unchanged, so a `disable --now`
    # on every switch would leave the timer stopped from the second `hms` on.
    retireUnmanagedEngineWorktreeCleanup = lib.hm.dag.entryBefore ["checkLinkTargets"] ''
      if [ -e "$HOME/.config/systemd/user/engine-worktree-cleanup.timer" ] &&
         [ ! -L "$HOME/.config/systemd/user/engine-worktree-cleanup.timer" ]; then
        ${pkgs.systemd}/bin/systemctl --user disable --now engine-worktree-cleanup.timer || true
        ${pkgs.systemd}/bin/systemctl --user stop engine-worktree-cleanup.service || true
        ${pkgs.coreutils}/bin/rm -f \
          "$HOME/.config/systemd/user/engine-worktree-cleanup.service" \
          "$HOME/.config/systemd/user/engine-worktree-cleanup.timer" \
          "$HOME/.config/systemd/user/timers.target.wants/engine-worktree-cleanup.timer" \
          "$HOME/.local/bin/engine-worktree-cleanup"
      fi
    '';

    resetFailedUserUnits = lib.hm.dag.entryBefore ["reloadSystemd"] ''
      ${pkgs.systemd}/bin/systemctl --user reset-failed || true
    '';

    # Keep language package caches under ~/.cache without moving executable
    # homes such as ~/.cargo/bin. Existing legacy directories are moved once
    # when their new destination is empty and retained as compatibility
    # symlinks; if both locations contain data, merge the cache first and then
    # replace the legacy directory with the compatibility symlink.
    normalizeLanguageCaches = lib.hm.dag.entryBefore ["checkLinkTargets"] ''
      cache_root="$HOME/.cache"
      ${pkgs.coreutils}/bin/mkdir -p "$cache_root"
      for old_and_new in \
        "$HOME/.mix:$cache_root/mix" \
        "$HOME/.hex:$cache_root/hex" \
        "$HOME/.npm:$cache_root/npm"; do
        old="''${old_and_new%%:*}"
        new="''${old_and_new#*:}"
        if [ -L "$old" ]; then
          # Already normalized; avoid copying a symlink target onto itself.
          continue
        elif [ -d "$old" ] && [ ! -e "$new" ] && [ ! -L "$new" ]; then
          ${pkgs.coreutils}/bin/mv "$old" "$new"
          ${pkgs.coreutils}/bin/ln -s "$new" "$old"
        elif [ -d "$old" ] && [ -d "$new" ]; then
          ${pkgs.coreutils}/bin/cp -a "$old"/. "$new"/
          ${pkgs.coreutils}/bin/rm -rf "$old"
          ${pkgs.coreutils}/bin/ln -s "$new" "$old"
        fi
      done
    '';

    # programs.gh and programs.jujutsu own these files as nix-store symlinks.
    # If they exist as plain files (written by `gh auth` or `jj init`) home-manager
    # aborts with "would be clobbered". Remove them before checkLinkTargets.
    removeConflictingConfigs = lib.hm.dag.entryBefore ["checkLinkTargets"] ''
      rm -f "$HOME/.config/gh/config.yml"
      rm -f "$HOME/.config/jj/config.toml"

      if [ "$(${pkgs.hostname}/bin/hostname)" = "mikki-bunker" ]; then
        rm -f "$HOME/.config/systemd/user/remote-gpu-worker.service.d/combined.conf"
        rm -f "$HOME/.config/systemd/user/remote-gpu-worker.service.d/no-watchdog.conf"
        rmdir "$HOME/.config/systemd/user/remote-gpu-worker.service.d" 2>/dev/null || true
      fi
      rm -f "$HOME/.npm-global/bin/claude"
    '';

    # Seed ~/.copilot as mutable files so the Copilot CLI can persist its own
    # settings, global instructions, and /agent definitions in place. Home
    # Manager store symlinks are read-only (root-owned, on a read-only /nix/store),
    # so any in-client write to them fails. These paths are therefore excluded
    # from home.file in files.nix and seeded here instead, following the same
    # mutable-config pattern as goose config.yaml.
    #
    # Convergent and non-destructive: an existing regular file is left untouched
    # so client-written edits survive activation; a stale store symlink or a
    # missing file is (re)seeded from the dotfiles source of truth.
    seedMutableCopilotConfig = lib.hm.dag.entryAfter ["writeBoundary"] ''
      mkdir -p "$HOME/.copilot/agents"
      for entry in \
        "settings.json|${../../config/copilot/settings.json}" \
        "copilot-instructions.md|${../../config/copilot/copilot-instructions.md}" \
        "agents/balanced.agent.md|${../../config/copilot/agents/balanced.agent.md}" \
        "agents/cheap-explore.agent.md|${../../config/copilot/agents/cheap-explore.agent.md}" \
        "agents/tri-lane.agent.md|${../../config/copilot/agents/tri-lane.agent.md}" \
        "agents/task-prompts.md|${../../config/copilot/agents/task-prompts.md}" \
        "agents/README.md|${../../config/copilot/agents/README.md}" \
        "providers.json|${../../config/copilot/providers.json.example}"
      do
        rel="''${entry%%|*}"
        src="''${entry#*|}"
        dest="$HOME/.copilot/$rel"
        if [ -L "$dest" ] || [ ! -e "$dest" ]; then
          if [ -f "$src" ]; then
            ${pkgs.coreutils}/bin/rm -f "$dest"
            ${pkgs.coreutils}/bin/cp "$src" "$dest"
            ${pkgs.coreutils}/bin/chmod u+rw "$dest"
          else
            echo "WARNING: copilot seed source missing for $rel: $src" >&2
          fi
        fi
      done
    '';

    linkMutableMiseConfig = lib.hm.dag.entryAfter ["writeBoundary"] ''
      mkdir -p "$HOME/.config/mise"
      target="$HOME/.dotfiles/config/mise/config.toml"
      if [ -f "$target" ]; then
        current=""
        if [ -L "$HOME/.config/mise/config.toml" ]; then
          current="$(readlink "$HOME/.config/mise/config.toml")"
        fi
        if [ "$current" != "$target" ]; then
          rm -f "$HOME/.config/mise/config.toml"
          ln -s "$target" "$HOME/.config/mise/config.toml"
        fi
      else
        echo "WARNING: mise config seed missing at $target" >&2
      fi
    '';

    renderPersonalAdminSshKey =
      sshKeyActivation "personal-servers-ssh.yaml"
      ["personal_admin" "ssh" "private_key"] "personal_admin_id_ed25519" "personal-admin";
    renderHetznerSshKey =
      sshKeyActivation "hetzner-ssh.yaml"
      ["hetzner" "ssh" "private_key"] "hetzner_id_ed25519" "Hetzner";
    renderGithubSshKey =
      sshKeyActivation "github-ssh.yaml"
      ["github_mikkihugo_private_key"] "github_mikkihugo" "GitHub";

    # Repository-scoped MCP templates remain under their repository's ownership.
    normalizeGlobalMcpConfigs = lib.hm.dag.entryAfter ["installPackages"] (
      lib.optionalString (purposeCommand != null) ''
        run ${lib.getExe normalizeCodexMcp} "$HOME/.codex/config.toml" \
          ${json.generate "codex-purpose-mcp.json" {command = purposeCommand;}}
      ''
      + lib.concatStrings (lib.mapAttrsToList (destination: fragment: let
        apply = ''
          run ${lib.getExe mergeClientJson} "$HOME"/${lib.escapeShellArg destination} \
            ${fragment} ${lib.optionalString (mcp.clients.${destination} ? board) (lib.escapeShellArg "${mcp.boardState}/participants.json")}
        '';
      in
        if mcp.clients.${destination}.existingOnly or false
        then ''
          if [[ -e "$HOME"/${lib.escapeShellArg destination} ]]; then
            ${apply}
          fi
        ''
        else apply)
      clientFragments)
      + ''
        run ${lib.getExe normalizeGoose} ${gooseFragment}
        run ${lib.getExe pkgs.perl} ${./normalize-vtcode.pl} \
          ${vtcodeFragment} "$HOME/.vtcode/vtcode.toml" "$HOME/.config/vtcode/vtcode.toml"
      ''
    );

    # Authorise the public keys published at https://sshid.io/mhugo.
    #
    # Not home.file: that would make ~/.ssh/authorized_keys a symlink into
    # /nix/store (root:nixbld 0775, group-writable) while sshd here runs
    # StrictModes yes. Writing a real 0600 user-owned file keeps it clean, the
    # same reason renderHetznerSshKey writes key material instead of linking it.
    #
    # Append-only: these hosts also authorise keys dotfiles does not own
    # (ssh-import-id, Termius, ECDSA-SK hardware tokens), so a declarative
    # overwrite would silently revoke them. The key list is checked in and never
    # fetched during activation. See scripts/merge-authorized-keys.
    mergeDeclaredAuthorizedKeys = lib.hm.dag.entryAfter ["writeBoundary"] ''
      ${toolchain.python}/bin/python3 "${../../scripts/merge-authorized-keys}" \
        --declared "${../../config/ssh/authorized_keys.sshid}" \
        --target "${config.home.homeDirectory}/.ssh/authorized_keys"
    '';

    # @opencode-ai/sdk — TypeScript SDK for OpenCode API (programmatic access to
    # both OpenAI-compatible /v1/chat/completions and Anthropic /v1/messages endpoints).
    # Installed via npm global so it is available to ad-hoc Node scripts.
    installOpencodeSdk = lib.hm.dag.entryAfter ["writeBoundary"] ''
      echo "Updating @opencode-ai/sdk..."
      export NPM_CONFIG_PREFIX="$HOME/.npm-global"
      PATH="${USER_TOOL_PATH}:$PATH" \
      ${pkgs.nodejs_26}/bin/npm install -g @opencode-ai/sdk@latest && \
        echo "@opencode-ai/sdk ready — import via: const { OpencodeClient } = require('@opencode-ai/sdk')" || \
        echo "WARNING: @opencode-ai/sdk install failed" >&2
    '';
  };
}
