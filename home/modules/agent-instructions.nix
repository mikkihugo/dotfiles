# home/modules/agent-instructions.nix — user-level agent instructions
#
# Purpose: the global instruction files every Codex and Claude Code session
# reads live in this repo, so every Home Manager host gets the same rules and
# history keeps every revision.
#
# Consumers:
#   ~/.codex/AGENTS.md            Codex global instructions
#   ~/.codex/agents/*.toml        Codex agent roles (auto-loaded by Codex)
#   ~/.codex/config.toml          developer_instructions key (and, from activation.nix,
#                                 features.mcp_2026_07_28)
#   ~/.agents/skills/<name>       repair-learning, using-skills, purpose-first
#                                 (one store link per skill directory; see the
#                                 owner rule below)
#   ~/.claude/CLAUDE.md           Claude Code global instructions
#   ~/.claude/rules/*.md          Claude Code path-scoped language rules
#
# Contract:
#   - AGENTS.md and CLAUDE.md are store links (read-only):
#     the target always exists, whatever state the host's ~/.dotfiles checkout
#     is in. Change them in this repo and re-run `hms`.
#   - Codex requires regular role files. After linking, copy roles atomically
#     with mode 0600 and preserve differing local files as private backups.
#   - Every file in config/codex/agents is installed (builtins.readDir, no
#     list to keep in step); tests/test_codex_agent_skills.py fails otherwise.
#   - Skills are linked as whole directories. Codex follows a symlinked skill
#     directory but silently skips a skill whose SKILL.md alone is a symlink
#     (openai/codex#9365, #10470, #10976; codex-cli 0.174.0 has no option to
#     change that), so per-file links made repair-learning, using-skills and
#     purpose-first invisible to it. A directory link also carries references/.
#   - Each skill directory has one owner. On a purposeToolSkillSyncHosts host
#     the purpose-tool pod (centralcloud-mcp) mounts ~/.agents and writes the
#     Purpose catalog, using-skills and purpose-first included, as real files
#     (listed in ~/.agents/skills/.purpose-bundle-hash), so Home Manager
#     neither links nor preflights these skills. It seeds a missing repair-learning
#     package after releasing its old link. Everywhere else Home
#     Manager owns them. Without this every `hms` on such a host refused.
#   - Preflight rejects symlinked parents and non-store destination symlinks.
#     Before linking, local regular files are replaced atomically; differing files are
#     first copied to timestamped .pre-dotfiles-YYYYMMDDHHMMSS backups.
#     A skill directory that is still the older per-file layout (real directory,
#     store links only) is accepted and replaced by Home Manager; one holding
#     any local file is refused so no local edit is lost.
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
  hostname,
  purposeSkills,
  ...
}: let
  pythonWithTomlkit = pkgs.python3.withPackages (pythonPackages: [pythonPackages.tomlkit]);
  codexAgentRoleFiles = builtins.attrNames (builtins.readDir ../../config/codex/agents);
  agentSkillDirectories = {
    # Purpose Tool owns the source. Keep the last packaged copy for pins
    # predating the migration so a Home Manager switch cannot drop the skill.
    repair-learning =
      if builtins.pathExists (purposeSkills + "/repair-learning/SKILL.md")
      then purposeSkills + "/repair-learning"
      else ../../config/agents/skills/repair-learning;
    using-skills = purposeSkills + "/using-skills";
    purpose-first = purposeSkills + "/purpose-first";
  };
  # Hosts where the purpose-tool pod syncs its catalog into ~/.agents/skills.
  purposeToolSkillSyncHosts = ["cc-fr-lau-devbox-01"];
  purposeToolSyncedSkills = ["purpose-first" "using-skills" "repair-learning"];
  linkedSkillDirectories = removeAttrs agentSkillDirectories (
    lib.optionals (builtins.elem hostname purposeToolSkillSyncHosts) purposeToolSyncedSkills
  );
  agentSkillLinks = lib.mapAttrs' (skillName: skillSource:
    lib.nameValuePair ".agents/skills/${skillName}" {
      source = skillSource;
      force = true;
    })
  linkedSkillDirectories;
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
      }
      // agentSkillLinks;

    activation = {
      seedRepairLearning = lib.hm.dag.entryAfter ["linkGeneration"] (lib.optionalString (builtins.elem hostname purposeToolSkillSyncHosts) ''
        run ${pkgs.bash}/bin/bash ${./seed-repair-learning.sh} ${agentSkillDirectories.repair-learning}
      '');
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
        check_skill_directory() {
          local path="$1" resolved stray
          if [ -L "$path" ]; then
            resolved=$(readlink -f -- "$path") || resolved=""
            case "$resolved" in /nix/store/*) return 0 ;; esac
            echo "Unsafe agent skill directory (symlink outside the Nix store): $path" >&2
            return 1
          fi
          [ -e "$path" ] || return 0
          if [ ! -d "$path" ]; then
            echo "Unsafe agent skill directory (type): $path" >&2
            return 1
          fi
          stray=$(find "$path" -mindepth 1 ! -type d ! -lname '/nix/store/*' -print -quit)
          if [ -n "$stray" ]; then
            echo "Unsafe agent skill directory (local file would be lost): $stray" >&2
            return 1
          fi
        }
        check_instruction_path "$HOME/.codex" parent
        check_instruction_path "$HOME/.codex/agents" parent
        check_instruction_path "$HOME/.claude" parent
        check_instruction_path "$HOME/.agents" parent
        check_instruction_path "$HOME/.agents/skills" parent
        ${lib.concatMapStringsSep "\n" (skillName: ''
            check_skill_directory "$HOME/.agents/skills/${skillName}"
          '')
          (builtins.attrNames linkedSkillDirectories)}
        check_instruction_path "$HOME/.codex/AGENTS.md" destination
        check_instruction_path "$HOME/.claude/CLAUDE.md" destination
        ${lib.concatMapStringsSep "\n" (roleFile: ''
            check_instruction_path "$HOME/.codex/agents/${roleFile}" destination
          '')
          codexAgentRoleFiles}
        ${pkgs.bash}/bin/bash ${./install-codex-roles.sh} ${../../config/codex/agents} --check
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

      # The Codex role loader refuses symlinks at the final path component.
      installCodexAgentRoles = lib.hm.dag.entryAfter ["linkGeneration"] ''
        run ${pkgs.bash}/bin/bash ${./install-codex-roles.sh} ${../../config/codex/agents}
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
