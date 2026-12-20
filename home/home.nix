# home/home.nix — declarative user environment entry point
#
# Applies the full home-manager configuration via `hms` (alias in shell.nix).
#
# Structure (LazyVim-inspired — one file per concern, Nix merges them):
#   modules/activation.nix  — hms activation hooks (conflict cleanup, tool installs)
#   modules/packages.nix    — home.packages (CLI tools, runtimes, fonts)
#   modules/shell.nix       — bash, zsh, aliases, direnv, starship, zoxide
#   modules/git.nix         — git, jujutsu, gh
#   modules/files.nix       — home.file symlinks (configs for ripgrep, bat, VSCode…)
#
# Why home-manager instead of raw dotfile symlinks?
#   Atomic — either the whole generation activates or nothing changes.
#   Reproducible — same flake.lock = identical environment on any machine.
#   No drift — edits directly in $HOME are overwritten on the next `hms`.
{
  pkgs,
  hostname,
  sops-nix,
  ...
}: let
  localeEnvironment = {
    LANG = "C.UTF-8";
    LC_ALL = "C.UTF-8";
  };
  # Only cc-se-sto-devbox-01 is a k3s node that resolves the in-cluster
  # OpenBao Service. Every other profile (the eu-0001 Lau devbox, WSL
  # mikki-bunker, the laptop) uses the public address.
  # shell/bash/agent-shell-env.sh repeats this choice for shells that do
  # not read session variables.
  hasInClusterOpenBao = hostname == "cc-se-sto-devbox-01";
  baoAddr =
    if hasInClusterOpenBao
    then "http://vault-active.vault.svc.cluster.local:8200"
    else "https://kv.centralcloud.net";
