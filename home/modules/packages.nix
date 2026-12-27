# home/modules/packages.nix — user profile packages
#
# Installed into the user profile (available on PATH without a shell hook).
# Grouped by role — remove a whole group if a machine doesn't need it.
{
  pkgs,
  toolchain,
  ...
}: let
  # A rarely-run tool whose closure dwarfs its use: diffoscope pulls rpm,
  # fontforge and a dozen Python libraries
  # (about 1 GiB closure). The commands stay on PATH, but the package is only
  # realised on first use through the `nixpkgs` registry entry, instead of
  # shipping in every generation. `nix shell` fails loudly when offline.
  lazyNixpkgsTool = name: attr:
    pkgs.writeShellScriptBin name ''
      exec nix shell "nixpkgs#${attr}" --command ${name} "$@"
    '';
in {
  home.packages = with pkgs; [
    # Networking — resilient remote shell and DNS diagnostics.
    tmux # multiplexed shells (HM config in modules/tmux.nix; jc/jcode-ui use it too)
    mosh # UDP-based ssh replacement, survives roaming/sleep, local echo
    abduco # session detach/attach only (no multiplexing); pairs with mosh
    dnsutils # dig, host, nslookup — DNS query tools

    # Agent sandboxing — Codex runs shell commands under bubblewrap and looks
    # for `bwrap` on PATH first. NixOS hosts (the devboxes) ship none; WSL has
    # the distro's /usr/bin/bwrap, which this shadows via ~/.nix-profile/bin.
    bubblewrap

    # Modern CLI replacements — faster, friendlier alternatives to coreutils.
    # Aliases (ls→eza, man→batman) are declared in shell.nix shellAliases.
    # Duplicates with /srv/infra/hosts/_shared/sysop-tools.nix are
    # intentional: HM is mhugo's personal toolbox on the devbox, sysop-tools
    # is the fleet-wide diagnostic kit. The devbox imports both.
    eza # ls replacement (tree view, git status, icons)
    bat # cat replacement (syntax highlight, paging)
    fd # find replacement (respects .gitignore, faster)
    ripgrep # grep replacement (recursive, fast, .gitignore-aware)
    fzf # fuzzy finder (piped into other tools or used standalone)
    zoxide # smarter cd (frecency-based, `z` alias)
    delta # git diff pager (side-by-side, syntax highlight)
    diffstat # per-file histogram of a unified diff
    jq # JSON query and transform
    yq-go # Mike Farah yq v4; repo validators rely on eval/ea and -o=json
    sqlite # sqlite3 CLI + libs; inspecting ~/.codex/*.sqlite thread state without python
    btop # process/resource monitor (replaces htop)
    psmisc # process-tree diagnostics (`pstree`) for agent/session ownership audits
    tokei # count lines of code by language
    dust # du replacement (interactive disk usage tree)
    sd # sed replacement (fast find & replace, regex-safe)
    xh # curl/HTTPie replacement (friendly HTTP client)
    procs # ps replacement (modern process listing)
    choose # cut/awk replacement (simpler field extraction)
    hyperfine # benchmarking tool (replaces `time` with statistical analysis)
    broot # interactive tree-based file browser
    bandwhich # network bandwidth usage by process
    grex # generate regex from example strings
    difftastic # structural diff (understands syntax, not just lines)

    # Repo and lane audit — the /srv/infra docs/runbooks/lane-audit-funnel.md
    # toolkit. Kept in the profile (not ad-hoc `nix shell`) so store paths are
    # GC-rooted.
    gfold # status table across many repos/worktrees (dirty/unpushed lanes)
    fclones # group duplicate working trees
    scc # LOC + complexity per lane (separates config-only from real code)
    zoekt # trigram code search across many branches/repos
    universal-ctags # symbol index alongside zoekt
    git-sizer # repository size and health metrics
    git-absorb # fold fixups into the right earlier commits
    git-branchless # smartlog + restack for stacked branches
    git-filter-repo # history rewriting (large files, leaked secrets)
    bfg-repo-cleaner # fast large-blob / secret purge from history (`bfg`)
    kondo # clean build artifacts (target/, node_modules, ...) across project trees
    gita # status/fetch across many repos at once

    # Structural merge drivers (jj resolve --tool <name>; see modules/jj config).
    mergiraf # tree-sitter 3-way merge for code
    gitleaks # secret scan of rescued or new code before it is pushed (Engine lint::secrets uses it too)
    weave # entity-level merge: functions/classes/imports as sets (from unstable overlay)

    # Diff viewers beyond delta/difftastic/diffstat above.
    diffsitter # tree-sitter AST diff (ignores formatting-only changes)
    riffdiff # highlights changed words inside changed lines
    icdiff # side-by-side colored diff
    diff-so-fancy # human-friendly git diff pager
    colordiff # colorized diff(1)
    ydiff # side-by-side terminal diff viewer
    dyff # semantic YAML/JSON diff (k8s manifests)
    (lazyNixpkgsTool "diffoscope" "diffoscopeMinimal") # in-depth diff of archives, binaries, store paths; on-demand (~1 GiB closure otherwise)

    # Terminal images: Windows Terminal Preview renders sixel, and tmux 3.6
    # (built --enable-sixel) passes it through over SSH.
    chafa # image/GIF viewer: `chafa -f sixel img.png`
    libsixel # img2sixel encoder

    # bat-extras — bat-powered wrappers for standard tools
    bat-extras.batman # man pages with syntax highlighting
    bat-extras.batgrep # ripgrep output through bat
    bat-extras.batdiff # diff output through bat

    # Dev tools — language runtimes and package managers available globally.
    # (project-level runtimes live in per-repo flake devShells via direnv)
    nodejs_26 # `node`/`npm`/`npx` on ~/.nix-profile/bin (26.11.1 — the Engine contract, versions.json `languages.node.attr`). Grok leader is a systemd user unit whose PATH is the Nix profile, not ~/.local/bin, so the profile must carry the runtime: without it, Stop hooks with `#!/usr/bin/env node` exit 127.
    toolchain.bun # opencode-swarm engines.bun >=1.3.13; nixpkgs attr `bun` only (no bun_1_* on 26.05)
    ccache # C/C++ compiler cache; CMake launcher env is set in home.nix
    # Forgejo-native CLI (binary: `fj`). Packaged upstream avoids maintaining
    # a hand-vendored CLI derivation and per-architecture hashes here.
    # NOTE: fj has no raw `api` passthrough. For endpoints without an fj
    # subcommand, use curl with a token instead.
    forgejo-cli
    git-lfs # large file storage extension for git
    gcc # provides `cc` for local source builds during HM activation
    gnumake # native builds for non-Python mise backends and local compiles
    # Native linker toolchain on the profile PATH. singularity-engine's
    # .cargo/config.toml selects `linker = "clang"` + `-fuse-ld=mold`; a shell
    # that has not (fully) loaded the repo devShell -- a fresh lane's first
    # direnv load, agent `bash -c` tool shells, hooks, timers -- otherwise dies
    # with "linker `clang` not found". Only `clang`/`clang++` are linked: the
    # full clang wrapper also ships cc/c++/ld.bfd, which collide with gcc's.
    (runCommand "clang-driver-only" {} ''
      mkdir -p $out/bin
      ln -s ${clang}/bin/clang ${clang}/bin/clang++ $out/bin/
    '')
    mold # linker selected via -fuse-mold=mold
    cmake # native dependency builds (llama-cpp-sys and similar -sys crates)
    # Daily Python is python314 (Engine contract), not mise or pkgs.python3 (3.13 on 26.05).
    # withPackages keeps pyyaml on the interpreter search path (`import yaml` works).
    toolchain.pythonWithYaml
    pkg-config # native library discovery for remaining mise source builds
    toolchain.go # stable nixpkgs Go on devbox; other profiles use the fleet pin
    pnpm_12 # fast, disk-efficient Node package manager (12.9.0 — the Engine contract, versions.json `languages.pnpm.attr`; the default `pnpm` attr is 11.27.0)
    uv # Python package/runner — provides `uvx` required by the Serena MCP plugin

    # Secret management — SOPS/age toolchain for encrypting dotfile secrets.
    # Also in devShell but listed here so they're always available without
    # entering `nix develop`.
    sops # encrypts/decrypts YAML/JSON secrets
    age # encryption backend (replaces GPG for SOPS)
    ssh-to-age # derives age pubkey from SSH ed25519 key
    openbao # `bao` CLI — BAO_ADDR points at vault-active.vault.svc.cluster.local:8200 (in-cluster); public UI at kv.admin.centralcloud.net/ui
    openssl # CLI for generating random secrets/tokens (openssl rand) before a `bao kv patch`; was missing from the daily shell (only in devShells.default)
    # Shell tooling — linters used by lefthook pre-commit hooks.
    shellcheck # static analysis for shell scripts
    shfmt # formatter for shell scripts

    # Nix tooling — meta-tools for working with the Nix ecosystem.
    nixd # Nix language server (autocomplete, diagnostics in editors)
    alejandra # opinionated Nix formatter (used in lefthook + nix-dev-tooling skill)
    statix # Nix linter — anti-patterns (lefthook + nix-dev-tooling)
    deadnix # unused Nix bindings (lefthook --fail + nix-dev-tooling)
    nix-tree # derivation/closure browser (nix-dev-tooling runbook)
    nvd # HM/NixOS generation diff (wired into `hms` alias)
    nix-output-monitor # `nom build|develop|shell` (aliases nb/nd/ns)
    nix-index # `nix-locate`: find which package provides a binary
    # The database is generated by the nix-index-update timer; without it both
    # nix-locate and comma fail with a missing-database error.
    comma # `,` runs a package without installing it
    nix-diff # explains why two derivations differ
    nurl # generates fetcher calls with hashes for dependency updates
    nix-du # identifies which garbage-collector roots consume the store
    nix-fast-build # parallel evaluation/build, used by the repository check
    nh # builds, shows the generation diff, then activates Home Manager
    kubectl # Kubernetes CLI for Flux/k3s validation and ops
    kubectl-linstor # Piraeus LINSTOR admin client (kubectl linstor)
    kubernetes-helm # K8s package manager (chart install/upgrade)
    fluxcd # Flux CD CLI (GitOps reconciliation)
    kubectx # fast K8s context switching (`kubectx`, `kubens`)
    k9s # K8s TUI (interactive cluster browser)
    stern # multi-pod log tailing
    kubeseal # sealed-secrets CLI (encrypts secrets for GitOps)
    cosign # container/image signing and verification (sigstore)
    openapi-generator-cli # OpenAPI codegen. The npm @openapitools wrapper only
    # downloads this Java generator at runtime; nixpkgs ships the generator itself.
    gitui # terminal git UI (fast, keyboard-driven)
    flyctl # Fly.io CLI (deploy, scale, monitor)
    hcloud # Hetzner Cloud CLI
    # Contabo provider CLI is NOT a nix package: manual pinned binary at
    # ~/.local/share/cntb/cntb behind the ~/.local/bin/cntb -> cntb-bao
    # OpenBao-credentials shim (2026-11-05).
    # Vultr provider CLI — nixpkgs vultr-cli 3.11.0 (nixpkgs-unstable pin; 26.05 has 3.10.0).
    vultr-cli
    cloudflared # Cloudflare tunnel client/CLI
    pulumi # infrastructure-as-code (TypeScript/Python/Go)

    # Nerd Fonts — required for starship icons, eza glyphs, git symbols.
    # WSL2/VSCode Remote: also install on the Windows side for the terminal font:
    #   winget install -e --id DEVCOM.JetBrainsMonoNerdFont
    nerd-fonts.jetbrains-mono

    # Clipboard — Wayland clipboard integration.
    wl-clipboard

    # Pre-commit / code quality — run by lefthook on every commit.
    lefthook # git hook runner (runs alejandra, statix, shellcheck, etc.)
    typos # spell checker for source files
    detect-secrets # scans for accidentally committed credentials
    markdownlint-cli2 # Markdown structure linter (lefthook pre-commit + flake check)
  ];
}
