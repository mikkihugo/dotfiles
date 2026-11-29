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
#   - AGENTS.md and CLAUDE.md are out-of-store symlinks into the ~/.dotfiles
#     checkout, so in-session edits (Claude `#` memory, agents editing their
#     own rules) land in the working tree and are committed like any change.
#   - Agent roles are store links (read-only; edit them in the repo).
#   - ~/.codex/config.toml stays Codex-owned and writable (why it left this
#     repo on 2026-11-19, 8169dc5). Activation replaces only its top-level
#     `developer_instructions` value with config/codex/developer-instructions.md
#     and validates the result as TOML before writing.
#
# Failure boundary: user home only. A config.toml that fails to parse is left
# untouched and activation warns.
{
  config,
  lib,
  pkgs,
  ...
}: let
  dotfilesCheckout = "${config.home.homeDirectory}/.dotfiles";
  liveLink = repoPath: config.lib.file.mkOutOfStoreSymlink "${dotfilesCheckout}/${repoPath}";
  codexAgentRoleFiles = builtins.attrNames (builtins.readDir ../../config/codex/agents);
  codexAgentRoleLinks = lib.listToAttrs (map (roleFile:
    lib.nameValuePair ".codex/agents/${roleFile}" {
      source = ../../config/codex/agents + "/${roleFile}";
      force = true;
    })
  codexAgentRoleFiles);
  mergeCodexDeveloperInstructions = pkgs.writeText "merge-codex-developer-instructions.py" ''
    import pathlib, re, sys, tomllib

    config_path = pathlib.Path(sys.argv[1])
    instructions = pathlib.Path(sys.argv[2]).read_text().rstrip("\n")
    if '"""' in instructions:
        sys.exit("developer-instructions.md must not contain triple quotes")

    original = config_path.read_text() if config_path.exists() else ""
    try:
        tomllib.loads(original)
    except tomllib.TOMLDecodeError as exc:
        sys.exit(f"{config_path} does not parse; left untouched: {exc}")

    block = 'developer_instructions = """\n' + instructions + '\n"""\n'
    existing = re.compile(r'^developer_instructions\s*=\s*""".*?^"""\s*$\n?', re.S | re.M)
    without_old = existing.sub("", original, count=1)
    updated = block + ("\n" if without_old and not without_old.startswith("\n") else "") + without_old

    parsed = tomllib.loads(updated)
    if parsed.get("developer_instructions", "").rstrip("\n") != instructions:
        sys.exit("merged config.toml does not round-trip developer_instructions")
    if updated != original:
        config_path.write_text(updated)
        config_path.chmod(0o600)
  '';
in {
  home.file =
    {
      ".codex/AGENTS.md" = {
        source = liveLink "config/codex/AGENTS.md";
        force = true;
      };
      ".claude/CLAUDE.md" = {
        source = liveLink "config/claude/CLAUDE.md";
        force = true;
      };
    }
    // codexAgentRoleLinks;

  home.activation.mergeCodexDeveloperInstructions = lib.hm.dag.entryAfter ["writeBoundary"] ''
    mkdir -p "$HOME/.codex"
    if ! ${pkgs.python3}/bin/python3 ${mergeCodexDeveloperInstructions} \
      "$HOME/.codex/config.toml" ${../../config/codex/developer-instructions.md}; then
      echo "mergeCodexDeveloperInstructions: ~/.codex/config.toml left unchanged" >&2
    fi
  '';
}