in {
  imports = [
    sops-nix.homeManagerModules.sops
    ./modules/systemd-limits.nix
    ./modules/machine-role.nix
    ./modules/activation.nix
    ./modules/packages.nix
    ./modules/ast-grep.nix
    ./modules/repository-operator.nix
    ./modules/ergo-serve.nix
    ./modules/claude-worktree-hook.nix
    ./modules/cargo-pgrx.nix
    ./modules/cargo-build-jobs.nix
    ./modules/cargo-subcommand-proxies.nix
    ./modules/shell.nix
    ./modules/tmux.nix
    ./modules/git.nix
    ./modules/stable-shell.nix
    ./modules/reap-abandoned-searches.nix
    ./modules/repo-readback.nix
    ./modules/forgejo-token-file.nix
    ./modules/kube.nix
    ./modules/home-emergency-backup.nix
    ./modules/opencode-otel-ingest.nix
    ./modules/files.nix
    ./modules/agent-instructions.nix
    ./modules/ai-tools.nix
    ./modules/kimi-code-otel.nix
    ./modules/jcode-providers.nix
    ./modules/jcode-server.nix
    ./modules/ops-tools.nix
    ./modules/nix-index.nix
    ./modules/dotfiles-auto-update.nix
    ./modules/checkout-sync.nix
    ./modules/droid-remote-control.nix
    ./modules/9router.nix
    ./modules/muse.nix
    ./modules/sshid-key-sync.nix
    ./modules/agent-direnv.nix
    ./modules/devshell-prewarm.nix
    ./modules/cargo-target-prune.nix
    ./modules/home-trash-expire.nix
    ./modules/mise-auto-update.nix
    ./modules/grok-leader.nix
    ./modules/minimax-responses-compat.nix
    ./modules/ollama-server.nix
    ./modules/tailscale.nix
    ./modules/tabby.nix
    ./modules/wezterm.nix
  ];

  # Top-level SOPS key source so every managed host can decrypt its secrets.
  sops.age.keyFile = "/home/mhugo/.config/sops/age/keys.txt";
  sops.defaultSopsFile = ../secrets/api-keys.yaml;

  # The session locale is C.UTF-8 (localeEnvironment above), which glibc
  # builds in. Home Manager otherwise ships the all-locales archive
  # (glibc-locales, 222 MiB) through hm-session-vars.sh as LOCALE_ARCHIVE.
  # Keep an English UTF-8 locale for tools that probe en_US.
  i18n.glibcLocales = pkgs.glibcLocales.override {
    allLocales = false;
    locales = ["en_US.UTF-8/UTF-8"];
  };

  home = {
    username = "mhugo";
    homeDirectory = "/home/mhugo";

    # stateVersion pins the home-manager release that manages migration.
    # Do NOT change this after first activation — it controls format upgrades,
    # not the software versions (those come from nixpkgs).
    stateVersion = "25.11";

    # PATH additions — prepended before the system PATH in every session.
    sessionPath = [
      "$HOME/bin" # operator wrappers
      "$HOME/${(import ./lib/agent-cli.nix).bin}"
      "$HOME/.local/bin" # local tools
      "$HOME/.npm-global/bin" # codex and other npm globals

      "$HOME/.amp/bin"
      # zsh and other home-manager packages. Nothing else puts this on PATH
      # here (no /etc/profile.d/nix.sh), so `zsh` is not found from bash.
      "$HOME/.nix-profile/bin"
      # Agent shells can inherit the daemon profile marker without its PATH.
      "/nix/var/nix/profiles/default/bin"
      # pnpm global bin — opencode (pnpm-managed, so `opencode upgrade` can
      # detect its install method and self-upgrade). pnpm itself is nixpkgs (pnpm_12 12.9.0).
      "$HOME/.local/share/pnpm/bin"
      # MiniMax Code CLI (mcode). Its upstream install.sh owns ~/.minimax-code and
      # cannot append to the home-manager-managed ~/.bashrc, so PATH is set here.
      # The dir holds only mcode and mcode-tools, so nothing is shadowed.
      "$HOME/.minimax-code/bin"
      "$HOME/.local/share/mise/shims" # shim-only tools in sessions without mise activation
    ];

    # Environment variables exported into every session before shell init runs.
    sessionVariables =
      localeEnvironment
      // {
        # Route all nix CLI through the daemon. Without this, nix tries direct
        # /nix/store writes for flake-source coercion and fails on this
        # daemon-owned multi-user install (drwxrwxr-t root:nixbld).
        NIX_REMOTE = "daemon";
        # On the eu-0001 devbox kube.nix renders ~/.kube/config (server, CA and an exec
        # plugin that gets an OpenBao client cert); it is not a hand-maintained file.
        KUBECONFIG = "$HOME/.kube/config";
        # Keep package caches in one user-scoped tree while preserving
        # ~/.cargo/bin for installed Cargo tools and rustup compatibility.
        XDG_CACHE_HOME = "$HOME/.cache";
        CARGO_HOME = "$HOME/.cargo";
        MIX_HOME = "$HOME/.cache/mix";
        HEX_HOME = "$HOME/.cache/hex";
        "npm_config_cache" = "$HOME/.cache/npm";
        NPM_CONFIG_CACHE = "$HOME/.cache/npm";
        NPM_CONFIG_PREFIX = "$HOME/.npm-global";
        # pnpm global home. Must match the pnpm global bin dir on sessionPath
        # ($HOME/.local/share/pnpm/bin) — pnpm refuses to install globally
        # otherwise ("ERR_PNPM_GLOBAL_BIN_DIR_NOT_IN_PATH").
        PNPM_HOME = "$HOME/.local/share/pnpm";
        SOPS_AGE_KEY_FILE = "$HOME/.config/sops/age/keys.txt";
        MINIMAX_API_HOST = "https://api.minimax.io";
        # kimi-code: enable the experimental [secondary_model] subagent pool.
        # config.toml binds it to minimax-coding-plan/MiniMax-M3 (api.minimax.io);
        # the pool stays inert without this flag.
        KIMI_CODE_EXPERIMENTAL_SECONDARY_MODEL = "1";
        # kimi-code: master experiment gate — enables every experimental
        # feature (the specific flag above is then redundant, kept to document
        # the intent). Side effect: update rollout gating is skipped, so new
        # kimi versions are always offered immediately (rollout.ts).
        KIMI_CODE_EXPERIMENTAL_FLAG = "1";
        # kimi-code: disable auto-mode permission reminders (added in 0.42.0;
        # permissionModeService.ts:45). When unset or truthy, the agent-core-v2
        # engine injects PermissionModeInjection reminders into the prompt
        # stream on auto mode; setting to "false" suppresses them.
        KIMI_CODE_PERMISSION_MODE_REMINDER = "false";
        # Factory (droid): airgap off — Remote Control / computer SSH and
        # hosted Factory APIs need cloud. Re-enable ("true") for BYOK-only
        # (built-in models refused; MCP/marketplaces still ok).
        # One-shot: FACTORY_AIRGAP_ENABLED=true droid ...
        FACTORY_AIRGAP_ENABLED = "false";
        MISE_YES = "1";
        COLORTERM = "truecolor";
        RIPGREP_CONFIG_PATH = "$HOME/.config/ripgrep/config";
        BAT_CONFIG_PATH = "$HOME/.config/bat/config";
        CCACHE_DIR = "$HOME/.cache/ccache";
        CMAKE_C_COMPILER_LAUNCHER = "ccache";
        CMAKE_CXX_COMPILER_LAUNCHER = "ccache";
        LETTA_BASE_URL = "http://127.0.0.1:8283";
        # OpenBao CLI — see baoAddr above. Inside the k3s cluster the CLI
        # talks to the active server's ClusterIP service directly (plain HTTP).
        # bao appends /v1, so no trailing slash.
        BAO_ADDR = baoAddr;
        FORGEJO_HOST = "git.centralcloud.net";
        # Coordination v4 bus (C50): repo-memory stays the memory tier (C08);
        # coordination events flow over the v4 REST API, never through the
        # repo_memory MCP tools. Bearer = OpenBao client_token (sha256 f4b995f2fa2e),
        # written to ~/.config/ergo/coordination-client-token (0600) by the
        # 2026-12-20 restore; the _FILE indirection keeps the token out of the
        # nix store.
      }
      // lib.optionalAttrs (hostname == "cc-fr-lau-devbox-01") {
        # Devbox-only: the v4 URL is in-cluster DNS and the bearer file exists
        # only here; other hosts must not fail config on a missing file.
        REPOSITORY_OPERATOR_COORDINATION_URL = "https://coordination.centralcloud-mcp.svc.cluster.local:8443";
        REPOSITORY_OPERATOR_COORDINATION_BEARER_TOKEN_FILE = "$HOME/.config/ergo/coordination-client-token";
        REPOSITORY_MANAGER_COORDINATION_URL = "https://coordination.centralcloud-mcp.svc.cluster.local:8443";
        REPOSITORY_MANAGER_COORDINATION_BEARER_TOKEN_FILE = "$HOME/.config/ergo/coordination-client-token";
        # Claude Code task tools (TaskCreate/TaskUpdate/...) are default-on only
        # up to Opus 4.7; newer models need this opt-in. The team rules in
        # ~/.claude/CLAUDE.md require task-list tracking in every session.
        CLAUDE_CODE_ENABLE_TODO_TOOLS = "1";
        # Bare `bash -c` (Claude/Codex/Kimi/jcode) does not source bashrc.
        # Export BASH_ENV so every non-interactive bash hits the shared
        # enter-once direnv loader without inheriting a parent shell.
        BASH_ENV = "$HOME/.dotfiles/shell/bash/agent-shell-env.sh";
      }
      // lib.optionalAttrs (hostname == "cc-fr-lau-devbox-01") {
        REPOSITORY_OPERATOR_COORDINATION_URL = "https://coordination.centralcloud-mcp.svc.cluster.local:8443";
        REPOSITORY_OPERATOR_COORDINATION_BEARER_TOKEN_FILE = "%h/.config/ergo/coordination-client-token";
        REPOSITORY_MANAGER_COORDINATION_URL = "https://coordination.centralcloud-mcp.svc.cluster.local:8443";
        REPOSITORY_MANAGER_COORDINATION_BEARER_TOKEN_FILE = "%h/.config/ergo/coordination-client-token";
        # Evaluation bounds live in /etc/direnv (nix-eval-queue). DIRENV_NIX_EVAL_*
        # values are bare seconds; the queue appends the unit. Do not export them
        # from Home Manager and do not install ~/.config/direnv/direnvrc.
      };
  };

  # GUI and background clients launched as user services do not inherit a
  # login shell. Keep their locale identical to managed interactive clients,
  # and export BASH_ENV so systemd-spawned `bash -c` hits the same loader.
  systemd.user.sessionVariables =
    localeEnvironment
    // {
      BASH_ENV = "$HOME/.dotfiles/shell/bash/agent-shell-env.sh";
      # Keep user services (including Grok's shared leader) on the same
      # language-cache layout as interactive shells.
      XDG_CACHE_HOME = "$HOME/.cache";
      CARGO_HOME = "$HOME/.cargo";
      MIX_HOME = "$HOME/.cache/mix";
      HEX_HOME = "$HOME/.cache/hex";
      "npm_config_cache" = "$HOME/.cache/npm";
      NPM_CONFIG_CACHE = "$HOME/.cache/npm";
      NPM_CONFIG_PREFIX = "$HOME/.npm-global";
    }
    // (
      if !hasInClusterOpenBao
      # User services do not inherit session variables, and their scripts
      # default to the in-cluster Service.
      then {BAO_ADDR = baoAddr;}
      else {}
    );

  # home-manager manages its own config file (~/.config/home-manager/).
  programs.home-manager.enable = true;

  # Silent the post-activation news readout. Upstream default is "notify",
  # which prints "There are N unread and relevant news items" to stderr
  # after every `home-manager switch`. We don't act on this on autopilot
  # and the count grows by ~30 entries per upstream release; on this
  # devbox it had ballooned to 379 before being addressed. Use
  # `home-manager news` (or `hmn`) explicitly to view news when needed.
  # Breaking-change news is a maintenance concern best surfaced in the
  # upstream home-manager news feed (github.com/nix-community/home-manager)
  # rather than via stderr after every activation.
  news.display = "silent";

  # Use Home Manager's standard mise module and the nixpkgs package. The shared
  # runtime hook in shell/bash/bashrc remains the single activation authority
  # for bash and zsh because it also restores wrapper precedence after mise
  # prepends its tool directories. The mutable global tool list remains linked
  # from config/mise/config.toml by activation.nix.
  programs.mise = {
    enable = true;
    package = pkgs.mise;
    enableBashIntegration = false;
    enableZshIntegration = false;
    enableFishIntegration = false;
    enableNushellIntegration = false;
  };
}
