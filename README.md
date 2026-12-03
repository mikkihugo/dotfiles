# dotfiles

Declarative user environment for `Mikki-Bunker`. A single Nix flake pins every
package and tool version; home-manager applies the configuration to `$HOME`.
Secrets are SOPS-encrypted with an age key derived from the SSH ed25519 key —
no separate password, no plaintext credentials in the repo.

## How it works

```
flake.nix           ← nixpkgs + home-manager + sops-nix pins
home/home.nix       ← everything installed and configured in $HOME
secrets/            ← SOPS-encrypted YAML (age backend, .sops.yaml rules)
config/             ← static config files linked into $HOME by home-manager
shell/bash/bashrc   ← on-demand LLM key loader (sourced by HM initExtra)
scripts/secrets-edit   ← sops edit wrapper for SOPS-encrypted YAML
```

`home-manager switch` is the only command needed after any change. It:
1. Builds the Nix derivation (packages, symlinks, shell init)
2. Links config files from `config/` into `~/.config/`
3. Writes generated shell init blocks into `~/.bashrc` / `~/.zshrc`

## New machine setup

```bash
# 1. Install Nix (multi-user, flakes enabled)
curl -L https://nixos.org/nix/install | sh -s -- --daemon
mkdir -p ~/.config/nix
echo 'experimental-features = nix-command flakes' >> ~/.config/nix/nix.conf

# 2. Clone
git clone git@github.com:mikkihugo/dotfiles.git ~/.dotfiles
cd ~/.dotfiles

# 3. Bootstrap
./install.sh
```

`install.sh` now preflights the SOPS age key before Home Manager runs. If this
machine has not been added to `.sops.yaml` yet, bootstrap continues but secret
decryption will stay partial until you add the new `ssh-to-age -i ~/.ssh/id_ed25519.pub`
recipient and re-encrypt the repo secrets.

## Day-to-day

| Task | Command |
|------|---------|
| Apply config changes | `hms` — type it alone; it already includes `switch` |
| Load LLM API keys | `load-ai-keys` |
| Edit SOPS-encrypted secrets | `secrets` (sops $EDITOR) |
| Fetch runtime secret from OpenBao | `bao login -method=oidc && bao kv get kv/<name>` |
| Enter dotfiles maintenance shell | `nix develop ~/.dotfiles` |

## Repo layout

```
flake.nix                    Entry point — nixpkgs/HM/sops-nix pins
home/
  home.nix                   Declarative user config (packages, shell, git, tools)
config/
  starship.toml              Prompt theme (managed by programs.starship)
  direnv/direnv.toml         Direnv settings (strict mode, warn timeout)
  git/                       Git config fragments (linked by programs.git)
secrets/
  api-keys.yaml              SOPS-encrypted LLM gateway + Claude OAuth token
  .sops.yaml                 Encryption rules (which keys can decrypt which files)
shell/
  bash/bashrc                On-demand load-ai-keys function (sourced by HM)
.sops.yaml                   Age key recipients for secret re-encryption
lefthook.yml                 Git hooks: alejandra, statix, deadnix, shellcheck,
                             shfmt, typos, detect-secrets on pre-commit
                             (jj backend does not auto-run these — agents:
                             `lefthook run` / `ergo check`, never raw git/jj)
```

## Secrets

