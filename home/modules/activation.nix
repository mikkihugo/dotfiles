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
  inherit (toolchain) pythonWithYaml;
  pythonWithMcp = pkgs.python3.withPackages (ps: [ps.pyyaml ps.tomlkit]);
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
    ${pkgs.coreutils}/bin/timeout 12s ${boardBridge}/bin/board-rmcp-bridge \
      --client "$1" --lifecycle "$2" </dev/null >/dev/null 2>&1 || true
  '';
  USER_TOOL_PATH = "${config.home.homeDirectory}/.local/bin:${config.home.homeDirectory}/.npm-global/bin";
in {
  home.file = lib.mkIf onBoardHost {
    ".local/bin/agent-board-job-event".source = boardHook;
    ".config/opencode/plugins/shared-agent-board.js".source = ./shared-agent-board/opencode.js;
  };

  home.activation = {
    configureSharedAgentBoard = lib.mkIf onBoardHost (
      lib.hm.dag.entryBetween ["normalizeGlobalMcpConfigs"] ["installPackages"] ''
        run ${pkgs.python3}/bin/python3 ${./shared-agent-board/configure.py} \
          ${./shared-agent-board/enroll-cursor.py} ${boardBridge}/bin/board-rmcp-bridge \
          ${config.home.homeDirectory}/.local/bin/agent-board-job-event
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

    # Extract personal-admin SSH key from SOPS into ~/.ssh/ for monitor,
    # portal automation, and the Hetzner storage box.
    renderPersonalAdminSshKey = lib.hm.dag.entryAfter ["installPackages"] ''
            PATH="${pkgs.sops}/bin:${pkgs.age}/bin:${pythonWithYaml}/bin:$PATH" \
            ${pythonWithYaml}/bin/python3 - <<'PY'
      import subprocess, sys, yaml
      r = subprocess.run(
        ["${pkgs.sops}/bin/sops", "--decrypt",
         "${config.home.homeDirectory}/.dotfiles/secrets/personal-servers-ssh.yaml"],
        capture_output=True, text=True)
      if r.returncode != 0:
        print("WARNING: could not decrypt personal-admin SSH key from SOPS", file=sys.stderr)
        sys.exit(0)
      key = yaml.safe_load(r.stdout)["personal_admin"]["ssh"]["private_key"]
      path = "${config.home.homeDirectory}/.ssh/personal_admin_id_ed25519"
      import os, stat
      with open(path, "w") as f:
        f.write(key if key.endswith("\n") else key + "\n")
      os.chmod(path, stat.S_IRUSR | stat.S_IWUSR)
      PY
    '';

    # Extract Hetzner SSH private key from SOPS into ~/.ssh/ so `ssh mail.hugo.dk`
    # works without a password. chmod 600 so ssh accepts it.
    renderHetznerSshKey = lib.hm.dag.entryAfter ["installPackages"] ''
            # sops --extract mangles multiline PEM keys; use python3 yaml to extract cleanly.
            PATH="${pkgs.sops}/bin:${pkgs.age}/bin:${pythonWithYaml}/bin:$PATH" \
            ${pythonWithYaml}/bin/python3 - <<'PY'
      import subprocess, sys, yaml
      r = subprocess.run(
        ["${pkgs.sops}/bin/sops", "--decrypt",
         "${config.home.homeDirectory}/.dotfiles/secrets/hetzner-ssh.yaml"],
        capture_output=True, text=True)
      if r.returncode != 0:
        print("WARNING: could not decrypt hetzner SSH key from SOPS", file=sys.stderr)
        sys.exit(0)
      key = yaml.safe_load(r.stdout)["hetzner"]["ssh"]["private_key"]
      path = "${config.home.homeDirectory}/.ssh/hetzner_id_ed25519"
      import os, stat
      with open(path, "w") as f:
        f.write(key if key.endswith("\n") else key + "\n")
      os.chmod(path, stat.S_IRUSR | stat.S_IWUSR)
      PY
    '';

    # Extract GitHub SSH private key from SOPS into ~/.ssh/github_mikkihugo.
    renderGithubSshKey = lib.hm.dag.entryAfter ["installPackages"] ''
            PATH="${pkgs.sops}/bin:${pkgs.age}/bin:${pythonWithYaml}/bin:$PATH" \
            ${pythonWithYaml}/bin/python3 - <<'PY'
      import subprocess, sys, yaml
      r = subprocess.run(
        ["${pkgs.sops}/bin/sops", "--decrypt",
         "${config.home.homeDirectory}/.dotfiles/secrets/github-ssh.yaml"],
        capture_output=True, text=True)
      if r.returncode != 0:
        print("WARNING: could not decrypt GitHub SSH key from SOPS", file=sys.stderr)
        sys.exit(0)
      key = yaml.safe_load(r.stdout)["github_mikkihugo_private_key"]
      path = "${config.home.homeDirectory}/.ssh/github_mikkihugo"
      import os, stat
      with open(path, "w") as f:
        f.write(key if key.endswith("\n") else key + "\n")
      os.chmod(path, stat.S_IRUSR | stat.S_IWUSR)
      PY
    '';

    # User-level MCP surfaces use the CentralCloud gateway. Repository-scoped
    # templates remain repository-owned and must never be rendered with secrets
    # by Home Manager.
    normalizeGlobalMcpConfigs = lib.hm.dag.entryAfter ["installPackages"] ''
      ${pythonWithMcp}/bin/python3 - <<'PY'
      import json
      import os
      import sys
      import tempfile
      import tomllib
      import tomlkit
      from pathlib import Path
      import yaml

      home = Path.home()
      gateway_url = "http://mcp-gateway.svc/mcp"
      purpose_command = ${
        if purposeTool == null
        then "None"
        else builtins.toJSON "${purposeTool}/bin/purpose"
      }
      purpose_stdio = {"command": purpose_command, "args": []}
      # Stale MCP server keys from earlier wiring — these used to be the
      # canonical name in every client config and are still found in live
      # files from before the migration. After writing the current key,
      # each spec also pops every stale key from its parent dict so old
      # entries don't linger next to the live one. Update this list when
      # the canonical key changes again.
      STALE_MCP_KEYS = ("centralcloud-mcp-gateway",)
      generic = {"ccgw": {"url": gateway_url}}
      typed_http = {"ccgw": {"type": "http", "url": gateway_url}}
      opencode = {"ccgw": {"type": "remote", "url": gateway_url}}
      copilot = {
          "ccgw": {
              "type": "http",
              "url": gateway_url,
              "tools": ["*"],
              "deferTools": "auto",
              "headers": {"X-Request-Id": "copilot-cli"},
          }
      }
      factory = {
          "ccgw": {
              "type": "http",
              "url": gateway_url,
              "disabled": False,
          }
      }

      board_key = "shared_agent_board"
      board_state = home / ".local" / "state" / "shared-agent-board"
      board_adapter = board_state / "adapter.py"
      board_bridge = ${
        if onBoardHost
        then builtins.toJSON "${boardBridge}/bin/board-rmcp-bridge"
        else "None"
      }
      board_clients = {}
      if board_bridge is not None and board_adapter.is_file() and os.access(board_bridge, os.X_OK):
          try:
              registry = json.loads((board_state / "participants.json").read_text(encoding="utf-8"))
              if isinstance(registry, dict) and isinstance(registry.get("clients"), dict):
                  board_clients = registry["clients"]
          except (OSError, ValueError):
              # Preserve any existing client wiring until the board state is usable.
              pass

      def shared_board_server(client):
          participant = board_clients.get(client)
          if not isinstance(participant, str) or not participant:
              return None
          args = [str(board_adapter), "--client", client, "--state-dir", str(board_state)]
          if client == "opencode":
              return {"type": "local", "command": [sys.executable, *args], "enabled": True}
          server = {"command": sys.executable, "args": args}
          if client in ("claude", "factory"):
              server["type"] = "stdio"
          if client == "factory":
              server["disabled"] = False
          return server

      if purpose_command is not None:
          for registry in (generic, typed_http):
              registry["purpose_tool"] = purpose_stdio
          copilot["purpose_tool"] = {**purpose_stdio, "type": "stdio", "tools": ["*"]}
          factory["purpose_tool"] = {**purpose_stdio, "type": "stdio", "disabled": False}
          opencode["purpose_tool"] = {"type": "local", "command": [purpose_command]}

      # Codex owns this mutable file. Set only our keys and validate the
      # complete parsed result before an atomic replacement.
      codex_path = home / ".codex" / "config.toml"
      if codex_path.is_symlink() or codex_path.parent.is_symlink():
          print(f"WARNING: {codex_path} is symlinked; left unchanged", flush=True)
      else:
          try:
              original = codex_path.read_bytes() if codex_path.exists() else b""
              before = tomllib.loads(original.decode("utf-8"))
              document = tomlkit.parse(original.decode("utf-8"))
              expected = dict(before)
              # The new MCP proxy (not yet live) accepts only protocol 2026-07-28.
              if "features" not in document:
                  document["features"] = tomlkit.table()
              document["features"]["mcp_2026_07_28"] = True
              expected["features"] = dict(before.get("features", {}))
              expected["features"]["mcp_2026_07_28"] = True
              if purpose_command is not None:
                  if "mcp_servers" not in document:
                      document["mcp_servers"] = tomlkit.table()
                  document["mcp_servers"]["purpose_tool"] = {"command": purpose_command}
                  expected["mcp_servers"] = dict(before.get("mcp_servers", {}))
                  expected["mcp_servers"]["purpose_tool"] = {"command": purpose_command}
              rendered = tomlkit.dumps(document)
              after = tomllib.loads(rendered)
              if after != expected:
                  raise ValueError("unrelated Codex configuration changed")
              if after != before:
                  codex_path.parent.mkdir(parents=True, exist_ok=True)
                  fd, tmp = tempfile.mkstemp(dir=codex_path.parent, prefix=".config.toml.")
                  try:
                      with os.fdopen(fd, "w", encoding="utf-8") as output:
                          output.write(rendered)
                      if (codex_path.read_bytes() if codex_path.exists() else b"") != original:
                          raise ValueError("Codex configuration changed during merge")
                      os.replace(tmp, codex_path)
                  finally:
                      if os.path.exists(tmp):
                          os.unlink(tmp)
          except (OSError, ValueError, TypeError) as exc:
              print(f"WARNING: {codex_path} left unchanged: {exc}", flush=True)

      specs = [
          (home / ".mcp.json", "mcpServers", generic),
          (home / ".cline" / "mcp.json", "mcpServers", generic),
          (home / ".claude.json", "mcpServers", typed_http),
          (home / ".config" / "amp" / "settings.json", "amp.mcpServers", generic),
          (home / ".config" / "devin" / "config.json", "mcpServers", generic),
          (home / ".gemini" / "settings.json", "mcpServers", generic),
          (home / ".copilot" / "mcp-config.json", "mcpServers", copilot),
          (home / ".cursor" / "mcp.json", "mcpServers", generic),
          (home / ".factory" / "mcp.json", "mcpServers", factory),
          (home / ".junie" / "mcp" / "mcp.json", "mcpServers", generic),
          (home / ".kimi-code" / "mcp.json", "mcpServers", generic),
          (home / ".qoder" / "settings.json", "mcpServers", generic),
          (home / ".config" / "opencode" / "opencode.json", "mcp", opencode),
          (home / ".config" / "crush" / "crush.json", "mcpServers", typed_http),
      ]
      board_config_clients = {
          home / ".claude.json": "claude",
          home / ".cursor" / "mcp.json": "cursor",
          home / ".factory" / "mcp.json": "factory",
          home / ".kimi-code" / "mcp.json": "kimi",
          home / ".config" / "opencode" / "opencode.json": "opencode",
      }

      for path, key, value in specs:
          if path.exists():
              try:
                  data = json.loads(path.read_text(encoding="utf-8"))
              except json.JSONDecodeError as exc:
                  print(f"WARNING: {path} is not valid JSON: {exc}", flush=True)
                  continue
              if not isinstance(data, dict):
                  print(f"WARNING: {path} does not contain a JSON object", flush=True)
                  continue
          else:
              data = {}
          existing_servers = data.get(key)
          value = dict(value)
          if isinstance(existing_servers, dict):
              if purpose_command is None and "purpose_tool" in existing_servers:
                  value["purpose_tool"] = existing_servers["purpose_tool"]
              if board_key in existing_servers:
                  value[board_key] = existing_servers[board_key]
          if path in board_config_clients:
              board_server = shared_board_server(board_config_clients[path])
              if board_server is not None:
                  value[board_key] = board_server
          data[key] = value
          if isinstance(data[key], dict):
              for stale in STALE_MCP_KEYS:
                  data[key].pop(stale, None)
          if path == home / ".qoder" / "settings.json":
              data["mcp"] = {
                  "enabledProjectMcpServers": [],
                  "disabledProjectMcpServers": [],
              }
              # Qoder's own auto-memory store (~/.qoder/memories/) is off:
              # durable agent memory belongs in the repo_memory bank reached
              # through the gateway above, not in a per-client store no other
              # coding client can read, supersede, retain, or purge.
              data["autoMemoryEnabled"] = False
          path.parent.mkdir(parents=True, exist_ok=True)
          path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")

      goose_path = home / ".config" / "goose" / "config.yaml"
      # Goose streamable_http requires `uri` (not `url`); `url` is skipped as malformed.
      goose_mcp_entry = {
          "name": "ccgw",
          "type": "streamable_http",
          "description": "CentralCloud MCP gateway",
          "uri": gateway_url,
          "enabled": True,
          "timeout": 300,
      }
      # llm-gateway only — force openai; keep ACP/mistral disabled if doctor/configure re-adds them.
      # Kimi K3 is the default; MiniMax-M3 is the planner.
      # Swarm alternative: auto-deepseek (Ollama Cloud DeepSeek V4 Pro).
      goose_provider_defaults = {
          "openai": {
              "enabled": True,
              "configured": True,
              "model": "kimi-code/k3",
          },
          "claude-acp": {"enabled": False, "configured": False, "model": "current"},
          "mistral": {"enabled": False, "configured": False, "model": "mistral-medium-latest"},
      }
      # Goose must be able to write telemetry consent into this file. Replace any
      # Home Manager store symlink with a mutable YAML merge of durable defaults.
      if goose_path.is_symlink():
          try:
              resolved = goose_path.resolve()
              seeded = yaml.safe_load(resolved.read_text(encoding="utf-8")) if resolved.is_file() else {}
          except Exception as exc:
              print(f"WARNING: could not read goose symlink target: {exc}", flush=True)
              seeded = {}
          goose_path.unlink()
          goose_config = seeded if isinstance(seeded, dict) else {}
      elif goose_path.exists():
          try:
              goose_config = yaml.safe_load(goose_path.read_text(encoding="utf-8"))
          except yaml.YAMLError as exc:
              print(f"WARNING: {goose_path} is not valid YAML: {exc}", flush=True)
              goose_config = None
      else:
          goose_config = {}
      if goose_config is None:
          goose_config = {}
      if not isinstance(goose_config, dict):
          print(f"WARNING: {goose_path} does not contain a YAML object", flush=True)
      else:
          goose_config["active_provider"] = "openai"
          goose_config["OPENAI_HOST"] = "http://llm-gateway.svc"
          goose_config["GOOSE_DISABLE_KEYRING"] = True
          # From llm-gateway /v1/models context_length for kimi-code/k3.
          goose_config["GOOSE_CONTEXT_LIMIT"] = 1048576
          # CLI — Claude Code-like: clean, minimal noise
          goose_config["GOOSE_MODEL"] = "kimi-code/k3"
          goose_config["GOOSE_FAST_MODEL"] = "auto-flash"
          goose_config["GOOSE_PLANNER_PROVIDER"] = "openai"
          goose_config["GOOSE_PLANNER_MODEL"] = "minimax-coding-plan/MiniMax-M3"
          goose_config["GOOSE_PLANNER_CONTEXT_LIMIT"] = 1000000
          goose_config["GOOSE_CLI_THEME"] = "dark"
          goose_config["GOOSE_CLI_MIN_PRIORITY"] = 0.3
          goose_config["GOOSE_DISABLE_TOOL_CALL_SUMMARY"] = True
          goose_config["GOOSE_DISABLE_SESSION_NAMING"] = True
          goose_config["GOOSE_MAX_BACKGROUND_TASKS"] = 10
          goose_config["GOOSE_CLI_SHOW_COST"] = True
          goose_config["GOOSE_MAX_CODE_BLOCK_LINES"] = 100
          goose_config["GOOSE_MODE"] = "auto"
          goose_config["claude-acp_configured"] = False
          goose_config["mistral_configured"] = False
          providers = goose_config.setdefault("providers", {})
          if not isinstance(providers, dict):
              providers = {}
              goose_config["providers"] = providers
          for name, defaults in goose_provider_defaults.items():
              entry = providers.setdefault(name, {})
              if not isinstance(entry, dict):
                  entry = {}
                  providers[name] = entry
              for key, value in defaults.items():
                  entry[key] = value
          # Disable any other providers doctor/configure may have enabled.
          for name, entry in list(providers.items()):
              if name == "openai" or not isinstance(entry, dict):
                  continue
              entry["enabled"] = False
              entry["configured"] = False
          goose_config.pop("GOOSE_PROVIDER", None)
          goose_config.pop("GOOSE_MODEL", None)
          extensions = goose_config.setdefault("extensions", {})
          if not isinstance(extensions, dict):
              extensions = {}
              goose_config["extensions"] = extensions
          extensions["ccgw"] = goose_mcp_entry
          if purpose_command is not None:
              extensions["purpose_tool"] = {
                  "name": "purpose_tool", "type": "stdio", "cmd": purpose_command,
                  "args": [], "enabled": True,
              }
          for stale in STALE_MCP_KEYS:
              extensions.pop(stale, None)
          extensions["summon"] = {
              "name": "summon",
              "type": "platform",
              "description": "Load knowledge and delegate tasks to subagents",
              "enabled": True,
              "bundled": True,
              "display_name": "Summon",
          }
          extensions.pop("orchestrator", None)
          goose_path.parent.mkdir(parents=True, exist_ok=True)
          goose_path.write_text(
              yaml.safe_dump(goose_config, sort_keys=False),
              encoding="utf-8",
          )
          goose_path.chmod(0o600)

          # Seed OPENAI_API_KEY into goose secrets.yaml (keyring unavailable on
          # this host). Source is sops-nix; never commit this file.
          secrets_path = home / ".config" / "goose" / "secrets.yaml"
          token_path = home / ".config" / "sops-nix" / "secrets" / "llm_gateway_api_key"
          edge_token = ""
          if token_path.is_file():
              edge_token = token_path.read_text(encoding="utf-8").strip()
          if edge_token:
              secrets = {}
              if secrets_path.exists() and not secrets_path.is_symlink():
                  try:
                      loaded = yaml.safe_load(secrets_path.read_text(encoding="utf-8"))
                      if isinstance(loaded, dict):
                          secrets = loaded
                  except yaml.YAMLError as exc:
                      print(f"WARNING: {secrets_path} is not valid YAML: {exc}", flush=True)
              secrets["OPENAI_API_KEY"] = edge_token
              secrets_path.write_text(
                  yaml.safe_dump(secrets, sort_keys=False),
                  encoding="utf-8",
              )
              secrets_path.chmod(0o600)
          else:
              print(
                  "WARNING: missing sops llm_gateway_api_key; goose secrets.yaml not seeded",
                  flush=True,
              )

      nanobot_path = home / ".nanobot" / "config.json"
      nanobot_mcp = {
          "ccgw": {
              "type": "streamableHttp",
              "url": gateway_url,
              "tool_timeout": 120,
              "enabled_tools": ["*"],
          }
      }
      if purpose_command is not None:
          nanobot_mcp["purpose_tool"] = purpose_stdio
      if nanobot_path.exists():
          try:
              nanobot_config = json.loads(nanobot_path.read_text(encoding="utf-8"))
          except json.JSONDecodeError as exc:
              print(f"WARNING: {nanobot_path} is not valid JSON: {exc}", flush=True)
          else:
              if isinstance(nanobot_config, dict):
                  tools = nanobot_config.setdefault("tools", {})
                  previous = tools.get("mcpServers")
                  if purpose_command is None and isinstance(previous, dict) and "purpose_tool" in previous:
                      nanobot_mcp["purpose_tool"] = previous["purpose_tool"]
                  tools["mcpServers"] = nanobot_mcp
                  nanobot_path.write_text(
                      json.dumps(nanobot_config, indent=2) + "\n",
                      encoding="utf-8",
                  )
              else:
                  print(f"WARNING: {nanobot_path} does not contain a JSON object", flush=True)

      # vtcode — pin openai → llm-gateway.svc and MCP → mcp-gateway.svc
      # via surgical edits (do not round-trip the large ~/.vtcode/vtcode.toml).
      import re

      def _normalize_vtcode_toml(path: Path) -> None:
          if not path.exists():
              return
          try:
              text = path.read_text(encoding="utf-8")
          except OSError as exc:
              print(f"WARNING: could not read {path}: {exc}", flush=True)
              return

          def set_agent_field(src: str, key: str, value: str) -> str:
              pattern = rf"(?m)^(\[agent\](?:(?!\n\[).)*?^{key}\s*=\s*)([^\n]+)"
              if re.search(pattern, src, flags=re.S):
                  return re.sub(pattern, rf'\g<1>"{value}"', src, count=1, flags=re.S)
              # Insert after [agent] if missing.
              return re.sub(
                  r"(?m)^(\[agent\]\s*\n)",
                  rf'\g<1>{key} = "{value}"\n',
                  src,
                  count=1,
              )

          text = set_agent_field(text, "provider", "openai")
          text = set_agent_field(text, "api_key_env", "OPENAI_API_KEY")
          text = set_agent_field(text, "default_model", "auto-glm")
          text = re.sub(
              r"(?m)^custom_providers\s*=\s*\[[^\]]*\]",
              "custom_providers = []",
              text,
              count=1,
          )
          # Enable MCP block.
          if re.search(r"(?m)^\[mcp\]", text):
              text = re.sub(
                  r"(?m)^(\[mcp\](?:(?!\n\[).)*?^enabled\s*=\s*)(true|false)",
                  r"\g<1>true",
                  text,
                  count=1,
                  flags=re.S,
              )
          else:
              text += "\n[mcp]\nenabled = true\n"

          # Strip any [[mcp.providers]] blocks from stale keys before we
          # either rewrite the live one or append the canonical one.
          for stale in STALE_MCP_KEYS:
              text = re.sub(
                  rf'(?ms)\[\[mcp\.providers\]\]\s*\nname\s*=\s*"{re.escape(stale)}"\s*\n(?:(?!\[\[).)*?(?=\n\[\[|\Z)',
                  "",
                  text,
              )

          provider_block = (
              "\n[[mcp.providers]]\n"
              'name = "ccgw"\n'
              f'endpoint = "{gateway_url}"\n'
              'protocol_version = "2024-11-05"\n'
              "enabled = true\n"
              "max_concurrent_requests = 3\n"
          )
          if 'name = "ccgw"' in text:
              # Rewrite endpoint on the centralcloud provider only.
              text = re.sub(
                  r'(?ms)(\[\[mcp\.providers\]\]\s*\nname\s*=\s*"ccgw"\s*\n(?:(?!\[\[).)*?^endpoint\s*=\s*)"[^"]*"',
                  rf'\g<1>"{gateway_url}"',
                  text,
                  count=1,
              )
          else:
              text += provider_block

          path.write_text(text, encoding="utf-8")
          print(f"vtcode: normalized provider+mcp in {path}", flush=True)

      for vtcode_cfg in (
          home / ".vtcode" / "vtcode.toml",
          home / ".config" / "vtcode" / "vtcode.toml",
      ):
          _normalize_vtcode_toml(vtcode_cfg)
      PY
    '';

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
