# home/modules/ai-tools.nix — AI coding CLI tools
#
# Major AI CLIs are installed globally by mise where mise has a registry or
# backend entry. Home Manager keeps only wrappers that inject SOPS secrets and
# Nix-only tools that mise cannot currently manage.
#
# Tools that need API keys are wrapped with a shell script that reads the
# decrypted SOPS secret at invocation time — never hardcoded.
#
# Keys expected in secrets/api-keys.yaml (SOPS):
#   openrouter/api_key → kv/openrouter:api_key
#   amp/token          → kv/amp:token
#
# Tools managed by mise (see config/mise/config.toml) rely on the SOPS secret
# loader in shell/bash/bashrc for API keys. Wrappers below are only for tools
# that need key injection where the SOPS loader is not available.
{
  config,
  hostname ? "",
  lib,
  pkgs,
  toolchain,
  llm-agents,
  ...
}: let
  sopsSecrets = config.sops.secrets;
  llm-pkgs = llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
  # OpenCode 2.x is managed by pnpm (`pnpm add -g @opencode/cli`), not by Nix.
  # The in-tree derivation at home/modules/opencode-2 was removed: OpenCode's
  # `Service.method()` install detector recognises only curl/npm/pnpm/bun/yarn/
  # vp/brew/winget layouts, so a Nix store binary left `opencode upgrade`
  # failing with "Could not detect the installation method."
  # The swarm devbox CLI launcher is jcode's install_release wrapper
  # (~/.local/bin/jcode -> ~/.jcode/builds/current/jcode). Do not force-shadow
  # it with the laptop allowlist wrapper, which isolates JCODE_RUNTIME_DIR and
  # would detach PATH `jcode` from castle.
  isSwarmDevbox = lib.toLower hostname == "cc-se-sto-devbox-01";

  # Prefer in-cluster Service (https then http on .svc), then public edge.
  # Note: llm-gateway.svc currently answers on http; https probe fails fast.
  # `edge_token` is already set (and checked non-empty) by the caller.
  gatewayUrlResolver = binName: ''
    gateway_url=""
    for candidate in \
      "https://llm-gateway.svc" \
      "http://llm-gateway.svc" \
      "https://llm-gateway.centralcloud.com"; do
      if curl -skS --max-time 2 -H "authorization: Bearer $edge_token" \
          "$candidate/v1/models" >/dev/null 2>&1; then
        gateway_url="$candidate"
        break
      fi
    done
    if [ -z "$gateway_url" ]; then
      echo "${binName}: gateway not reachable (tried llm-gateway.svc https/http and llm-gateway.centralcloud.com)" >&2
      exit 1
    fi
  '';

  # One client process gets one inherited repository-workspace owner. Tool
  # subprocesses keep this identity; hostnames and transient child PIDs never
  # become lease owners. The same ID is attached to OTLP resource attributes.
  clientSessionIdentity = client: ''
    if [ -z "''${REPOSITORY_OPERATOR_WORKSPACE_OWNER:-}" ]; then
      client_session_id="$(${pkgs.coreutils}/bin/tr -d '\n' < /proc/sys/kernel/random/uuid)"
      export REPOSITORY_OPERATOR_WORKSPACE_OWNER="${client}:$client_session_id"
    else
      client_session_id="''${REPOSITORY_OPERATOR_WORKSPACE_OWNER#*:}"
    fi
    export OTEL_RESOURCE_ATTRIBUTES="''${OTEL_RESOURCE_ATTRIBUTES:+$OTEL_RESOURCE_ATTRIBUTES,}agent.client=${client},agent.session.id=$client_session_id"
  '';

  # ampWrapper disabled until `amp` section exists in secrets/api-keys.yaml.
  # When ready, re-enable + add the amp_token sops.secrets block below.

  agentCli = import ../lib/agent-cli.nix;
  miseConfig = builtins.fromTOML (builtins.readFile ../../config/mise/config.toml);
  # Resolve the selected global install directly. An existing shim can be
  # stale, and mise may select a legacy PATH executable when offline.
  resolveAgentCli = tool: ''
    mise_bin="$HOME/.local/bin/mise"
    [ -x "$mise_bin" ] || mise_bin="${pkgs.mise}/bin/mise"
    agent_data="''${MISE_DATA_DIR:-''${XDG_DATA_HOME:-$HOME/.local/share}/mise}"
    agent_bin="$(cd "$HOME" && MISE_OFFLINE=1 MISE_AUTO_INSTALL=0 \
      ${pkgs.coreutils}/bin/timeout -k 1 2 "$mise_bin" which ${tool} 2>/dev/null)" || agent_bin=
    case "$agent_bin" in
      "$agent_data"/installs/*)
        # Resolve the version directory before the launch check. A parallel
        # upgrade may move mise's latest symlink, but keeps older versions.
        if agent_dir="$("${pkgs.coreutils}/bin/realpath" -e -- "''${agent_bin%/*}")"; then
          agent_bin="$agent_dir/''${agent_bin##*/}"
          [ -f "$agent_bin" ] && [ -x "$agent_bin" ] || agent_bin=
        else
          agent_bin=
        fi
        ;;
      *) agent_bin= ;;
    esac
  '';

  # Service and Cursor entrypoints can run without an interactive shell.
  checkAgentLaunch = ''
    case ":$PATH:" in
      *":${toolchain.nodejs_26}/bin:"*) ;;
      *) export PATH="$PATH:${toolchain.nodejs_26}/bin" ;;
    esac
    agent_launches() {
      [ -f "$1" ] && [ -x "$1" ] && [ ! "$1" -ef "$0" ] &&
        ${pkgs.coreutils}/bin/timeout -k 1 5 "$1" --version >/dev/null 2>&1
    }
    agent_checked_bin="$agent_bin"
    if ! agent_launches "$agent_bin"; then
      agent_bin=
    fi
  '';

  # Upgrade retains concrete version directories. Ignore moving aliases and
  # try the newest launchable install of the same backend before legacy paths.
  useRetainedAgent = installName: candidates: ''
    if [ -z "$agent_bin" ]; then
      while IFS= read -r -d "" version_dir; do
        [ -d "$version_dir" ] && [ ! -L "$version_dir" ] || continue
        for candidate in ${lib.concatStringsSep " " candidates}; do
          [ ! "$candidate" -ef "$agent_checked_bin" ] || continue
          if agent_launches "$candidate"; then
            agent_bin="$candidate"
            break 2
          fi
        done
      done < <(
        printf '%s\0' "$agent_data/installs/${installName}/"* |
          LC_ALL=C ${pkgs.coreutils}/bin/sort -zVr
      )
    fi
  '';

  useAgentCandidates = check: candidates: ''
    if [ -z "$agent_bin" ]; then
      for candidate in ${lib.concatStringsSep " " candidates}; do
        if ${check}; then
          agent_bin="$candidate"
          break
        fi
      done
    fi
  '';

  useLegacyAgent = useAgentCandidates ''[ -f "$candidate" ] && [ -x "$candidate" ] && [ ! "$candidate" -ef "$0" ]'';
  useLaunchableAgent = useAgentCandidates ''agent_launches "$candidate"'';

  execAgentCli = tool: ''
    if [ -z "$agent_bin" ]; then
      echo "${tool}: no usable mise install or legacy executable" >&2
      exit 127
    fi
    exec "$agent_bin" "$@"
  '';

  simpleAgentEntrypoint = tool:
    pkgs.writeShellScript tool ''
      ${resolveAgentCli tool}
      ${useLegacyAgent [
        ''"$HOME/.local/bin/${tool}"''
        ''"$HOME/.npm-global/bin/${tool}"''
        ''"$HOME/.nix-profile/bin/${tool}"''
      ]}
      ${execAgentCli tool}
    '';

  kimiNode = pkgs.writeShellScriptBin "node" ''
    export PATH="$KIMI_CALLER_PATH"
    unset KIMI_CALLER_PATH
    exec ${toolchain.nodejs_26}/bin/node "$@"
  '';

  kimiEntrypoint = pkgs.writeShellScript "kimi" ''
    ${resolveAgentCli "kimi"}
    # Preserve the native wrapper environment for bare and managed Kimi.
    set +x
    source ${../../config/kimi-code/init-otel.sh}
    if [ -z "''${LLM_MUX_API_KEY:-}" ] &&
      LLM_MUX_API_KEY="$(${pkgs.coreutils}/bin/cat "${sopsSecrets.llm_gateway_api_key.path}" 2>/dev/null)"; then
      export LLM_MUX_API_KEY
    fi
    if [ -z "''${LLM_MUX_BASE_URL:-}" ] &&
      LLM_MUX_BASE_URL="$(${pkgs.coreutils}/bin/cat "${sopsSecrets.llm_gateway_base_url.path}" 2>/dev/null)"; then
      export LLM_MUX_BASE_URL
    fi
    if [ -z "''${KIMI_MODEL_MAX_COMPLETION_TOKENS:-}" ]; then
      export KIMI_MODEL_MAX_COMPLETION_TOKENS=${lib.escapeShellArg miseConfig.env.KIMI_MODEL_MAX_COMPLETION_TOKENS}
    fi
    # The npm shim needs packaged Node even when the caller uses an older Node.
    # Supply dirname and readlink for invocations from bare shells as well.
    export KIMI_CALLER_PATH="$PATH"
    export PATH="${kimiNode}/bin:$PATH:${pkgs.coreutils}/bin"
    ${checkAgentLaunch}
    ${useLaunchableAgent [
      ''"$HOME/.local/bin/kimi"''
      ''"$HOME/.npm-global/bin/kimi"''
      ''"$HOME/.nix-profile/bin/kimi"''
      ''"$HOME/.kimi-code/bin/kimi"''
    ]}
    case "$agent_bin" in
      "$agent_data"/installs/npm-moonshot-ai-kimi-code/*) ;;
      *) export PATH="$KIMI_CALLER_PATH"; unset KIMI_CALLER_PATH ;;
    esac
    ${execAgentCli "kimi"}
  '';

  copilotEntrypoint = pkgs.writeShellScript "copilot" ''
    ${resolveAgentCli "copilot"}
    ${checkAgentLaunch}
    # The old npm tool is inactive in mise once the Aqua config is linked.
    # Its installed bin remains usable even when the version lookup is offline.
    ${useLaunchableAgent [
      ''"$agent_data/installs/npm-github-copilot/latest/node_modules/.bin/copilot"''
      ''"$agent_data/installs/npm-github-copilot/latest/bin/copilot"''
    ]}
    ${useLegacyAgent [
      ''"$HOME/.local/bin/copilot"''
      ''"$HOME/.npm-global/bin/copilot"''
      ''"$HOME/.nix-profile/bin/copilot"''
    ]}
    ${execAgentCli "copilot"}
  '';

  grokEntrypoint = pkgs.writeShellScript "grok" ''
    ${resolveAgentCli "grok"}
    ${checkAgentLaunch}
    ${useRetainedAgent "grok" [''"$version_dir/grok"'' ''"$version_dir/bin/grok"'']}
    ${useLegacyAgent [''"$HOME/.local/bin/grok"'']}
    ${execAgentCli "grok"}
  '';

  # vtcode — mise binary, always openai → http://llm-gateway.svc/v1 only
  # (no public edge fallback). MCP is pinned in ~/.vtcode/vtcode.toml to
  # http://mcp-gateway.svc/mcp via activation.nix.
  vtcodeGatewayEnv = binName: model: ''
    set -euo pipefail
    # shellcheck source=/dev/null
    [ -f "$HOME/.dotfiles/shell/bash/otel-env.sh" ] && . "$HOME/.dotfiles/shell/bash/otel-env.sh"
    export OTEL_SERVICE_NAME="${binName}"
    ${resolveAgentCli "vtcode"}
    if [ -z "$agent_bin" ]; then
      echo "${binName}: no active mise install for vtcode" >&2
      exit 127
    fi
    edge_token="$(cat "${sopsSecrets.llm_gateway_api_key.path}" 2>/dev/null || true)"
    if [ -z "''${edge_token:-}" ] && command -v bao >/dev/null 2>&1; then
      edge_token="$(
        BAO_ADDR="''${BAO_ADDR:-http://vault-active.vault.svc.cluster.local:8200}" \
          bao kv get -field=api_key -mount=kv llm-gateway 2>/dev/null || true
      )"
    fi
    if [ -z "''${edge_token:-}" ]; then
      echo "${binName}: missing llm-gateway token (SOPS llm_gateway_api_key or bao kv/llm-gateway api_key)" >&2
      exit 1
    fi
    gateway_url="http://llm-gateway.svc"
    export OPENAI_API_KEY="$edge_token"
    export OPENAI_BASE_URL="$gateway_url/v1"
    exec "$agent_bin" \
      --provider openai --model ${model} --api-key-env OPENAI_API_KEY \
      "$@"
  '';

  vtcodeWrapper = pkgs.writeShellScriptBin "vtcode" (vtcodeGatewayEnv "vtcode" "auto-glm");

  # goose — upstream GitHub releases via mise.
  # Default: openai → llm-gateway.svc /v1 (SOPS/bao token), model kimi-code/k3 (1M ctx, tools+reasoning+vision).
  # Planner: minimax-coding-plan/MiniMax-M3; swarm alternative: auto-deepseek.
  # ACP backend (claude-acp) stays available via wrappers but is disabled in config.
  # Provider resolution: $GOOSE_PROVIDER > config active_provider > openai.
  gooseGatewayWrapper = pkgs.writeShellScriptBin "goose" ''
    set -euo pipefail
    ${clientSessionIdentity "goose"}
        # shellcheck source=/dev/null
        [ -f "$HOME/.dotfiles/shell/bash/otel-env.sh" ] && . "$HOME/.dotfiles/shell/bash/otel-env.sh"
        export OTEL_SERVICE_NAME="goose"
        ${resolveAgentCli "goose"}
        # Existing installs may still be usable when registry lookup fails.
        if [ -z "$agent_bin" ]; then
          agent_bin="$(ls -1d "$HOME"/.local/share/mise/installs/github-aaif-goose-goose/*/goose 2>/dev/null | sort -V | tail -n 1 || true)"
        fi
        if [ ! -x "$agent_bin" ]; then
          echo "goose: binary not found (mise use -g github:aaif-goose/goose)" >&2
          exit 127
        fi
        cfg="$HOME/.config/goose/config.yaml"
        if [ -n "''${GOOSE_PROVIDER:-}" ]; then
          provider="$GOOSE_PROVIDER"
        elif [ -f "$cfg" ]; then
          provider="$(
            ${toolchain.python}/bin/python3 - "$cfg" <<'PY'
    import sys
    from pathlib import Path
    try:
        import yaml
    except ImportError:
        print("openai")
        raise SystemExit(0)
    cfg = yaml.safe_load(Path(sys.argv[1]).read_text(encoding="utf-8")) or {}
    provider = cfg.get("GOOSE_PROVIDER") or cfg.get("active_provider") or "openai"
    print(provider)
    PY
          )"
        else
          provider="openai"
        fi
        export GOOSE_PROVIDER="$provider"

        case "$provider" in
          claude-acp)
            export GOOSE_MODEL="''${GOOSE_MODEL:-current}"
            exec "$agent_bin" "$@"
            ;;
        esac

        edge_token="$(cat "${sopsSecrets.llm_gateway_api_key.path}" 2>/dev/null || true)"
        if [ -z "''${edge_token:-}" ] && command -v bao >/dev/null 2>&1; then
          edge_token="$(
            BAO_ADDR="''${BAO_ADDR:-http://vault-active.vault.svc.cluster.local:8200}" \
              bao kv get -field=api_key -mount=kv llm-gateway 2>/dev/null || true
          )"
        fi
        if [ -z "''${edge_token:-}" ]; then
          echo "goose: missing llm-gateway token (SOPS llm_gateway_api_key or bao kv/llm-gateway api_key)" >&2
          exit 1
        fi

        ${gatewayUrlResolver "goose"}
        # Goose OPENAI_HOST is the API root (no /v1); client calls ''${OPENAI_HOST}/v1/models.
        export GOOSE_MODEL="''${GOOSE_MODEL:-kimi-code/k3}"
        export GOOSE_CONTEXT_LIMIT="''${GOOSE_CONTEXT_LIMIT:-1048576}"
        # Planner: MiniMax-M3 (1M ctx, tools+reasoning)
        export GOOSE_PLANNER_PROVIDER="''${GOOSE_PLANNER_PROVIDER:-openai}"
        export GOOSE_PLANNER_MODEL="''${GOOSE_PLANNER_MODEL:-minimax-coding-plan/MiniMax-M3}"
        export GOOSE_PLANNER_CONTEXT_LIMIT="''${GOOSE_PLANNER_CONTEXT_LIMIT:-1000000}"
        # Fast model for auxiliary calls (tool selection, session titles)
        export GOOSE_FAST_MODEL="''${GOOSE_FAST_MODEL:-auto-flash}"
        export GOOSE_MAX_BACKGROUND_TASKS="''${GOOSE_MAX_BACKGROUND_TASKS:-10}"
        export OPENAI_API_KEY="$edge_token"
        export OPENAI_HOST="$gateway_url"
        export OPENAI_BASE_URL="$gateway_url/v1"
        # TOM (Top Of Mind) — inject Purpose-First guardrails every turn.
        # Allow override via GOOSE_MOIM_MESSAGE_FILE already being set.
        if [ -z "''${GOOSE_MOIM_MESSAGE_FILE:-}" ]; then
          moim_file="$HOME/.config/goose/moim-guardrails.md"
          if [ -f "$moim_file" ]; then
            export GOOSE_MOIM_MESSAGE_FILE="$moim_file"
          fi
        fi
        exec "$agent_bin" "$@"
  '';

  gooseModels = pkgs.writeShellScriptBin "goose-models" ''
        set -euo pipefail
        edge_token="$(cat "${sopsSecrets.llm_gateway_api_key.path}" 2>/dev/null || true)"
        if [ -z "''${edge_token:-}" ] && command -v bao >/dev/null 2>&1; then
          edge_token="$(
            BAO_ADDR="''${BAO_ADDR:-http://vault-active.vault.svc.cluster.local:8200}" \
              bao kv get -field=api_key -mount=kv llm-gateway 2>/dev/null || true
          )"
        fi
        if [ -z "''${edge_token:-}" ]; then
          echo "goose-models: missing llm-gateway token" >&2
          exit 1
        fi
        ${gatewayUrlResolver "goose-models"}
        echo "# backend: openai → llm-gateway (default: kimi-code/k3, ctx 1M)"
        echo "# gateway: $gateway_url/v1/models"
        curl -sS --max-time 15 -H "authorization: Bearer $edge_token" \
          "$gateway_url/v1/models" \
          | ${toolchain.python}/bin/python3 -c '
    import json,sys
    data=json.load(sys.stdin).get("data") or []
    for item in data:
        mid=item.get("id")
        if not mid:
            continue
        ctx=item.get("context_length") or ""
        caps=",".join(item.get("capabilities") or [])
        print(f"{mid}\tctx={ctx}\tcaps={caps}")
    print(f"# {len(data)} models — goose run --provider openai --model <id> -t \"…\"", file=sys.stderr)
    '
  '';

  gooseClaude = pkgs.writeShellScriptBin "goose-claude" ''
    set -euo pipefail
    export GOOSE_PROVIDER=claude-acp
    export GOOSE_MODEL="''${GOOSE_MODEL:-current}"
    exec "$HOME/.local/bin/goose" "$@"
  '';

  gooseGateway = pkgs.writeShellScriptBin "goose-gateway" ''
    set -euo pipefail
    export GOOSE_PROVIDER=openai
    export GOOSE_MODEL="''${GOOSE_MODEL:-kimi-code/k3}"
    export GOOSE_CONTEXT_LIMIT="''${GOOSE_CONTEXT_LIMIT:-1048576}"
    exec "$HOME/.local/bin/goose" "$@"
  '';

  # goose-kimi — kimi-code/k3 (1M ctx, tools+reasoning+vision)
  gooseKimi = pkgs.writeShellScriptBin "goose-kimi" ''
    set -euo pipefail
    export GOOSE_PROVIDER=openai
    export GOOSE_MODEL="kimi-code/k3"
    export GOOSE_CONTEXT_LIMIT="1048576"
    exec "$HOME/.local/bin/goose" "$@"
  '';

  # goose-deepseek — auto-deepseek (Ollama Cloud DeepSeek V4 Pro)
  gooseDeepseek = pkgs.writeShellScriptBin "goose-deepseek" ''
    set -euo pipefail
    export GOOSE_PROVIDER=openai
    export GOOSE_MODEL="auto-deepseek"
    export GOOSE_CONTEXT_LIMIT="131072"
    exec "$HOME/.local/bin/goose" "$@"
  '';

  # goose-glm — auto-glm (Ollama Cloud GLM-5.2)
  gooseGlm = pkgs.writeShellScriptBin "goose-glm" ''
    set -euo pipefail
    export GOOSE_PROVIDER=openai
    export GOOSE_MODEL="auto-glm"
    export GOOSE_CONTEXT_LIMIT="131072"
    exec "$HOME/.local/bin/goose" "$@"
  '';

  # goose-qwen-fast — auto-qwen-fast (Ollama Cloud Qwen 3.5 397B)
  gooseQwenFast = pkgs.writeShellScriptBin "goose-qwen-fast" ''
    set -euo pipefail
    export GOOSE_PROVIDER=openai
    export GOOSE_MODEL="auto-qwen-fast"
    export GOOSE_CONTEXT_LIMIT="131072"
    exec "$HOME/.local/bin/goose" "$@"
  '';

  # code / coder — @just-every/code (Codex fork). Config (~/.code/config.toml)
  # uses model_provider=llm-gateway → http://llm-gateway.svc/codex/v1.
  # Wrapper injects LLM_MUX_API_KEY (and prefers in-cluster gateway).
  codeGatewayWrapper = pkgs.writeShellScriptBin "coder" ''
    set -euo pipefail
    # shellcheck source=/dev/null
    [ -f "$HOME/.dotfiles/shell/bash/otel-env.sh" ] && . "$HOME/.dotfiles/shell/bash/otel-env.sh"
    export OTEL_SERVICE_NAME="coder"
    code_bin=""
    for candidate in \
      "$HOME/.local/share/mise/shims/coder" \
      "$HOME/.npm-global/bin/coder"; do
      if [ -x "$candidate" ]; then
        code_bin="$candidate"
        break
      fi
    done
    if [ -z "''${code_bin:-}" ]; then
      code_bin="$(ls -1d "$HOME"/.local/share/mise/installs/npm-just-every-code/*/bin/coder 2>/dev/null | sort -V | tail -n 1 || true)"
    fi
    if [ -z "''${code_bin:-}" ] || [ ! -x "$code_bin" ]; then
      echo "coder: binary not found (mise use -g npm:@just-every/code)" >&2
      exit 127
    fi

    edge_token="''${LLM_MUX_API_KEY:-}"
    if [ -z "''${edge_token:-}" ]; then
      edge_token="$(cat "${sopsSecrets.llm_gateway_api_key.path}" 2>/dev/null || true)"
    fi
    if [ -z "''${edge_token:-}" ] && command -v bao >/dev/null 2>&1; then
      edge_token="$(
        BAO_ADDR="''${BAO_ADDR:-http://vault-active.vault.svc.cluster.local:8200}" \
          bao kv get -field=api_key -mount=kv llm-gateway 2>/dev/null || true
      )"
    fi
    if [ -z "''${edge_token:-}" ]; then
      echo "coder: missing llm-gateway token (SOPS llm_gateway_api_key or bao kv/llm-gateway api_key)" >&2
      exit 1
    fi

    ${gatewayUrlResolver "coder"}
    export LLM_MUX_API_KEY="$edge_token"
    # Prefer cluster Service for Responses API (matches ~/.code model_providers.llm-gateway).
    export OPENAI_API_KEY="$edge_token"
    export OPENAI_BASE_URL="''${OPENAI_BASE_URL:-$gateway_url/codex/v1}"
    export OPENAI_WIRE_API="''${OPENAI_WIRE_API:-responses}"
    exec "$code_bin" "$@"
  '';

  # The Cursor installer and IDE can still call either .local/bin alias.
  cursorAgentEntrypoint = pkgs.writeShellScript "cursor-agent" ''
    set -euo pipefail
    # shellcheck source=/dev/null
    [ -f "$HOME/.dotfiles/shell/bash/otel-env.sh" ] && . "$HOME/.dotfiles/shell/bash/otel-env.sh"
    export OTEL_SERVICE_NAME="cursor-agent"
    ${resolveAgentCli "cursor-agent"}
    ${checkAgentLaunch}
    if [ -z "$agent_bin" ]; then
      agent_bin="$(
        ls -1dt "$HOME"/.local/share/cursor-agent/versions/*/cursor-agent 2>/dev/null | head -n 1 || true
      )"
      if [ ! -x "$agent_bin" ] || [ "$agent_bin" -ef "$0" ]; then
        agent_bin="${llm-pkgs.cursor-agent}/bin/cursor-agent"
      fi
    fi
    ${execAgentCli "cursor-agent"}
  '';

  # Explicit, one-time install of Factory's native droid. Factory's own
  # installer does the download and checksum check; this only points it at the
  # self-updating directory instead of ~/.local/bin, where the Nix launcher
  # lives. Never run at activation: a switch must not reach the network.
  droidBootstrap = pkgs.writeShellApplication {
    name = "droid-bootstrap";
    runtimeInputs = with pkgs; [bash coreutils curl gawk gnugrep gnused];
    text = ''
      droid_dir="$HOME/.local/share/factory-droid/bin"
      installer_url="$(printenv FACTORY_DROID_INSTALLER_URL || echo https://app.factory.ai/cli)"
      if [ -x "$droid_dir/droid" ] && timeout 5 "$droid_dir/droid" --version >/dev/null 2>&1; then
        echo "droid-bootstrap: droid is already installed at $droid_dir/droid. Update it with: droid update"
        exit 0
      fi
      work="$(mktemp -d)"
      trap 'rm -rf "$work"' EXIT
      curl -fsSL -o "$work/install.sh" "$installer_url"
      # The installer hardcodes its destination. Redirect it, and refuse to run
      # an installer whose layout changed rather than overwrite the launcher.
      # shellcheck disable=SC2016 # literal text of the installer, not an expansion
      if ! grep -qxF 'DST="$HOME/.local/bin"' "$work/install.sh"; then
        echo "droid-bootstrap: $installer_url no longer sets DST=\"\$HOME/.local/bin\"; refusing to run it" >&2
        exit 1
      fi
      # shellcheck disable=SC2016
      sed 's|^DST="\$HOME/.local/bin"$|DST="\$FACTORY_DROID_DIR"|' "$work/install.sh" > "$work/install-here.sh"
      FACTORY_DROID_DIR="$droid_dir" sh "$work/install-here.sh"
      if ! [ -x "$droid_dir/droid" ]; then
        echo "droid-bootstrap: the installer finished but $droid_dir/droid is missing" >&2
        exit 1
      fi
      echo "droid-bootstrap: installed $droid_dir/droid. It updates itself with: droid update"
    '';
  };

  droidEntrypoint = pkgs.writeShellScript "droid" ''
    set -euo pipefail
    # shellcheck source=/dev/null
    [ -f "$HOME/.dotfiles/shell/bash/otel-env.sh" ] && . "$HOME/.dotfiles/shell/bash/otel-env.sh"
    export OTEL_SERVICE_NAME="factory-droid"
    export PATH="$PATH:${pkgs.coreutils}/bin"
    # Native droid is standalone and updates itself in place, so the path is
    # stable across updates. There is deliberately no npm or mise fallback.
    native_droid="$HOME/.local/share/factory-droid/bin/droid"
    if [ -f "$native_droid" ] && [ -x "$native_droid" ] && [ ! "$native_droid" -ef "$0" ] &&
      ${pkgs.coreutils}/bin/timeout -k 1 5 "$native_droid" --version >/dev/null 2>&1; then
      exec "$native_droid" "$@"
    fi
    echo "droid: the native Factory droid is missing or does not launch: $native_droid" >&2
    echo "droid: there is no npm fallback. Install it with: ${droidBootstrap}/bin/droid-bootstrap" >&2
    exit 127
  '';

  ensureDroid = lib.hm.dag.entryAfter ["linkGeneration"] ''
    if [ -z "''${DRY_RUN:-}" ]; then
      native_droid="$HOME/.local/share/factory-droid/bin/droid"
      if [ ! -x "$native_droid" ] ||
        ! ${pkgs.coreutils}/bin/timeout -k 1 5 "$native_droid" --version >/dev/null 2>&1; then
        if ! ${pkgs.coreutils}/bin/timeout -k 2 120 ${droidBootstrap}/bin/droid-bootstrap; then
          echo "ensureDroid: native droid install failed or timed out; run droid-bootstrap manually" >&2
        fi
      fi
      unset native_droid
    fi
  '';

  # Keep the pnpm-managed OpenCode behind the same telemetry and Exa wrapper
  # at both its managed PATH entrypoint and its existing absolute path.
  opencodeWrapper = pkgs.writeShellScript "opencode" ''
    set -euo pipefail
    # shellcheck source=/dev/null
    [ -f "$HOME/.dotfiles/shell/bash/otel-env.sh" ] && . "$HOME/.dotfiles/shell/bash/otel-env.sh"
    export OTEL_SERVICE_NAME="''${OTEL_SERVICE_NAME:-opencode}"
    export OPENCODE_ENABLE_EXA=1
    exa_key_file="${config.sops.secrets.exa_api_key.path}"
    if [ ! -r "$exa_key_file" ]; then
      echo "opencode: missing SOPS Exa API key: $exa_key_file" >&2
      exit 1
    fi
    exa_key="$(cat "$exa_key_file")"
    if [ -z "$exa_key" ]; then
      echo "opencode: SOPS Exa API key is empty: $exa_key_file" >&2
      exit 1
    fi
    export EXA_API_KEY="$exa_key"
    if [ "''${1:-}" = "serve" ]; then
      exec "$HOME/.config/opencode/serve-with-otel.sh" "$@"
    fi
    # The pnpm-managed binary is resolved at runtime, not read out of
    # ~/.local/share/pnpm/bin/opencode: that path is Home-Manager-owned
    # and holds the OTLP delegate (opencode-otel-ingest.nix), so it
    # carries no cmd-shim-target marker and the lookup always missed.
    pnpm_opencode=""
    pnpm_root="$(PATH="$PATH:''${PNPM_HOME:-$HOME/.local/share/pnpm}" pnpm root -g 2>/dev/null || true)"
    # pnpm root -g can return the global node_modules directory itself.
    if [ -n "$pnpm_root" ] && [ -x "$pnpm_root/@opencode/cli/bin/opencode.exe" ]; then
      pnpm_opencode="$pnpm_root/@opencode/cli/bin/opencode.exe"
    fi
    if [ -z "$pnpm_opencode" ] && [ -n "$pnpm_root" ]; then
      for cand in "$pnpm_root"/*/node_modules/@opencode/cli/bin/opencode.exe; do
        if [ -x "$cand" ]; then
          pnpm_opencode="$cand"
          break
        fi
      done
    fi
    if [ -z "$pnpm_opencode" ]; then
      for cand in "$HOME/.local/share/pnpm/global/v"*/[0-9a-f]*/node_modules/@opencode/cli/bin/opencode.exe; do
        if [ -x "$cand" ]; then
          pnpm_opencode="$cand"
          break
        fi
      done
    fi
    if [ ! -x "$pnpm_opencode" ]; then
      echo "opencode: pnpm-managed binary not found (run: pnpm add -g @opencode/cli@latest)" >&2
      exit 127
    fi
    exec "$pnpm_opencode" "$@"
  '';

  agentEntrypoints =
    builtins.mapAttrs (name: _: simpleAgentEntrypoint name) agentCli.tools
    // {
      copilot = copilotEntrypoint;
      cursor-agent = cursorAgentEntrypoint;
      droid = droidEntrypoint;
      goose = "${gooseGatewayWrapper}/bin/goose";
      grok = grokEntrypoint;
      kimi = kimiEntrypoint;
      opencode = opencodeWrapper;
      vtcode = "${vtcodeWrapper}/bin/vtcode";
    };

  # jcode — shadow the self-updater binary with an exact provider allowlist:
  # llm-gateway named profile, Claude Max OAuth, and ChatGPT OAuth.
  jcodeGatewayWrapper = pkgs.writeShellScriptBin "jcode" ''
    set -euo pipefail
    ${clientSessionIdentity "jcode"}
    # shellcheck source=/dev/null
    [ -f "$HOME/.dotfiles/shell/bash/otel-env.sh" ] && . "$HOME/.dotfiles/shell/bash/otel-env.sh"
    export OTEL_SERVICE_NAME="jcode"

    edge_token="''${LLM_GATEWAY_API_KEY:-}"
    if [ -z "''${edge_token:-}" ]; then
      edge_token="$(cat "${sopsSecrets.llm_gateway_api_key.path}" 2>/dev/null || true)"
    fi
    if [ -z "''${edge_token:-}" ] && command -v bao >/dev/null 2>&1; then
      edge_token="$(
        BAO_ADDR="''${BAO_ADDR:-http://vault-active.vault.svc.cluster.local:8200}" \
          bao kv get -field=api_key -mount=kv llm-gateway 2>/dev/null || true
      )"
    fi
    if [ -z "''${edge_token:-}" ]; then
      echo "jcode: missing llm-gateway token (SOPS llm_gateway_api_key or bao kv/llm-gateway api_key)" >&2
      exit 1
    fi
    ${gatewayUrlResolver "jcode"}
    export LLM_GATEWAY_API_KEY="$edge_token"

    # Isolate jcode-owned per-provider env files from ~/.config/jcode, where
    # previously configured MiniMax/Cursor/etc. credentials may remain.
    export XDG_CONFIG_HOME="$HOME/.config/jcode-allowlisted"
    # Do not attach to a daemon started by the former unrestricted entrypoint.
    export JCODE_RUNTIME_DIR="$HOME/.jcode/runtime-allowlisted"

    # Strip ambient credentials before jcode's provider auto-detection runs.
    unset \
      ALIBABA_API_KEY \
      ALIBABA_CODING_PLAN_API_KEY \
      ALIBABA_TOKEN_PLAN_API_KEY \
      ANTHROPIC_API_KEY \
      AZURE_OPENAI_API_KEY \
      AZURE_OPENAI_ENDPOINT \
      CEREBRAS_API_KEY \
      CHUTES_API_KEY \
      COMTEGRA_API_KEY \
      COPILOT_GITHUB_TOKEN \
      CORTECS_API_KEY \
      CURSOR_ACCESS_TOKEN \
      CURSOR_API_KEY \
      CURSOR_REFRESH_TOKEN \
      DEEPINFRA_API_KEY \
      DEEPSEEK_API_KEY \
      FIREWORKS_API_KEY \
      FIRMWARE_API_KEY \
      F${"PT"}_API_KEY \
      GEMINI_API_KEY \
      GOOGLE_API_KEY \
      GOOGLE_GENERATIVE_AI_API_KEY \
      GROQ_API_KEY \
      HUGGINGFACE_API_KEY \
      HF_TOKEN \
      JCODE_NAMED_PROVIDER_PROFILE \
      JCODE_OPENAI_COMPAT_API_BASE \
      JCODE_OPENAI_COMPAT_API_KEY_NAME \
      JCODE_OPENAI_COMPAT_DEFAULT_MODEL \
      JCODE_OPENAI_COMPAT_ENV_FILE \
      JCODE_OPENROUTER_API_BASE \
      JCODE_OPENROUTER_API_KEY_NAME \
      JCODE_OPENROUTER_ENV_FILE \
      JCODE_OPENROUTER_PROVIDER \
      JCODE_PROVIDER \
      JCODE_PROVIDER_PROFILE_ACTIVE \
      JCODE_PROVIDER_PROFILE_NAME \
      KIMI_API_KEY \
      KIMI_CODE_API_KEY \
      LONGCAT_API_KEY \
      MINIMAX_API_KEY \
      MISTRAL_API_KEY \
      MOONSHOT_API_KEY \
      NEBIUS_API_KEY \
      NVIDIA_API_KEY \
      OLLAMA_API_KEY \
      OLLAMA_CLOUD_API_KEY \
      OPENAI_API_KEY \
      OPENAI_API_BASE \
      OPENAI_BASE_URL \
      OPENROUTER_API_KEY \
      PERPLEXITY_API_KEY \
      SCALEWAY_API_KEY \
      STACKIT_API_KEY \
      TOGETHERAI_API_KEY \
      TOGETHER_API_KEY \
      XAI_API_KEY \
      XIAOMI_API_KEY \
      ZAI_API_KEY \
      GH_TOKEN \
      GITHUB_TOKEN \
      || true

    # Disable the remaining Cursor Agent CLI credential probe. File imports are
    # separately denied by [auth] in ~/.jcode/config.toml.
    export JCODE_CURSOR_CLI_PATH="/nonexistent/jcode-disabled-cursor-agent"

    jcode_bin="$HOME/.jcode/server/jcode"
    if [ ! -x "$jcode_bin" ]; then
      echo "jcode: binary not found in ~/.jcode/server/jcode" >&2
      exit 127
    fi

    allowed_provider() {
      case "$1" in
        claude|openai|minimax|ollama-cloud|kimi|kimi-code) return 0 ;;
        *) return 1 ;;
      esac
    }

    oauth_login_provider() {
      case "$1" in
        claude|openai) return 0 ;;
        *) return 1 ;;
      esac
    }

    # Fail closed for explicit provider/profile requests, even if credentials
    # for another compiled-in integration later appear on disk.
    args=("$@")
    provider_arg_seen=0
    provider_arg_count=0
    provider_requested=""
    for ((i = 0; i < ''${#args[@]}; i++)); do
      case "''${args[$i]}" in
        -p|--provider)
          provider_arg_seen=1
          provider_arg_count=$((provider_arg_count + 1))
          i=$((i + 1))
          if [ "$i" -ge "''${#args[@]}" ] || ! allowed_provider "''${args[$i]}"; then
            echo "jcode: provider is not allowed (allowed: claude, openai, minimax, ollama-cloud, kimi, kimi-code)" >&2
            exit 64
          fi
          provider_requested="''${args[$i]}"
          ;;
        --provider=*)
          provider_arg_seen=1
          provider_arg_count=$((provider_arg_count + 1))
          provider="''${args[$i]#--provider=}"
          if ! allowed_provider "$provider"; then
            echo "jcode: provider '$provider' is not allowed (allowed: claude, openai, minimax, ollama-cloud, kimi, kimi-code)" >&2
            exit 64
          fi
          provider_requested="$provider"
          ;;
        -p?*)
          provider_arg_seen=1
          provider_arg_count=$((provider_arg_count + 1))
          provider="''${args[$i]#-p}"
          if ! allowed_provider "$provider"; then
            echo "jcode: provider '$provider' is not allowed (allowed: claude, openai, minimax, ollama-cloud, kimi, kimi-code)" >&2
            exit 64
          fi
          provider_requested="$provider"
          ;;
        --provider-profile)
          i=$((i + 1))
          if [ "$i" -ge "''${#args[@]}" ] || [ "''${args[$i]}" != "llm-gateway" ]; then
            echo "jcode: only provider profile 'llm-gateway' is allowed" >&2
            exit 64
          fi
          ;;
        --provider-profile=*)
          profile="''${args[$i]#--provider-profile=}"
          if [ "$profile" != "llm-gateway" ]; then
            echo "jcode: provider profile '$profile' is not allowed" >&2
            exit 64
          fi
          ;;
      esac
    done

    # Locate the command after global flags so `--quiet provider add ...` and
    # equivalent reorderings cannot bypass command policy.
    command_name=""
    command_arg1=""
    for ((i = 0; i < ''${#args[@]}; i++)); do
      case "''${args[$i]}" in
        --no-update|--auto-update|--trace|--quiet|--no-selfdev|--onboarding-sim|--debug-socket|--disable-base-tools)
          ;;
        -p|--provider|-C|--cwd|--remote-working-dir|--socket|-m|--model|--provider-profile|--tool-profile|--tools|--disabled-tools)
          i=$((i + 1))
          ;;
        --provider=*|--cwd=*|--remote-working-dir=*|--socket=*|--model=*|--provider-profile=*|--tool-profile=*|--tools=*|--disabled-tools=*|-p?*|-C?*|-m?*)
          ;;
        -*)
          ;;
        *)
          command_name="''${args[$i]}"
          command_arg1="''${args[$((i + 1))]:-}"
          break
          ;;
      esac
    done

    if [ "$command_name" = "provider" ] && [ "$command_arg1" = "add" ]; then
      echo "jcode: provider profiles are managed by Home Manager; only llm-gateway is allowed" >&2
      exit 64
    fi
    if [ "$command_name" = "login" ]; then
      case "$command_arg1" in
        claude|openai)
          if [ "$provider_arg_count" -ne 0 ]; then
            echo "jcode: login accepts either a positional OAuth provider or one --provider flag, not both" >&2
            exit 64
          fi
          ;;
        "")
          echo "jcode: specify the allowed OAuth provider: jcode login --provider claude|openai" >&2
          exit 64
          ;;
        -*)
          if [ "$provider_arg_count" -ne 1 ] || ! oauth_login_provider "$provider_requested"; then
            echo "jcode: login requires --provider claude or --provider openai" >&2
            exit 64
          fi
          ;;
        *)
          echo "jcode: provider $command_arg1 is not allowed for login" >&2
          exit 64
          ;;
      esac
    fi

    # These built-in inventory commands enumerate compiled integrations rather
    # than the effective allowlist, so expose the wrapper contract instead.
    if [ "$command_name" = "provider" ] && [ "$command_arg1" = "list" ]; then
      printf '%s\n' \
        "minimax	OpenAI-compatible	https://api.minimax.io/v1 (MiniMax-M3, MiniMax-M3.1-Flash-Preview)" \
        "ollama-cloud	OpenAI-compatible	https://ollama.com/v1 (glm-5.3, glm-5.3-flash, deepseek-v4.1-flash)" \
        "kimi	OpenAI-compatible	https://api.kimi.com/coding/v1 (k3)" \
        "llm-gateway	OpenAI-compatible	internal CentralCloud LLM gateway" \
        "claude	Anthropic/Claude	Claude Pro or Max OAuth subscription" \
        "openai	OpenAI	ChatGPT Plus or Pro OAuth subscription"
      exit 0
    fi
    if [ "$command_name" = "auth" ] && [ "$command_arg1" = "status" ]; then
      if [[ " $* " = *" --json "* ]]; then
        echo "jcode: auth status --json is unavailable through the managed allowlist wrapper" >&2
        exit 64
      fi
      printf '%s\n' \
        "llm-gateway	available	API key	SOPS/bao bearer via LLM_GATEWAY_API_KEY	readiness: credential present	not validated"
      "$jcode_bin" "$@" | ${pkgs.gawk}/bin/awk '$1 == "claude" || $1 == "openai"'
      exit "''${PIPESTATUS[0]}"
    fi

    exec "$jcode_bin" "$@"
  '';
