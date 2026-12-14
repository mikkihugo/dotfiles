# shellcheck shell=bash
# Purpose: Export Engine org NIX_CONFIG before dotfiles flake admission.
# Consumer: .envrc — remote builds default (max-jobs from builders-nix-config.json).
# Contract: Thin wrapper around nix/cache/org-nix-config.sh; data owner is Engine.
#   Engine's activator is engine_org_nix_config_activate (org-nix-config/v5),
#   rooted by ENGINE_ORG_NIX_CONFIG_ROOT. An Engine checkout that predates it
#   fails with a message naming the checkout instead of exit 127.

_engine_org_nix_activate() {
  local root="${ENGINE_ORG_NIX_CONFIG_ROOT:-${REPOSITORY_OPERATOR_ORG_NIX_CONFIG_ROOT:-${SINGULARITY_ENGINE_ROOT:-}}}"
  if [[ -z "$root" || ! -f "$root/nix/cache/org-nix-config.sh" ]]; then
    for root in "${HOME}/code/singularity-engine" "/home/mhugo/code/singularity-engine"; do
      if [[ -f "$root/nix/cache/org-nix-config.sh" ]]; then
        break
      fi
      root=""
    done
  fi
  [[ -n "$root" && -f "$root/nix/cache/org-nix-config.sh" ]] || {
    echo "dotfiles org-direnv: missing Engine nix/cache/org-nix-config.sh (set ENGINE_ORG_NIX_CONFIG_ROOT)" >&2
    return 1
  }
  # shellcheck source=/dev/null
  source "$root/nix/cache/org-nix-config.sh" || return $?
  # `command -v`, not `declare -F`: under zsh, `declare -F` succeeds for an
  # undefined function name, so the guard would pass and the call exit 127.
  command -v engine_org_nix_config_activate >/dev/null 2>&1 || {
    echo "dotfiles org-direnv: $root/nix/cache/org-nix-config.sh does not define engine_org_nix_config_activate; the Engine checkout is too old (update it or set ENGINE_ORG_NIX_CONFIG_ROOT to a current one)" >&2
    return 1
  }
  ENGINE_ORG_NIX_CONFIG_ROOT="$root" engine_org_nix_config_activate || return $?
}
_engine_org_nix_activate
