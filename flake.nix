# flake.nix — dotfiles entry point
#
# Purpose:
#   Single source of truth for the entire user environment. Profiles:
#
#   homeConfigurations."mikki-bunker"  — x86_64 WSL2 desktop
#   homeConfigurations."mikki-laptop"  — aarch64 laptop
#   homeConfigurations."cc-se-sto-devbox-01" — x86_64 fleet devbox
#   homeConfigurations."cc-fr-lau-devbox-01" — x86_64 fleet devbox
#   homeConfigurations."mhugo"         — generic x86_64 fallback
#
#   devShells.default  — lightweight shell for dotfiles maintenance.
#
{
  description = "mhugo dotfiles — home-manager + SOPS (multi-arch)";

  nixConfig = {
    extra-substituters = [
      "https://hydra.svc"
      "https://nix-community.cachix.org"
      "https://cache.numtide.com"
    ];
    extra-trusted-public-keys = [
      "hydra-cache-1:UcV4U/3FzNHzGdTvv22nEF4+j7MA9gCuzJxw1dkOgVs="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
    ];
    accept-flake-config = true;
    # No devbox-specific Nix settings here. The devbox host's daemon config
    # is owned by /srv/infra (GitOps owns the host):
    # hosts/cc-se-sto-devbox-01/etc/nixos/configuration.nix sets the remote
    # builder set, the per-builder pinned host keys, and the bounded
    # timeouts that govern them.
    #
    # An earlier revision of this block carried `connect-timeout = 30` and
    # blamed `fallback` for the 2026-11-16 build wedge. Both belong
    # elsewhere: `fallback` is the substitute-failure knob (Nix manual 2.24:
    # "if set to true, Nix will fall back to building from source if a binary
    # substitute fails"), and the daemon's `max-jobs = 0` is what disables
    # local builds. The actual cause was a stale SSH host key on a builder
    # that had been reinstalled.
  };

  inputs = {
    # Main nixpkgs for every home configuration: an exact nixos-26.11 rev
    # (no branch float, reproducible lock). It is no longer the same rev as
    # Engine's toolchain pin (nix/toolchains/versions.json `nixpkgs_rev`,
    # still nixos-26.05); the one place that must match Engine exactly, the
    # cc-se-sto-devbox-01 cargo proxies, uses nixpkgs-engine-rust below.
    nixpkgs.url = "github:NixOS/nixpkgs/ddb397fda8b255035d717e1d2b9170f57a8edfc7"; # nixos-26.11

    # Go from a pinned stable nixos-26.11 package set.
    nixpkgs-go = {
      url = "github:NixOS/nixpkgs/ddb397fda8b255035d717e1d2b9170f57a8edfc7"; # nixos-26.11
      flake = false;
    };

    # Rust for the cc-se-sto-devbox-01 cargo proxies (cargo-fmt, cargo-clippy,
    # clippy-driver): Engine's toolchain rev, exactly. Source of truth is
    # singularity-engine nix/toolchains/versions.json (`nixpkgs_rev` and
    # `languages.rust.attr`). clippy-driver must match the rustc Engine
    # builds with down to the patch release, so this does not follow the
    # dotfiles nixpkgs. Bump this URL and the attr in the toolchain block
    # below together with Engine.
    nixpkgs-engine-rust = {
      url = "github:NixOS/nixpkgs/2ced669bc364aaadc953d5891c0d3edb6f521a00"; # nixos-26.05, Engine rustPackages_1_100
      flake = false;
    };

    # Unstable provides selected tools that lag in nixos-26.05: mise and
    # ast-grep. Drop each override when the stable input meets its contract.
    # jujutsu is not on this input. A channel update must not move it.
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";

    # Exact jujutsu 0.47.1. nixos-26.05 still ships 0.41.0. This rev is the
    # nixpkgs commit whose pkgs/by-name/ju/jujutsu/package.nix sets
    # version = "0.47.1". Canonical source of truth for jj fleet-wide is
    # singularity-engine nix/toolchains/versions.json languages.jujutsu
    # (version + nixpkgs_rev). Bump the URL on purpose, in lockstep.
    nixpkgs-jujutsu = {
      url = "github:NixOS/nixpkgs/0af6f16619d7338e7cd7b6ef0e48e3c006d1d0ee";
      flake = false;
    };

    # direnv 2.38.2 (published 2026-10-10). nixos-26.05 ships 2.37.1 and the
    # nixpkgs-unstable pin (6510408d147d, 2026-10-10 01:01Z) predates the
    # 2.38.2 packaging later that day. This rev is the nixos-unstable channel
    # commit that packages 2.38.2. Bump the URL on purpose.
    nixpkgs-direnv = {
      url = "github:NixOS/nixpkgs/3ec636362e1816bc2f0888fa0fa2c69f1bc9e504";
      flake = false;
    };

    # crate2nix 0.15.0, for Rust crates built from their own Cargo.lock with
    # the upstream IFD helper (tools.nix `appliedCargoNix`). It is a
    # source-only input: the flake output `lib.tools` is exactly this file
    # called with pkgs.callPackage, and importing the source avoids locking
    # crate2nix's own dev inputs. Nothing is committed as a Cargo.nix.
    crate2nix = {
      url = "github:nix-community/crate2nix/7c33e664668faecf7655fa53861d7a80c9e464a2"; # 0.15.0
      flake = false;
    };

    # Home Manager release branch follows the matching nixpkgs release.
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # sops-nix: home-manager module that can decrypt SOPS secrets at
    # activation time and expose them as files/env vars. Wired into
    # extraSpecialArgs so home.nix can opt in when needed.
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # flake-utils: builds the devShell for all default systems without
    # copy-pasting the per-system boilerplate.
    flake-utils.url = "github:numtide/flake-utils";

    # llm-agents: daily-updated Nix packages for AI coding agents (codex,
    # gemini-cli, opencode, amp, goose-cli, cursor-agent, droid, …).
    # Intentionally NOT following our nixpkgs — cache hits depend on the exact
    # store paths numtide built; overriding nixpkgs invalidates all of them.
    llm-agents.url = "github:numtide/llm-agents.nix";

    # singularity-engine: consumed ONLY for the repository-operator ELF
    # (`packages.ergo`), re-exported below as `packages.<system>.ergo`. One
    # derivation, built once in Engine; installed by Home Manager as
    # `~/.local/bin/ergo` on hosts without repo direnv, while the fleet devbox
    # takes its per-repository pin from direnv. No launcher in between. Do NOT use this input
    # for anything else —
    # evaluation cost and lock churn stay bounded to the operator. Follows
    # Engine's `release` ref (Engine pins its release there), so a lock
    # refresh takes the latest ergo.
    singularity-engine = {
      url = "git+ssh://git@git.centralcloud.net:2222/singularity/singularity-engine?ref=release";
    };

    # ninerouter: the 9router gateway fork (upstream decolua/9router plus the
    # local Ollama Cloud, MiniMax, subscription and tunnel fixes), consumed
    # only for its standalone package (`packages.x86_64-linux.default`, Hydra
    # job `gateway`). Home Manager runs it as 9router.service on
    # cc-fr-lau-devbox-01. Pinned to the head of
    # sync/upstream-v0.6.3-fix-merge-20261218 at 86321466 (adds Responses
    # finish_reason and terminal-status mapping, the Muse usage window and
    # weekly quota, full-key usage groups with proxy redaction, the disjoint
    # muse-cli workspace, HMAC usage buckets, and Muse thinking tiers;
    # 2026-12-20).
    # Intentionally NOT following our nixpkgs: the fork's fixed-output Bun
    # dependency hash is computed with the fork's own pinned bun, and moving
    # nixpkgs under it could change that output.
    ninerouter.url = "github:mikkihugo/9router/86321466a7c1952af73edc9b28f64374df769393";

    # nix-direnv-gc: prunes stale nix-direnv gc roots. Installed on
    # cc-fr-lau-devbox-01 for infra's nix-gc-sweep.service
    # (home/modules/nix-direnv-gc.nix). The repo ships no lock of its own.
    nix-direnv-gc = {
      url = "git+ssh://git@git.centralcloud.net:2222/mhugo/nix-direnv-gc.git";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    nixpkgs,
    nixpkgs-go,
    nixpkgs-engine-rust,
    nixpkgs-unstable,
    nixpkgs-jujutsu,
    nixpkgs-direnv,
    crate2nix,
    home-manager,
    sops-nix,
    flake-utils,
    llm-agents,
    singularity-engine,
    ninerouter,
    nix-direnv-gc,
    ...
  }: let
    # Semantic release asserted independently of the nixpkgs source revision.
    jujutsuVersion = "0.47.1";

    # direnv export-shell guard, vendored from centralcloud/infra
    # (hosts/_shared/direnv-export-shell-guard.nix). Vendored rather than
    # taken as a flake input on purpose: a `path:/srv/infra` input makes every
    # dotfiles build evaluate infra's whole flake and copy its 253k-file tree
    # into the store, so an in-flight edit in another repo blocked
    # publication here. scripts/test-infra-guard-drift.sh keeps the copy
    # honest; re-vendor from infra when that check fails.
    direnvExportShellGuard = ./config/direnv/direnv-export-shell-guard.nix;

    lib = import ./nix/lib/source-lib.nix nixpkgs.lib;
    # Extend each package set's own lib. Home Manager takes pkgs.lib and adds
    # lib.hm on top, so lib must not be passed through specialArgs (that
    # would replace Home Manager's extended lib and drop lib.hm).
    sourceOverlay = _final: prev: {lib = import ./nix/lib/source-lib.nix prev.lib;};
    specialArgs = {
      inherit sops-nix llm-agents crate2nix;
    };

    # Single nixpkgs per system, shared across the outputs below. Re-using
    # this binding instead of re-importing inside the `formatter` and
    # `checks` blocks keeps the closure shareable (substituters cache the
    # same store path for the same args) and avoids the per-system evaluation
    # cost of two `import nixpkgs` calls.
    pkgsFor = system:
      import nixpkgs {
        inherit system;
        config.allowUnfree = true;
        overlays = [sourceOverlay];
      };

    # Add a host only once it can substitute the Engine Hydra job
    # fabrics-tools-services-purpose-tool-default.
    purposeToolHosts = [];

    # Single home.nix works on all arches. targetSystem is passed as
    # specialArgs so imports can branch without referencing pkgs.
    mkHome = sys: hostname: let
      pkgs = import nixpkgs {
        system = sys;
        config.allowUnfree = true;
        overlays = [
          sourceOverlay
          # jujutsu 0.47.1 comes from the exact nixpkgs-jujutsu input.
          # 26.05 still ships 0.41.0. Do not take it from nixpkgs-unstable.
          #
          # mise 2026.10.3: pull from nixpkgs-unstable for newer version
          # (26.05 has 2026.5.12, unstable has 2026.10.3)
          #
          # ripgrep 15.2.0: pull from nixpkgs-unstable for the .jj VCS
          # detection + gitignore-across-dirs fixes (#3212/#3320/#3376).
          # 26.05 has 15.1.0, where cwd-based rg inside jj lanes
          # intermittently returns exit 1 / zero results (verified on
          # cc-se-sto-devbox-01 2026-10-27, reproducible 10/10).
          #
          # direnv 2.38.2 + export-shell guard (AIP-193-style CLI errors).
          (import ./flake/overlay.nix {
            inherit direnvExportShellGuard nixpkgs-direnv;
            system = sys;
          })
          (_final: prev: {
            ast-grep = nixpkgs-unstable.legacyPackages.${sys}.ast-grep;
            # weave (entity-level merge driver, `jj resolve --tool weave`) is not
            # in the pinned nixpkgs; unstable carries 0.5.4 with the libgit2
            # build fix (nixpkgs #585655).
            inherit (nixpkgs-unstable.legacyPackages.${sys}) weave;
            inherit (nixpkgs-unstable.legacyPackages.${sys}) ripgrep;
            # git 2.56.0 for the user only (programs.git.package). Replacing
            # `git` itself rebuilds everything that depends on it, none of which
            # is in a binary cache.
            git-latest = nixpkgs-unstable.legacyPackages.${sys}.git;
            inherit (import nixpkgs-jujutsu {system = sys;}) jujutsu;
            inherit (nixpkgs-unstable.legacyPackages.${sys}) mise;
            # vultr-cli 3.11.0: from nixpkgs-unstable so the Nix build serves
            # the same version mise served (3.11.0; nixos-26.05 ships 3.10.0).
            # The vultr-cli-pin check below fails loudly if this input moves.
            # cntb is NOT a nix package here anymore: it is a manual pinned
            # binary at ~/.local/share/cntb/cntb, driven through the
            # ~/.local/bin/cntb -> cntb-bao shim (OpenBao credentials).
            vultr-cli = nixpkgs-unstable.legacyPackages.${sys}."vultr-cli";
            nix-index = prev.nix-index.overrideAttrs (old: {
              buildCommand =
                old.buildCommand
                + ''
                  command_not_found=$out/etc/profile.d/command-not-found.sh
                  command_not_found_source=$(readlink -f "$command_not_found")
                  rm -f "$command_not_found"
                  cp "$command_not_found_source" "$command_not_found"
                  chmod u+w "$command_not_found"
                  substituteInPlace "$command_not_found" \
                    --replace-fail "nix profile install" "nix profile add"
                '';
            });
          })
        ];
      };
      toolchain =
        (import ./home/lib/toolchain.nix pkgs)
        // (
          if hostname == "cc-se-sto-devbox-01"
          then {
            go = (import nixpkgs-go {system = sys;}).go_1_27;
            engineRustPackages = (import nixpkgs-engine-rust {system = sys;}).rustPackages_1_100;
          }
          else {}
        );
      home = home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        extraSpecialArgs =
          specialArgs
          // {
            targetSystem = sys;
            ergo = singularity-engine.packages.${sys}.ergo;
            # Only x86_64-linux is packaged; 9router.nix asserts it on the devbox.
            ninerouter = ninerouter.packages.${sys}.default or null;
            nixDirenvGc = nix-direnv-gc.packages.${sys}.default;
            purposeTool =
              if builtins.elem hostname purposeToolHosts
              then singularity-engine.packages.${sys}.fabrics-tools-services-purpose-tool-default
              else null;
            # builtins.path copies only the skills subtree. Interpolating the input
            # path directly kept the whole Engine source tree (about 390 MiB) in
            # every closure through its string context.
            purposeSkills = builtins.path {
              path = singularity-engine + "/fabrics/tools/services/purpose-tool/skills";
              name = "purpose-tool-skills";
            };
            inherit hostname toolchain;
          };
        modules = [
          ./home/home.nix
        ];
      };
      # Exercise the generated configuration in the same tmux package shipped
      # to this profile. Both Hydra activation jobs depend on this check.
      tmuxConfigurationCheck =
        pkgs.runCommand "tmux-configuration-${hostname}" {
          nativeBuildInputs = [pkgs.tmux];
          configuration = pkgs.writeText "tmux.conf" home.config.xdg.configFile."tmux/tmux.conf".text;
        } ''
          export HOME="$TMPDIR/home" TMUX_TMPDIR="$TMPDIR" TERM=xterm-256color
          mkdir -p "$HOME"
          tmux -L configuration-check -f /dev/null new-session -d -s configuration-check '${pkgs.coreutils}/bin/sleep 60'
          trap 'tmux -L configuration-check kill-server || true' EXIT
          default_format=$(tmux -L configuration-check show-options -sv extended-keys-format)
          tmux -L configuration-check source-file "$configuration"
          test "$(tmux -L configuration-check show-options -gv extended-keys)" = on
          test "$(tmux -L configuration-check show-options -sv extended-keys-format)" = "$default_format"
          terminal_features=$(tmux -L configuration-check show-options -sv terminal-features)
          case "$terminal_features" in
            *ms-terminal:RGB:hyperlinks:usstyle:clipboard:extkeys*) ;;
            *) echo "Windows Terminal extended-key features missing" >&2; exit 1 ;;
          esac
          terminal_overrides=$(tmux -L configuration-check show-options -sv terminal-overrides)
          case "$terminal_overrides" in
            *ms-terminal:*) echo "Windows Terminal must use default key negotiation" >&2; exit 1 ;;
          esac
          touch "$out"
        '';
    in
      home
      // {
        inherit tmuxConfigurationCheck;
        # Home Manager upstream still emits the deprecated Nix 2.34 alias.
        # Patch only the generated activation entrypoint until upstream #9598
        # replaces `profile install` with `profile add`.
        activationPackage = home.activationPackage.overrideAttrs (old: {
          buildCommand =
            old.buildCommand
            + ''
              test -e ${tmuxConfigurationCheck}
              substituteInPlace $out/activate \
                --replace-fail "profile install" "profile add"
            '';
        });
      };
  in
    rec {
      homeConfigurations = {
        # mikki-bunker: x86_64 WSL2 desktop.
        "mikki-bunker" = mkHome "x86_64-linux" "mikki-bunker";
        # mikki-laptop: aarch64 portable machine.
        "mikki-laptop" = mkHome "aarch64-linux" "mikki-laptop";
        # CentralCloud development host: x86_64 without the bunker GPU role.
        "cc-se-sto-devbox-01" = mkHome "x86_64-linux" "cc-se-sto-devbox-01";
        "cc-fr-lau-devbox-01" = mkHome "x86_64-linux" "cc-fr-lau-devbox-01";
        # Generic username fallback. Named machines use their explicit profile,
        # so pure evaluation never depends on evaluator state and an unknown
        # host cannot accidentally enable the bunker GPU role.
        "mhugo" = mkHome "x86_64-linux" "";
      };

      # Hydra flake project (fleet build fabric): main-push eval builds the devbox
      # activation closure into the binary cache so repo-check can substitute.
      hydraJobs = lib.genAttrs ["x86_64-linux"] (system: {
        checks = checks.${system};
        homeConfigurations-cc-se-sto-devbox-01-activationPackage =
          homeConfigurations."cc-se-sto-devbox-01".activationPackage;
        homeConfigurations-cc-fr-lau-devbox-01-activationPackage =
          homeConfigurations."cc-fr-lau-devbox-01".activationPackage;
        # WSL workstation: its max-jobs = 0 user config builds nothing locally,
        # so hms there substitutes this closure from the fleet cache.
        homeConfigurations-mikki-bunker-activationPackage =
          homeConfigurations."mikki-bunker".activationPackage;
      });

      # `nix fmt` runs alejandra on every .nix file in the repo.
      formatter =
        lib.genAttrs ["x86_64-linux" "aarch64-linux"]
        (sys: (pkgsFor sys).alejandra);

      # `nix flake check` runs the same lint chain the pre-commit hook
      # enforces. Canonical Nix shape: each check is a NAMED derivation
      # under `checks.<system>` (not a single derivation per system;
      # that's the schema trap because an unnamed `checks.<sys> =
      # derivation;` is read as a derivation whose `.outPath` is then
      # checked as if it were itself a derivation).
      checks =
        lib.genAttrs ["x86_64-linux" "aarch64-linux"]
        (sys: let
          pkgs = pkgsFor sys;
        in
          {
            tmux-configuration = (mkHome sys "").tmuxConfigurationCheck;
            home-warnings = let
              homes = lib.filterAttrs (_: home: home.pkgs.stdenv.hostPlatform.system == sys) homeConfigurations;
              warnings = lib.concatLists (lib.mapAttrsToList (name: home:
                map (warning: "${name}: ${warning}") home.config.warnings)
              homes);
            in
              pkgs.runCommand "home-warnings-${sys}" {} ''
                ${lib.optionalString (warnings != []) ''
                  printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep "\n" warnings)} >&2
                  exit 1
                ''}
                touch "$out"
              '';
            direnv-source-pool = import ./nix/lib/source-pool-audit.nix {inherit pkgs;};
            agent-direnv-queue =
              pkgs.runCommand "dotfiles-agent-direnv-queue" {
                nativeBuildInputs = with pkgs; [bash coreutils findutils gawk gnugrep gnused nodejs_26 python3 ripgrep util-linux zsh];
              } ''
                cd ${./.}
                unset BASH_ENV ENV NIX_EVAL_QUEUE_STATE_DIR AGENT_DIRENV_SHELL_ENTRY
                pattern='^((ordinary non-interactive shells|a moved flake|a legacy nix-direnv fallback|managed BASH_ENV|fill runs direnv allow|prebuilt-only shell consumers).*)$'
                set -o pipefail
                node --test --test-name-pattern "$pattern" scripts/test-stable-shell-path.mjs | tee "$out"
                bash scripts/test-agent-direnv-managed-enter.sh | tee -a "$out"
              '';
            lau-home-profile = let
              home = homeConfigurations."cc-fr-lau-devbox-01".config;
              hostnamectl = pkgs.writeShellScriptBin "hostnamectl" ''
                echo cc-fr-lau-devbox-01
              '';
            in
              assert home.home.username == "mhugo";
              assert !home.programs.direnv.enable;
              assert !(home.home.file ? ".config/nix/nix.conf");
                pkgs.runCommand "lau-home-profile" {nativeBuildInputs = [hostnamectl pkgs.bash];} ''
                  test "$(bash ${./scripts/current-home-profile})" = cc-fr-lau-devbox-01
                  touch "$out"
                '';
            codex-instructions =
              pkgs.runCommand "codex-instructions-test" {
                nativeBuildInputs = [(pkgs.python3.withPackages (ps: [ps.tomlkit]))];
              } ''
                cp -r ${./.} source
                chmod -R u+w source
                python source/tests/test_codex_instructions.py
                touch "$out"
              '';
            # Factory droid roles: every droid must name a model id that
            # exists, must be linked by home/modules/files.nix, and must carry
            # the shared Coordination rules. A droid pointing at an undefined
            # id does not error; Droid falls back to the default model.
            factory-droid-roles =
              pkgs.runCommand "factory-droid-roles-test" {
                nativeBuildInputs = [pkgs.python3];
              } ''
                cp -r ${./.} source
                chmod -R u+w source
                python source/tests/test_factory_droid_roles.py
                touch "$out"
              '';
            shared-agent-board =
              pkgs.runCommand "shared-agent-board-test" {
                nativeBuildInputs = [pkgs.python3];
              } ''
                cp -r ${./.} source
                chmod -R u+w source
                python source/tests/test_shared_agent_board.py
                touch "$out"
              '';
            format =
              pkgs.runCommand "dotfiles-format-check-${sys}" {
                src = lib.cleanSource ./.;
                buildInputs = [pkgs.alejandra];
              } ''
                cd "$src"
                alejandra --check .
                touch $out
              '';
            # Markdown structure: the same markdownlint-cli2 the lefthook
            # pre-commit hook runs, over every tracked Markdown file. The
            # rule set lives in .markdownlint-cli2.jsonc (root) and
            # config/.markdownlint.jsonc (instruction fragments).
            markdownlint =
              pkgs.runCommand "dotfiles-markdownlint-check-${sys}" {
                src = lib.cleanSource ./.;
                buildInputs = [pkgs.markdownlint-cli2];
              } ''
                cd "$src"
                markdownlint-cli2 "**/*.md"
                touch $out
              '';
            # The retired singularity-engine abbreviation must not come back;
            # cc-se-sto-* (site code) is allowed.
            retired-engine-prefix =
              pkgs.runCommand "dotfiles-retired-engine-prefix-${sys}" {
                src = lib.cleanSource ./.;
                nativeBuildInputs = with pkgs; [bash coreutils findutils gnugrep gnused];
              } ''
                bash ${./scripts/check-retired-engine-prefix.sh} "$src"
                touch $out
              '';
            statix-check =
              pkgs.runCommand "dotfiles-statix-check-${sys}" {
                src = lib.cleanSource ./.;
                buildInputs = [pkgs.statix];
              } ''
                cd "$src"
                statix check .
                touch $out
              '';
            deadnix-check =
              pkgs.runCommand "dotfiles-deadnix-check-${sys}" {
                src = lib.cleanSource ./.;
                buildInputs = [pkgs.deadnix];
              } ''
                cd "$src"
                # 1.3 dropped --no-unused/--error. --fail matches lefthook.
                deadnix --fail .
                touch $out
              '';
            jujutsu-pin = let
              pinned = import nixpkgs-jujutsu {system = sys;};
            in
              pkgs.runCommand "dotfiles-jujutsu-pin-${sys}" {
                inherit (pinned.jujutsu) version;
              } ''
                test "$version" = ${jujutsuVersion}
                printf '%s\n' "$version" > "$out"
              '';
            vultr-cli-pin =
              pkgs.runCommand "dotfiles-vultr-cli-pin-${sys}" {
                inherit (nixpkgs-unstable.legacyPackages.${sys}."vultr-cli") version;
              } ''
                test "$version" = 3.11.0
                printf '%s\n' "$version" > "$out"
              '';
          }
          // lib.optionalAttrs (sys == "x86_64-linux") {
            agent-skill-ownership = let
              synced = homeConfigurations."cc-fr-lau-devbox-01".config;
              unsynced = homeConfigurations."mikki-bunker".config;
              linked = config: name: config.home.file ? ".agents/skills/${name}";
              preflighted = config: name:
                lib.hasInfix ''check_skill_directory "$HOME/.agents/skills/${name}"''
                config.home.activation.checkAgentInstructionPaths.data;
              tests = {
                test_skill_links_when_host_syncs_purpose_skills_excludes_them =
                  !(linked synced "purpose-first") && !(linked synced "using-skills");
                test_skill_preflight_when_host_syncs_purpose_skills_skips_them =
                  !(preflighted synced "purpose-first") && !(preflighted synced "using-skills");
                test_skill_links_when_host_syncs_purpose_skills_leaves_repair_learning_to_sync =
                  !(linked synced "repair-learning") && !(preflighted synced "repair-learning");
                test_skill_links_when_host_has_no_sync_includes_purpose_skills =
                  lib.all (name: linked unsynced name && preflighted unsynced name)
                  ["purpose-first" "using-skills" "repair-learning"];
              };
              failures = lib.attrNames (lib.filterAttrs (_: passed: !passed) tests);
            in
              pkgs.runCommand "agent-skill-ownership-${sys}" {} ''
                ${lib.optionalString (failures != []) ''
                  printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep "\n" failures)} >&2
                  exit 1
                ''}
                touch "$out"
              '';
            nix-direnv-gc-path = let
              file = homeConfigurations."cc-fr-lau-devbox-01".config.home.file;
              entry = file.".local/bin/nix-direnv-gc" or null;
              expected = lib.getExe nix-direnv-gc.packages.${sys}.default;
              tests = {
                test_nix_direnv_gc_when_lau_links_the_pinned_binary =
                  entry != null && "${entry.source}" == expected;
                test_nix_direnv_gc_when_lau_replaces_a_hand_made_link =
                  entry != null && entry.force;
                test_nix_direnv_gc_when_other_host_is_not_installed =
                  !(homeConfigurations."mikki-bunker".config.home.file ? ".local/bin/nix-direnv-gc");
              };
              failures = lib.attrNames (lib.filterAttrs (_: passed: !passed) tests);
            in
              pkgs.runCommand "nix-direnv-gc-path-${sys}" {} ''
                ${lib.optionalString (failures != []) ''
                  printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep "\n" failures)} >&2
                  exit 1
                ''}
                touch "$out"
              '';
            session-path = let
              sessionPath = homeConfigurations."cc-fr-lau-devbox-01".config.home.sessionPath;
              expected = [
                "$HOME/bin"
                "$HOME/${(import ./home/lib/agent-cli.nix).bin}"
                "$HOME/.local/bin"
                "$HOME/.npm-global/bin"
                "$HOME/.amp/bin"
                "$HOME/.nix-profile/bin"
                "$HOME/.local/share/pnpm/bin"
                "$HOME/.minimax-code/bin"
                "$HOME/.local/share/mise/shims"
              ];
              tests = {
                test_session_path_when_lau_contains_expected_entries = lib.all (entry: builtins.elem entry sessionPath) expected;
                test_session_path_when_lau_excludes_kimi_code_bin = !(builtins.elem "$HOME/.kimi-code/bin" sessionPath);
              };
              failures = lib.attrNames (lib.filterAttrs (_: passed: !passed) tests);
            in
              pkgs.runCommand "session-path-${sys}" {} ''
                ${lib.optionalString (failures != []) ''
                  printf '%s\n' ${lib.escapeShellArg (lib.concatStringsSep "\n" failures)} >&2
                  exit 1
                ''}
                touch "$out"
              '';
            agent-cli-path =
              pkgs.runCommand "agent-cli-path-test" {
                nativeBuildInputs = [pkgs.python3 pkgs.bash pkgs.coreutils pkgs.gnused pkgs.gnugrep];
                AGENT_CLI_TEST_GENERATION = homeConfigurations."cc-se-sto-devbox-01".activationPackage;
                AGENT_CLI_TEST_SERVICE_GENERATION = homeConfigurations."cc-se-sto-devbox-01".activationPackage;
                AGENT_CLI_TEST_MISE = "${homeConfigurations."cc-se-sto-devbox-01".activationPackage}/home-path/bin/mise";
                AGENT_CLI_TEST_BASH = "${pkgs.bash}/bin/bash";
                AGENT_CLI_TEST_PATH = nixpkgs.lib.makeBinPath [pkgs.bash pkgs.coreutils pkgs.gnused pkgs.gnugrep];
              } ''
                python ${./.}/tests/test_agent_cli_path.py
                touch "$out"
              '';
          });
    }
    // flake-utils.lib.eachDefaultSystem (sys: let
      # Re-use the shared `pkgsFor` binding so this block's derivations
      # are path-equal to the `formatter` / `checks` ones above. Without
      # this, each system would have two nixpkgs instances differing only
      # by file id, which breaks `nix path-info --requisites` deduplication
      # for any consumer of multiple outputs.
      maintenance-pkgs = pkgsFor sys;
    in {
      # Bootstrap runner from the same locked Home Manager input used to build
      # the profiles. `nix run path:.#home-manager -- switch ...` therefore
      # cannot drift to a mutable Home Manager branch.
      packages = {
        home-manager = home-manager.packages.${sys}.home-manager;

        # Engine's repository operator `ergo`, re-exported as-is under the
        # standard packages.<system> shape so `nix build .#ergo` resolves it
        # in one evaluation. Home Manager installs it as `~/.local/bin/ergo`
        # on hosts without repo direnv; on cc-fr-lau-devbox-01 direnv supplies
        # each repository's locked ergo.
        ergo = singularity-engine.packages.${sys}.ergo;
      };

      # `nix develop` — for editing secrets and running dotfiles linters.
      # Not the daily shell (home-manager provides that); this shell is
      # only needed when working on the dotfiles repo itself.
      devShells.default = maintenance-pkgs.mkShell {
        packages = with maintenance-pkgs; [
          go_1_27 # Engine contract (versions.json languages.go.attr)
          cargo # build and validate local Rust tools
          nodejs_26 # run Node contract tests from the canonical repo check
          python314 # Engine contract (versions.json languages.python.attr)
          nix-fast-build # parallel activation evaluation/build for `repo check`
          gnumake # native builds in the maintenance shell
          pkg-config # native dependency discovery for rust crates when needed
          sops # encrypt/decrypt secrets/api-keys.yaml
          age # age key generation and encryption backend
          ssh-to-age # derive age public key from SSH ed25519 key
          shellcheck # lint shell scripts
          shfmt # format shell scripts
          markdownlint-cli2 # Markdown structure linter (same gate as the flake check)
        ];

        shellHook = ''
          export DOTFILES_ROOT="$(pwd -P)"
          export PATH="$DOTFILES_ROOT/bin:$PATH"
          # Contract tests scope this immutable Git path to child processes
          # that need native Git while keeping the agent-facing facade intact.
          export ENGINE_GIT_BIN="${maintenance-pkgs.git}/bin/git"
          export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt"
          mkdir -p "$(dirname "$SOPS_AGE_KEY_FILE")"

          echo "dotfiles maintenance shell (${sys})"
          echo "  secrets-view  — decrypt and print api-keys.yaml"
          echo "  secrets-edit  — open api-keys.yaml in \$EDITOR via sops"
          echo "  age-keygen    — print age pubkey derived from SSH key"

          # Convenience aliases for the secrets workflow.
          # sops set/unset must be used for in-place edits (never redirect stdout
          # back to the same file — sops overwrites it atomically).
          alias age-keygen="ssh-to-age -i ~/.ssh/id_ed25519.pub"
          alias secrets-edit="sops secrets/api-keys.yaml"
          alias secrets-view="sops -d secrets/api-keys.yaml"
        '';
      };
    });
}
