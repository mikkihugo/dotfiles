{
  bin = builtins.head (builtins.split "\n" (builtins.readFile ../../shell/bash/agent-cli-bin));
  # droid is not here: Factory's native, self-updating binary
  # (~/.local/share/factory-droid/bin/droid) replaced the npm copy. mise must
  # not install or upgrade npm:droid. The launcher and the remote-control unit
  # name the native path themselves.
  tools = {
    copilot = "copilot";
    cursor-agent = "cursor-agent";
    goose = "github:aaif-goose/goose";
    kilocode = "npm:@kilocode/cli";
    vtcode = "github:vinhnx/vtcode";
  };
}
