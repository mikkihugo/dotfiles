{
  lib,
  homeDirectory,
  purposeCommand,
  boardCommand,
}: let
  defaultLinks = builtins.fromJSON (builtins.readFile ../../profiles/default/links.json);
  gatewayUrl = "http://mcp-gateway.svc/mcp";
  boardState = "${homeDirectory}/.local/state/shared-agent-board";
  purposeStdio = {
    command = purposeCommand;
    args = [];
  };
  withPurpose = gateway: purpose:
    {ccgw = gateway;} // lib.optionalAttrs (purposeCommand != null) {purpose_tool = purpose;};
  generic = withPurpose {url = gatewayUrl;} purposeStdio;
  typedHttp =
    withPurpose {
      type = "http";
      url = gatewayUrl;
    }
    purposeStdio;
  opencode =
    withPurpose {
      type = "remote";
      url = gatewayUrl;
    } {
      type = "local";
      command = [purposeCommand];
    };
  copilot =
    withPurpose {
      type = "http";
      url = gatewayUrl;
      tools = ["*"];
      deferTools = "auto";
      headers."X-Request-Id" = "copilot-cli";
    } (purposeStdio
      // {
        type = "stdio";
        tools = ["*"];
      });
  factory =
    withPurpose {
      type = "http";
      url = gatewayUrl;
      disabled = false;
    } (purposeStdio
      // {
        type = "stdio";
        disabled = false;
      });
  nanobot =
    withPurpose {
      type = "streamableHttp";
      url = gatewayUrl;
      tool_timeout = 120;
      enabled_tools = ["*"];
    }
    purposeStdio;
  boardServer = client: let
    args = ["--client" client "--state-dir" boardState];
  in
    if client == "opencode"
    then {
      type = "local";
      command = [boardCommand] ++ args;
      enabled = true;
    }
    else
      {
        command = boardCommand;
        inherit args;
      }
      // lib.optionalAttrs (builtins.elem client ["claude" "factory" "muse"]) {type = "stdio";}
      // lib.optionalAttrs (client == "factory") {disabled = false;};
  registry = servers: {
    inherit servers;
    key = ["mcpServers"];
    staleServers = ["centralcloud-mcp-gateway"];
    preserveBoard = true;
  };
  board = client:
    lib.optionalAttrs (boardCommand != null) {
      board = {
        inherit client;
        server = boardServer client;
      };
    };
in {
  inherit gatewayUrl purposeStdio boardState boardServer;
  clients = {
    ".mcp.json" = registry generic;
    ".cline/mcp.json" = registry generic;
    ".claude.json" = registry typedHttp // board "claude";
    ".config/amp/settings.json" = registry generic // {key = ["amp.mcpServers"];};
    ".config/devin/config.json" = registry generic;
    ".gemini/settings.json" = registry generic;
    ".copilot/mcp-config.json" = registry copilot;
    ".cursor/mcp.json" = registry generic // board "cursor";
    ".factory/mcp.json" = registry factory // board "factory";
    ".junie/mcp/mcp.json" = registry generic;
    ".kimi-code/mcp.json" = registry generic // board "kimi";
    ".qoder/settings.json" =
      registry generic
      // {
        extra = {
          mcp = {
            enabledProjectMcpServers = [];
            disabledProjectMcpServers = [];
          };
          autoMemoryEnabled = false;
        };
      };
    ".config/opencode/opencode.json" =
      registry opencode
      // board "opencode"
      // {
        key = ["mcp"];
        checkoutSeed = rec {
          target = "~/.config/opencode/opencode.json";
          source = defaultLinks.seeds.${target};
        };
      };
    ".config/crush/crush.json" = registry typedHttp;
    ".nanobot/config.json" =
      registry nanobot
      // {
        key = ["tools" "mcpServers"];
        preserveBoard = false;
        existingOnly = true;
      };
  };
}
