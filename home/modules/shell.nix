# home/modules/shell.nix — interactive shell configuration
#
# Covers: bash, zsh (oh-my-zsh plugins + starship), aliases, direnv, zoxide.
# Tmux defaults: modules/tmux.nix.
# The shared `shellInit` string is injected into both bash and zsh so
# there's a single source of truth for the runtime init sequence.
{
  lib,
  pkgs,
  hostname ? "",
  direnv-instant,
  ...
}: let
  dotfilesRoot = "$HOME/.dotfiles";
  nixosOwnsInteractiveDirenv = builtins.elem (lib.toLower hostname) ["cc-se-sto-devbox-01" "cc-fr-lau-devbox-01"];

  # NixOS `programs.direnv-instant` puts `eval "$(direnv-instant hook bash)"` in
  # /etc/bashrc, which bash sources BEFORE ~/.bashrc. The hook arms a SIGUSR1
  # trap and starts the daemon straight away, so the repository environment is
  # computed from a PATH that has no home.sessionPath entries yet — ~/.bashrc
  # only re-sources hm-session-vars.sh afterwards. `direnv export` emits an
  # absolute PATH snapshot, so when the daemon's signal lands mid-startup the
  # handler replaces the freshly repaired PATH with the truncated one and
  # ~/.npm-global/bin is gone. Source the guard twice: once from bashrcExtra,
  # the earliest point this module owns, and once after direnv-instant's own
  # initExtra chunk, which redefines both hook functions. Only mkAfter orders
  # that second one — the upstream module uses a plain (order 1000) initExtra.
  direnvInstantGuard = ''
    [ -f "${dotfilesRoot}/shell/bash/direnv-instant-guard.sh" ] \
      && . "${dotfilesRoot}/shell/bash/direnv-instant-guard.sh"
  '';

  # Injected into both bash initExtra and zsh initContent.
  # Activates mise/SOPS/direnv at shell startup; reads Letta API key from file.
  shellInit = ''
    export DOTFILES_ROOT="${dotfilesRoot}"
    export HM_MANAGED=1

    # home-manager only sources hm-session-vars.sh from ~/.profile (login shells).
    # WSL/terminal-emulator bash starts as a non-login interactive shell, so PATH
    # entries from home.sessionPath (~/.bun/bin, ~/.npm-global/bin, ~/.cargo/bin,
    # etc.) never get added. Source it here so codex/gemini/opencode
    # resolve in interactive shells.
    unset __HM_SESS_VARS_SOURCED
    [ -f "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh" ] \
      && . "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh"

    # Activate mise, load SOPS secrets, handle non-interactive direnv,
    # and source runtime shell hooks. See shell/bash/bashrc for details.
    [ -f "$DOTFILES_ROOT/shell/bash/bashrc" ] && source "$DOTFILES_ROOT/shell/bash/bashrc"

    # Letta API key from file (LETTA_BASE_URL is in home.sessionVariables).
    if [ -f "$HOME/.letta/api_key" ]; then
      export LETTA_API_KEY="$(cat "$HOME/.letta/api_key")"
    fi

    # On SSH login, show detached tmux sessions that can be resumed.
    if [ "''${TMUX_LOGIN_PROMPT:-}" = "1" ] && [ -n "''${SSH_CONNECTION:-}" ] && [ -z "''${TMUX:-}" ] && [ -t 1 ] && command -v tmux >/dev/null 2>&1; then
      _tmux_detached="$(
        tmux list-sessions -F '#{session_attached}	#{session_name}	#{session_windows}	#{session_created_string}' 2>/dev/null \
          | awk -F '	' '$1 == 0 { printf "  %s (%s windows, created %s)\n", $2, $3, $4 }'
      )"
      if [ -n "$_tmux_detached" ]; then
        printf 'Detached tmux sessions:\n%s\n' "$_tmux_detached"
        printf 'Enter an existing session to attach, a new name to create, or empty to skip.\n'
        if [ -r /dev/tty ]; then
          printf 'tmux session: ' > /dev/tty
          IFS= read -r _tmux_attach < /dev/tty || _tmux_attach=
          if [ -n "$_tmux_attach" ]; then
            exec tmux new-session -A -s "$_tmux_attach"
          fi
          unset _tmux_attach
        fi
      fi
      unset _tmux_detached
    fi

    # fj (forgejo-cli) does not support a config file for default host. Pin
    # the central host at the wrapper layer so any `fj` invocation from
    # any directory works without `--host`. Pass-through when the caller
    # already supplied `--host` or `-H*`. Host is overridable via $FJ_HOST.
    if command -v fj >/dev/null 2>&1; then
      fj() {
        # Default host; FJ_HOST env var overrides for ad-hoc or future hosts.
        FJ_HOST_DEFAULT="https://git.centralcloud.net"
        # Apply the default when unset/empty; FJ_HOST="$FJ_HOST" was a
        # no-op that left an empty --host, sending fj to ~/.config/fj/config.toml
        # (port 2222) and dying with "received corrupt message of type InvalidContentType".
        FJ_HOST="''${FJ_HOST:-$FJ_HOST_DEFAULT}"
        # Walk argv looking for an explicit --host or -H flag (in either
        # separated or joined form). When found, pass through unchanged.
        has_host=
        for arg in "$@"; do
          case "$arg" in
            --host|-H|--host=*|-H*) has_host=1; break ;;
          esac
        done
        if [[ -n "$has_host" ]]; then
          command fj "$@"
        else
          command fj --host "$FJ_HOST" "$@"
        fi
      }
    fi

  '';
