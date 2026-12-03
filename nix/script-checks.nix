{
  pkgs,
  homeConfigurations,
  system,
}: let
  inherit (pkgs) lib;
  fs = lib.fileset;
  root = ../.;
  source = fileset: fs.toSource {inherit root fileset;};

  mkCheck = name: {
    script,
    interpreter,
    files ? [],
    tools ? [],
    env ? {},
    prepare ? "",
  }:
    pkgs.runCommand "dotfiles-${name}" ({
        src = source (fs.unions ([script] ++ files));
        nativeBuildInputs = tools;
      }
      // env) ''
      export HOME="$TMPDIR/home"
      mkdir -p "$HOME"
      cd "$src"
      ${prepare}
      set -o pipefail
      ${interpreter} scripts/${baseNameOf script} | tee "$out"
    '';

  bashTest = args: name:
    mkCheck name ({interpreter = "bash";} // args);
  nodeTest = args: name:
    mkCheck name ({
        interpreter = "node --test";
        tools = [pkgs.nodejs_26];
      }
      // args);
  pythonTest = args: name:
    mkCheck name ({
        interpreter = "python3";
        tools = [pkgs.python3];
      }
      // args);

  # These contracts scan a class of files for regressions in new files as well.
  moduleFiles =
    map (name: ../home/modules + "/${name}")
    (lib.filter (lib.hasSuffix ".nix") (lib.attrNames (builtins.readDir ../home/modules)));
  scannedTree = filter:
    fs.fromSource (lib.cleanSourceWith {
      src = root;
      inherit filter;
    });

  queueFiles = [
    ../scripts/lib/stable-shell-wrapper.mjs
    ../home/modules/agent-direnv.nix
    ../home/modules/shell.nix
    ../shell/bash/agent-direnv-prebuilt-apply.sh
    ../shell/bash/bashrc
    ../shell/bash/direnv-export.sh
    ../shell/bash/direnv-strip-snapshot.py
    ../shell/bash/noninteractive-path.sh
  ];
  profile =
    if system == "aarch64-linux"
    then "mikki-laptop"
    else "cc-se-sto-devbox-01";
  queueTools = with pkgs; [bash coreutils dash findutils gawk gnugrep gnused nodejs_26 python3 ripgrep util-linux zsh];
  direnvIntegrations = lib.genAttrs ["cc-se-sto-devbox-01" "cc-fr-lau-devbox-01" "mhugo"] (name: {
    inherit (homeConfigurations.${name}.config.programs.direnv) enableBashIntegration enableZshIntegration;
  });
  sccacheMatrix = lib.genAttrs ["cc-se-sto-devbox-01" "mikki-laptop" "mikki-bunker" "mhugo"] (name: let
    cfg = homeConfigurations.${name}.config.home;
  in {
    cargoConfig = cfg.file.".cargo/config.toml".text or null;
    sccachePackages =
      map (pkg: pkg.name)
      (lib.filter (pkg: (pkg.pname or (builtins.parseDrvName pkg.name).name) == "sccache") cfg.packages);
    wrapperVariables = lib.filter (name: builtins.elem name ["RUSTC_WRAPPER" "RUSTC_WORKSPACE_WRAPPER"] || lib.hasPrefix "SCCACHE_" name) (lib.attrNames cfg.sessionVariables);
  });
  hostTests = ["test-deployed-stable-shell.mjs" "test-infra-guard-drift.sh"];

  scriptChecks = lib.mapAttrs (name: make: make name) {
    test-ast-grep-shim = bashTest {
      script = ../scripts/test-ast-grep-shim.sh;
      env = {
        DOTFILES_ACTIVATION_PACKAGE = homeConfigurations.${profile}.activationPackage;
        DOTFILES_AST_GREP_TEST_PATH = lib.makeBinPath [pkgs.bash pkgs.coreutils pkgs.shadow];
      };
    };
    test-cargo-pgrx-wrapper = nodeTest {
      script = ../scripts/test-cargo-pgrx-wrapper.mjs;
      env.DOTFILES_TEST_BASH = lib.getExe' pkgs.bash "bash";
      files = [
        ../home/home.nix
        ../home/modules/cargo-pgrx.nix
        ../home/modules/cargo-pgrx-wrapper.sh
        ./script-checks.nix
      ];
    };
    test-checkout-sync = bashTest {
      script = ../scripts/test-checkout-sync.sh;
      files = [../scripts/checkout-sync];
      tools = [pkgs.git pkgs.python3];
      prepare = ''
        cp -R "$src" "$TMPDIR/source"
        cd "$TMPDIR/source"
        chmod u+w scripts/checkout-sync
        patchShebangs scripts/checkout-sync
      '';
    };
    test-codex-standalone = pythonTest {
      script = ../scripts/test-codex-standalone.py;
      files = [
        ../home/home.nix
        ../home/modules/activation.nix
        ../home/modules/ai-tools.nix
        ../home/modules/files.nix
        ../home/modules/shell.nix
      ];
    };
    test-detect-secrets-work-packet-filter = nodeTest {
      script = ../scripts/test-detect-secrets-work-packet-filter.mjs;
      files = [
        ../.secrets.baseline
        ../lefthook.yml
        ../scripts/detect-secrets-work-packet-filter.py
      ];
      tools = [pkgs.nodejs_26 pkgs.detect-secrets pkgs.git];
      env.SE_GIT_BIN = lib.getExe' pkgs.git "git";
      prepare = ''
        cp -R "$src" "$TMPDIR/source"
        cd "$TMPDIR/source"
        chmod u+w .
        mkdir -p docs/work
        git init -q
      '';
    };
    test-ergo-vcs = bashTest {
      script = ../scripts/test-ergo-vcs.sh;
      files = [
        (scannedTree (path: type:
          !(type == "directory" && builtins.elem (baseNameOf path) [".git" ".jj" "archive" "work"])
          && path != toString ../docs/adr/005-devshell-shell-variable-collisions.md
          && path != toString ../home/modules/repository-operator.nix))
      ];
    };
    test-flake-source = bashTest {
      script = ../scripts/test-flake-source.sh;
      files = [
        (fs.fileFilter (file: file.hasExt "nix") ./lib)
        ../scripts/lib/flake-source.sh
      ];
      tools = with pkgs; [git jujutsu nix];
      # Exercise real Nix store admission using a writable store inside the build.
      prepare = ''
        export NIX_REMOTE=local NIX_STORE_DIR="$TMPDIR/store"
        export NIX_STATE_DIR="$TMPDIR/nix-state" NIX_LOG_DIR="$TMPDIR/nix-log"
        export NIX_CONFIG='build-users-group ='
      '';
    };
    test-forgejo-token-sync = bashTest {
      script = ../scripts/test-forgejo-token-sync.sh;
      files = [../scripts/forgejo-token-sync];
      tools = [pkgs.jq];
      prepare = ''
        cp -R "$src" "$TMPDIR/source"
        cd "$TMPDIR/source"
        chmod u+w scripts/forgejo-token-sync
        patchShebangs scripts/forgejo-token-sync
      '';
    };
    test-git-credential-forgejo-bao = bashTest {
      script = ../scripts/test-git-credential-forgejo-bao.sh;
      files = [../scripts/git-credential-forgejo-bao];
      prepare = ''
        cp -R "$src" "$TMPDIR/source"
        cd "$TMPDIR/source"
        chmod u+w scripts/git-credential-forgejo-bao
        patchShebangs scripts/git-credential-forgejo-bao
      '';
    };
    test-hms-primary-checkout-guard = nodeTest {
      script = ../scripts/test-hms-primary-checkout-guard.mjs;
      files = [../home/modules/shell.nix];
      env.DOTFILES_TEST_BASH = lib.getExe' pkgs.bash "bash";
    };
    test-jcode-lane-settle-retirement = nodeTest {
      script = ../scripts/test-jcode-lane-settle-retirement.mjs;
      files = [../home/modules/activation.nix];
    };
    test-jcode-preferences = pythonTest {
      script = ../scripts/test-jcode-preferences.py;
      files = [
        ../config/jcode/shared-preferences.toml
        ../scripts/jcode-preferences
        ../secrets/api-keys.yaml
      ];
    };
    test-language-cache-layout = bashTest {
      script = ../scripts/test-language-cache-layout.sh;
      files = [../home/home.nix ../home/modules/activation.nix];
    };
    test-merge-authorized-keys = pythonTest {
      script = ../scripts/test-merge-authorized-keys.py;
      files = [../scripts/merge-authorized-keys];
    };
    test-nix-direnv-no-flake-input-gcroots = nodeTest {
      script = ../scripts/test-nix-direnv-no-flake-input-gcroots.mjs;
      files = [
        ../home/modules/shell.nix
        ../home/patches/nix-direnv-3.2.0-no-flake-input-gcroots.patch
        ../shell/bash/direnv-export.sh
      ];
    };
    test-nix-gate-script-coverage = bashTest {
      script = ../scripts/test-nix-gate-script-coverage.sh;
      # The reference scan resolves every relative path in home/, flake.nix and
      # config/direnv against the repository, so the targets must be present.
      files = [
        (scannedTree (path: type: !(type == "directory" && builtins.elem (baseNameOf path) [".git" ".jj" "archive" "work"])))
      ];
      env = {
        DOTFILES_TEST_SCRIPTS = lib.concatStringsSep "\n" (lib.filter (name: builtins.match "test-.+[.](sh|py|mjs)" name != null) (lib.attrNames (builtins.readDir ../scripts)));
        DOTFILES_TEST_CHECKS = lib.concatStringsSep "\n" (lib.attrNames scriptChecks);
        DOTFILES_HOST_TESTS = lib.concatStringsSep "\n" hostTests;
      };
    };
    test-nix-tooling = nodeTest {
      script = ../scripts/test-nix-tooling.mjs;
      files =
        [
          ../.envrc
          ../.nix/direnv.sh
          ../bootstrap/steps/20-home-manager.sh
          ../config/common/env.sh
          ../config/jcode/shared-preferences.toml
          ../config/jcode/swarm-prompt.md
          ../config/mise/config.toml
          ../flake.nix
          ../home/home.nix
          ../scripts/org2nix.sh
          ../scripts/repo-check.sh
          ../shell/bash/bashrc
          ../shell/bash/otel-env.sh
        ]
        ++ moduleFiles;
      tools = [pkgs.nodejs_26 pkgs.zsh];
    };
    test-opencode-config = nodeTest {
      script = ../scripts/test-opencode-config.mjs;
      files = [
        ../config/opencode/opencode.json
        ../home/modules/ai-tools.nix
        ../secrets/api-keys.yaml
      ];
    };
    test-purpose-backbone = pythonTest {
      script = ../scripts/test-purpose-backbone.py;
      files = [../config/jcode/swarm-prompt.md ../home/modules/jcode-providers.nix];
    };
    test-retired-infra-hosts = nodeTest {
      script = ../scripts/test-retired-infra-hosts.mjs;
      # rg searches all visible files outside the root archive.
      files = [
        (scannedTree (path: type:
          type
          != "symlink"
          && !(lib.hasPrefix "." (baseNameOf path))
          && path != "${toString root}/archive"))
      ];
      tools = [pkgs.nodejs_26 pkgs.ripgrep];
    };
    test-sccache-profile-scope = bashTest {
      script = ../scripts/test-sccache-profile-scope.sh;
      files = [../shell/bash/bashrc];
      tools = [pkgs.jq];
      env.DOTFILES_SCCACHE_MATRIX = builtins.toJSON sccacheMatrix;
    };
    test-sops-trace-guard = nodeTest {
      script = ../scripts/test-sops-trace-guard.mjs;
      files = [
        ../shell/bash/bashrc
        ../shell/bash/direnv-export.sh
        ../shell/bash/otel-env.sh
      ];
      tools = [pkgs.nodejs_26 pkgs.zsh];
    };
    test-ssh-bunker-windows = nodeTest {
      script = ../scripts/test-ssh-bunker-windows.mjs;
      files = [../config/ssh_config];
    };
    test-ssh-sto-core = nodeTest {
      script = ../scripts/test-ssh-sto-core.mjs;
      files = [../config/ssh_config];
    };
    test-stable-shell-path = nodeTest {
      script = ../scripts/test-stable-shell-path.mjs;
      interpreter = "node --test --test-concurrency=1";
      files =
        queueFiles
        ++ [
          ../flake.nix
          ../home/home.nix
          ../home/modules/stable-shell.nix
          ../nix/bootstrap.sh
          ../patches/direnv-instant-async-without-multiplexer.patch
          ../shell/bash/agent-cli-bin
          ../shell/bash/agent-cli-path.sh
          ../shell/bash/direnv-instant-guard.sh
        ];
      tools = queueTools ++ [homeConfigurations.${profile}.config.programs.direnv-instant.package];
      env = {
        DOTFILES_TEST_SH = lib.getExe' pkgs.dash "dash";
        DOTFILES_DIRENV_INTEGRATIONS = builtins.toJSON direnvIntegrations;
      };
    };
    test-tabby-terminal = nodeTest {
      script = ../scripts/test-tabby-terminal.mjs;
      files = [
        ../config/tabby/config.yaml
        ../home/home.nix
        ../home/modules/tabby.nix
        ../home/modules/wezterm.nix
      ];
    };
  };
in
  scriptChecks
  // {
    agent-direnv-queue = mkCheck "agent-direnv-queue" {
      script = ../scripts/test-stable-shell-path.mjs;
      files = queueFiles;
      tools = queueTools;
      env.DOTFILES_TEST_SH = lib.getExe' pkgs.dash "dash";
      prepare = "unset BASH_ENV ENV NIX_EVAL_QUEUE_STATE_DIR AGENT_DIRENV_SHELL_ENTRY";
      # Keep the existing queue-focused check alongside the full shell suite.
      interpreter = "node --test --test-name-pattern '^((ordinary non-interactive shells|a moved flake|a legacy nix-direnv fallback|managed BASH_ENV|fill runs direnv allow|prebuilt-only shell consumers).*)$'";
    };
    codex-instructions =
      pkgs.runCommand "codex-instructions-test" {
        src = source (fs.unions [
          ../config/claude/CLAUDE.md
          ../config/codex/AGENTS.md
          ../config/codex/developer-instructions.md
          ../home/modules/agent-instructions.nix
          ../home/modules/merge-codex-developer-instructions.py
          ../tests/test_codex_instructions.py
        ]);
        nativeBuildInputs = [(pkgs.python3.withPackages (ps: [ps.tomlkit]))];
      } ''
        PYTHONDONTWRITEBYTECODE=1 python "$src/tests/test_codex_instructions.py"
        touch "$out"
      '';
  }
