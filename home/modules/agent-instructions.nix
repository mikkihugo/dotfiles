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
#   ~/.agents/skills/repair-learning/*  reusable repair-learning guidance
#   ~/.claude/CLAUDE.md           Claude Code global instructions
#   ~/.claude/rules/*.md          Claude Code path-scoped language rules
#
# Contract:
#   - AGENTS.md, CLAUDE.md and the agent roles are store links (read-only):
#     the target always exists, whatever state the host's ~/.dotfiles checkout
#     is in. Change them in this repo and re-run `hms`.
#   - Preflight rejects symlinked parents and non-store destination symlinks.
#     Before linking, local regular files are replaced atomically; differing files are
#     first copied to timestamped .pre-dotfiles-YYYYMMDDHHMMSS backups.
#   - ~/.codex/config.toml stays Codex-owned and writable (why it left this
#     repo on 2026-11-19, 8169dc5). Activation sets only its top-level
#     `developer_instructions` value from config/codex/developer-instructions.md
#     with tomlkit (comments, order and every other key preserved) and refuses
#     to write unless every other key parses back identical.
#
# Failure boundary: preflight and collision checks write nothing; subsequent
# writes stay under user home, and dry runs write nothing. A config.toml that
# fails to parse or is a symlink is left untouched and activation warns.
# Activation runs only on hms. Codex takes no lock, so a save between the final
# metadata/content check and rename can be lost.
{
  lib,
  pkgs,
  purposeSkills,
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
  repairLearningRoot = ../../config/agents/skills/repair-learning;
  repairLearningFiles = ["SKILL.md" "references/persona-prompts.md"];
  repairLearningLinks = lib.listToAttrs (map (file:
    lib.nameValuePair ".agents/skills/repair-learning/${file}" {
      source = repairLearningRoot + "/${file}";
      force = true;
    })
  repairLearningFiles);
  mergeCodexDeveloperInstructions = ./merge-codex-developer-instructions.py;
in {
  home = {
    file =
      {
        ".codex/AGENTS.md" = {
          source = ../../config/codex/AGENTS.md;
          force = true;
        };
        ".claude/CLAUDE.md" = {
          source = ../../config/claude/CLAUDE.md;
          force = true;
        };
        # Path-scoped language rules (python, go, rust, nix); each file links
        # individually so ~/.claude/rules stays a real directory.
        ".claude/rules" = {
          source = ../../config/claude/rules;
          recursive = true;
          force = true;
        };
        ".agents/skills/using-skills" = {
          source = purposeSkills + "/using-skills";
          recursive = true;
        };
        ".agents/skills/purpose-first" = {
          source = purposeSkills + "/purpose-first";
          recursive = true;
        };
      }
      // codexAgentRoleLinks
      // repairLearningLinks;

    activation = {
      checkAgentInstructionPaths = lib.hm.dag.entryBefore ["checkLinkTargets"] ''
        check_instruction_path() {
          local path="$1" kind="$2" resolved
          if [ -L "$path" ]; then
            if [ "$kind" = destination ]; then
              resolved=$(readlink -f -- "$path") || resolved=""
              case "$resolved" in /nix/store/*) return 0 ;; esac
            fi
            echo "Unsafe agent instruction path (symlink): $path" >&2
            return 1
          fi
          if [ -e "$path" ]; then
            if { [ "$kind" = parent ] && [ ! -d "$path" ]; } ||
              { [ "$kind" = destination ] && [ ! -f "$path" ]; }; then
              echo "Unsafe agent instruction path (type): $path" >&2
              return 1
            fi
          fi
          resolved=$(realpath -m -- "$path")
          case "$resolved" in
            "$HOME"/*) ;;
            *) echo "Unsafe agent instruction path (outside HOME): $path" >&2; return 1 ;;
          esac
        }
        check_instruction_path "$HOME/.codex" parent
        check_instruction_path "$HOME/.codex/agents" parent
        check_instruction_path "$HOME/.claude" parent
        check_instruction_path "$HOME/.agents" parent
        check_instruction_path "$HOME/.agents/skills" parent
        check_instruction_path "$HOME/.agents/skills/repair-learning" parent
        check_instruction_path "$HOME/.agents/skills/repair-learning/references" parent
        ${lib.concatMapStringsSep "\n" (file: ''
            check_instruction_path "$HOME/.agents/skills/repair-learning/${file}" destination
          '')
          repairLearningFiles}
        check_instruction_path "$HOME/.codex/AGENTS.md" destination
        check_instruction_path "$HOME/.claude/CLAUDE.md" destination
        ${lib.concatMapStringsSep "\n" (roleFile: ''
            check_instruction_path "$HOME/.codex/agents/${roleFile}" destination
          '')
          codexAgentRoleFiles}
      '';

      backupAgentInstructions = lib.hm.dag.entryBetween ["linkGeneration"] ["installPackages" "writeBoundary"] ''
        instruction_destinations=()
        instruction_sources=()
        backup_instruction() {
          local destination="$1" source="$2" backup
          if [ -f "$destination" ] && [ ! -L "$destination" ]; then
            if ! cmp -s "$destination" "$source"; then
              backup="$destination.pre-dotfiles-$(date +%Y%m%d%H%M%S)"
              if [ -e "$backup" ] || [ -L "$backup" ]; then
                echo "Backup already exists: $backup" >&2
                return 1
              fi
              if ! run cp -p -- "$destination" "$backup"; then
                echo "Failed to back up agent instruction: $destination" >&2
                return 1
              fi
            fi
            instruction_destinations+=("$destination")
            instruction_sources+=("$source")
          fi
        }
        backup_instruction "$HOME/.codex/AGENTS.md" ${../../config/codex/AGENTS.md}
        backup_instruction "$HOME/.claude/CLAUDE.md" ${../../config/claude/CLAUDE.md}
        ${lib.concatMapStringsSep "\n" (roleFile: ''
            backup_instruction "$HOME/.codex/agents/${roleFile}" ${../../config/codex/agents + "/${roleFile}"}
          '')
          codexAgentRoleFiles}
        ${lib.concatMapStringsSep "\n" (file: ''
            backup_instruction "$HOME/.agents/skills/repair-learning/${file}" ${repairLearningRoot + "/${file}"}
          '')
          repairLearningFiles}
        replace_instruction() {
          local destination="$1" source="$2" tmp="$1.dotfiles-tmp-$$"
          if ! run ln -s -- "$source" "$tmp"; then
            echo "Failed to create agent instruction link: $destination" >&2
            return 1
          fi
          if ! run mv -T -f -- "$tmp" "$destination"; then
            run rm -f -- "$tmp"
            echo "Failed to replace agent instruction: $destination" >&2
            return 1
          fi
        }
        for i in "''${!instruction_destinations[@]}"; do
          replace_instruction "''${instruction_destinations[$i]}" "''${instruction_sources[$i]}"
        done
      '';

      mergeCodexDeveloperInstructions = lib.hm.dag.entryAfter ["writeBoundary"] ''
        run mkdir -p "$HOME/.codex"
        if ! run ${pythonWithTomlkit}/bin/python3 ${mergeCodexDeveloperInstructions} \
          "$HOME/.codex/config.toml" ${../../config/codex/developer-instructions.md}; then
          echo "mergeCodexDeveloperInstructions: ~/.codex/config.toml left unchanged" >&2
        fi
      '';
    };
  };
}
