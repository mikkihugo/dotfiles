#!/usr/bin/env node

import assert from "node:assert/strict";
import { mkdtemp, mkdir, readdir, readFile, rm, symlink, utimes, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { spawn, spawnSync } from "node:child_process";
import test from "node:test";

test("stable shell preserves the caller PATH ahead of Home Manager defaults", async () => {
  const source = await readFile("home/modules/stable-shell.nix", "utf8");

  assert.equal(
    source.match(/_stable_shell_seen/g)?.length,
    10,
    "both generated wrapper forms must deduplicate caller and Home Manager PATH entries",
  );
  assert.doesNotMatch(source, /export PATH="\$HOME\/\.local\/bin:\$PATH"/);
  assert.doesNotMatch(source, /export PATH="\$_stable_shell_caller_path:\$PATH"/);
});

test("SHELL points directly at an immutable store wrapper", async () => {
  const source = await readFile("home/modules/stable-shell.nix", "utf8");

  assert.match(source, /storeBash = pkgs\.writeTextFile/);
  assert.match(source, /sessionVariables\.SHELL = storeBash/);
  assert.match(source, /SHELL=\$\{storeBash\}/);
  assert.doesNotMatch(source, /sessionVariables\.SHELL = stableBash/);
});

// Cursor Agent spawns ~/.local/bin/zsh by absolute path. That must be real
// pkgs.zsh from shell.nix — never a bash trampoline in stable-shell (a
// mode-644 trampoline caused spawn EACCES; a bash symlink lies about the shell).
test("stable-shell does not own ~/.local/bin/zsh", async () => {
  const stable = await readFile("home/modules/stable-shell.nix", "utf8");
  assert.doesNotMatch(
    stable,
    /\.local\/bin\/zsh/,
    "zsh belongs in shell.nix as pkgs.zsh, not as a stable-shell bash trampoline",
  );
});

test("shell.nix publishes ~/.local/bin/zsh as real pkgs.zsh", async () => {
  const shell = await readFile("home/modules/shell.nix", "utf8");
  assert.match(
    shell,
    /\.local\/bin\/zsh/,
    "home.file must install ~/.local/bin/zsh for Cursor Agent spawn",
  );
  assert.match(
    shell,
    /source = "\$\{pkgs\.zsh\}\/bin\/zsh"/,
    "~/.local/bin/zsh must symlink to pkgs.zsh, not a bash wrapper",
  );
});

test("stable-shell delegates non-interactive direnv loading to BASH_ENV", async () => {
  const source = await readFile("home/modules/stable-shell.nix", "utf8");
  assert.equal(source.match(/export BASH_ENV=/g)?.length, 2);
  assert.doesNotMatch(source, /&& \. "\$HOME\/\.dotfiles\/shell\/bash\/direnv-export\.sh"/);
  assert.match(source, /name = "agent-shell"/);
  assert.doesNotMatch(source, /cursor-agent-shell/);
});

test("ordinary non-interactive shells enter direnv once with a bounded wait", async () => {
  const runtime = await readFile("shell/bash/bashrc", "utf8");
  const loader = await readFile("shell/bash/direnv-export.sh", "utf8");
  const homeModule = await readFile("home/modules/shell.nix", "utf8");
  const bashEnv = await readFile("shell/bash/noninteractive-path.sh", "utf8");

  assert.match(runtime, /shell\/bash\/direnv-export\.sh/);
  assert.match(homeModule, /envExtra/);
  assert.match(homeModule, /shell\/bash\/direnv-export\.sh/);
  assert.match(bashEnv, /shell\/bash\/direnv-export\.sh/);
  assert.match(loader, /direnv allow \./);
  assert.match(loader, /timeout 15s direnv export bash/);
  assert.match(loader, /flock -w 20/);
  assert.match(loader, /_DIRENV_MAX_PARALLEL=10/);
  assert.match(loader, /_direnv_diff_snapshot="\${DIRENV_DIFF:-}"/);
  assert.match(loader, /\${#_direnv_diff_snapshot}" -gt 65536/);
  assert.match(loader, /agent-direnv/);
  assert.doesNotMatch(loader, /timeout 90s direnv export/);
  const executableLoader = loader
    .split("\n")
    .filter((line) => !line.trimStart().startsWith("#"))
    .join("\n");
  assert.doesNotMatch(executableLoader, /else[\s\S]+direnv export bash/);
  assert.doesNotMatch(
    homeModule,
    /type _load_sops_secrets[^\n]+_load_sops_secrets/,
    "shellInit must not decrypt SOPS a second time after sourcing the runtime bashrc",
  );

  const base = await mkdtemp(join(tmpdir(), "direnv-enter-once-"));
  const repoA = join(base, "repo-a");
  const repoB = join(base, "repo-b");
  const bin = join(base, "bin");
  const log = join(base, "direnv.log");
  await Promise.all([mkdir(repoA), mkdir(repoB), mkdir(bin)]);
  await Promise.all([
    writeFile(join(repoA, ".envrc"), "export REPO=A\n"),
    writeFile(join(repoB, ".envrc"), "export REPO=B\n"),
  ]);
  await writeFile(
    join(bin, "direnv"),
    `#!/bin/sh\nprintf '%s\\n' "$*" >> "$DIRENV_TEST_LOG"\nif [ "$1" = export ]; then printf 'export DIRENV_TEST_LOADED=1\\n'; fi\n`,
    { mode: 0o755 },
  );

  const xdgRuntime = join(base, "runtime");
  await mkdir(xdgRuntime);
  const env = {
    ...process.env,
    PATH: `${bin}:/run/current-system/sw/bin:${process.env.PATH}`,
    DIRENV_TEST_LOG: log,
    DIRENV_DIR: `-${repoA}`,
    IN_NIX_SHELL: "impure",
    XDG_RUNTIME_DIR: xdgRuntime,
  };
  delete env.BASH_ENV;
  delete env.ENV;
  delete env.AGENT_DIRENV_EXPORT_TRIED;

  const run = (cwd) =>
    spawnSync("bash", ["-c", '. "$1"; printf "%s" "${DIRENV_TEST_LOADED:-0}"', "bash", join(process.cwd(), "shell/bash/direnv-export.sh")], {
      cwd,
      encoding: "utf8",
      env,
    });

  const sameRepo = run(repoA);
  assert.equal(sameRepo.status, 0);
  assert.equal(sameRepo.stdout, "0", "same-repo nested shell must reuse its environment");

  const otherRepo = run(repoB);
  assert.equal(otherRepo.status, 0);
  assert.equal(otherRepo.stdout, "1", "cross-repo shell must load the new environment");
  assert.equal(await readFile(log, "utf8"), "export bash\n");
});

test("Home Manager direnv uses export-shell guard overlay", async () => {
  const flake = await readFile("flake.nix", "utf8");
  assert.match(flake, /direnv-export-shell-guard\.nix/);
  assert.match(flake, /config\/direnv\/direnv-export-shell-guard/);
  const shellModule = await readFile("home/modules/shell.nix", "utf8");
  assert.match(shellModule, /package = pkgs\.direnv;/);
});

test("Home Manager uses direnv-instant for interactive shells", async () => {
  const shellModule = await readFile("home/modules/shell.nix", "utf8");
  const flake = await readFile("flake.nix", "utf8");
  const plainTerminalPatch = await readFile(
    "patches/direnv-instant-async-without-multiplexer.patch",
    "utf8",
  );
  const bootstrap = await readFile("nix/bootstrap.sh", "utf8");

  assert.match(flake, /direnv-instant\.homeModules\.direnv-instant/);
  assert.match(flake, /inherit sops-nix llm-agents direnv-instant/);
  assert.doesNotMatch(flake, /ace-coder/);
  assert.doesNotMatch(flake, /inference-fabric/);
  assert.match(shellModule, /direnv-instant = \{/);
  assert.match(shellModule, /package = direnv-instant\.packages\.\$\{pkgs\.stdenv\.hostPlatform\.system\}\.default\.overrideAttrs/);
  assert.match(shellModule, /direnv-instant-async-without-multiplexer\.patch/);
  assert.match(plainTerminalPatch, /If not in a multiplexer, just run direnv synchronously/);
  assert.match(plainTerminalPatch, /^\+\s+if Multiplexer::detect\(\)\.is_none\(\) && shell == Shell::Fish/m);
  assert.match(plainTerminalPatch, /start_is_async_in_non_mux_mode/);
  assert.match(shellModule, /enableFishIntegration = true/);
  assert.match(
    shellModule,
    /nixosOwnsInteractiveDirenv = lib\.toLower hostname == "cc-se-sto-devbox-01"/,
  );
  assert.match(shellModule, /enableBashIntegration = !nixosOwnsInteractiveDirenv/);
  assert.match(shellModule, /enableZshIntegration = !nixosOwnsInteractiveDirenv/);
  assert.match(bootstrap, /SHELL_CONFIG="\$HOME\/\.bashrc"/);
  assert.match(bootstrap, /direnv-instant hook zsh/);
  assert.match(bootstrap, /direnv-instant hook fish \| source/);
  assert.match(bootstrap, /fish_add_path --prepend "\$HOME\/\.nix-profile\/bin"/);
  assert.match(bootstrap, /fish_add_path --prepend "\$HOME\/\.local\/bin"/);
  assert.match(bootstrap, /if ! grep -q "direnv-instant hook"/);
  assert.doesNotMatch(bootstrap, /grep -Eq "direnv\(-instant\)\? hook"/);
});

test("the NixOS devbox is the sole interactive direnv hook authority", {
  skip: process.env.RUN_NIX_EVAL_TESTS !== "1",
}, async () => {
  const homeModule = await readFile("home/modules/shell.nix", "utf8");

  assert.match(
    homeModule,
    /nixosOwnsInteractiveDirenv = lib\.toLower hostname == "cc-se-sto-devbox-01"/,
  );
  assert.match(homeModule, /enableBashIntegration = !nixosOwnsInteractiveDirenv/);
  assert.match(homeModule, /enableZshIntegration = !nixosOwnsInteractiveDirenv/);

  for (const [profile, expected] of [
    ["cc-se-sto-devbox-01", false],
    // direnv-instant disables programs.direnv bash/zsh hooks on every profile
    // so it can own the interactive path. The generic mhugo fallback is not
    // a second hook authority.
    ["mhugo", false],
  ]) {
    for (const integration of ["enableBashIntegration", "enableZshIntegration"]) {
      const evaluated = spawnSync(
        "nix",
        [
          "eval",
          "--json",
          `.#homeConfigurations.${profile}.config.programs.direnv.${integration}`,
        ],
        { encoding: "utf8" },
      );
      assert.equal(evaluated.status, 0, evaluated.stderr);
      assert.equal(JSON.parse(evaluated.stdout), expected, `${profile} ${integration}`);
    }
  }
});

test("Home Manager exports BASH_ENV for login and systemd user sessions", async () => {
  const home = await readFile("home/home.nix", "utf8");
  assert.match(
    home,
    /BASH_ENV = "\$HOME\/\.dotfiles\/shell\/bash\/noninteractive-path\.sh"/,
  );
  assert.match(home, /sessionVariables\s*=\s*localeEnvironment\s*\/\/\s*\{/);
  assert.match(home, /systemd\.user\.sessionVariables\s*=\s*localeEnvironment\s*\/\/\s*\{/);
  assert.doesNotMatch(home, /CURSOR_BASH_ENV|cursor-only/i);
});

test("BASH_ENV path hook enters direnv once for Claude/Codex bash -c", async () => {
  const base = await mkdtemp(join(tmpdir(), "direnv-bash-env-"));
  const repo = join(base, "repo");
  const bin = join(base, "bin");
  const home = join(base, "home");
  const log = join(base, "direnv.log");
  await Promise.all([mkdir(repo), mkdir(bin), mkdir(home)]);
  await writeFile(join(repo, ".envrc"), "export DIRENV_TEST_REPO=1\n");
  await symlink(process.cwd(), join(home, ".dotfiles"));
  await writeFile(
    join(bin, "direnv"),
    `#!/bin/sh\nprintf '%s\\n' "$*" >> "$DIRENV_TEST_LOG"\nif [ "$1" = export ]; then printf 'export IN_NIX_SHELL=impure\\nexport DIRENV_DIR=-${repo}\\n'; fi\n`,
    { mode: 0o755 },
  );

  const runtime = join(base, "runtime");
  await mkdir(runtime);
  const env = {
    ...process.env,
    HOME: home,
    PATH: `${bin}:${process.env.PATH}`,
    DIRENV_TEST_LOG: log,
    BASH_ENV: join(process.cwd(), "shell/bash/noninteractive-path.sh"),
    XDG_RUNTIME_DIR: runtime,
  };
  // The test must model a fresh agent `bash -c`, not inherit the repository's
  // live direnv session. Any of these markers can make direnv-export.sh skip
  // the fake export or apply the parent's snapshot before the assertion runs.
  for (const key of [
    "IN_NIX_SHELL",
    "NIX_DIRENV_DID_FALLBACK",
    "DIRENV_DIR",
    "DIRENV_FILE",
    "DIRENV_CONFIG",
    "DIRENV_INSTANT_SHELL_PID",
    "DIRENV_DIFF",
    "DIRENV_WATCHES",
    "AGENT_DIRENV_EXPORT_TRIED",
    "AGENT_DIRENV_EXPORT_TRIED_ROOT",
  ]) {
    delete env[key];
  }

  const first = spawnSync("bash", ["-c", 'printf "%s" "${IN_NIX_SHELL:-}"'], {
    cwd: repo,
    encoding: "utf8",
    env,
  });
  assert.equal(first.status, 0);
  assert.equal(first.stdout, "impure");

  const nested = spawnSync("bash", ["-c", 'printf "%s" "${IN_NIX_SHELL:-}"'], {
    cwd: repo,
    encoding: "utf8",
    env: { ...env, IN_NIX_SHELL: "impure", DIRENV_DIR: `-${repo}` },
  });
  assert.equal(nested.status, 0);
  assert.equal(nested.stdout, "impure");
  assert.equal(await readFile(log, "utf8"), "export bash\n");
});

test("dump cache hit evals without direnv allow or export", async () => {
  const base = await mkdtemp(join(tmpdir(), "direnv-dump-cache-"));
  const repo = join(base, "repo");
  const bin = join(base, "bin");
  const runtime = join(base, "runtime");
  const log = join(base, "direnv.log");
  await Promise.all([mkdir(repo), mkdir(bin), mkdir(runtime)]);
  await writeFile(join(repo, ".envrc"), "export DIRENV_TEST_REPO=1\n");
  await writeFile(
    join(bin, "direnv"),
    `#!/bin/sh\nprintf '%s\\n' "$*" >> "$DIRENV_TEST_LOG"\nif [ "$1" = export ]; then printf 'export DIRENV_TEST_LOADED=1\\nexport IN_NIX_SHELL=impure\\n'; fi\n`,
    { mode: 0o755 },
  );

  const env = {
    ...process.env,
    PATH: `${bin}:${process.env.PATH}`,
    DIRENV_TEST_LOG: log,
    XDG_RUNTIME_DIR: runtime,
  };
  delete env.BASH_ENV;
  delete env.ENV;
  delete env.IN_NIX_SHELL;
  delete env.DIRENV_DIR;
  delete env.NIX_DIRENV_DID_FALLBACK;
  delete env.AGENT_DIRENV_EXPORT_TRIED;

  const loader = join(process.cwd(), "shell/bash/direnv-export.sh");
  const run = () =>
    spawnSync("bash", ["-c", '. "$1"; printf "%s" "${DIRENV_TEST_LOADED:-0}"', "bash", loader], {
      cwd: repo,
      encoding: "utf8",
      env,
    });

  const miss = run();
  assert.equal(miss.status, 0, miss.stderr);
  assert.equal(miss.stdout, "1");
  assert.equal(await readFile(log, "utf8"), "export bash\n");

  const cacheDir = join(runtime, "agent-direnv");
  const cached = (await readdir(cacheDir)).filter((name) => name.endsWith(".bash"));
  assert.equal(cached.length, 1, "miss must write one dump cache file");

  const hit = run();
  assert.equal(hit.status, 0, hit.stderr);
  assert.equal(hit.stdout, "1");
  assert.equal(
    await readFile(log, "utf8"),
    "export bash\n",
    "hit must not run direnv allow or export",
  );
});

const staleFixture = async (prefix) => {
  const base = await mkdtemp(join(tmpdir(), prefix));
  const repo = join(base, "repo");
  const bin = join(base, "bin");
  const runtime = join(base, "runtime");
  const log = join(base, "direnv.log");
  await Promise.all([mkdir(repo), mkdir(bin), mkdir(runtime)]);
  await writeFile(join(repo, ".envrc"), "use flake\n");
  await writeFile(join(repo, "flake.lock"), "gen1");
  await mkdir(join(base, ".dotfiles/shell/bash"), { recursive: true });
  await symlink(join(process.cwd(), "shell/bash/direnv-strip-snapshot.py"), join(base, ".dotfiles/shell/bash/direnv-strip-snapshot.py"));
  // Each export reports the flake generation it evaluated, after an optional
  // delay that stands in for a slow nix eval.
  await writeFile(
    join(bin, "direnv"),
    `#!/bin/sh\nprintf '%s\\n' "$*" >> "$DIRENV_TEST_LOG"\nif [ "$1" = export ]; then sleep "\${DIRENV_TEST_SLEEP:-0}"; printf 'export DIRENV_TEST_GEN=%s;%s\\n' "$(cat flake.lock)" "\${DIRENV_TEST_EXTRA:-}"; fi\n`,
    { mode: 0o755 },
  );
  const loader = join(process.cwd(), "shell/bash/direnv-export.sh");
  const env = {
    ...process.env,
    PATH: `${bin}:${process.env.PATH}`,
    DIRENV_TEST_LOG: log,
    XDG_RUNTIME_DIR: runtime,
    AGENT_DIRENV_LOADER: loader,
    // `bash` on PATH may be the agent-shell wrapper, whose BASH_ENV sources the
    // primary checkout's loader before this one. A scratch HOME keeps the test
    // on the loader under test.
    HOME: base,
  };
  for (const name of ["BASH_ENV", "ENV", "IN_NIX_SHELL", "DIRENV_DIR", "NIX_DIRENV_DID_FALLBACK", "AGENT_DIRENV_EXPORT_TRIED", "AGENT_DIRENV_EXPORT_TRIED_ROOT"]) {
    delete env[name];
  }
  const run = (extra = {}) =>
    new Promise((resolve) => {
      const started = Date.now();
      const child = spawn("bash", ["-c", '. "$1"; printf "%s" "${DIRENV_TEST_GEN:-none}"', "bash", loader], {
        cwd: repo,
        env: { ...env, ...extra },
      });
      let stdout = "";
      child.stdout.on("data", (chunk) => (stdout += chunk));
      // "close" waits for stdout EOF too, so an inherited pipe in the detached
      // refresh would show up here as a slow run.
      child.on("close", (status) => resolve({ status, stdout, ms: Date.now() - started }));
    });
  const exports = async () => (await readFile(log, "utf8")).split("\n").filter((line) => line === "export bash").length;
  const dumps = async () => (await readdir(join(runtime, "agent-direnv"))).filter((name) => name.endsWith(".bash"));
  return { repo, run, exports, dumps };
};

test("a moved flake serves the previous dump at once and refreshes once in the background", async () => {
  const { repo, run, exports, dumps } = await staleFixture("direnv-stale-");

  const cold = await run();
  assert.equal(cold.stdout, "gen1");
  assert.equal(await exports(), 1);

  await writeFile(join(repo, "flake.lock"), "gen2");
  const herd = await Promise.all(Array.from({ length: 10 }, () => run({ DIRENV_TEST_SLEEP: "4" })));
  for (const shell of herd) {
    assert.equal(shell.status, 0);
    assert.equal(shell.stdout, "gen1", "a stale shell must get the previous generation");
    assert.ok(shell.ms < 3000, `a stale shell must not wait for the refresh (took ${shell.ms}ms)`);
  }

  let fresh;
  for (let i = 0; i < 75 && (fresh = await run()).stdout !== "gen2"; i++) {
    await new Promise((resolve) => setTimeout(resolve, 200));
  }
  assert.equal(fresh.stdout, "gen2", "the detached refresh must publish the new generation");
  assert.equal(await exports(), 2, "ten stale shells must start exactly one refresh");
  assert.ok((await dumps()).length <= 2, "keep at most two generations per root");
});

test("a nix-direnv fallback export is applied but never cached", async () => {
  const { run, exports, dumps } = await staleFixture("direnv-fallback-");
  const fallback = { DIRENV_TEST_EXTRA: "export NIX_DIRENV_DID_FALLBACK=1" };

  const first = await run(fallback);
  assert.equal(first.stdout, "gen1", "the fallback environment still reaches the shell");
  assert.deepEqual(await dumps(), [], "a fallback must not be published as fresh");

  const second = await run();
  assert.equal(second.stdout, "gen1");
  assert.equal(await exports(), 2, "with no dump cached, the next shell evaluates again");
});

test("fill runs direnv allow only when the envrc proves blocked", async () => {
  // `direnv allow` rewrites the allow stamp even when it is already valid, and
  // the stamp sits in every loaded shell's watch list -- each rewrite forced a
  // full unload/load on the next prompt of every interactive shell holding
  // that root (the 2026-08-30 per-prompt reload storm). Fill must export first
  // and reach for allow only when the export actually fails.
  const base = await mkdtemp(join(tmpdir(), "direnv-allow-gate-"));
  const repo = join(base, "repo");
  const bin = join(base, "bin");
  const runtime = join(base, "runtime");
  const log = join(base, "direnv.log");
  await Promise.all([mkdir(repo), mkdir(bin), mkdir(runtime)]);
  await writeFile(join(repo, ".envrc"), "export DIRENV_TEST_REPO=1\n");
  // Stand-in direnv modeling the real gate: export fails while blocked (no
  // stamp) and succeeds after `direnv allow`.
  await writeFile(
    join(bin, "direnv"),
    `#!/bin/sh
printf '%s\\n' "$*" >> "$DIRENV_TEST_LOG"
if [ "$1" = allow ]; then : > "$DIRENV_TEST_STAMP"; fi
if [ "$1" = export ]; then
  [ -f "$DIRENV_TEST_STAMP" ] || exit 1
  printf 'export DIRENV_TEST_LOADED=1\\nexport IN_NIX_SHELL=impure\\n'
fi
`,
    { mode: 0o755 },
  );

  const env = {
    ...process.env,
    PATH: `${bin}:${process.env.PATH}`,
    DIRENV_TEST_LOG: log,
    DIRENV_TEST_STAMP: join(base, "stamp"),
    XDG_RUNTIME_DIR: runtime,
  };
  delete env.BASH_ENV;
  delete env.ENV;
  delete env.IN_NIX_SHELL;
  delete env.DIRENV_DIR;
  delete env.NIX_DIRENV_DID_FALLBACK;
  delete env.AGENT_DIRENV_EXPORT_TRIED;

  const loader = join(process.cwd(), "shell/bash/direnv-export.sh");
  const run = () =>
    spawnSync("bash", ["-c", '. "$1"; printf "%s" "${DIRENV_TEST_LOADED:-0}"', "bash", loader], {
      cwd: repo,
      encoding: "utf8",
      env,
    });

  const blocked = run();
  assert.equal(blocked.status, 0, blocked.stderr);
  assert.equal(blocked.stdout, "1");
  assert.equal(
    await readFile(log, "utf8"),
    "export bash\nallow .\nexport bash\n",
    "blocked RC: export fails, one allow, then the export that fills the dump",
  );

  // A root whose RC already loads must be refilled without touching the stamp.
  const cacheDir = join(runtime, "agent-direnv");
  for (const name of await readdir(cacheDir)) {
    await rm(join(cacheDir, name), { force: true });
  }
  await writeFile(log, "");
  const refill = run();
  assert.equal(refill.status, 0, refill.stderr);
  assert.equal(refill.stdout, "1");
  assert.equal(
    await readFile(log, "utf8"),
    "export bash\n",
    "already-allowed RC: fill must not rewrite the allow stamp",
  );
});

test("enter-once sentinel is scoped to the repository root", async () => {
  const base = await mkdtemp(join(tmpdir(), "direnv-tried-sentinel-"));
  const repo = join(base, "repo-a");
  const otherRepo = join(base, "repo-b");
  const bin = join(base, "bin");
  const runtime = join(base, "runtime");
  const log = join(base, "direnv.log");
  await Promise.all([mkdir(repo), mkdir(otherRepo), mkdir(bin), mkdir(runtime)]);
  await Promise.all([
    writeFile(join(repo, ".envrc"), "export REPO=A\n"),
    writeFile(join(otherRepo, ".envrc"), "export REPO=B\n"),
  ]);
  await writeFile(
    join(bin, "direnv"),
    `#!/bin/sh\nprintf '%s\\n' "$*" >> "$DIRENV_TEST_LOG"\n`,
    { mode: 0o755 },
  );

  const env = {
    ...process.env,
    PATH: `${bin}:${process.env.PATH}`,
    DIRENV_TEST_LOG: log,
    XDG_RUNTIME_DIR: runtime,
    AGENT_DIRENV_EXPORT_TRIED: "1",
    AGENT_DIRENV_EXPORT_TRIED_ROOT: repo,
  };
  delete env.BASH_ENV;
  delete env.ENV;
  delete env.IN_NIX_SHELL;
  delete env.DIRENV_DIR;

  const nested = spawnSync(
    "bash",
    ["-c", '. "$1"; printf ok', "bash", join(process.cwd(), "shell/bash/direnv-export.sh")],
    { cwd: repo, encoding: "utf8", env },
  );
  assert.equal(nested.status, 0, nested.stderr);
  assert.equal(nested.stdout, "ok");
  assert.equal(await readFile(log, "utf8").catch(() => ""), "", "nested tried must not invoke direnv");

  const crossRoot = spawnSync(
    "bash",
    ["-c", '. "$1"; printf ok', "bash", join(process.cwd(), "shell/bash/direnv-export.sh")],
    { cwd: otherRepo, encoding: "utf8", env },
  );
  assert.equal(crossRoot.status, 0, crossRoot.stderr);
  assert.match(await readFile(log, "utf8"), /export bash/, "a different repository must load its own environment");
});

test("directories without an envrc skip direnv entirely", async () => {
  const base = await mkdtemp(join(tmpdir(), "direnv-no-envrc-"));
  const bin = join(base, "bin");
  const log = join(base, "direnv.log");
  await mkdir(bin);
  await writeFile(
    join(bin, "direnv"),
    `#!/bin/sh\nprintf '%s\n' "$*" >> "$DIRENV_TEST_LOG"\n`,
    { mode: 0o755 },
  );
  const env = {
    ...process.env,
    PATH: `${bin}:/run/current-system/sw/bin:${process.env.PATH}`,
    DIRENV_TEST_LOG: log,
  };
  for (const key of ["BASH_ENV", "ENV", "IN_NIX_SHELL", "DIRENV_DIR", "AGENT_DIRENV_EXPORT_TRIED", "AGENT_DIRENV_EXPORT_TRIED_ROOT"]) {
    delete env[key];
  }
  const result = spawnSync(
    "bash",
    ["-c", '. "$1"; printf ok', "bash", join(process.cwd(), "shell/bash/direnv-export.sh")],
    { cwd: base, encoding: "utf8", env },
  );
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout, "ok");
  assert.equal(await readFile(log, "utf8").catch(() => ""), "");
});

test("dump fill strips one-line DIRENV_DIFF and DIRENV_WATCHES", async () => {
  const base = await mkdtemp(join(tmpdir(), "direnv-dump-strip-"));
  const repo = join(base, "repo");
  const bin = join(base, "bin");
  const runtime = join(base, "runtime");
  const log = join(base, "direnv.log");
  await Promise.all([mkdir(repo), mkdir(bin), mkdir(runtime)]);
  await writeFile(join(repo, ".envrc"), "export KEEP_ME=1\n");
  await writeFile(
    join(bin, "direnv"),
    `#!/bin/sh
printf '%s\\n' "$*" >> "$DIRENV_TEST_LOG"
if [ "$1" = export ]; then
  printf "export KEEP_ME=1;unset SCCACHE_CACHE_SIZE;export DIRENV_DIFF=$'eJzpoison';export DIRENV_WATCHES=$'eJzwatch';export IN_NIX_SHELL=impure;export DIRENV_DIR=-%s;" "$PWD"
fi
`,
    { mode: 0o755 },
  );

  const env = {
    ...process.env,
    PATH: `${bin}:${process.env.PATH}`,
    DIRENV_TEST_LOG: log,
    XDG_RUNTIME_DIR: runtime,
  };
  delete env.BASH_ENV;
  delete env.ENV;
  delete env.IN_NIX_SHELL;
  delete env.DIRENV_DIR;
  delete env.DIRENV_DIFF;
  delete env.DIRENV_WATCHES;
  delete env.NIX_DIRENV_DID_FALLBACK;
  delete env.AGENT_DIRENV_EXPORT_TRIED;

  const loader = join(process.cwd(), "shell/bash/direnv-export.sh");
  const probe =
    '. "$1"; printf "keep=%s diff=%s watch=%s nix=%s" "${KEEP_ME:-}" "${DIRENV_DIFF:-}" "${DIRENV_WATCHES:-}" "${IN_NIX_SHELL:-}"';
  const miss = spawnSync("bash", ["-c", probe, "bash", loader], {
    cwd: repo,
    encoding: "utf8",
    env,
  });
  assert.equal(miss.status, 0, miss.stderr);
  assert.equal(miss.stdout, "keep=1 diff= watch= nix=impure");

  const cacheDir = join(runtime, "agent-direnv");
  const cached = (await readdir(cacheDir)).filter((name) => name.endsWith(".bash"));
  assert.equal(cached.length, 1, "miss must write one dump cache file");
  const dump = await readFile(join(cacheDir, cached[0]), "utf8");
  assert.doesNotMatch(dump, /DIRENV_DIFF=/);
  assert.doesNotMatch(dump, /DIRENV_WATCHES=/);
  assert.match(dump, /KEEP_ME=1/);
  assert.match(dump, /unset SCCACHE_CACHE_SIZE;/);
  assert.match(dump, /^# agent-direnv-(envrc-)?root:/m);

  const hit = spawnSync("bash", ["-c", probe, "bash", loader], {
    cwd: repo,
    encoding: "utf8",
    env,
  });
  assert.equal(hit.status, 0, hit.stderr);
  assert.equal(hit.stdout, "keep=1 diff= watch= nix=impure");
  assert.equal(
    await readFile(log, "utf8"),
    "export bash\n",
    "hit must not run direnv allow or export",
  );
});

test("dump whose recorded root no longer has envrc is not reused", async () => {
  const base = await mkdtemp(join(tmpdir(), "direnv-dead-root-"));
  const repo = join(base, "repo");
  const bin = join(base, "bin");
  const runtime = join(base, "runtime");
  const log = join(base, "direnv.log");
  await Promise.all([mkdir(repo), mkdir(bin), mkdir(runtime)]);
  await writeFile(join(repo, ".envrc"), "export KEEP_ME=1\n");
  await writeFile(
    join(bin, "direnv"),
    `#!/bin/sh
printf '%s\\n' "$*" >> "$DIRENV_TEST_LOG"
if [ "$1" = export ]; then
  printf "export KEEP_ME=1;export IN_NIX_SHELL=impure;export DIRENV_DIR=-%s;" "$PWD"
fi
`,
    { mode: 0o755 },
  );

  const env = {
    ...process.env,
    PATH: `${bin}:${process.env.PATH}`,
    DIRENV_TEST_LOG: log,
    XDG_RUNTIME_DIR: runtime,
  };
  delete env.BASH_ENV;
  delete env.ENV;
  delete env.IN_NIX_SHELL;
  delete env.DIRENV_DIR;
  delete env.NIX_DIRENV_DID_FALLBACK;
  delete env.AGENT_DIRENV_EXPORT_TRIED;

  const loader = join(process.cwd(), "shell/bash/direnv-export.sh");
  const first = spawnSync(
    "bash",
    ["-c", '. "$1"; printf "%s" "${KEEP_ME:-}"', "bash", loader],
    { cwd: repo, encoding: "utf8", env },
  );
  assert.equal(first.status, 0, first.stderr);
  assert.equal(first.stdout, "1");

  const cacheDir = join(runtime, "agent-direnv");
  const cached = (await readdir(cacheDir)).filter((name) => name.endsWith(".bash"));
  assert.equal(cached.length, 1);
  const dumpPath = join(cacheDir, cached[0]);
  const dump = await readFile(dumpPath, "utf8");
  const poisoned = dump.replace(
    /^# agent-direnv-(?:envrc-)?root:.*$/m,
    "# agent-direnv-envrc-root:/no/such/direnv-root",
  );
  assert.notEqual(poisoned, dump, "fill must record an envrc root header");
  await writeFile(dumpPath, poisoned);

  const second = spawnSync(
    "bash",
    ["-c", '. "$1"; printf "%s" "${KEEP_ME:-}"', "bash", loader],
    { cwd: repo, encoding: "utf8", env },
  );
  assert.equal(second.status, 0, second.stderr);
  assert.equal(
    await readFile(log, "utf8"),
    "export bash\nexport bash\n",
    "dead recorded root must miss and refill without touching the allow stamp",
  );
});

test("a cached dump that carries only direnv bookkeeping is not reused", async () => {
  // direnv emits DIRENV_FILE and DIRENV_DIR even when the .envrc fails. A dump
  // that carries nothing else describes no shell: applying it leaves the
  // caller with no environment, and the hit looks successful, so the loader
  // never refills and the root stays broken until the tree content changes.
  // The repository operator then refuses the root with "invalid Nix
  // environment for repository root ...".
  const { repo, run, dumps } = await staleFixture("direnv-bookkeeping-dump-");

  const first = await run();
  assert.equal(first.stdout, "gen1", "the first fill publishes the environment");
  const names = await dumps();
  assert.equal(names.length, 1, "the first fill publishes exactly one dump");

  const dumpPath = join(repo, "..", "runtime", "agent-direnv", names[0]);
  const header = (await readFile(dumpPath, "utf8")).split("\n")[0];
  await writeFile(
    dumpPath,
    `${header}\nexport DIRENV_FILE=$'${repo}/.envrc';export DIRENV_DIR=$'-${repo}';\n`,
  );

  const second = await run();
  assert.equal(second.stdout, "gen1", "a bookkeeping-only dump must not be reused");
  assert.match(
    await readFile(dumpPath, "utf8"),
    /DIRENV_TEST_GEN=gen1/,
    "the root must refill and publish a real environment",
  );
});

test("dump miss drops leftover flock locks without a matching dump", async () => {
  const base = await mkdtemp(join(tmpdir(), "direnv-orphan-lock-"));
  const repo = join(base, "repo");
  const bin = join(base, "bin");
  const runtime = join(base, "runtime");
  const cacheDir = join(runtime, "agent-direnv");
  const log = join(base, "direnv.log");
  await Promise.all([mkdir(repo), mkdir(bin), mkdir(runtime)]);
  await mkdir(cacheDir);
  await writeFile(join(repo, ".envrc"), "export KEEP_ME=1\n");
  await writeFile(join(cacheDir, "orphan.lock"), "");
  await mkdir(join(base, ".dotfiles/shell/bash"), { recursive: true });
  await symlink(join(process.cwd(), "shell/bash/direnv-strip-snapshot.py"), join(base, ".dotfiles/shell/bash/direnv-strip-snapshot.py"));
  const twoHoursAgo = new Date(Date.now() - 2 * 3600 * 1000);
  await utimes(join(cacheDir, "orphan.lock"), twoHoursAgo, twoHoursAgo);
  // A fresh lock with no dump may belong to a fill that has opened but not yet
  // flocked it; unlinking that lets a second fill start.
  await writeFile(join(cacheDir, "in-flight.lock"), "");
  await writeFile(
    join(bin, "direnv"),
    `#!/bin/sh
printf '%s\\n' "$*" >> "$DIRENV_TEST_LOG"
if [ "$1" = export ]; then
  printf "export KEEP_ME=1;export IN_NIX_SHELL=impure;export DIRENV_DIR=-%s;" "$PWD"
fi
`,
    { mode: 0o755 },
  );

  const env = {
    ...process.env,
    PATH: `${bin}:${process.env.PATH}`,
    DIRENV_TEST_LOG: log,
    XDG_RUNTIME_DIR: runtime,
    HOME: base,
  };
  delete env.BASH_ENV;
  delete env.ENV;
  delete env.IN_NIX_SHELL;
  delete env.DIRENV_DIR;
  delete env.NIX_DIRENV_DID_FALLBACK;
  delete env.AGENT_DIRENV_EXPORT_TRIED;

  const miss = spawnSync(
    "bash",
    ["-c", '. "$1"; printf ok', "bash", join(process.cwd(), "shell/bash/direnv-export.sh")],
    { cwd: repo, encoding: "utf8", env },
  );
  assert.equal(miss.status, 0, miss.stderr);
  assert.equal(miss.stdout, "ok");
  const names = await readdir(cacheDir);
  assert.equal(names.includes("orphan.lock"), false, "orphan flock lock must be removed on miss");
  assert.equal(names.includes("in-flight.lock"), true, "a fresh lock must survive the prune");
});

test("a dump that froze a truncated PATH cannot strip the caller's tool dirs", async () => {
  // `direnv export` emits an absolute PATH snapshot of whichever shell filled
  // the dump, and the dump cache key has no PATH component -- so a filler that
  // never sourced hm-session-vars.sh used to overwrite healthy shells and make
  // `codex` (~/.npm-global/bin) and `direnv-instant` (~/.nix-profile/bin) stop
  // resolving mid-session. The applied environment may add entries; it must
  // never remove one the caller had.
  const base = await mkdtemp(join(tmpdir(), "direnv-path-restore-"));
  const repo = join(base, "repo");
  const bin = join(base, "bin");
  const caller = join(base, "caller-only");
  const runtime = join(base, "runtime");
  await Promise.all([mkdir(repo), mkdir(bin), mkdir(caller), mkdir(runtime)]);
  await writeFile(join(repo, ".envrc"), "# test\n");

  // Stand-in direnv: its export replaces PATH wholesale and drops `caller`.
  await writeFile(
    join(bin, "direnv"),
    `#!/bin/sh\nif [ "$1" = export ]; then printf "export PATH='%s'\\n" "${bin}:/usr/bin"; fi\n`,
    { mode: 0o755 },
  );

  const env = {
    ...process.env,
    HOME: process.env.HOME,
    PATH: `${caller}:${bin}:${process.env.PATH}`,
    XDG_RUNTIME_DIR: runtime,
  };
  delete env.BASH_ENV;
  delete env.ENV;
  delete env.IN_NIX_SHELL;
  delete env.DIRENV_DIR;
  delete env.AGENT_DIRENV_EXPORT_TRIED;
  delete env.AGENT_DIRENV_EXPORT_TRIED_ROOT;

  const run = spawnSync(
    "bash",
    ["-c", '. "$1"; printf "%s" "$PATH"', "bash", join(process.cwd(), "shell/bash/direnv-export.sh")],
    { cwd: repo, encoding: "utf8", env },
  );
  assert.equal(run.status, 0);
  assert.ok(
    run.stdout.split(":").includes(caller),
    `caller PATH entry was dropped by the applied environment: ${run.stdout}`,
  );
});

test("an interactive direnv-instant apply cannot strip the caller's tool dirs", async () => {
  const guard = join(process.cwd(), "shell/bash/direnv-instant-guard.sh");
  const base = await mkdtemp(join(tmpdir(), "direnv-instant-guard-"));
  const bin = join(base, "bin");
  const caller = join(base, "caller-only");
  const repoBin = join(base, "repo-bin");
  await Promise.all([mkdir(bin), mkdir(caller), mkdir(repoBin)]);

  const envFile = join(base, "env");
  await writeFile(envFile, `export GUARD_TEST_APPLIED=1;export PATH=$'${repoBin}:/usr/bin';\n`);

  const hook = spawnSync("direnv-instant", ["hook", "bash"], { encoding: "utf8" });
  assert.equal(hook.status, 0, "direnv-instant must resolve for this test");
  await writeFile(join(bin, "direnv-instant"),
    '#!/bin/sh\nif [ "$1" = hook ]; then cat "$0.hook"; fi\nexit 0\n', { mode: 0o755 });
  await writeFile(join(bin, "direnv-instant.hook"), hook.stdout);

  const startup = (apply) => [
    'eval "$(direnv-instant hook bash)"',
    `. "${guard}"`,
    'eval "$(direnv-instant hook bash)"',
    `. "${guard}"`,
    '__DIRENV_INSTANT_ENV_FILE="$GUARD_TEST_ENV_FILE"',
    apply,
    'printf "%s\\n" "$PATH"',
    'printf "applied=%s\\n" "${GUARD_TEST_APPLIED:-0}"',
  ].join("\n");

  const run = (apply) => spawnSync("bash", ["--norc", "--noprofile", "-i", "-c", startup(apply)], {
    encoding: "utf8",
    env: { HOME: process.env.HOME, TERM: "dumb",
           PATH: `${bin}:${caller}:${process.env.PATH}`, GUARD_TEST_ENV_FILE: envFile },
  });

  for (const [label, apply] of [
    ["SIGUSR1", "kill -USR1 $$"],
    ["prompt-time", "DIRENV_INSTANT_USE_CACHE=1 _direnv_instant_guard_hook"],
  ]) {
    const out = run(apply).stdout.trim().split("\n");
    assert.equal(out.at(-1), "applied=1", `${label}: the repository environment must still be applied`);
    assert.ok(out.at(-2).split(":").includes(caller),
      `${label} apply dropped a caller PATH entry: ${out.at(-2)}`);
  }
});

test("the interactive and non-interactive PATH restores stay one rule", async () => {
  const guard = await readFile("shell/bash/direnv-instant-guard.sh", "utf8");
  const loader = await readFile("shell/bash/direnv-export.sh", "utf8");
  assert.match(guard, /PATH="\$\{PATH:\+\$PATH:\}\$entry"/);
  assert.match(loader, /PATH="\$\{PATH:\+\$PATH:\}\$_direnv_restore_entry"/);
  assert.doesNotMatch(guard, /__HM_SESS_VARS_SOURCED/);
});

test("fj wrapper falls back to FJ_HOST_DEFAULT when FJ_HOST is unset", async () => {
  // FJ_HOST_DEFAULT used to be assigned and never read (FJ_HOST="$FJ_HOST"
  // was a no-op), so an unset FJ_HOST produced an empty --host and fj fell
  // back to ~/.config/fj/config.toml's SSH-port host, dying with
  // "received corrupt message of type InvalidContentType".
  const source = await readFile("home/modules/shell.nix", "utf8");
  const match = source.match(/if command -v fj >\/dev\/null 2>&1; then\n([\s\S]*?)\n    fi\n/);
  assert.ok(match, "fj wrapper block not found in home/modules/shell.nix");
  const fjBlock = match[1].replace(/''\$\{/g, "${");

  const stub = `
command() {
  if [ "$1" = "-v" ] && [ "$2" = "fj" ]; then return 0; fi
  if [ "$1" = "fj" ]; then shift; printf '<%s>\\n' "$@"; return 0; fi
  builtin command "$@"
}
${fjBlock}
fj
`;

  const result = spawnSync("bash", ["-c", stub], { encoding: "utf8", env: { ...process.env, FJ_HOST: "" } });
  assert.equal(result.status, 0, result.stderr);
  assert.match(
    result.stdout,
    /<--host>\n<https:\/\/[^>]+>\n/,
    `fj must pass a non-empty --host when FJ_HOST is unset, got: ${JSON.stringify(result.stdout)}`,
  );
});

// --- agent-shell wrapper: interpreter and exec target must be absolute -------
//
// 2026-09-20 outage (mhugo/dotfiles#48): the wrapper was rewritten with the
// literal shebang `#!bash` and `exec bash "$@"`. The kernel cannot exec a
// relative shebang, so every agent hook on the devbox died with
// "bash: bad interpreter: No such file or directory". Worse, ~/.local/bin/bash
// IS the wrapper and IS on PATH, so repairing only the shebang would have made
// `exec bash` re-exec the wrapper forever.
//
// The writer was ~/.cursor/hooks/fix-stable-shell-chmod.cjs, which the repo no
// longer owns (AGENTS.md "Agent hooks — not managed here", 2026-09-19). A test
// over home/modules/stable-shell.nix alone therefore cannot catch a recurrence:
// the invariant has to be asserted over the artifact, whoever wrote it.

import { accessSync, constants, existsSync, readFileSync } from "node:fs";
import { homedir } from "node:os";

// Returns the reasons `text` is not a safely executable wrapper. Pure over the
// text plus an executable-file predicate, so it is exercised by the fixtures
// below whether or not a deployed wrapper exists on this host.
export function wrapperDefects(text, isExecutable) {
  const defects = [];
  const [shebang = ""] = text.split("\n", 1);
  if (!shebang.startsWith("#!")) {
    defects.push("no shebang");
  } else {
    const interp = shebang.slice(2).trim().split(/\s+/)[0] ?? "";
    if (!interp.startsWith("/")) defects.push(`relative interpreter: ${interp}`);
    else if (!isExecutable(interp)) defects.push(`interpreter not executable: ${interp}`);
  }
  // The final exec hands off to the real bash; a relative target re-enters the
  // wrapper through PATH instead of leaving it.
  const execLine = text
    .split("\n")
    .filter((l) => /^\s*exec\s/.test(l))
    .pop();
  if (!execLine) defects.push("no exec line");
  else {
    const target = (execLine.match(/^\s*exec\s+"?([^"\s]+)"?/) ?? [])[1] ?? "";
    if (!target.startsWith("/")) defects.push(`relative exec target: ${target}`);
  }
  return defects;
}

const BROKEN_2026_09_20 = '#!bash\nexec bash "$@"\n';
const HEALTHY_SAMPLE = '#!/nix/store/x-bash/bin/bash\nexec "/nix/store/x-bash/bin/bash" "$@"\n';

test("wrapper validator rejects the exact shape that caused the 2026-09-20 outage", () => {
  const defects = wrapperDefects(BROKEN_2026_09_20, () => true);
  assert.deepEqual(defects, [
    "relative interpreter: bash",
    "relative exec target: bash",
  ]);
});

test("wrapper validator accepts an absolute interpreter and exec target", () => {
  assert.deepEqual(wrapperDefects(HEALTHY_SAMPLE, () => true), []);
});

test("wrapper validator rejects a shebang pointing at a missing interpreter", () => {
  // Guards the garbage-collection case: an absolute path is not enough if the
  // store path it names has been collected.
  assert.deepEqual(wrapperDefects(HEALTHY_SAMPLE, () => false), [
    "interpreter not executable: /nix/store/x-bash/bin/bash",
  ]);
});

test("the deployed agent-shell wrapper is executable on this host", () => {
  const stable = join(homedir(), ".local/share/stable-shell/bash");
  if (!existsSync(stable)) {
    // Absent in CI and in sandboxes; the fixtures above still exercise the rule.
    return;
  }
  const defects = wrapperDefects(readFileSync(stable, "utf8"), (p) => {
    try {
      accessSync(p, constants.X_OK);
      return true;
    } catch {
      return false;
    }
  });
  assert.deepEqual(defects, [], `${stable} is not safely executable`);
});

test("stable-shell.nix generators never emit a relative interpreter", async () => {
  const source = await readFile("home/modules/stable-shell.nix", "utf8");
  // Both in-repo generators (declarative wrapper text and refresh script) must
  // interpolate an absolute path, never a bare command name.
  assert.doesNotMatch(source, /^\s*#!\s*bash\s*$/m, "wrapper shebang must not be a bare command name");
  assert.match(source, /#!\$\{bashBin\}/, "declarative wrapper must interpolate the store bash");
  assert.match(source, /exec \$\{bashBin\} "\$@"/, "declarative wrapper must exec the store bash by absolute path");
});


// Synthetic producer bytes and fixed sentinels exercise real shell consumers.
// The child inherits the declared toolchain PATH, but no shell startup hooks.
test("prebuilt-only shell consumers enforce producer and miss contracts", async () => {
  const program = String.raw`import hashlib, os, pathlib, subprocess, tempfile, time, sys, re, shutil
BASH = shutil.which('bash')
ZSH = shutil.which('zsh')
assert BASH and ZSH
S = pathlib.Path(sys.argv[1]).resolve()
tmp = pathlib.Path(tempfile.mkdtemp(prefix='prebuilt-proof-'))
root = tmp / 'root'
root.mkdir()
run = tmp / 'run'
(run / 'agent-direnv').mkdir(parents=True)
home = tmp / 'home'
helper = home / '.dotfiles/shell/bash/agent-direnv-prebuilt-apply.sh'
helper.parent.mkdir(parents=True)
bins = tmp / 'bin'
bins.mkdir()
calls = tmp / 'calls'
calls.write_text('')
for name in ['direnv', 'nix', 'systemctl', 'sleep', 'setsid']:
    p = bins / name
    p.write_text('#!' + BASH + '\nprintf "%s\\n" ' + name + ' >> "$SENTINEL"\nexit 1\n')
    p.chmod(0o755)
strip = bins / 'strip'
# --identity stands in for the shared validator's key: it hashes the same
# material as fixture() below, so changed declared inputs still miss.
strip.write_text('#!' + BASH + '''
if [ "$1" = --identity ]; then
  shift
  while [ $# -gt 1 ]; do
    case $1 in --admit-root) r=$2 ;; --repository) repo=$2 ;; --identity-system) sys=$2 ;; --identity-devshell) ds=$2 ;; esac
    shift 2
  done
  d() { if [ -f "$1" ] && [ ! -L "$1" ]; then sha256sum <"$1" | cut -d" " -f1; else echo -; fi; }
  {
    printf "repo:%s\\nsystem:%s\\ndevShell:%s\\n" "$repo" "$sys" "$ds"
    for n in .envrc flake.lock flake.nix; do printf "%s:%s\\n" "$n" "$(d "$r/$n")"; done
    printf "inputs:%s\\n" "$(d "$r/.agent-direnv-inputs")"
    if [ -f "$r/.agent-direnv-inputs" ]; then
      while IFS= read -r i || [ -n "$i" ]; do [ -n "$i" ] && printf "input:%s:%s\\n" "$i" "$(d "$r/$i")"; done <"$r/.agent-direnv-inputs"
    fi
    printf "rebind:-\\n"
  } | sha256sum | cut -d" " -f1
elif [ "$1" = --validate ]; then cat >/dev/null; else cat; fi
''')
strip.chmod(0o755)
(root / '.envrc').write_text('fixture\n')
(root / 'flake.nix').write_text('fixture\n')
(root / 'flake.lock').write_text('fixture\n')
(root / '.agent-direnv-inputs').write_text('input.txt\n')
(root / 'input.txt').write_text('declared fixture\n')

def rewrite(p):
    s = (S / p).read_text()
    return s.replace('/home/mhugo/code/singularity-engine', str(tmp / 'missing-engine')).replace('/home/mhugo/code/jcode', str(root)).replace('/srv/infra', str(tmp / 'missing-infra'))
helper.write_text(rewrite('shell/bash/agent-direnv-prebuilt-apply.sh'))
loader = tmp / 'loader'
loader.write_text(rewrite('shell/bash/direnv-export.sh'))
env = {'HOME': str(home), 'PATH': str(bins) + os.pathsep + os.environ['PATH'], 'XDG_RUNTIME_DIR': str(run), 'AGENT_DIRENV_STATE': str(tmp / 'state'), 'SENTINEL': str(calls), 'STRIP_AGENT_DIRENV_SNAPSHOT': str(strip), 'AGENT_DIRENV_PREBUILT_ONLY': '1', 'TMPDIR': str(tmp)}

def call(script, args=(), env_override=None):
    e = env.copy()
    e.update(env_override or {})
    return subprocess.run([BASH, '--noprofile', '--norc', '-c', script, 'bash', *map(str, args)], cwd=root, env=e, capture_output=True, text=True, )

def digest(p):
    return hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else '-'

def fixture(declared='input.txt'):
    material = 'repo:jcode\nsystem:x86_64-linux\ndevShell:default\n' + ''.join((f'{n}:{digest(root / n)}\n' for n in ['.envrc', 'flake.lock', 'flake.nix'])) + f"inputs:{digest(root / '.agent-direnv-inputs')}\ninput:{declared}:{digest(root / declared)}\nrebind:-\n"
    key = hashlib.sha256(material.encode()).hexdigest()
    d = run / 'agent-direnv' / f'{key}.bash'
    m = d.with_suffix('.meta')
    d.unlink(missing_ok=True)
    m.unlink(missing_ok=True)
    d.write_text(f'# agent-direnv-prebuilt repo=jcode key={key} system=x86_64-linux devshell=default rebind=-\nexport FIXTURE_LOADED=yes\nexport PATH=/prebuilt/bin\n')
    now = int(time.time())
    m.write_text(f'schema=centralcloud.agent-direnv/prebuilt\nrepo=jcode\nkey={key}\nsystem=x86_64-linux\ndevshell=default\nrebind=-\ncreated_at={now}\nexpires_at={now + 7200}\n')
    d.chmod(0o444)
    m.chmod(0o444)
    return (d, m)
fail = []

def check(name, ok, detail=''):
    detail = detail.replace(os.environ['PATH'], '<inherited PATH>')
    print(('PASS' if ok else 'FAIL') + ' ' + name + (' ' + detail if not ok else ''))
    fail.extend([] if ok else [name])

def clear():
    calls.write_text('')

def load():
    return call('. "$1"; printf "loaded=%s shell=%s path=%s\\n" "${'${'}FIXTURE_LOADED:-no}" "${'${'}IN_NIX_SHELL:-unset}" "$PATH"', [loader])
clear()
r = load()
check(
    'missing prebuilt fails open without local execution',
    r.returncode == 0 and 'loaded=no shell=unset' in r.stdout and (not calls.read_text()),
    repr((r.stdout, r.stderr, calls.read_text())),
)
d, m = fixture()
clear()
r = load()
check(
    'valid prebuilt and caller PATH',
    r.returncode == 0 and 'loaded=yes' in r.stdout and (str(bins) in r.stdout) and (not calls.read_text()),
    repr((r.stdout, r.stderr, calls.read_text())),
)
m.chmod(0o644)
m.write_text(re.sub('expires_at=\\d+', 'expires_at=1', m.read_text()))
m.chmod(0o444)
clear()
r = load()
check(
    'expired prebuilt rejected',
    'loaded=no shell=unset' in r.stdout and (not calls.read_text()),
    repr((r.stdout, r.stderr, calls.read_text())),
)
d, m = fixture()
d.chmod(0o644)
d.write_text('malformed\nexport FIXTURE_LOADED=yes\n')
d.chmod(0o444)
clear()
r = load()
check(
    'malformed prebuilt rejected',
    'loaded=no shell=unset' in r.stdout and (not calls.read_text()),
    repr((r.stdout, r.stderr, calls.read_text())),
)
d, m = fixture()
(root / 'input.txt').write_text('changed bytes\n')
clear()
r = load()
check(
    'changed declared input rejected',
    'loaded=no shell=unset' in r.stdout and (not calls.read_text()),
    repr((r.stdout, r.stderr, calls.read_text())),
)
(root / 'input.txt').write_text('declared fixture\n')
d, m = fixture()
out = tmp / 'snapshot'
r = call('. "$1"; agent_direnv_prebuilt_write_snapshot "$2" "$3"', [helper, root, out])
check(
    'declared input snapshot produced',
    r.returncode == 0 and (out / 'fingerprint').is_file(),
    repr((r.returncode, r.stdout, r.stderr)),
)
hashroot = hashlib.sha256(str(root).encode()).hexdigest()
dest = tmp / 'state' / hashroot
dest.parent.mkdir(parents=True, exist_ok=True)
if out.is_dir():
    out.rename(dest)
clear()
r = load() if not dest.exists() else call('. "$1"; printf "loaded=%s\\n" "${'${'}FIXTURE_LOADED:-no}"', [loader], {'AGENT_DIRENV_PREBUILT_ONLY': '0'})
check(
    'snapshot accepted by actual legacy consumer without local profile',
    r.returncode == 0 and 'loaded=yes' in r.stdout and (not calls.read_text()),
    repr((r.stdout, r.stderr, calls.read_text())),
)
(root / '.envrc').write_text('legacy changed\n')
for path in (run / 'agent-direnv').glob('*.bash'):
    if path.read_text().startswith('# agent-direnv-root:') or path.read_text().startswith('# agent-direnv-envrc-root:'):
        path.unlink()
clear()
r = load() if False else call('. "$1"; printf done', [loader], {'AGENT_DIRENV_PREBUILT_ONLY': '0'})
check('policy off retains legacy export', 'direnv' in calls.read_text(), repr((r.stdout, r.stderr, calls.read_text())))
nix = (S / 'home/modules/agent-direnv.nix').read_text()
text = nix.split('pkgs.writeShellScriptBin "direnv-agent" \'\'\n', 1)[1].split("\n  '';", 1)[0]
pkgs = tmp / 'pkgs'
(pkgs / 'bin').mkdir(parents=True)
for tool in ('sha256sum', 'tail', 'mktemp', 'sed'):
    executable = shutil.which(tool)
    if not executable:
        raise RuntimeError(f'required declared test tool unavailable: {tool}')
    (pkgs / 'bin' / tool).symlink_to(executable)
text = text.replace("''${'${'}", '${'${'}')
text = text.replace('${'${'}lib.optionalString prebuiltOnly "1"}', '1')
text = text.replace('${'${'}pkgs.coreutils}', str(pkgs))
text = text.replace('${'${'}pkgs.gnused}', str(pkgs))
text = text.replace('${'${'}pkgs.direnv}', str(tmp / 'no-real-direnv'))
agent = tmp / 'agent'
agent.write_text(text)
clear()
r = call('source "$1" "$2"', [agent, root])
check(
    'generated agent miss nonzero empty stdout',
    r.returncode == 75 and (not r.stdout) and ('direnv' not in calls.read_text()) and ('sleep' not in calls.read_text()),
    repr((r.returncode, r.stdout, r.stderr, calls.read_text())),
)
(root / '.envrc').write_text('fixture\n')
d, m = fixture()
clear()
r = call('source "$1" "$2"', [agent, root])
check(
    'generated agent valid prebuilt hit',
    r.returncode == 0 and 'FIXTURE_LOADED=yes' in r.stdout and (not calls.read_text()),
    repr((r.returncode, r.stdout, r.stderr, calls.read_text())),
)
m.chmod(0o644)
m.write_text(re.sub('expires_at=\\d+', 'expires_at=1', m.read_text()))
m.chmod(0o444)
clear()
r = call('source "$1" "$2"', [agent, root])
check(
    'generated agent rejects expired producer',
    r.returncode == 75 and (not r.stdout) and ('direnv' not in calls.read_text()),
    repr((r.returncode, r.stdout, r.stderr, calls.read_text())),
)
d, m = fixture()
d.chmod(0o644)
d.write_text('malformed\n')
d.chmod(0o444)
clear()
r = call('source "$1" "$2"', [agent, root])
check(
    'generated agent rejects malformed producer',
    r.returncode == 75 and (not r.stdout) and ('direnv' not in calls.read_text()),
    repr((r.returncode, r.stdout, r.stderr, calls.read_text())),
)
d, m = fixture()
(root / 'input.txt').write_text('different\n')
clear()
r = call('source "$1" "$2"', [agent, root])
check(
    'generated agent rejects changed input',
    r.returncode == 75 and (not r.stdout) and ('direnv' not in calls.read_text()),
    repr((r.returncode, r.stdout, r.stderr, calls.read_text())),
)
outside = tmp / 'outside'
outside.mkdir()
(outside / 'input.txt').write_text('outside bytes\n')
(root / 'link').symlink_to(outside, target_is_directory=True)
(root / '.agent-direnv-inputs').write_text('link/input.txt\n')
fixture('link/input.txt')
clear()
r = call('. "$1"; agent_direnv_prebuilt_write_snapshot "$2" "$3"', [helper, root, tmp / 'escape-snapshot'])
check(
    'parent symlink escape rejected',
    r.returncode != 0 and (not (tmp / 'escape-snapshot' / 'env').exists()),
    repr((r.returncode, r.stdout, r.stderr)),
)
r = load()
check(
    'loader rejects parent symlink escape',
    'loaded=no' in r.stdout and (not calls.read_text()),
    repr((r.stdout, r.stderr, calls.read_text())),
)
(root / '.agent-direnv-inputs').write_text('input.txt\n')
d, m = fixture()
d.chmod(0o644)
d.write_text(d.read_text().replace('rebind=-', 'rebind=foreign'))
d.chmod(0o444)
clear()
r = load()
check(
    'foreign header rebind rejected by loader',
    'loaded=no' in r.stdout and (not calls.read_text()),
    repr((r.stdout, r.stderr, calls.read_text())),
)
r = call('. "$1"; agent_direnv_prebuilt_write_snapshot "$2" "$3"', [helper, root, tmp / 'bad-header'])
check(
    'foreign header rebind rejected by snapshot',
    r.returncode != 0 and (not (tmp / 'bad-header' / 'env').exists()),
    repr((r.returncode, r.stdout, r.stderr)),
)
d, m = fixture()
blocked = tmp / 'blocked'
blocked.write_text('owned file')
r = call('. "$1"; if agent_direnv_prebuilt_write_snapshot "$2" "$3"; then printf false-success; else printf rejected; fi', [helper, root, blocked])
check(
    'snapshot destination failure reported',
    r.returncode == 0 and r.stdout == 'rejected',
    repr((r.returncode, r.stdout, r.stderr)),
)
locked = tmp / 'unwritable'
locked.mkdir(mode=0o500)
r = call('. "$1"; if agent_direnv_prebuilt_write_snapshot "$2" "$3"; then printf false-success; else printf rejected; fi', [helper, root, locked])
check(
    'unwritable snapshot directory rejected',
    r.returncode == 0 and r.stdout == 'rejected' and (not (locked / 'env').exists()),
    repr((r.returncode, r.stdout, r.stderr)),
)
clear()
r = call('. "$1"; printf "%s" "$IN_NIX_SHELL"', [loader], {'IN_NIX_SHELL': 'impure', 'DIRENV_DIR': '-' + str(root)})
check(
    'matching inherited shell preserved',
    r.stdout == 'impure' and (not calls.read_text()),
    repr((r.stdout, r.stderr, calls.read_text())),
)
clear()
zsh = ZSH
e = env.copy()
e['TEST_PATH'] = env['PATH']
r = subprocess.run([zsh, '-f', '-c', 'PATH=$TEST_PATH; export PATH; . "$1"; printf "loaded=%s path=%s\\n" "${'${'}FIXTURE_LOADED:-no}" "$PATH"', 'zsh', str(loader)], cwd=root, env=e, capture_output=True, text=True, )
check(
    'zsh prebuilt hit and caller PATH',
    r.returncode == 0 and 'loaded=yes' in r.stdout and (str(bins) in r.stdout) and (not calls.read_text()),
    repr((r.returncode, r.stdout, r.stderr, calls.read_text())),
)

# Producer timestamps must be present, sensible and match the 7200s producer TTL.
d, m = fixture()
metadata = m.read_text()
for label, changed in (
    ('missing creation', re.sub(r'created_at=\d+\n', '', metadata)),
    ('future creation', re.sub(r'created_at=\d+', f'created_at={int(time.time()) + 100}', metadata)),
    ('invalid lifetime', re.sub(r'expires_at=\d+', f'expires_at={int(time.time()) + 8000}', metadata)),
):
    m.chmod(0o644)
    m.write_text(changed)
    m.chmod(0o444)
    r = load()
    check(f'{label} rejected by loader', 'loaded=no' in r.stdout, repr((r.returncode, r.stderr)))
    r = call('. "$1"; agent_direnv_prebuilt_write_snapshot "$2" "$3"', [helper, root, tmp / 'invalid-date'])
    check(f'{label} rejected by snapshot', r.returncode != 0, repr((r.returncode, r.stdout, r.stderr)))


print('fixture:', tmp)
sys.exit(bool(fail))
`;
  const base = await mkdtemp(join(tmpdir(), "prebuilt-only-contract-"));
  const runner = join(base, "proof.py");
  await writeFile(runner, program);
  const env = { HOME: base, PATH: process.env.PATH, TMPDIR: base };
  const result = spawnSync("python3", [runner, process.cwd()], { env, encoding: "utf8" });
  const evidence = `${result.stdout}\n${result.stderr}\n${result.error ?? ""}`;
  assert.equal(result.status, 0, evidence);
  const scenarios = [
    "missing prebuilt fails open without local execution",
    "valid prebuilt and caller PATH",
    "expired prebuilt rejected",
    "malformed prebuilt rejected",
    "changed declared input rejected",
    "declared input snapshot produced",
    "snapshot accepted by actual legacy consumer without local profile",
    "policy off retains legacy export",
    "generated agent miss nonzero empty stdout",
    "generated agent valid prebuilt hit",
    "generated agent rejects expired producer",
    "generated agent rejects malformed producer",
    "generated agent rejects changed input",
    "parent symlink escape rejected",
    "loader rejects parent symlink escape",
    "foreign header rebind rejected by loader",
    "foreign header rebind rejected by snapshot",
    "snapshot destination failure reported",
    "unwritable snapshot directory rejected",
    "matching inherited shell preserved",
    "zsh prebuilt hit and caller PATH",
    "missing creation rejected by loader",
    "missing creation rejected by snapshot",
    "future creation rejected by loader",
    "future creation rejected by snapshot",
    "invalid lifetime rejected by loader",
    "invalid lifetime rejected by snapshot",
];
  for (const scenario of scenarios) {
    assert.ok(result.stdout.includes(`PASS ${scenario}\n`), `${scenario}\n${evidence}`);
  }
  assert.equal((result.stdout.match(/^PASS /gm) ?? []).length, scenarios.length, evidence);
});
