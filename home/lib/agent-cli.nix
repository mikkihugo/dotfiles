{
  bin = builtins.head (builtins.split "\n" (builtins.readFile ../../shell/bash/agent-cli-bin));
  tools = {
    copilot = "copilot";
    cursor-agent = "cursor-agent";
    goose = "github:aaif-goose/goose";
    kilocode = "npm:@kilocode/cli";
    vtcode = "github:vinhnx/vtcode";
  };
}