in {
  sops.secrets = {
    exa_api_key = {
      key = "exa/api_key";
      mode = "0600";
      sopsFile = ../../secrets/api-keys.yaml;
    };
    ollama_api_key = {
      key = "sf/env/OLLAMA_API_KEY";
      mode = "0600";
      sopsFile = ../../secrets/api-keys.yaml;
    };
    minimax_api_key = {
      key = "sf/env/MINIMAX_API_KEY";
      mode = "0600";
      sopsFile = ../../secrets/api-keys.yaml;
    };
    llm_gateway_api_key = {
      key = "llm_gateway/api_key";
      mode = "0600";
      sopsFile = ../../secrets/api-keys.yaml;
    };
    llm_gateway_base_url = {
      key = "llm_gateway/base_url";
      mode = "0600";
      sopsFile = ../../secrets/api-keys.yaml;
    };
  };

  # Single `home` attrset — repeated `home.*` keys trip statix.
  home = {
    packages =
      [
        # Agent CLIs resolve through mise; explicit gateway helpers remain available.
        # OpenCode remains pnpm-managed behind its telemetry wrapper.
        gooseModels # binary: goose-models -> list llm-gateway /v1/models
        gooseClaude # binary: goose-claude -> claude-acp
        gooseGateway # binary: goose-gateway -> openai via llm-gateway
        gooseKimi # binary: goose-kimi -> kimi-code/k3 (1M ctx)
        gooseDeepseek # binary: goose-deepseek -> auto-deepseek (Ollama Cloud DeepSeek V4 Pro)
        gooseGlm # binary: goose-glm -> auto-glm (Ollama Cloud GLM-5.2)
        gooseQwenFast # binary: goose-qwen-fast -> auto-qwen-fast (Ollama Cloud Qwen 3.5 397B)
        codeGatewayWrapper # binary: coder -> @just-every/code via llm-gateway.svc /codex/v1
        llm-pkgs.mistral-vibe # binary: vibe
        # llm-pkgs.amp disabled until amp/token added to secrets/api-keys.yaml
      ]
      ++ lib.optionals (!isSwarmDevbox) [
        jcodeGatewayWrapper # binary: jcode -> llm-gateway.svc /v1 (+ strip ambient provider keys)
      ];

    # codex is deliberately NOT installed from llm-agents.
    #
    # It was, on x86_64 only, as a fallback for repository devShells believed
    # to drop ~/.npm-global/bin from PATH. Measured 2026-09-20 inside
    # ~/code/jcode's devShell: ~/.npm-global/bin IS present, so the fallback is
    # unnecessary -- but ~/.nix-profile/bin preceded it, so `codex` resolved to
    # the nix build (codex-cli 0.148.0) while the app-server daemon and
    # ~/.codex/state_5.sqlite ran 0.155.0-alpha.16. Every agent working under
    # ~/code/* was driving a seven-minor-older CLI against a newer store.
    #
    # Codex is npm-managed only (`npm i -g @openai/codex`), the same decision
    # already recorded in ~/.config/mise/config.toml for the aqua registry.
    # One install, one version, no PATH-order dependence.
    #
    # Falsifier: `command -v codex` inside a repo devShell returns anything
    # other than ~/.npm-global/bin/codex.

    file = {
      "${agentCli.bin}" = {
        source = pkgs.linkFarm "agent-cli-entrypoints" (
          lib.mapAttrsToList (name: path: {inherit name path;}) agentEntrypoints
        );
        recursive = true;
      };

      # Laptop/generic hosts: shadow update/mise install so llm-gateway SOPS
      # wrapper wins. On cc-se-sto-devbox-01, jcode install_release owns
      # ~/.local/bin/jcode (metadata-aware wrapper -> builds/current) and
      # jcode-providers.nix owns ~/.jcode/config.toml via shared-preferences.
      ".local/bin/jcode" = lib.mkIf (!isSwarmDevbox) {
        executable = true;
        force = true;
        source = "${jcodeGatewayWrapper}/bin/jcode";
      };

      # ~/.jcode/config.toml is owned by the jcode-provider-config oneshot
      # (jcode-providers.nix), which applies config/jcode/shared-preferences.toml
      # on every activation and leaves the file a writable regular file. A
      # Home-Manager home.file entry for it was a second, contradictory writer:
      # it installed different [provider] defaults than the shared preferences
      # and shipped the file as a read-only store symlink, which breaks J-Code's
      # own persistence of UI and keybinding state
      # (crates/jcode-base/src/config/config_file.rs: Config::save writes
      # ~/.jcode/config.toml directly).

      # node/npm/npx entry points for mise's npm backend. mise strips its own
      # install and shim dirs from the PATH of spawned backend commands (anti-
      # recursion), so `npm view` spawns fail with ENOENT unless npm is reachable
      # on a non-mise PATH entry. ~/.local/bin survives stripping, so forward to
      # the Home Manager profile — node, npm and npx are nix-owned since
      # 2026-10-27 (nodejs_26 = 26.11.1). The profile path is used rather than a
      # store path so one profile switch moves all three together.
      ".local/bin/node" = {
        executable = true;
        force = true;
        text = ''
          #!/usr/bin/env bash
          exec "$HOME/.nix-profile/bin/node" "$@"
        '';
      };
      ".local/bin/npm" = {
        executable = true;
        force = true;
        text = ''
          #!/usr/bin/env bash
          exec "$HOME/.nix-profile/bin/npm" "$@"
        '';
      };
      ".local/bin/npx" = {
        executable = true;
        force = true;
        text = ''
          #!/usr/bin/env bash
          exec "$HOME/.nix-profile/bin/npx" "$@"
        '';
      };

      # Qoder CLI lives under ~/.qoder/bin/qodercli/qodercli-<ver> and is not on
      # PATH by default. Keep a stable ~/.local/bin entry that tracks version.txt.
      ".local/bin/qodercli" = {
        executable = true;
        force = true;
        text = ''
          #!/usr/bin/env bash
          set -euo pipefail
          # shellcheck source=/dev/null
          [ -f "$HOME/.dotfiles/shell/bash/otel-env.sh" ] && . "$HOME/.dotfiles/shell/bash/otel-env.sh"
          export OTEL_SERVICE_NAME="qoder"
          root="$HOME/.qoder/bin/qodercli"
          bin=""
          if [[ -f "$root/version.txt" ]]; then
            ver="$(tr -d '[:space:]' <"$root/version.txt")"
            [[ -n "$ver" && -x "$root/qodercli-$ver" ]] && bin="$root/qodercli-$ver"
          fi
          if [[ -z "$bin" ]]; then
            bin="$(ls -1 "$root"/qodercli-* 2>/dev/null | sort -V | tail -n 1 || true)"
          fi
          [[ -n "$bin" && -x "$bin" ]] || {
            echo "qodercli: no binary under $root (install Qoder CLI first)" >&2
            exit 127
          }
          exec "$bin" "$@"
        '';
      };

      # OpenCode 2.x — managed by pnpm (`pnpm add -g @opencode/cli`), NOT by
      # Nix/Home Manager. Rationale: OpenCode's `Service.method()` detector only
      # recognises curl/npm/pnpm/bun/yarn/vp/brew/winget layouts. A Nix store
      # binary matches none of them, so `opencode upgrade` failed with
      # "Could not detect the installation method." pnpm gives the CLI a
      # recognisable install tree, so `opencode upgrade` now self-upgrades
      # ("Using method: pnpm").
      #
      # Keep the existing absolute entrypoint for pnpm and other callers.
      ".local/bin/opencode" = {
        force = true;
        source = opencodeWrapper;
      };

      ".local/bin/vtcode" = {
        force = true;
        source = agentEntrypoints.vtcode;
      };

      ".local/bin/qoder" = {
        executable = true;
        force = true;
        text = ''
          #!/usr/bin/env bash
          set -euo pipefail
          exec "$HOME/.local/bin/qodercli" "$@"
        '';
      };

      # Cursor Agent CLI — OTEL env; cursor-agent and agent share one wrapper.
      ".local/bin/cursor-agent" = {
        executable = true;
        force = true;
        source = cursorAgentEntrypoint;
      };

      # Cursor `agent` entrypoint (IDE / remote agent). Upstream installer
      # symlinks this to the versioned binary and never sources bashrc — so
      # long-lived sessions inherit no OTEL_*. Shadow that symlink with the
      # same OTEL loader and binary resolution as cursor-agent.
      ".local/bin/agent" = {
        executable = true;
        force = true;
        source = cursorAgentEntrypoint;
      };

      # Keep the daemon and direct users on the same managed launcher.
      ".local/bin/droid" = {
        force = true;
        source = droidEntrypoint;
      };

      # Run by hand, once, when the native droid is missing.
      ".local/bin/droid-bootstrap" = {
        executable = true;
        force = true;
        source = "${droidBootstrap}/bin/droid-bootstrap";
      };

      ".local/bin/goose" = {
        force = true;
        source = agentEntrypoints.goose;
      };

      ".local/bin/goose-models" = {
        executable = true;
        force = true;
        source = "${gooseModels}/bin/goose-models";
      };

      ".local/bin/goose-claude" = {
        executable = true;
        force = true;
        source = "${gooseClaude}/bin/goose-claude";
      };

      ".local/bin/goose-gateway" = {
        executable = true;
        force = true;
        source = "${gooseGateway}/bin/goose-gateway";
      };

      ".local/bin/goose-kimi" = {
        executable = true;
        force = true;
        source = "${gooseKimi}/bin/goose-kimi";
      };

      ".local/bin/goose-deepseek" = {
        executable = true;
        force = true;
        source = "${gooseDeepseek}/bin/goose-deepseek";
      };

      ".local/bin/goose-glm" = {
        executable = true;
        force = true;
        source = "${gooseGlm}/bin/goose-glm";
      };

      ".local/bin/goose-qwen-fast" = {
        executable = true;
        force = true;
        source = "${gooseQwenFast}/bin/goose-qwen-fast";
      };

      ".local/bin/copilot-byok" = {
        executable = true;
        force = true;
        source = ../../config/copilot/bin/copilot-byok;
      };

      ".local/bin/9router-sync-copilot-providers" = {
        executable = true;
        force = true;
        source = ../../config/copilot/bin/9router-sync-copilot-providers;
      };
    };
    activation.ensureDroid = ensureDroid;
  };
}
