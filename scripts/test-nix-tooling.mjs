import assert from "node:assert/strict";
import { readdir, readFile, mkdtemp, mkdir, writeFile } from "node:fs/promises";
import { spawnSync } from "node:child_process";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import test from "node:test";

// home/modules/git-auto-backup.nix and home/modules/forgejo-pr-autofix.nix were
// removed 2026-09-11 (commit head ffcb4629). They belonged to the operator tier
// (`/srv/infra/clusters/default/...` and `/srv/infra/hosts/_shared/...`),
// not Home Manager; tests that asserted their home-manager-side contracts moved
// with them. The borgmatic test below still asserts the negative —
// `home/home.nix` does NOT import git-auto-backup.nix — which is the remaining
// ~/.dotfiles↔/srv/infra boundary contract.

const contractRoot = resolve(process.env.DOTFILES_CONTRACT_ROOT ?? ".");
const source = async (path) => readFile(join(contractRoot, path), "utf8");

const listBody = (text, pattern, label) => {
  const match = text.match(pattern);
  assert.ok(match, `${label} list was not found`);
  return match[1];
};

const packageEntry = (name) => new RegExp(
  `^\\s*${name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}(?:\\s|#|$)`,
  "m",
);

test("Home Manager preserves the requested Forgejo and fast-Nix toolchain without tea", async () => {
  const packages = await source("home/modules/packages.nix");
  const entries = listBody(
    packages,
    /home\.packages\s*=\s*with pkgs;\s*\[([\s\S]*?)\n\s*\];/,
    "home.packages",
  );

  for (const name of [
    "forgejo-cli",
    "nixd",
    "alejandra",
    "statix",
    "deadnix",
    "nix-tree",
    "nix-output-monitor",
    "nix-fast-build",
    "nh",
    "comma",
    "nix-diff",
    "nix-du",
    "nurl",
    "nix-index",
    "psmisc",
  ]) {
    assert.match(entries, packageEntry(name), `missing home package ${name}`);
  }

  assert.doesNotMatch(packages, /\bteaLatest\b/);
  assert.doesNotMatch(packages, /gitea\.com\/gitea\/tea\/releases/);
  assert.doesNotMatch(entries, /^\s*tea(?:\s|#|$)/m);
});

test("Home Manager owns nix-index database refresh wiring", async () => {
  const home = await source("home/home.nix");
  assert.match(home, /\.\/modules\/nix-index\.nix/);

  const nixIndex = await source("home/modules/nix-index.nix");
  assert.match(nixIndex, /NH_HOME_FLAKE\s*=\s*"\$HOME\/\.dotfiles"/);
  assert.match(nixIndex, /systemd\.user\.services\.nix-index-update/);
  assert.match(nixIndex, /systemd\.user\.timers\.nix-index-update/);
  assert.match(nixIndex, /OnCalendar\s*=\s*"weekly"/);
  assert.match(nixIndex, /Persistent\s*=\s*true/);

  const dotfilesTimer = await source("home/modules/dotfiles-auto-update.nix");
  assert.match(dotfilesTimer, /OnCalendar\s*=\s*"hourly"/);
  assert.match(dotfilesTimer, /RandomizedDelaySec\s*=\s*"5min"/);
  assert.doesNotMatch(dotfilesTimer, /OnBootSec|OnUnitActiveSec/);
  assert.doesNotMatch(dotfilesTimer, /network-online\.target/);
});

test("Home Manager raises the systemd user-manager nofile limit", async () => {
  const home = await source("home/home.nix");
  const limits = await source("home/modules/systemd-limits.nix");
  assert.match(home, /\.\/modules\/systemd-limits\.nix/, "home.nix must import systemd-limits.nix");
  assert.match(
    limits,
    /xdg\.configFile\."systemd\/user\.conf\.d\/50-nofile\.conf"\.text\s*=\s*''[\s\S]*DefaultLimitNOFILE=524288:524288/,
    "missing durable systemd user-manager nofile drop-in",
  );
});

test("Home Manager activation does not launch emergency backup jobs", async () => {
  const backup = await source("home/modules/home-emergency-backup.nix");
  assert.match(backup, /X-SwitchMethod\s*=\s*"keep-old"/);
});

test("mutable home sweeps serialize and report bounded lock failures", async () => {
  const emergencyBackup = await source("home/modules/home-emergency-backup.nix");
  assert.match(emergencyBackup, /home-mutable-workspace-sweep\.lock/);
  assert.match(emergencyBackup, /flock --exclusive --wait/);
  assert.doesNotMatch(
    emergencyBackup,
    /--wait\s+\d+[hms]/,
    "flock --wait only accepts integer seconds; time suffixes like 12h are invalid and silently break service startup",
  );
  assert.match(emergencyBackup, /mutable sweep lock unavailable/);
});
test("home emergency backup ssh command keeps long uploads alive on Hetzner Storage Box", async () => {

  const emergencyBackup = await source("home/modules/home-emergency-backup.nix");
  // The ssh command must include an SSH keepalive so a 9GB emergency backup
  // doesn't idle-disconnect from the Storage Box mid-upload. Without it the
  // borg create run dies around 28min wall time with "Connection closed by
  // remote host" (observed 2026-09-04 → 2026-09-05).
  assert.match(
    emergencyBackup,
    /-o\s+ServerAliveInterval=\d+/,
    "sshCommand must include -o ServerAliveInterval=<seconds>",
  );
  assert.match(
    emergencyBackup,
    /-o\s+ServerAliveCountMax=\d+/,
    "sshCommand must include -o ServerAliveCountMax=<count>",
  );
  // The ssh command variable itself must wrap those flags; a one-off copy in
  // a different location is not the same contract.
  assert.match(
    emergencyBackup,
    /sshCommand\s*=\s*"[^"]*-o\s+ServerAliveInterval/m,
  );
});
test("home emergency backup ssh command never shares an ssh connection with sibling jobs", async () => {
  const emergencyBackup = await source("home/modules/home-emergency-backup.nix");
  // home-emergency-backup-* and hot-source-* use this sshCommand against the
  // same Storage Box accounts, and ~/.ssh/config's `Host *` enables
  // ControlMaster auto + ControlPersist. A shared master lets one job's exit
  // tear down the sibling's session: fsn1 failed 13/13 runs 2026-09-11 →
  // 2026-09-22 with "Connection closed by remote host", each within 0-134s of
  // a same-account hot-source cycle boundary.
  assert.match(
    emergencyBackup,
    /sshCommand\s*=\s*"[^"]*-o\s+ControlMaster=no[^"]*-o\s+ControlPath=none/m,
    "sshCommand must disable ssh connection sharing (ControlMaster=no, ControlPath=none)",
  );
});


test("borgmatic worktree backup remains; hot-source timers and jobs are gone", async () => {
  const backup = await source("home/modules/home-emergency-backup.nix");
  const home = await source("home/home.nix");

  assert.match(home, /\.\/modules\/home-emergency-backup\.nix/);
  // Per-workspace cache directories under ~/.local/{share,state}/singularity-engine
  // workspaces must be excluded. On 2026-09-04 the home emergency backup failed
  // because mode 0700 mix/hex/rebar3 dirs inside durable-lease-recover-recovery-*
  // paths rejected traversal with EACCES and borgmatic aborted with exit status 80.
  assert.match(
    backup,
    /workspaces\/\*\/root-\*\/(?:mix|hex|rebar3|erlang|python|node|direnv)/,
    "singularity-engine per-workspace cache dirs must be excluded",
  );
  assert.doesNotMatch(
    home,
    /\.\/modules\/git-auto-backup\.nix/,
    "legacy mutating git snapshots must be retired when Borgmatic is enabled",
  );
  for (const root of [".dotfiles", ".dotfiles-worktrees", "code", "workspaces", "backups"]) {
    assert.match(backup, new RegExp(`\\$\\{homeDir\\}\\/${root.replaceAll(".", "\\.")}`));
  }
  assert.match(backup, /"\/srv\/infra"/);
  // 2026-10-31: hot-source hel1/fsn1 systemd jobs removed (disk saturation).
  assert.doesNotMatch(backup, /hotSourceRunner|hotSourceTimersEnabled|hotConfigPath/);
  assert.doesNotMatch(backup, /nameValuePair "hot-source-\$\{name\}"/);
  // No live borgmatic.d/hot-source-*.yaml config publication (retire may still rm orphans).
  assert.doesNotMatch(backup, /nameValuePair "borgmatic\.d\/hot-source-/);
  assert.match(backup, /retireHotSourceBackup/);
  assert.match(backup, /worktreeRoot = "\$\{homeDir\}\/code\/worktrees"/);
  assert.match(backup, /worktrees-hel1 = \{/);
  assert.match(backup, /worktrees-fsn1 = \{/);
  assert.match(backup, /OnCalendar\s*=\s*"\*-\*-\* 02:30:00"/);
  assert.match(backup, /OnCalendar\s*=\s*"\*-\*-\* 03:30:00"/);
  assert.match(backup, /worktreeRunner = name: borgRunner "worktrees-\$\{name\}" \(worktreeConfigPath name\) "--wait 21600"/);
  assert.match(backup, /match_archives = "sh:\$\{backupHost\}-worktrees-\$\{name\}-\*"/);
  // the daily whole-home emergency backup must not walk the lane worktrees either
  assert.match(backup, /"\$\{homeDir\}\/\.cache"\n(?:\s*#.*\n)*\s*"\$\{homeDir\}\/code\/worktrees"/);
  assert.match(backup, /Type\s*=\s*"exec"/);
  assert.match(backup, /Nice\s*=\s*19/);
  assert.match(backup, /IOSchedulingClass\s*=\s*"idle"/);
  assert.match(backup, /lock="\$XDG_RUNTIME_DIR\/borgmatic-worktrees\.lock"/);
  assert.match(backup, /flock \$\{lockMode\} -E 75 "\$lock"/);
  assert.match(backup, /borgmatic[^\n]*create/);
  assert.match(backup, /borg_hot_source_passphrase/);
  assert.match(backup, /BORG_PASSPHRASE/);
  assert.match(backup, /repo-info[\s\S]*repo-create --encryption repokey/);
  assert.doesNotMatch(backup, /repo-create --encryption none/);
  assert.match(backup, /create prune compact/);
  assert.match(backup, /make_parent_directories\s*=\s*true/);
  assert.match(backup, /unsafe_skip_path_validation_before_create\s*=\s*true/);
  assert.doesNotMatch(backup, /GIT_INDEX_FILE|git\s+add|update-ref|refs\/backup/);
  for (const excluded of ["**/target", "**/.target", "**/node_modules", "**/.direnv"]) {
    assert.match(
      backup,
      new RegExp(excluded.replaceAll(".", "\\.").replaceAll("*", "\\*").replaceAll("/", "\\/")),
    );
  }
  // .cache uses a regex exclude (not **/ glob) so a source root under .cache is kept.
  assert.match(backup, /re:\(\^\|\/\)\\\\\.cache\$/);
  // Home emergency backup must skip both Cargo target spellings too.
  assert.match(backup, /\$\{homeDir\}\/\*\*\/target/);
  assert.match(backup, /\$\{homeDir\}\/\*\*\/\.target/);
});

test("Home Manager gives every managed agent client a deterministic UTF-8 locale", async () => {
  const home = await source("home/home.nix");
  const localeEnvironment = listBody(
    home,
    /localeEnvironment\s*=\s*\{([\s\S]*?)\n\s*\};/,
    "localeEnvironment",
  );

  assert.match(localeEnvironment, /^\s*LANG\s*=\s*"C\.UTF-8";/m);
  assert.match(localeEnvironment, /^\s*LC_ALL\s*=\s*"C\.UTF-8";/m);
  assert.match(home, /sessionVariables\s*=\s*localeEnvironment\s*\/\/\s*\{/);
  assert.match(home, /systemd\.user\.sessionVariables\s*=\s*localeEnvironment\s*\/\/\s*\{/);
  assert.match(
    home,
    /BASH_ENV\s*=\s*"\$HOME\/\.dotfiles\/shell\/bash\/agent-shell-env\.sh"/,
  );
});

test("NixOS owns the JCode units; Home Manager must not shadow them", async () => {
  const home = await source("home/home.nix");
  assert.match(home, /\.\/modules\/jcode-server\.nix/);

  const service = await source("home/modules/jcode-server.nix");
  assert.match(service, /lib\.toLower hostname == "cc-se-sto-devbox-01"/);

  // jcode-server and jcode-webtty are systemd *user* services declared by NixOS
  // in /srv/infra/.../swarm-runtime.nix. Home Manager writes
  // ~/.config/systemd/user, which takes precedence over /etc/systemd/user, so
  // redeclaring either name here silently shadows the system unit. That is how
  // jcode-webtty ended up piping jcode-tui straight into ttyd with no socket,
  // losing the 7681 bind to a hand-started webtty-manual.service and restarting
  // 38 times in 5 minutes (2026-08-08).
  assert.doesNotMatch(
    service,
    /systemd\.user\.services\.jcode-server\b/,
    "jcode-server is owned by NixOS; declaring it here shadows the system unit",
  );
  assert.doesNotMatch(
    service,
    /systemd\.user\.services\.jcode-webtty\b/,
    "jcode-webtty is owned by NixOS; declaring it here shadows the system unit",
  );

  // The jcode-tui launcher stays Home Manager's, and keeps its tmux persistence.
  assert.match(service, /name\s*=\s*"jcode-tui"/);
  assert.match(
    service,
    /runtimeDir="\/run\/user\/\$\(\$\{pkgs\.coreutils\}\/bin\/id -u\)"/,
  );
  assert.doesNotMatch(service, /runtimeDir="\/tmp/);
  assert.match(service, /tmuxSocket="\$runtimeDir\/jcode-ui\.tmux\.sock"/);
  assert.match(
    service,
    /tmux}\/bin\/tmux -S "\$tmuxSocket" new-session -A -s jcode-ui "\$\{jcodeLauncher\}\/bin\/jcode"/,
  );

  assert.doesNotMatch(
    service,
    /ExecStartPre|rm\s+-f.*jcode(?:-daemon\.lock|\.sock)/,
    "must not delete another daemon's live lock or socket",
  );
  assert.doesNotMatch(
    service,
    /ttyd[^"\n]*(?:0\.0\.0\.0|\[::\]|--credential|jcode connect)/,
    "WebTTY must remain loopback-only and credential-free behind SSH",
  );
});

test("JCode keeps one runtime with direct-preferred K3 and M3 plus explicit gateway fallbacks", async () => {
  const home = await source("home/home.nix");
  const service = await source("home/modules/jcode-server.nix");
  const aiTools = await source("home/modules/ai-tools.nix");
  const providers = await source("home/modules/jcode-providers.nix");
  const preferences = await source("config/jcode/shared-preferences.toml");
  const prompt = await source("config/jcode/swarm-prompt.md");

  assert.match(home, /\.\/modules\/jcode-providers\.nix/);

  assert.match(service, /jcodeLauncher\s*=\s*pkgs\.writeShellApplication/);
  assert.match(service, /name\s*=\s*"jcode"/);
  // jcodeLauncher must stay OUT of home.packages: it is a writeShellApplication
  // named "jcode", so listing it collides in pkgs.buildEnv with ai-tools.nix's
  // jcodeGatewayWrapper on non-swarm hosts. The swarm CLI launcher is jcode's
  // install_release wrapper; the watchdog reaches castle via store-path PATH.
  assert.match(service, /packages\s*=\s*\[jcodeTui\]/);
  assert.doesNotMatch(service, /packages\s*=\s*\[[^\]]*jcodeLauncher/);
  assert.doesNotMatch(service, /file\."\.local\/bin\/jcode"/);
  assert.match(service, /jcode-swarm-fleet-watchdog\.service\.d\/50-server-jcode/);
  assert.match(service, /jcode-swarm-fleet-watchdog\.service\.d\/95-server-jcode-path/);
  assert.match(service, /\[Service\]\n\s*Environment=PATH=\$\{jcodeLauncher\}/);
  assert.match(service, /jcode-swarm-fleet-watchdog\.timer\.d\/10-calendar/);
  assert.match(service, /OnCalendar=\*:0\/5/);
  assert.match(
    aiTools,
    /isSwarmDevbox\s*=\s*lib\.toLower hostname == "cc-se-sto-devbox-01"/,
  );
  assert.match(aiTools, /mkIf\s*\(!isSwarmDevbox\)/);
  assert.match(aiTools, /install_release/);
  assert.match(
    service,
    /unset[\s\S]*JCODE_PROVIDER_LLM_GATEWAY_API_KEY[\s\S]*KIMI_API_KEY/,
  );
  // The jcode-server ExecStart (and therefore its --model routing) moved to the
  // NixOS unit in /srv/infra/.../swarm-runtime.nix. Home Manager must not
  // redeclare it, or it shadows the system unit — see the anti-shadowing test
  // above. Only the launcher's provider hygiene is Home Manager's contract here.
  assert.doesNotMatch(service, /--provider-profile llm-gateway/);
  assert.match(
    service,
    /tmux}\/bin\/tmux -S "\$tmuxSocket" new-session -A -s jcode-ui "\$\{jcodeLauncher\}\/bin\/jcode"/,
  );
  assert.match(
    service,
    /paneStartCommand=.*pane_start_command[\s\S]*\$\{jcodeLauncher\}\/bin\/jcode[\s\S]*kill-session -t jcode-ui/,
  );
  assert.doesNotMatch(service, /JCODE_RUNTIME_DIR|runtime-allowlisted/);

  for (const provider of ["minimax", "ollama-cloud", "kimi"]) {
    assert.match(
      aiTools,
      new RegExp(`claude\\|openai[^\\n]*${provider}`),
      `the JCode wrapper must allow the managed ${provider} profile`,
    );
    assert.match(
      aiTools,
      new RegExp(`"${provider}\\tOpenAI-compatible`),
      `jcode provider list must expose ${provider}`,
    );
  }
  assert.ok(
    aiTools.includes("minimax\tOpenAI-compatible\thttps://api.minimax.io/v1 (MiniMax-M3, MiniMax-M3.1-Flash-Preview)"),
    "the MiniMax listing must include M3 and M3.1 Flash",
  );
  assert.ok(
    aiTools.includes("ollama-cloud\tOpenAI-compatible\thttps://ollama.com/v1 (glm-5.3, glm-5.3-flash, deepseek-v4.1-flash)"),
    "the direct Ollama listing must match the managed model profile",
  );
  assert.ok(
    aiTools.includes("kimi\tOpenAI-compatible\thttps://api.kimi.com/coding/v1 (k3)"),
    "Kimi Code must be listed under its jcode provider id",
  );
  assert.match(aiTools, /claude\|openai\|minimax\|ollama-cloud\|kimi\|kimi-code\) return 0 ;;/);
  assert.doesNotMatch(aiTools, /byteplus-ark|BYTEPLUS_ARK_API_KEY|ark\.ap-southeast\.bytepluses\.com/);
  assert.doesNotMatch(preferences, /byteplus-ark|BYTEPLUS_ARK_API_KEY|ark\.ap-southeast\.bytepluses\.com/);
  assert.doesNotMatch(preferences, /id = "deepseek-v4-flash"/);
  assert.match(preferences, /id = "deepseek-v4\.1-flash"/);
  assert.match(providers, /rm -f -- "\$provider_dir\/byteplus-ark\.env"/);
  assert.doesNotMatch(providers, /BYTEPLUS_ARK_API_KEY|byteplus_ark_api_key|ark\.ap-southeast\.bytepluses\.com/);
  assert.doesNotMatch(aiTools, /minimax-direct/, "the retired minimax-direct profile must not be allowed or listed");
  assert.match(aiTools, /\*\) return 1 ;;/, "unknown providers must remain denied");
  assert.match(aiTools, /oauth_login_provider\(\)/);
  assert.match(aiTools, /claude\|openai\) return 0 ;;/);
  assert.match(aiTools, /provider_requested="''\$\{args\[\$i\]\}"/);
  assert.match(aiTools, /provider_requested="\$provider"/);
  assert.match(
    aiTools,
    /provider_arg_count" -ne 1 \] \|\| ! oauth_login_provider "\$provider_requested"/,
    "login must reject duplicate flags and keep every spelling OAuth-only",
  );
  assert.equal(aiTools.match(/provider_arg_count=\$\(\(provider_arg_count \+ 1\)\)/g)?.length, 3);
  assert.match(
    aiTools,
    /claude\|openai\)[\s\S]*?provider_arg_count" -ne 0[\s\S]*?not both/,
    "positional OAuth login must reject every additional provider flag",
  );

  assert.match(
    providers,
    /kimi_api_key\s*=\s*\{[\s\S]*?key\s*=\s*"sf\/env\/KIMI_API_KEY";[\s\S]*?mode\s*=\s*"0600";/,
  );
  assert.match(providers, /config\.sops\.secrets\.kimi_api_key\.path/);
  assert.match(providers, /config\.sops\.secrets\.minimax_api_key\.path/);
  assert.match(providers, /config\.sops\.secrets\.llm_gateway_api_key\.path/);
  assert.match(providers, /kimi\.env/);
  assert.match(providers, /KIMI_API_KEY/);
  assert.match(providers, /"\$provider_dir\/minimax\.env"/);
  assert.doesNotMatch(providers, /minimax-direct/);
  assert.match(providers, /MINIMAX_API_KEY/);
  assert.match(providers, /provider-llm-gateway\.env/);
  assert.match(providers, /JCODE_PROVIDER_LLM_GATEWAY_API_KEY/);
  assert.match(providers, /chmod 600/);
  assert.match(providers, /jcode-preferences/);
  assert.match(providers, /shared-preferences\.toml/);
  assert.match(providers, /swarm-prompt\.md/);
  assert.match(providers, /systemd\.user\.services\.jcode-provider-config/);
  assert.match(providers, /Requires\s*=\s*\["sops-nix\.service"\]/);
  assert.match(providers, /After\s*=\s*\["sops-nix\.service"\]/);
  assert.match(providers, /Before\s*=\s*\["jcode-server\.service"\]/);
  assert.doesNotMatch(providers, /home\.activation\.configureJcodeProviders/);
  // jcode-server itself is a NixOS unit now. Home Manager keeps the ordering
  // against its own jcode-provider-config through a systemd drop-in, which adds
  // the dependency without redefining (and therefore shadowing) the unit.
  assert.match(
    service,
    /jcode-server\.service\.d\/10-provider-config\.conf/,
  );
  assert.match(service, /Requires=jcode-provider-config\.service/);
  assert.match(service, /After=jcode-provider-config\.service/);
  assert.doesNotMatch(
    providers,
    /(?:KIMI_API_KEY|MINIMAX_API_KEY|JCODE_PROVIDER_LLM_GATEWAY_API_KEY)\s*=\s*"[A-Za-z0-9_-]{16,}"/,
  );

  // Commit 3b827f74 removed the managed allowlist so additional providers
  // remain visible. An absent list leaves routes unfiltered in JCode.
  assert.doesNotMatch(preferences, /^model_picker_providers\s*=/m);
  assert.match(preferences, /cross_provider_failover\s*=\s*"(manual|countdown)"/);
  assert.match(preferences, /trusted_external_sources\s*=\s*\[\]/);
  assert.match(preferences, /trusted_external_source_paths\s*=\s*\[\]/);
  assert.match(preferences, /\[providers\.llm-gateway\]/);
  assert.match(preferences, /base_url\s*=\s*"https:\/\/llm-gateway\.centralcloud\.com\/v1"/);
  // MiniMax uses J-Code's built-in `minimax` provider (api.minimax.io; China
  // endpoint is opt-in via JCODE_MINIMAX_CN), not a separately named profile.
  assert.match(preferences, /default_provider\s*=\s*"minimax"/);
  assert.match(preferences, /default_model\s*=\s*"minimax:MiniMax-M3"/);
  assert.doesNotMatch(preferences, /minimax-direct/);
  assert.doesNotMatch(preferences, /api\.minimaxi\.com/);

  assert.match(prompt, /direct `kimi:k3`/);
  assert.match(prompt, /direct `minimax:MiniMax-M3`/);
  assert.doesNotMatch(prompt, /minimax-direct/);
  assert.match(prompt, /`llm-gateway:kimi-for-coding\/k3`/);
  assert.match(prompt, /`llm-gateway:minimax-coding-plan\/MiniMax-M3`/);
  assert.doesNotMatch(prompt, /`llm-gateway:opencode-go\/kimi-k3`/);
  assert.doesNotMatch(prompt, /`llm-gateway:minimax\/MiniMax-M3`/);
  assert.doesNotMatch(prompt, /Never route (?:MiniMax M3|K3) through `llm-gateway`/);
});

test("shell aliases consume the managed Nix tooling", async () => {
  const shell = await source("home/modules/shell.nix");
  // Keep automation non-interactive (no --ask), and require an explicit
  // profile selection. Without -c, nh matches homeConfigurations on $USER and
  // picks the generic "mhugo" fallback, which is built with hostname = "" —
  // every host-gated module then evaluates false and activation silently
  // removes those services. current-home-profile is the same resolver the
  // .local/bin/home-manager wrapper uses.
  // The pinned part is the nh invocation itself: no --ask, and always -c with
  // the profile resolver. A prefix is allowed so the alias can guard before it
  // builds -- the primary checkout is routinely parked on another agent's lane,
  // and hms would otherwise deploy that tree silently (dotfiles#33). What must
  // not drift is everything after the guard, which is still matched exactly.
  // The checkout is admitted through the source helper, never a bare path,
  // and nh does not run when admission fails.
  const hmsAlias = /^\s*hms\s*=\s*''[\s\S]*?\( flake_ref="\$\(bash "\$HOME\/\.dotfiles\/scripts\/lib\/flake-source\.sh" "\$HOME\/\.dotfiles"\)" && nh home switch "\$flake_ref" -c "\$\("\$HOME\/\.dotfiles\/scripts\/current-home-profile"\)" \)'';/m;
  assert.match(shell, hmsAlias);
  assert.doesNotMatch(shell, /nh home switch "\$HOME\/\.dotfiles"/);
  assert.doesNotMatch(shell, /hms\s*=\s*\S*nh home switch[^;]*--ask/);
  // hms must never activate without naming the configuration.
  const hmsLine = shell.match(/^\s*hms\s*=.*$/m)[0];
  assert.match(hmsLine, /-c /);
  assert.match(hmsLine, /current-home-profile/);
  assert.match(shell, /nixwhy\s*=\s*"nix-diff /);
  assert.match(shell, /nixdu\s*=\s*"nix-du /);
});

test("the Home Manager wrapper preserves an explicitly requested flake", async () => {
  const shell = await source("home/modules/shell.nix");
  const wrapper = listBody(
    shell,
    /"\.local\/bin\/home-manager"\s*=\s*\{[\s\S]*?text\s*=\s*''([\s\S]*?)\n\s*'';/,
    "home-manager wrapper",
  );

  assert.match(wrapper, /has_explicit_flake=0/);
  assert.match(wrapper, /--flake\|--flake=\*\|-f\|-f\?\*\)/);
  assert.match(
    wrapper,
    /if \[\[ "\$has_explicit_flake" -eq 0 \]\]; then[\s\S]*?flake_ref="\$\(bash "\$HOME\/\.dotfiles\/scripts\/lib\/flake-source\.sh" "\$HOME\/\.dotfiles"\)"\n\s*set -- --flake "\$flake_ref#\$\("\$HOME\/\.dotfiles\/scripts\/current-home-profile"\)" "\$@"/,
  );
  assert.doesNotMatch(wrapper, /--flake "\$HOME\/\.dotfiles#/);
  assert.match(wrapper, /set -euo pipefail/);
  assert.match(
    wrapper,
    /exec "\$real_home_manager" switch[\s\S]*?--extra-experimental-features 'nix-command flakes'[\s\S]*?"\$@"/,
  );
});

test("the maintenance shell supplies every executable used by the canonical check", async () => {
  const flake = await source("flake.nix");
  const entries = listBody(
    flake,
    /devShells\.default\s*=\s*maintenance-pkgs\.mkShell\s*\{[\s\S]*?packages\s*=\s*with maintenance-pkgs;\s*\[([\s\S]*?)\n\s*\];/,
    "maintenance devShell packages",
  );

  for (const name of ["nodejs_26", "python314", "nix-fast-build"]) {
    assert.match(entries, packageEntry(name), `maintenance shell is missing ${name}`);
  }

  assert.doesNotMatch(
    entries,
    packageEntry("mise"),
    "mise is Home Manager-owned and must not trigger a maintenance-shell build",
  );
});

test("Home Manager does not include the retired Hermes agent", async () => {
  const flake = await source("flake.nix");
  const home = await source("home/home.nix");

  assert.doesNotMatch(flake, /\bhermes-agent\b/);
  assert.doesNotMatch(home, /hermes-(?:proxy|tui)\.nix/);
});

test("Home Manager uses the nixpkgs mise package without a private overlay", async () => {
  const flake = await source("flake.nix");
  const home = await source("home/home.nix");
  const packages = await source("home/modules/packages.nix");
  const bootstrap = await source("bootstrap/steps/20-home-manager.sh");
  const updater = await source("home/modules/mise-auto-update.nix");

  assert.doesNotMatch(flake, /overlays\/mise\.nix/);
  assert.match(home, /programs\.mise\s*=\s*\{/);
  assert.match(home, /package\s*=\s*pkgs\.mise;/);
  assert.doesNotMatch(packages, /^\s*mise(?:\s|#|$)/m);
  // The home-manager package is re-exported per system from the home-manager
  // input. The attribute lives in the `packages` set, which statix requires
  // to be written as one attrset rather than repeated keys.
  assert.match(flake, /packages\s*=\s*\{[\s\S]*?home-manager\s*=\s*home-manager\.packages\.\$\{sys\}\.home-manager;/);
  assert.match(bootstrap, /flake_ref="\$\(bash "\$ROOT_DIR\/scripts\/lib\/flake-source\.sh" "\$ROOT_DIR"\)"/);
  assert.match(bootstrap, /"\$flake_ref#home-manager" -- switch/);
  assert.doesNotMatch(bootstrap, /home-manager\/master|nix profile install/);
  assert.match(packages, /^\s*gnumake\b/m);
  assert.match(packages, /^\s*pkg-config\b/m);
  assert.match(packages, /\bpython3\b/m);
  assert.doesNotMatch(updater, /pythonBuildDeps|NIX_CFLAGS_COMPILE|NIX_LDFLAGS/);
  assert.doesNotMatch(updater, /nix develop|just mise-upgrade/);
  // No systemd auto-update timer (crush/cosign failures); operator upgrades.
  assert.doesNotMatch(updater, /systemd\.user\.(services|timers)\.mise-auto-update/);
});

test("mise is managed by mise without a flake bump; no auto-update timer", async () => {
  const miseConfig = await source("config/mise/config.toml");
  const updater = await source("home/modules/mise-auto-update.nix");

  // The bare `mise` shorthand is not in the mise registry, so the tool alias
  // names the upstream release backend explicitly. packslip is the
  // upstream-preferred signed backend: it verifies the publisher's signature
  // against the project identity the name implies and pins the signer.
  assert.match(miseConfig, /^\[tool_alias\]$/m);
  assert.match(miseConfig, /^mise\s*=\s*"packslip:github\.com\/jdx\/mise"$/m);
  assert.match(miseConfig, /^mise\s*=\s*"latest"$/m);
  // The old unsigned GitHub release backend must not come back.
  assert.doesNotMatch(miseConfig, /^mise\s*=\s*"github:jdx\/mise"$/m);

  // nixpkgs disables `mise self-update` (.disable-self-update marker plus a
  // read-only store), so the nixpkgs copy stays the bootstrap and the managed
  // copy needs its own PATH entry ahead of it (activation linkManagedMise).
  assert.match(updater, /\.local\/share\/mise\/installs\/mise\/latest\/bin\/mise/);
  assert.match(updater, /\.local\/bin\/mise/);
  assert.match(updater, /linkManagedMise\s*=\s*\n?\s*lib\.hm\.dag/);
  // The PATH entry must be a symlink to the managed binary, not a wrapper
  // script: mise points its shim farm at the mise it finds on PATH, and a
  // script there breaks argv[0] dispatch for every other tool.
  assert.match(updater, /ln -s "\$managed" "\$HOME\/\.local\/bin\/mise"/);
  assert.doesNotMatch(updater, /home\.file\."\.local\/bin\/mise"/);
  // Comments may name nixpkgs' `.disable-self-update` / refused `mise
  // self-update`; forbid an actual self-update invocation or timer unit.
  assert.match(updater, /\.disable-self-update/);
  assert.doesNotMatch(updater, /\$mise_bin"\s+self-update|ExecStart=.*self-update/);
  assert.doesNotMatch(updater, /systemd\.user\.(services|timers)\.mise-auto-update/);
});
test("Codex daemon lifecycle is not managed by Home Manager", async () => {
  const home = await source("home/home.nix");
  assert.doesNotMatch(home, /\.\/modules\/codex-managed-daemon\.nix/);
  assert.doesNotMatch(home, /\.\/modules\/codex-thread-gc\.nix/);
});

test("Droid Remote Control owns the daemon lifecycle on every host", async () => {
  const home = await source("home/home.nix");
  assert.match(home, /\.\/modules\/droid-remote-control\.nix/);

  const service = await source("home/modules/droid-remote-control.nix");
  assert.match(service, /systemd\.user\.services\.droid-remote-control/);
  assert.doesNotMatch(service, /lib\.mkIf|hostname|droid-provider-config|sops/);
  // The unit runs Factory's native, self-updating droid directly.
  assert.match(
    service,
    /nativeDroid\s*=\s*"%h\/\.local\/share\/factory-droid\/bin\/droid"/,
  );
  assert.match(
    service,
    /ExecStart\s*=\s*"\$\{nativeDroid\} daemon --remote-control"/,
  );
  assert.match(service, /ConditionFileIsExecutable\s*=\s*nativeDroid/);
  assert.doesNotMatch(service, /\.local\/bin\/droid/);
  assert.match(service, /"%h\/\.factory\/computer\.json"/);
  // The daemon must come back after any exit, not only after a failure:
  // Factory never wakes an offline Remote Control computer.
  assert.match(service, /Restart\s*=\s*"always"/);
  assert.match(service, /RestartSec\s*=\s*"5s"/);
  // The start limit is what makes Restart=always safe against a restart loop.
  assert.match(service, /StartLimitIntervalSec\s*=\s*300/);
  assert.match(service, /StartLimitBurst\s*=\s*5/);
  assert.match(service, /WantedBy\s*=\s*\["default\.target"\]/);
  assert.doesNotMatch(service, /computer register|computer remove/);
});

test("daily python314 is nixpkgs, not mise", async () => {
  const mise = await source("config/mise/config.toml");
  const env = await source("config/common/env.sh");
  const packages = await source("home/modules/packages.nix");
  const flake = await source("flake.nix");
  const activation = await source("home/modules/activation.nix");

  assert.doesNotMatch(mise, /^\s*python\s*=/m);
  assert.doesNotMatch(env, /^export MISE_ECOSYSTEM_PYTHON=/m);
  assert.match(packages, /toolchain\.pythonWithYaml/m);
  assert.match(flake, /^\s*python314\b/m);
  assert.match(activation, /retireMisePython/);
  assert.doesNotMatch(flake, /mise\/python-build|python@latest/);
});

test("node and pnpm are nix-owned, not mise", async () => {
  const mise = await source("config/mise/config.toml");
  const packages = await source("home/modules/packages.nix");
  const aiTools = await source("home/modules/ai-tools.nix");
  const bashrc = await source("shell/bash/bashrc");
  const home = await source("home/home.nix");
  const activation = await source("home/modules/activation.nix");

  // mise must no longer list node or pnpm.
  assert.doesNotMatch(mise, /^\s*node\s*=/m);
  assert.doesNotMatch(mise, /^\s*pnpm\s*=/m);

  // The profile must carry the Engine's node/pnpm contract.
  assert.match(packages, /^\s*nodejs_26\b/m);
  assert.match(packages, /^\s*pnpm_12\b/m);
  assert.doesNotMatch(packages, /^\s*nodejs\s/m);
  assert.doesNotMatch(packages, /^\s*pnpm\s/m);

  // The ~/.local/bin wrappers must exec the profile, never a mise shim.
  assert.match(aiTools, /exec "\$HOME\/\.nix-profile\/bin\/node"/);
  assert.match(aiTools, /exec "\$HOME\/\.nix-profile\/bin\/npm"/);
  assert.match(aiTools, /exec "\$HOME\/\.nix-profile\/bin\/npx"/);
  assert.doesNotMatch(aiTools, /mise\/shims\/(node|npm|npx)/);

  // bashrc must not prepend the mise node install dir.
  assert.doesNotMatch(bashrc, /which node/);
  assert.doesNotMatch(bashrc, /_mise_node_dir/);

  // Activation retires leftover mise installs (no auto-update timer on main).
  assert.match(activation, /retireMiseFleetRuntimes/);
  assert.match(activation, /retireMiseClaudeSquad/);

  // pnpm's global bin dir must stay where the opencode wrapper expects it.
  assert.match(home, /PNPM_HOME = "\$HOME\/\.local\/share\/pnpm"/);
});

test("dotfiles direnv exports Engine org NIX_CONFIG before the flake", async () => {
  const envrc = await source(".envrc");
  const orgDirenv = await source(".nix/direnv.sh");
  assert.match(envrc, /source_env \.nix\/direnv\.sh/);
  assert.match(orgDirenv, /org-nix-config\.sh/);
  assert.match(orgDirenv, /repository_operator_org_nix_config_activate/);
});

test("dotfiles activation uses the selected provider and preserves callback failures", async () => {
  const fixture = await mkdtemp(join(tmpdir(), "dotfiles-org-nix-"));
  const cache = join(fixture, "nix/cache");
  await mkdir(cache, { recursive: true });
  const provider = join(cache, "org-nix-config.sh");
  const engineShim = join(cache, "org2nix.sh");
  const run = (script, extra = "") => spawnSync("bash", ["--noprofile", "--norc", "-c", `source "$1" || exit $?; ${extra}` , "bash", join(contractRoot, script)], {
    env: { ...process.env, BASH_ENV: "", HOME: fixture, EXPECTED_ROOT: fixture, REPOSITORY_OPERATOR_ORG_NIX_CONFIG_ROOT: fixture }, encoding: "utf8",
  });
  for (const preferredShim of [false, true]) {
    if (preferredShim) await writeFile(engineShim, "org2nix_activate() { return 91; }\n");
    for (const callback of ["repository_operator", "repository_manager"]) {
      await writeFile(provider, `${callback}_org_nix_config_activate() { [[ "$REPOSITORY_OPERATOR_ORG_NIX_CONFIG_ROOT" == "$EXPECTED_ROOT" ]] || return 72; ${callback === "repository_manager" ? '[[ "$REPOSITORY_MANAGER_ORG_NIX_CONFIG_ROOT" == "$EXPECTED_ROOT" ]] || return 73;' : ""} export NIX_CONFIG=fixture; }\n`);
      for (const script of [".nix/direnv.sh", "scripts/org2nix.sh"]) {
        const result = run(script, `EXPECTED_ROOT="$REPOSITORY_OPERATOR_ORG_NIX_CONFIG_ROOT"; export EXPECTED_ROOT; ${script.startsWith("scripts/") ? "org2nix_activate;" : ""} [[ "$NIX_CONFIG" == fixture* && -z "\${REPOSITORY_MANAGER_ORG_NIX_CONFIG_ROOT:-}" ]]`);
        assert.equal(result.status, 0, result.stderr);
      }
    }
  }
  await writeFile(provider, "repository_operator_org_nix_config_activate() { return 37; }\nrepository_manager_org_nix_config_activate() { return 0; }\n");
  for (const script of [".nix/direnv.sh", "scripts/org2nix.sh"]) {
    const failed = run(script, script.startsWith("scripts/") ? "org2nix_activate" : "true");
    assert.equal(failed.status, 37, failed.stderr);
  }
});

test("dotfiles activation switches Engine roots without reusing a stale callback", async () => {
  const fixture = await mkdtemp(join(tmpdir(), "dotfiles-org-nix-switch-"));
  for (const [name, callback] of [["current", "engine"], ["legacy", "repository_manager"]]) {
    const cache = join(fixture, name, "nix/cache");
    await mkdir(cache, { recursive: true });
    await writeFile(join(cache, "org-nix-config.sh"), `${callback}_org_nix_config_activate() { export NIX_CONFIG=${name}; }\n`);
  }
  const hasZsh = spawnSync("zsh", ["--version"], { encoding: "utf8" }).status === 0;
  for (const script of [".nix/direnv.sh", "scripts/org2nix.sh"]) {
    const shells = script === ".nix/direnv.sh" && hasZsh ? ["bash", "zsh"] : ["bash"];
    for (const shell of shells) {
      for (const [first, second] of [["current", "legacy"], ["legacy", "current"]]) {
        const activate = script === ".nix/direnv.sh" ? 'source "$1"' : 'org2nix_activate';
        const setup = script === ".nix/direnv.sh" ? "" : 'source "$1";';
        const code = `set -e; ${setup} ${activate}; [[ "$NIX_CONFIG" == ${first}* ]]; REPOSITORY_OPERATOR_ORG_NIX_CONFIG_ROOT="$3"; export REPOSITORY_OPERATOR_ORG_NIX_CONFIG_ROOT; ${activate}; [[ "$NIX_CONFIG" == ${second}* ]]`;
        const result = spawnSync(shell, ["-c", code, shell, join(contractRoot, script), join(fixture, first), join(fixture, second)], {
          env: { ...process.env, BASH_ENV: "", HOME: fixture, REPOSITORY_OPERATOR_ORG_NIX_CONFIG_ROOT: join(fixture, first) }, encoding: "utf8",
        });
        assert.equal(result.status, 0, `${shell} ${script} ${first} to ${second}: ${result.stderr}`);
      }
    }
  }
});

test("dotfiles activation resolves the owner function under zsh as well as bash", async () => {
  // `declare -F` succeeds for an undefined function name under zsh, so a
  // guard written with it calls a function that does not exist and the whole
  // .envrc evaluation aborts with exit 127. `command -v` is the portable check.
  const fixture = await mkdtemp(join(tmpdir(), "dotfiles-org-nix-zsh-"));
  const cache = join(fixture, "nix/cache");
  await mkdir(cache, { recursive: true });
  const provider = join(cache, "org-nix-config.sh");
  const hasZsh = spawnSync("zsh", ["--version"], { encoding: "utf8" }).status === 0;
  const shells = hasZsh ? ["bash", "zsh"] : ["bash"];
  for (const callback of ["repository_operator", "repository_manager"]) {
    await writeFile(provider, `${callback}_org_nix_config_activate() { export NIX_CONFIG=fixture; }\n`);
    for (const shell of shells) {
      const result = spawnSync(shell, ["-c", `source "$1" || exit $?; [[ "$NIX_CONFIG" == fixture* ]]`, shell, join(contractRoot, ".nix/direnv.sh")], {
        env: { ...process.env, BASH_ENV: "", HOME: fixture, REPOSITORY_OPERATOR_ORG_NIX_CONFIG_ROOT: fixture }, encoding: "utf8",
      });
      assert.equal(result.status, 0, `${shell} .nix/direnv.sh (${callback} provider): ${result.stderr}`);
    }
  }
  // The guard must not use `declare -F`: it is wrong under zsh. Match code
  // lines only, so a comment may still name the rejected form.
  for (const script of [".nix/direnv.sh", "scripts/org2nix.sh"]) {
    const text = await readFile(join(contractRoot, script), "utf8");
    const code = text.split("\n").filter((line) => !/^\s*#/.test(line)).join("\n");
    assert.doesNotMatch(code, /declare\s+-F/, `${script} must not guard with declare -F`);
  }
});

test("Home Manager activation uses the non-deprecated nix profile command", async () => {
  const flake = await source("flake.nix");
  assert.match(flake, /activationPackage = home\.activationPackage\.overrideAttrs/);
  assert.match(flake, /substituteInPlace \$out\/activate/);
  assert.match(flake, /--replace-fail "profile install" "profile add"/);
  assert.match(flake, /nix-index = prev\.nix-index\.overrideAttrs/);
  assert.match(flake, /command-not-found\.sh/);
});

test("dotfiles flake does not import ace-coder or the GPU worker", async () => {
  const flake = await source("flake.nix");
  const home = await source("home/home.nix");
  const shell = await source("home/modules/shell.nix");
  assert.doesNotMatch(flake, /ace-coder/);
  assert.doesNotMatch(flake, /inference-fabric/);
  assert.doesNotMatch(home, /remote-gpu-worker/);
  assert.doesNotMatch(shell, /promote-ace-coder/);
});

test("repo check delegates to the single repository check implementation", async () => {
  // After the just-removal migration, `justfile` no longer exists; the
  // canonical agent entry point is the native operator (`ergo`). The bootstrap
  // contracts below still apply: scripts/repo-check.sh must run the full gate
  // and the bootstrap references it from both `ergo check` and the
  // scripts/repo-maintenance.sh sync-mise-upgrade helper.
  const check = await source("scripts/repo-check.sh");
  for (const expected of [
    "scripts/test-ergo-vcs.sh",
    "scripts/test-codex-standalone.py",
    "scripts/test-tabby-terminal.mjs",
    "scripts/test-detect-secrets-work-packet-filter.mjs",
    "scripts/test-jcode-lane-settle-retirement.mjs",
    "scripts/test-nix-tooling.mjs",
  ]) {
    assert.match(check, new RegExp(expected.replaceAll(".", "\\.")), `repo check omits ${expected}`);
  }
  assert.match(check, /profile="\$\("\$root\/scripts\/current-home-profile"\)"/);
  assert.doesNotMatch(check, /homeConfigurations\.cc-se-sto-devbox-01/);
  assert.match(check, /check_stage activation-package-build build_activation_package/);
  assert.match(check, /org2nix build --no-link --print-out-paths/);
  assert.match(check, /source \"\$root\/scripts\/org2nix.sh\"/);
  assert.doesNotMatch(check, /nix-fast-build\s+--flake/);
});

test("otel-env.sh resolves OTLP helpers without mutating caller PATH", async () => {
  const otel = await source("shell/bash/otel-env.sh");
  assert.doesNotMatch(otel, /^\s*PATH=/m);
  assert.doesNotMatch(otel, /export\s+PATH/);
  assert.match(otel, /_cc_otel_resolve/);
  assert.match(otel, /\/run\/current-system\/sw\/bin/);
  assert.doesNotMatch(otel, /mise\/shims\/cursor-agent/);
});

test("Home Manager does not install the cursor-agent CLI or the agent link", async () => {
  const aiTools = await source("home/modules/ai-tools.nix");
  const agentCli = await source("home/lib/agent-cli.nix");
  const mise = await source("config/mise/config.toml");

  // Removed on purpose (operator 2026-12-08: uninstall cursor-agent, switching to grok).
  assert.doesNotMatch(aiTools, /"\.local\/bin\/cursor-agent"\s*=/);
  assert.doesNotMatch(aiTools, /"\.local\/bin\/agent"\s*=/);
  assert.doesNotMatch(aiTools, /^\s*cursor-agent = cursorAgentEntrypoint;/m);
  assert.doesNotMatch(agentCli, /^\s*cursor-agent\s*=/m);
  assert.doesNotMatch(mise, /^cursor-agent\s*=/m);
});

test("Claude Code remains native-installer-owned outside Home Manager", async () => {
  const aiTools = await source("home/modules/ai-tools.nix");
  const flake = await source("flake.nix");
  assert.doesNotMatch(aiTools, /"\.local\/bin\/claude"/);
  assert.doesNotMatch(aiTools, /pkgs\.claude-code/);
  assert.doesNotMatch(flake, /claude-code/);
});

// Home Manager merges every module's home.file set into one attrset and every
// module's home.packages into one pkgs.buildEnv, so two modules claiming one
// path is an eval-time error that otherwise surfaces only during a full nix
// build. GAP 7: ai-tools.nix and jcode-server.nix both claimed
// ~/.local/bin/jcode and both listed a derivation named "jcode", producing a
// conflicting home.file definition and then a buildEnv "conflicting subpath".
// These scanners are deliberately textual so the next such pair fails in
// `repo check` in milliseconds instead of during `land`.
//
// Known blind spots — a flagged duplicate needs triage, not an automatic bug
// verdict, and a clean run is not proof that no collision exists:
//   * computed keys (`${stableBashRel}` in stable-shell.nix) are
//     invisible to a quoted-key scan;
//   * generated attrsets (`xdg.configFile = lib.mapAttrs' …` in
//     home-emergency-backup.nix) are skipped whole;
//   * host gating (`lib.mkIf (lib.toLower hostname == …)` in jcode-server.nix)
//     is not modelled, so two modules may legitimately claim one path on
//     disjoint hosts;
//   * bin names of raw pkgs entries are not knowable without evaluating nix;
//     only the attr-name heuristic below approximates them.
// The sentinel assertions exist because a scanner whose regexes stopped
// matching reports zero duplicates exactly like a clean tree does.

const moduleSources = async () => {
  const dir = "home/modules";
  const names = (await readdir(join(contractRoot, dir)))
    .filter((name) => name.endsWith(".nix"))
    .sort();
  return Promise.all(
    names.map(async (name) => ({
      name,
      lines: (await source(join(dir, name))).split("\n"),
    })),
  );
};

// Quoted attr keys inside a `home.file = { … }` / `file = { … }` /
// `xdg.configFile = { … }` block at depth 0 of that block, plus the dotted
// single-key forms `home.file."…"`, `file."…"` and `xdg.configFile."…"`.
const collectFileKeys = (modules) => {
  const keys = new Map();
  const add = (key, where) => {
    if (!keys.has(key)) keys.set(key, []);
    keys.get(key).push(where);
  };
  for (const { name, lines } of modules) {
    let inBlock = false;
    let armed = false;
    let depth = 0;
    lines.forEach((line, index) => {
      const code = line.split("#")[0];
      const dotted = code.match(/(?:^|\s)(?:home\.)?(?:file|xdg\.configFile|configFile)\."([^"]+)"/);
      if (dotted) {
        add(dotted[1], `${name}:${index + 1}`);
        return;
      }
      if (!inBlock) {
        if (/^\s*(?:home\.file|file|xdg\.configFile|configFile)\s*=\s*\{/.test(code)) {
          inBlock = true;
          armed = false;
          depth = 0;
          return;
        }
        if (/^\s*(?:home\.file|file|xdg\.configFile|configFile)\s*=\s*$/.test(code)) {
          armed = true;
          return;
        }
        if (armed && code.includes("{")) {
          inBlock = true;
          armed = false;
          depth = 0;
          return;
        }
        if (armed && code.includes(";")) armed = false;
        return;
      }
      if (depth === 0) {
        const key = code.match(/^\s*"([^"]+)"\s*=/);
        if (key) add(key[1], `${name}:${index + 1}`);
      }
      depth += (code.match(/\{/g) ?? []).length - (code.match(/\}/g) ?? []).length;
      if (depth < 0) inBlock = false;
    });
  }
  return keys;
};

// `name = pkgs.writeShellScriptBin "bin"` and
// `name = pkgs.writeShellApplication { name = "bin"; … }`.
const collectWrappers = (modules) => {
  const wrappers = [];
  for (const { name, lines } of modules) {
    lines.forEach((line, index) => {
      const code = line.split("#")[0];
      const script = code.match(
        /^\s*([A-Za-z0-9_'-]+)\s*=\s*pkgs\.(?:writeShellScriptBin|writeScriptBin)\s+"([^"]+)"/,
      );
      if (script) {
        wrappers.push({ variable: script[1], bin: script[2], where: `${name}:${index + 1}` });
        return;
      }
      const application = code.match(
        /^\s*([A-Za-z0-9_'-]+)\s*=\s*pkgs\.writeShellApplication\s*\{/,
      );
      if (!application) return;
      for (let ahead = index + 1; ahead < Math.min(index + 6, lines.length); ahead += 1) {
        const bin = lines[ahead].match(/^\s*name\s*=\s*"([^"]+)"/);
        if (bin) {
          wrappers.push({ variable: application[1], bin: bin[1], where: `${name}:${index + 1}` });
          break;
        }
      }
    });
  }
  return wrappers;
};

// Tokens listed inside any `home.packages = [ … ]` / `packages = [ … ]`, with
// comments stripped so a commented-out entry does not count as active.
const collectPackageEntries = (modules) => {
  const entries = [];
  for (const { name, lines } of modules) {
    let inList = false;
    // Armed = we have seen `packages =` but not yet the `[` that opens its
    // value. alejandra reformats `packages = [ … ] ++ lib.optionals … [ … ]`
    // onto separate lines, leaving `packages =` alone with the opener below
    // it. Matching only the single-line form made the scanner skip such a
    // module entirely, which does not fail loudly -- every ownership
    // assertion built on the result just turns vacuous. Stay armed until the
    // `;` that ends the binding so the `++ … [` segments are scanned too.
    let armed = false;
    let depth = 0;
    lines.forEach((line, index) => {
      const code = line.split("#")[0];
      let scanFrom = code;
      if (!inList) {
        if (/^\s*(?:home\.packages|packages)\s*=\s*(?:with pkgs;\s*)?\[/.test(code)) {
          armed = true;
        } else if (/^\s*(?:home\.packages|packages)\s*=\s*$/.test(code)) {
          armed = true;
          return;
        } else if (!armed || !code.includes("[")) {
          if (armed && code.includes(";")) armed = false;
          return;
        }
        inList = true;
        depth = 1;
        scanFrom = code.slice(code.indexOf("[") + 1);
      }
      for (const token of scanFrom.match(/[A-Za-z0-9_'.-]+/g) ?? []) {
        entries.push({ token, where: `${name}:${index + 1}` });
      }
      depth += (scanFrom.match(/\[/g) ?? []).length - (scanFrom.match(/\]/g) ?? []).length;
      if (depth <= 0) {
        inList = false;
        // Keep `armed` so a following `++ lib.optionals … [` segment of the
        // same binding is still scanned; the `;` above disarms at its end.
        if (code.includes(";")) armed = false;
      }
    });
  }
  return entries;
};

test("Home Manager modules keep single ownership of every managed path and bin name", async () => {
  const modules = await moduleSources();
  assert.ok(modules.length >= 20, `module scan found only ${modules.length} files`);

  const fileKeys = collectFileKeys(modules);
  // Sentinel: the key scanner still sees the real key set.
  assert.ok(fileKeys.size >= 60, `home.file scan found only ${fileKeys.size} keys`);
  const duplicateKeys = [...fileKeys]
    .filter(([, sites]) => sites.length > 1)
    .map(([key, sites]) => `${key} <- ${sites.join(", ")}`);
  assert.deepEqual(
    duplicateKeys,
    [],
    "two modules claim one home.file path; home-manager merges them into one attrset and fails to evaluate",
  );

  const wrappers = collectWrappers(modules);
  // Sentinel: the wrapper scanner still sees both jcode-named derivations, so
  // the bin-collision assertion below is exercised rather than vacuous.
  assert.deepEqual(
    wrappers.filter((wrapper) => wrapper.bin === "jcode").map((wrapper) => wrapper.variable).sort(),
    ["jcodeGatewayWrapper", "jcodeLauncher"],
    "wrapper scan no longer sees both jcode-named derivations",
  );

  const entries = collectPackageEntries(modules);
  const listedVariables = new Set(entries.map((entry) => entry.token));
  // Sentinel: the packages scanner still reaches entries on continuation lines.
  assert.ok(
    listedVariables.has("jcodeGatewayWrapper"),
    "packages scan no longer sees multi-line home.packages entries",
  );
  // Sentinel: the scanner also reaches a `++ lib.optionals … [ … ]` segment.
  // Without this, an arch-guarded package is invisible to the bin-ownership
  // assertions below and a duplicate bin there would ship unnoticed.
  //
  // WEAKENED 2026-09-20: this used to point at `llm-pkgs.codex`, the only
  // arch-guarded (`x86_64-linux`) entry. Codex is now npm-managed only, so the
  // sole remaining `++ lib.optionals` segment is the !isSwarmDevbox one — the
  // same entry the multi-line sentinel above already covers. The assertion
  // still proves what it claims (the scanner reaches optionals segments) but is
  // no longer independent of the sentinel above. Repoint it at the next
  // genuinely arch- or host-guarded package that lands.
  assert.ok(
    listedVariables.has("jcodeGatewayWrapper"),
    "packages scan no longer sees ++ lib.optionals package segments",
  );

  const binOwners = new Map();
  for (const wrapper of wrappers) {
    if (!listedVariables.has(wrapper.variable)) continue;
    if (!binOwners.has(wrapper.bin)) binOwners.set(wrapper.bin, []);
    binOwners.get(wrapper.bin).push(`${wrapper.variable}@${wrapper.where}`);
  }
  const collidingBins = [...binOwners]
    .filter(([, owners]) => owners.length > 1)
    .map(([bin, owners]) => `bin/${bin} <- ${owners.join(", ")}`);
  assert.deepEqual(
    collidingBins,
    [],
    'two derivations named alike are both in home.packages; pkgs.buildEnv fails with "conflicting subpath"',
  );

  // A raw package whose attr name resolves to a wrapper's bin name collides the
  // same way (re-enabling llm-pkgs.goose-cli would shadow gooseGatewayWrapper).
  const wrapperVariables = new Set(wrappers.map((wrapper) => wrapper.variable));
  const wrapperBins = new Set(wrappers.map((wrapper) => wrapper.bin));
  const shadowedRawPackages = entries
    .filter((entry) => {
      if (wrapperVariables.has(entry.token)) return false;
      const base = entry.token.split(".").pop().replace(/-(?:cli|bin)$/, "");
      return wrapperBins.has(base);
    })
    .map((entry) => `${entry.token} @ ${entry.where}`);
  assert.deepEqual(
    shadowedRawPackages,
    [],
    "a raw package in home.packages provides a bin name a wrapper derivation already owns",
  );
});
