# home/modules/agent-instructions.nix — user-level agent instructions
#
# Purpose: the global instruction files every Codex and Claude Code session
# reads live in this repo, so every Home Manager host gets the same rules and
# history keeps every revision.
#
# Consumers:
#   ~/.codex/AGENTS.md            Codex global instructions
#   ~/.codex/agents/*.toml        Codex agent roles (auto-loaded by Codex)
#   ~/.codex/config.toml          developer_instructions key only
#   ~/.claude/CLAUDE.md           Claude Code global instructions
#
# Contract:
#   - AGENTS.md, CLAUDE.md and the agent roles are store links (read-only):
#     the target always exists, whatever state the host's ~/.dotfiles checkout
#     is in. Change them in this repo and re-run `hms`.
#   - ~/.codex/config.toml stays Codex-owned and writable (why it left this
#     repo on 2026-11-19, 8169dc5). Activation sets only its top-level
#     `developer_instructions` value from config/codex/developer-instructions.md
#     with tomlkit (comments, order and every other key preserved) and refuses
#     to write unless every other key parses back identical.
#
# Failure boundary: user home only. A config.toml that fails to parse or is a
# symlink is left untouched and activation warns; a dry run writes nothing.
{
  lib,
  pkgs,
  ...
}: let
  pythonWithTomlkit = pkgs.python3.withPackages (pythonPackages: [pythonPackages.tomlkit]);
  codexAgentRoleFiles = builtins.attrNames (builtins.readDir ../../config/codex/agents);
  codexAgentRoleLinks = lib.listToAttrs (map (roleFile:
    lib.nameValuePair ".codex/agents/${roleFile}" {
      source = ../../config/codex/agents + "/${roleFile}";
      force = true;
    })
  codexAgentRoleFiles);
  mergeCodexDeveloperInstructions = pkgs.writeText "merge-codex-developer-instructions.py" ''
    import os, pathlib, sys, tempfile, tomllib, tomlkit

    config_path = pathlib.Path(sys.argv[1])
    if config_path.is_symlink():
        sys.exit(f"{config_path} is a symlink; left untouched")
    instructions = pathlib.Path(sys.argv[2]).read_text().rstrip("\n")
    original = config_path.read_text() if config_path.exists() else ""
    try:
        before = tomllib.loads(original)
    except tomllib.TOMLDecodeError as exc:
        sys.exit(f"{config_path} does not parse; left untouched: {exc}")

    document = tomlkit.parse(original)
    document["developer_instructions"] = tomlkit.string("\n" + instructions + "\n", multiline=True)
    updated = tomlkit.dumps(document)
    after = tomllib.loads(updated)

    def others(parsed):
        return {key: value for key, value in parsed.items() if key != "developer_instructions"}

    if others(after) != others(before):
        sys.exit("merge would change keys other than developer_instructions; left untouched")
    if after["developer_instructions"].strip("\n") != instructions:
        sys.exit("developer_instructions does not round-trip; left untouched")
    if updated != original:
        descriptor, temporary = tempfile.mkstemp(dir=config_path.parent, prefix=".config.toml.")
        with os.fdopen(descriptor, "w") as temporary_file:
            temporary_file.write(updated)
        os.replace(temporary, config_path)
    config_path.chmod(0o600)
  '';
in {
  home.file =
    {
      ".codex/AGENTS.md" = {
        source = ../../config/codex/AGENTS.md;
        force = true;
      };
      ".claude/CLAUDE.md" = {
        source = ../../config/claude/CLAUDE.md;
        force = true;
      };
    }
    // codexAgentRoleLinks;

  home.activation.mergeCodexDeveloperInstructions = lib.hm.dag.entryAfter ["writeBoundary"] ''
    run mkdir -p "$HOME/.codex"
    if ! run ${pythonWithTomlkit}/bin/python3 ${mergeCodexDeveloperInstructions} \
      "$HOME/.codex/config.toml" ${../../config/codex/developer-instructions.md}; then
      echo "mergeCodexDeveloperInstructions: ~/.codex/config.toml left unchanged" >&2
    fi
  '';
}