Secrets live in `secrets/api-keys.yaml`, encrypted with [SOPS](https://github.com/getsops/sops)
using [age](https://github.com/FiloSottile/age) keys derived from SSH ed25519 keys.
No GPG, no separate key files — the SSH key you already have is the decryption key.

### View / edit

```bash
# Browse interactively (reveal, copy, edit)
secrets

# Or directly via sops
sops -d secrets/api-keys.yaml          # decrypt to stdout
sops secrets/api-keys.yaml             # open in $EDITOR (re-encrypts on save)

# In-place value update (never redirect stdout — use sops set)
sops set secrets/api-keys.yaml '["llm_mux"]["api_key"]' '"new-value"'
```

### Adding a new machine

```bash
# 1. Get the age pubkey for the new machine's SSH key
ssh-to-age -i ~/.ssh/id_ed25519.pub

# 2. Add it to .sops.yaml under keys:
#    - age: age1...newkey...

# 3. Re-encrypt all secrets with the new recipient
cd ~/.dotfiles
nix develop  # enters maintenance shell with sops available
sops updatekeys secrets/api-keys.yaml

# 4. Commit .sops.yaml + the re-encrypted secrets/api-keys.yaml
```

Until that recipient is added, `./install.sh` can lay down the non-secret parts
of the environment, but any SOPS-backed secrets and services will remain unavailable.

### Secret structure (api-keys.yaml)

```yaml
llm_mux:
    api_key: <gateway key>     # single key for all LLM providers
    base_url: <gateway URL>    # routes OpenAI / Anthropic / Google calls
claude_code:
    oauth_token: <token>       # Claude Code OAuth (bypasses ANTHROPIC_API_KEY)
```

`load-ai-keys` decrypts this file and exports the values as the environment
variables each SDK expects (`OPENAI_API_KEY`, `ANTHROPIC_API_KEY`, etc.).

## What home.nix configures

All user-space config is in `home/home.nix`. It is the single source of truth —
editing a dotfile directly will be overwritten on the next `hms`.

| Section | Purpose |
|---------|---------|
| `home.packages` | CLI tools installed into the user profile |
| `programs.bash` / `programs.zsh` | Shell init (exports DOTFILES_ROOT, sources bashrc) |
| `programs.git` | Git identity, delta pager, aliases |
| `programs.jujutsu` | jj identity and UI settings |
| `programs.direnv` | Auto-load nix shells on `cd` (nix-direnv caches evaluations) |
| `programs.starship` | Cross-shell prompt, config from `config/starship.toml` |
| `programs.zoxide` | Smarter `cd` with frecency scoring |
| `programs.gh` | GitHub CLI settings |

## Code quality (pre-commit hooks)

lefthook runs on every **git** commit (jj does not — run `lefthook run pre-commit`
explicitly). Agent doctrine: Purpose skill `nix-dev-tooling`.

| Hook | What it checks |
|------|---------------|
| `alejandra` | Nix formatting |
| `statix` | Nix anti-patterns |
| `deadnix` | Unused Nix bindings |
| `shellcheck` | Shell script correctness |
| `shfmt` | Shell script formatting |
| `typos` | Spell checking |
| `detect-secrets` | Credential leak prevention |

Also on PATH (see `nix-dev-tooling` runbook): `nom` (`nb`/`nd`/`ns` aliases), `nvd` (via `hms`), `nix-tree`, `nix-locate`.

Run manually: `lefthook run pre-commit`

## Repository checks

Use `scripts/repo-check.sh --lint FILE...` for a changed-file pass with
Alejandra, statix, deadnix, ShellCheck and shfmt. With no arguments,
`scripts/repo-check.sh` runs the two checks that need live host state. The
infra guard comparison reads the canonical files from `INFRA_ROOT` (defaults
to `/srv/infra`). The deployed shell check reads the current user's installed
`~/.local/share/stable-shell/bash` and checks its interpreter. Missing host
inputs fail the corresponding check. `--help` prints usage.

For the matching revision, find the script tests under
`x86_64-linux.checks.test-*` in [Hydra](https://hydra.centralcloud.net). Each
test owns one derivation and a declared source fileset in
`nix/script-checks.nix`. The two retired-surface scans need the files they
search across the repository. The format, statix and deadnix Hydra jobs lint
the whole tree. Activation packages and the Go launcher's tests also run in
Hydra. To inspect one test's derivation without building it, run
`nix eval --raw .#checks.x86_64-linux.test-flake-source.drvPath`.