in {
  home.file = {
    ".local/bin/home-manager" = {
      executable = true;
      force = true;
      text = ''
        #!/usr/bin/env bash
        set -euo pipefail

        real_home_manager="$HOME/.nix-profile/bin/home-manager"
        if [[ ! -x "$real_home_manager" ]]; then
          real_home_manager="/nix/var/nix/profiles/default/bin/home-manager"
        fi
        if [[ ! -x "$real_home_manager" ]]; then
          real_home_manager="/run/current-system/sw/bin/home-manager"
        fi

        if [[ "''${1:-}" == "switch" ]]; then
          shift
          has_explicit_flake=0
          for arg in "$@"; do
            case "$arg" in
              --flake|--flake=*|-f|-f?*)
                has_explicit_flake=1
                break
                ;;
            esac
          done
          if [[ "$has_explicit_flake" -eq 0 ]]; then
            # Admit the checkout through the source helper, never a bare path.
            flake_ref="$(bash "$HOME/.dotfiles/scripts/lib/flake-source.sh" "$HOME/.dotfiles")"
            set -- --flake "$flake_ref#$("$HOME/.dotfiles/scripts/current-home-profile")" "$@"
          fi
          exec "$real_home_manager" switch \
            --extra-experimental-features 'nix-command flakes' \
            "$@"
        fi

        exec "$real_home_manager" "$@"
      '';
    };

    # Global direnvrc: nix-direnv source + read-only-checkout layout_dir. Stderr
    # guard avoids nix-direnv 3.1.1 ENXIO on >/dev/stderr in agent shells.
    ".config/direnv/direnvrc" = lib.mkIf (!nixosOwnsInteractiveDirenv) {
      force = true;
      source = ../../config/direnv/direnvrc;
    };

    ".local/bin/receipts-browser" = {
      executable = true;
      force = true;
      text = ''
        #!/usr/bin/env bash
        set -euo pipefail

        profile_dir="''${RECEIPTS_CHROME_PROFILE:-$HOME/.local/share/receipts-browser/chrome-profile}"
        default_url="''${RECEIPTS_BROWSER_URL:-about:blank}"

        case "''${1:-}" in
          --help|-h)
            cat <<'USAGE'
        Usage: receipts-browser [url]

        Opens Chrome/Chromium with a dedicated persistent profile for receipt
        portals such as Mynt and supplier dashboards. Log in manually inside this
        browser; cookies, passkeys, and normal browser state remain in this
        dedicated profile. This launcher does not enable Chrome remote debugging.

        Environment:
          RECEIPTS_CHROME_PROFILE  Override the profile directory.
          RECEIPTS_BROWSER_URL     Override the default URL.
        USAGE
            exit 0
            ;;
          --profile-dir)
            printf '%s\n' "$profile_dir"
            exit 0
            ;;
        esac

        chrome=""
        for candidate in google-chrome-stable google-chrome chromium chromium-browser; do
          if command -v "$candidate" >/dev/null 2>&1; then
            chrome="$(command -v "$candidate")"
            break
          fi
        done

        if [[ -z "$chrome" ]]; then
          echo "receipts-browser: Chrome/Chromium not found on PATH" >&2
          exit 127
        fi

        mkdir -p "$profile_dir"

        exec "$chrome" \
          --user-data-dir="$profile_dir" \
          --no-first-run \
          --no-default-browser-check \
          --class=ReceiptsBrowser \
          --new-window \
          "''${1:-$default_url}"
      '';
    };

    ".local/bin/mynt-receipts" = {
      executable = true;
      force = true;
      text = ''
        #!/usr/bin/env bash
        set -euo pipefail

        if [[ "''${1:-}" == "--help" || "''${1:-}" == "-h" ]]; then
          cat <<'USAGE'
        Usage: mynt-receipts [url]

        Opens Mynt in the dedicated receipts browser profile. Use
        receipts-browser [url] for other receipt portals that should share the
        same authenticated receipt-viewing profile.
        USAGE
          exit 0
        fi

        exec "$HOME/.local/bin/receipts-browser" "''${1:-https://app.mynt.com/}"
      '';
    };

    ".local/bin/receipts-browser-api" = {
      executable = true;
      force = true;
      text = ''
        #!/usr/bin/env bash
        set -euo pipefail

        profile_dir="''${RECEIPTS_CHROME_PROFILE:-$HOME/.local/share/receipts-browser/chrome-profile}"
        default_url="''${RECEIPTS_BROWSER_URL:-https://app.mynt.com/}"
        port="''${RECEIPTS_CDP_PORT:-9223}"

        case "''${1:-}" in
          --help|-h)
            cat <<'USAGE'
        Usage: receipts-browser-api [url]

        Opens the dedicated receipts browser profile with Chrome DevTools Protocol
        bound to 127.0.0.1 only. Use this for manual login followed by local API
        discovery or receipt export helpers. Do not expose the port over the LAN.

        Environment:
          RECEIPTS_CHROME_PROFILE  Override the profile directory.
          RECEIPTS_BROWSER_URL     Override the default URL.
          RECEIPTS_CDP_PORT        Override the local CDP port, default 9223.
        USAGE
            exit 0
            ;;
          --profile-dir)
            printf '%s\n' "$profile_dir"
            exit 0
            ;;
          --cdp-url)
            printf 'http://127.0.0.1:%s\n' "$port"
            exit 0
            ;;
        esac

        chrome=""
        for candidate in google-chrome-stable google-chrome chromium chromium-browser; do
          if command -v "$candidate" >/dev/null 2>&1; then
            chrome="$(command -v "$candidate")"
            break
          fi
        done

        if [[ -z "$chrome" ]]; then
          echo "receipts-browser-api: Chrome/Chromium not found on PATH" >&2
          exit 127
        fi

        mkdir -p "$profile_dir"

        exec "$chrome" \
          --user-data-dir="$profile_dir" \
          --no-first-run \
          --no-default-browser-check \
          --remote-debugging-address=127.0.0.1 \
          --remote-debugging-port="$port" \
          --class=ReceiptsBrowserApi \
          --new-window \
          "''${1:-$default_url}"
      '';
    };

    ".local/bin/mynt-receipts-api" = {
      executable = true;
      force = true;
      text = ''
        #!/usr/bin/env bash
        set -euo pipefail
        exec "$HOME/.local/bin/receipts-browser-api" "''${1:-https://app.mynt.com/}"
      '';
    };

    # Cursor Agent spawns this absolute path for Shell (`zsh -c`). Must be
    # real pkgs.zsh (programs.zsh already enables it in the profile). Do not
    # replace with a bash trampoline — that caused spawn EACCES when mode 644.
    ".local/bin/zsh" = {
      source = "${pkgs.zsh}/bin/zsh";
      force = true;
    };

    # Cursor agent terminal snap helpers (no-op; silences command-not-found).
    ".local/bin/dump_zsh_state" = {
      executable = true;
      force = true;
      text = ''
        #!/bin/sh
        exit 0
      '';
    };
    ".local/bin/dump_bash_state" = {
      executable = true;
      force = true;
      text = ''
        #!/bin/sh
        exit 0
      '';
    };
  };

  # Claude Code is installed and auto-updated by Anthropic's native installer;
  # Home Manager deliberately does not own ~/.local/bin/claude.

  home.shellAliases = {
    # Build first and show the generation diff before activation. nh owns
    # profile discovery, so this does not parse generation symlinks by hand.
    #
    # -c is mandatory: without it nh matches the homeConfigurations attribute on
    # $USER, which selects the generic "mhugo" fallback. That fallback is built
    # with hostname = "" (see flake.nix), so every host-gated module silently
    # evaluates to false and activation SILENTLY REMOVES those services --
    # observed 2026-08-08 dropping jcode-server, jcode-webtty, jcode-tui and
    # ttyd on cc-se-sto-devbox-01. scripts/current-home-profile is the same
    # hostname->profile resolver the .local/bin/home-manager wrapper already
    # uses, so both activation paths agree on one source of truth.
    #
    # Warn (never refuse) when $HOME/.dotfiles is not a clean checkout of
    # main before building from it. Observed 2026-09-12: the primary sat on
    # lane/kimi-otel-stdin-fix-20260911, a day-old commit, with 22+ modified
    # files from another agent, and hms rebuilt and deployed that foreign
    # tree with exit 0 -- neither landed main nor a reviewable state. In
    # this multi-agent setup the primary is routinely parked on someone
    # else's in-flight lane, so a hard refusal would block hms as often as
    # it helps; naming the branch and dirty-file count is enough to stop an
    # operator deploying the wrong tree by accident while still letting a
    # deliberate build-from-WIP proceed.
    #
    # The warning is best-effort: agent and non-interactive shells can have git
    # replaced by the agent-vcs-refuse shim (exit 126). That must not be read as
    # "clean main", so the checkout state is reported as unknown and the switch
    # proceeds -- this check never gates the build. The build itself takes the
    # checkout through scripts/lib/flake-source.sh (git+file, or the filtered
    # copy for jj), never a bare path, and does not run when admission fails.
    # The helper resolves the profile's git and jj, not a shim on PATH.
    hms = ''( branch="$(git -C "$HOME/.dotfiles" rev-parse --abbrev-ref HEAD 2>/dev/null)"; case "$branch" in ""|HEAD) branch="unknown (git unavailable or detached)" ;; esac; dirty="$(git -C "$HOME/.dotfiles" status --porcelain 2>/dev/null | wc -l)"; if [ "$branch" != main ] || [ "$dirty" -ne 0 ]; then echo "hms: WARNING $HOME/.dotfiles is on branch=$branch dirty=$dirty (not a clean main checkout) -- building and deploying this tree as-is, not landed main" >&2; fi ); ( flake_ref="$(bash "$HOME/.dotfiles/scripts/lib/flake-source.sh" "$HOME/.dotfiles")" && nh home switch "$flake_ref" -c "$("$HOME/.dotfiles/scripts/current-home-profile")" )'';
    # Standard home-manager subcommand aliases. Same wrapper as hms.
    hmn = "nh home news";
    hmp = "nh home packages";
    hmg = "nh home generations";
    hmr = "nh home remove-generations";
    # Explain why the current and previous Home Manager generations differ.
    nixwhy = "nix-diff $(command ls -1dv \"$HOME\"/.local/state/nix/profiles/home-manager-*-link 2>/dev/null | tail -n 2 | head -n 1) $(readlink -f \"$HOME\"/.local/state/nix/profiles/home-manager)";
    # Show store roots over 500 MB as text.
    nixdu = "nix-du -s 500MB --dot=false";

    # Prefer nix-output-monitor wrappers for readable flake builds.
    nb = "nom build";
    nd = "nom develop";
    ns = "nom shell";

    # Secrets management
    secrets = "~/.dotfiles/scripts/secrets-edit";

    # Cluster: fetch the k3s kubeconfig from rigel for off-cluster kubectl
    fetch-kubeconfig = "~/.dotfiles/scripts/fetch-kubeconfig";
    k = "kubectl";
    kctx = "kubectx";
    kns = "kubens";
    kgp = "kubectl get pods";
    kgs = "kubectl get services";

    #ls replacements via eza. NOT aliasing grep→rg or find→fd — different
    # argument syntax would break scripts that rely on them.
    ls = "eza --group-directories-first";
    ll = "eza -la --group-directories-first --git";
    lt = "eza --tree --level=2 --group-directories-first";
    la = "eza -la --group-directories-first --git --all";

    # Rust disk-usage scanner; keep scans single-threaded and on one filesystem.
    du = "dust -T 1 -x";

    # bat-powered man pages
    man = "batman";

    # tmux (prefix Ctrl-a; see modules/tmux.nix)
    ta = "tmux attach -t";
    tl = "tmux list-sessions";
    ts = "tmux new-session -A -s";
  };

  programs = {
    bash = {
      enable = true;
      initExtra = lib.mkMerge [
        shellInit
        (lib.mkAfter direnvInstantGuard)
      ];

      # home-manager's own .bashrc template puts a bare
      # `[[ $- == *i* ]] || return` right after bashrcExtra, so
      # `source ~/.bashrc` always exits 1 in a non-interactive shell —
      # even though that's normal, by-design behavior (interactive-only
      # setup should skip). Non-interactive callers that chain on the
      # exit code (coder/codex's sandbox wrapper runs
      # `source ~/.bashrc && (cmd)`) treat that as a fatal error and
      # never run the actual command: every tool call failed instantly
      # with exit 1 and no output, regardless of which command was
      # requested (see /home/mhugo/code coder/codex investigation,
      # 2026-07-12). bashrcExtra runs *before* that guard, so handle the
      # non-interactive case here and return 0 explicitly before
      # home-manager's own guard is ever reached. This also makes the
      # non-interactive direnv-export/secrets-loading logic in
      # shell/bash/bashrc actually reachable, which it previously wasn't
      # (it lived in initExtra, past the guard, so it was dead code for
      # any non-interactive shell despite explicitly checking for one).
      bashrcExtra = ''
        if [[ $- != *i* ]]; then
          export DOTFILES_ROOT="${dotfilesRoot}"
          export HM_MANAGED=1
          [ -f "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh" ] \
            && . "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh"
          [ -f "$DOTFILES_ROOT/shell/bash/bashrc" ] && . "$DOTFILES_ROOT/shell/bash/bashrc"
          return 0
        fi

        ${direnvInstantGuard}
      '';
    };

    # zsh uses initContent (home-manager 24.11+); same init sequence as bash.
    # Prompt: Starship (programs.starship). Oh My Zsh supplies plugins only.
    zsh = {
      enable = true;
      enableCompletion = true;
      autosuggestion.enable = true;
      syntaxHighlighting.enable = true;
      history = {
        size = 10000;
        save = 10000;
        share = true;
        ignoreDups = true;
        ignoreSpace = true;
      };
      oh-my-zsh = {
        enable = true;
        theme = "";
        plugins = [
          "git"
          "kubectl"
          "tmux"
        ];
      };
      initContent =
        shellInit
        + ''

          # Oh My Zsh tmux plugin can auto-spawn; keep attach explicit (SSH prompt / jc).
          export ZSH_TMUX_AUTOSTART=false
          export ZSH_TMUX_FIXTERM=false
        '';
      # Cursor Agent runs `zsh -c` (non-interactive). That sources .zshenv
      # (envExtra) and skips .zshrc/initContent, so the interactive direnv
      # hook never fires. Enter Nix once here: direnv allow + export.
      # direnv-export.sh skips interactive shells (hook owns those) and
      # skips when IN_NIX_SHELL is already set (impure is valid).
      envExtra = ''
        [ -f "$HOME/.dotfiles/shell/bash/direnv-export.sh" ] \
          && . "$HOME/.dotfiles/shell/bash/direnv-export.sh"
      '';
    };

    fish = {
      enable = true;
    };

    direnv-instant = {
      enable = true;
      # Upstream 1.3.0 falls back to synchronous direnv outside tmux and other
      # supported multiplexers. This host also uses plain terminals, where that
      # fallback recreates the prompt stall this integration exists to remove.
      #
      # Three further patches, each a small upstreamable diff against the
      # pinned 1.3.0 input (rev dc2f615c):
      #   apply-before-command  -- the async apply leaves a window in which the
      #                             first command after a directory change runs
      #                             against the OLD environment. The barrier
      #                             applies the cached environment file before
      #                             that command runs.
      #   caller-path-restore   -- the daemon's `direnv export` child inherited
      #                             the daemon's PATH, so repository-local stubs
      #                             (agent-vcs-refuse and friends) leaked into
      #                             the environment of unrelated repositories.
      #   status-subcommand     -- `direnv-instant status` reports
      #                             pending/applied/stale and the cached
      #                             environment file's mtime, so the async
      #                             apply is observable without a pane.
      package = direnv-instant.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
        patches =
          (old.patches or [])
          ++ [
            ../../patches/direnv-instant-async-without-multiplexer.patch
            ../../patches/direnv-instant-1.3.0-apply-before-command.patch
            ../../patches/direnv-instant-1.3.0-caller-path-restore.patch
            ../../patches/direnv-instant-1.3.0-status-subcommand.patch
          ];
      });
      enableBashIntegration = true;
      enableZshIntegration = true;
      enableFishIntegration = true;
    };

    # direnv: auto-load nix devShell when cd-ing into a project.
    # nix-direnv caches the nix eval so `cd` is instant after the first load.
    # Pin 3.2.0 (nix-direnv#753): log with `>&2` instead of `>/dev/stderr`.
    # Agent/non-tty shells often ENXIO on /dev/stderr ("No such device or address").
    # Plain install (no resholve): ambient coreutils from the flake shell PATH.
    # Overlay: do not GC-root every `nix flake archive` input. The flake-profile
    # already keeps the built shell; per-input roots fan out across worktrees.
    direnv = {
      # NixOS programs.direnv owns /etc/direnv on this host, including the
      # loader that used to be config/direnv/direnvrc. Enabling it here would
      # write a second nix-direnv and a toml that DIRENV_CONFIG ignores.
      enable = !nixosOwnsInteractiveDirenv;
      package = pkgs.direnv;
      # The devbox installs direnv-instant from its NixOS host module. A second
      # Home Manager hook would synchronously evaluate the same .envrc after
      # the instant hook, defeating non-blocking activation. Other Home Manager
      # targets retain their existing integrations.
      enableBashIntegration = !nixosOwnsInteractiveDirenv;
      enableZshIntegration = !nixosOwnsInteractiveDirenv;
      nix-direnv = {
        enable = true;
        package = pkgs.stdenvNoCC.mkDerivation {
          pname = "nix-direnv";
          version = "3.2.0";
          src = pkgs.fetchFromGitHub {
            owner = "nix-community";
            repo = "nix-direnv";
            rev = "3.2.0";
            # Public nixpkgs SRI source hash, not a credential.
            hash = "sha256-dNJeSRuuqA2avtLpTse7mTTmnYdVnC5BxRsofuLXiqE="; # pragma: allowlist secret
          };
          patches = [
            ../patches/nix-direnv-3.2.0-no-flake-input-gcroots.patch
          ];
          dontConfigure = true;
          dontBuild = true;
          installPhase = ''
            runHook preInstall
            install -m400 -D direnvrc $out/share/nix-direnv/direnvrc
            runHook postInstall
          '';
        };
      };
      config = {
        global.warn_timeout = "5m";
        whitelist = {
          prefix = [
            "/home/mhugo/code/"
            "/srv/infra/"
            "/home/mhugo/vendors/"
            "/home/mhugo/.dotfiles/.worktrees/"
            "/home/mhugo/.dotfiles-worktrees/"
          ];
          exact = ["/home/mhugo/.dotfiles/.envrc"];
        };
      };
    };

    # Starship: cross-shell prompt. Config lives in config/starship.toml to
    # avoid Nix escaping issues with starship's format strings.
    starship = {
      enable = true;
      configPath = toString ../../config/starship.toml;
    };

    # Zoxide: frecency-based `cd` replacement. `z foo` jumps to the most-visited
    # directory matching "foo". Enabled for both shells.
    zoxide = {
      enable = true;
      # NixOS owns the interactive hook. Home Manager keeps the user package
      # declaration but must not install a second Bash or Zsh hook.
      enableBashIntegration = false;
      enableZshIntegration = false;
    };
  };
}
