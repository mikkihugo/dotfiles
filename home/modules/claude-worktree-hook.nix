# home/modules/claude-worktree-hook.nix — Claude Code worktrees live in the
# shared `<repo>/.worktrees/` lane pool, not `<repo>/.claude/worktrees/`.
#
# Claude Code has no settings key for the worktree directory (`worktree.*` only
# has baseRef, symlinkDirectories and sparsePaths); the documented way to place
# worktrees elsewhere is a WorktreeCreate hook whose last stdout line is the
# path, paired with a WorktreeRemove hook. Both hooks fire for EnterWorktree,
# `claude --worktree` and Agent `isolation: "worktree"`.
#
#   scripts/claude-worktree-hook         create: `ergo lane create` when the
#                                        repository is enrolled, else
#                                        `git worktree add` from the default
#                                        remote branch. remove: refuses dirty or
#                                        unpushed worktrees, never rm -rf.
#   scripts/merge-claude-worktree-hooks  registers it in ~/.claude/settings.json
#                                        (a Claude-owned mutable file, so merged,
#                                        not symlinked).
{
  config,
  lib,
  pkgs,
  ...
}: let
  hook = pkgs.writeShellApplication {
    name = "claude-worktree-hook";
    runtimeInputs = with pkgs; [coreutils git gnugrep gnused jq openssh];
    text = builtins.readFile ../../scripts/claude-worktree-hook;
  };
  merge = pkgs.writeShellApplication {
    name = "merge-claude-worktree-hooks";
    runtimeInputs = with pkgs; [coreutils jq];
    text = builtins.readFile ../../scripts/merge-claude-worktree-hooks;
  };
  hookPath = "${config.home.homeDirectory}/.local/bin/claude-worktree-hook";
in {
  home.file.".local/bin/claude-worktree-hook" = {
    source = "${hook}/bin/claude-worktree-hook";
    executable = true;
    force = true;
  };

  home.activation.configureClaudeWorktreeHook = lib.hm.dag.entryAfter ["writeBoundary"] ''
    run ${merge}/bin/merge-claude-worktree-hooks \
      ${config.home.homeDirectory}/.claude/settings.json ${hookPath}
  '';
}
