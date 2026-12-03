{
  bin = builtins.head (builtins.split "\n" (builtins.readFile ../../shell/bash/agent-cli-bin));
  tools = {
    claude = "claude";
    copilot = "copilot";
    cursor-agent = "cursor-agent";
    droid = "npm:droid";
    gemini = "npm:@google/gemini-cli";
    goose = "github:aaif-goose/goose";
    grok = "grok";
    kilocode = "npm:@kilocode/cli";
    kimi = "npm:@moonshot-ai/kimi-code";
    vtcode = "github:vinhnx/vtcode";
  };
}
