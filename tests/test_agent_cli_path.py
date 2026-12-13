import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
import tomllib
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/check-agent-cli-path.sh"
TOOLS = "claude copilot cursor-agent grok droid kimi gemini goose vtcode kilocode".split()
GENERATION = os.environ.get("AGENT_CLI_TEST_GENERATION")
SERVICE_GENERATION = os.environ.get("AGENT_CLI_TEST_SERVICE_GENERATION")
MANAGED_MISE = os.environ.get("AGENT_CLI_TEST_MISE")
MISE_CONFIG = ROOT / "config/mise/config.toml"
TEST_BASH = os.environ.get("AGENT_CLI_TEST_BASH", "/bin/bash")
TEST_PATH = os.environ.get("AGENT_CLI_TEST_PATH", "")
AGENT_BIN = Path(".local/share/agent-cli/bin")


class AgentPathTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.local = self.home / ".local/bin"
        self.npm = self.home / ".npm-global/bin"
        self.agents = self.home / AGENT_BIN
        self.shims = self.home / ".local/share/mise/shims"
        self.installs = self.shims.parent / "installs"
        self.profile = self.home / ".nix-profile/bin"
        (self.home / ".dotfiles").symlink_to(ROOT)
        self.env = {
            "HOME": tmp.name,
            "PATH": f"{self.shims}:{self.profile}:{self.local}:{self.npm}:/usr/bin:/bin:/usr/bin:{TEST_PATH}",
            "XDG_DATA_HOME": str(self.home / ".local/share"),
        }

    def executable(self, path, body):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(f"#!/bin/sh\n{body}\n")
        path.chmod(0o755)
        return path

    def bash(self, *args, **env):
        merged = dict(self.env, **env)
        if TEST_PATH:
            merged["PATH"] += f":{TEST_PATH}"
        return subprocess.run(
            [TEST_BASH, *args], env=merged, cwd=self.home,
            text=True, capture_output=True, timeout=65,
        )

    def assert_ok(self, result):
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_nested_shell_keeps_non_agent_tools_and_wrappers(self):
        cursor_dist = self.installs / "cursor-agent/2026.11.30-6facbbb/dist-package"
        for tool in ("node", "rg", "cursor-agent"):
            self.executable(cursor_dist / tool, "echo cursor-distribution")
        for tool in ("ruff", "uv", "starship", "zellij", "node", "rg"):
            self.executable(self.profile / tool, "echo profile")
            self.executable(self.shims / tool, "echo shim")
        for tool in ("opencode", "goose", "vtcode"):
            self.executable(self.shims / tool, "echo active-stale-mise")
            self.executable(self.agents / tool, "echo wrapper")
        self.executable(self.agents / "claude", "echo managed-agent")
        self.executable(self.agents / "cursor-agent", "echo cursor-wrapper")
        self.executable(self.local / "claude", "echo legacy")
        result = self.bash(
            "-c", """printf '%s\n' "$PATH"; bash -c '
              printf "%s\n" "$PATH"
              ruff; uv; starship; zellij; node; rg; opencode; goose; vtcode; claude; cursor-agent
            '""",
            BASH_ENV=str(ROOT / "shell/bash/agent-shell-env.sh"),
            PATH=f"{cursor_dist}:{self.env['PATH']}",
        )
        self.assert_ok(result)
        parent, child, *selected = result.stdout.splitlines()
        self.assertEqual(parent, child)
        entries = child.split(":")
        self.assertEqual(len(entries), len(set(entries)))
        self.assertNotIn(str(cursor_dist), entries)
        self.assertEqual(selected, ["profile"] * 6 + ["wrapper"] * 3 + ["managed-agent", "cursor-wrapper"])

    def test_agent_shell_keeps_repository_node_npm_and_npx_after_direnv(self):
        project = self.home / "project/bin"
        for tool in ("node", "npm", "npx"):
            self.executable(project / tool, f"echo project-{tool}")
            self.executable(self.local / tool, f"echo local-{tool}")
            self.executable(self.home / "bin" / tool, f"echo operator-{tool}")
        self.executable(project / "opencode", "echo project-opencode")
        self.executable(self.local / "opencode", "echo managed-opencode")
        self.executable(self.agents / "opencode", "echo managed-opencode")
        dotfiles = self.home / ".dotfiles"
        dotfiles.unlink()
        shell = dotfiles / "shell/bash"
        shell.mkdir(parents=True)
        for name in ("agent-shell-env.sh", "agent-cli-path.sh", "agent-cli-bin"):
            (shell / name).symlink_to(ROOT / "shell/bash" / name)
        (shell / "agent-direnv-export.sh").write_text(f'export PATH="{project}:$PATH"\n')
        command = "node; npm; npx; opencode; bash -ec 'node; npm; npx; opencode'"
        expected = [
            "project-node", "project-npm", "project-npx", "managed-opencode",
        ] * 2
        result = self.bash("-ec", command, BASH_ENV=str(shell / "agent-shell-env.sh"))
        self.assert_ok(result)
        self.assertEqual(result.stdout.splitlines(), expected)
        if GENERATION:
            agent_shell = Path(GENERATION) / "home-files/.local/share/stable-shell/bash"
            result = self.run_launcher(agent_shell, "-ec", command)
            self.assert_ok(result)
            self.assertEqual(result.stdout.splitlines(), expected)

    def test_checker_detects_shadow_and_inactive_install(self):
        for tool in TOOLS:
            self.executable(self.agents / tool, "echo managed")
            if tool != "gemini":
                self.executable(self.installs / tool / "1/bin" / tool, "echo installed")
        self.executable(self.agents / "opencode", "echo wrapper")
        self.executable(self.npm / "codex", "echo npm")
        self.executable(self.local / "goose", "echo gateway")
        self.executable(
            self.local / "mise",
            'printf "%s/.local/share/mise/installs/%s/1/bin/%s\n" "$HOME" "$2" "$2"',
        )
        result = self.bash(str(SCRIPT), *TOOLS, PATH=f"{self.agents}:{self.local}:{self.npm}:/usr/bin:/bin")
        self.assertEqual(result.returncode, 1)
        self.assertIn("no usable install for gemini", result.stderr)
        self.assertIn(str(self.local / "goose"), result.stderr)
        self.executable(self.shims / "opencode", "echo stale")
        result = self.bash(str(SCRIPT), *TOOLS, PATH=f"{self.shims}:{self.agents}:{self.local}:{self.npm}:/usr/bin:/bin")
        self.assertIn("opencode resolves to", result.stderr)

    def native_droid_environment(self, native_version, launcher_version):
        self.executable(self.home / ".local/share/factory-droid/bin/droid", f"echo {native_version}")
        self.executable(self.agents / "droid", f"echo {launcher_version}")
        self.executable(self.local / "mise", "exit 1")
        self.executable(self.agents / "opencode", "echo wrapper")
        self.executable(self.npm / "codex", "echo npm")
        return {"PATH": f"{self.agents}:{self.local}:{self.npm}:/usr/bin:/bin"}

    def test_checker_accepts_native_droid_without_a_mise_install(self):
        env = self.native_droid_environment("1.29.0", "1.29.0")
        result = self.bash(str(SCRIPT), "droid", **env)
        self.assert_ok(result)
        self.assertNotIn("no usable install", result.stderr)

    def test_checker_rejects_native_droid_when_the_launcher_runs_another_version(self):
        env = self.native_droid_environment("1.29.0", "1.28.0")
        result = self.bash(str(SCRIPT), "droid", **env)
        self.assertEqual(result.returncode, 1)
        self.assertIn("no usable install for droid", result.stderr)

    def test_checker_rejects_native_droid_that_is_the_launcher_itself(self):
        env = self.native_droid_environment("1.29.0", "1.29.0")
        launcher = self.agents / "droid"
        launcher.unlink()
        launcher.symlink_to(self.home / ".local/share/factory-droid/bin/droid")
        result = self.bash(str(SCRIPT), "droid", **env)
        self.assertEqual(result.returncode, 1)
        self.assertIn("no usable install for droid", result.stderr)

    def test_checker_still_requires_a_mise_install_for_other_tools(self):
        env = self.native_droid_environment("1.29.0", "1.29.0")
        self.executable(self.agents / "goose", "echo managed")
        result = self.bash(str(SCRIPT), "goose", **env)
        self.assertEqual(result.returncode, 1)
        self.assertIn("no usable install for goose", result.stderr)

    def activation_step(self, name, **env):
        activate = (Path(GENERATION) / "activate").read_text()
        block = re.search(
            rf'^_iNote .* "{re.escape(name)}"\n(.*?)(?=^_iNote )',
            activate, re.M | re.S,
        )
        self.assertIsNotNone(block, name)
        return self.bash("-ec", block[1], **env)

    def refresh(self, **env):
        return self.activation_step("refreshAgentClis", **env)

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_activation_path_check_propagates_failure(self):
        self.executable(self.local / "mise", "exit 1")
        result = self.activation_step("checkAgentCliPath")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Agent CLI PATH check failed", result.stderr)

    def test_retention_keeps_selected_and_launchable_fallback(self):
        install = self.installs / "npm-goose"
        for version in ("1", "2", "3", "4", "5"):
            self.executable(install / version / "bin/goose", "exit 1" if version == "4" else "exit 0")
        (install / "latest").symlink_to("5")
        mise = self.executable(self.local / "mise", 'printf "%s\\n" "$HOME/.local/share/mise/installs/npm-goose/latest/bin/goose"')
        script = ROOT / "scripts/prune-agent-cli-versions.sh"
        result = self.bash(str(script), str(mise), "goose")
        self.assert_ok(result)
        if "cannot read pid" in result.stderr:
            # Restricted /proc must fail closed instead of deleting a release.
            self.assertEqual({p.name for p in install.iterdir()}, {"1", "2", "3", "4", "5", "latest"})
            return
        self.assertEqual({p.name for p in install.iterdir()}, {"3", "4", "5", "latest"})
        self.executable(install / "5/bin/goose", "exit 1")
        self.executable(install / "2/bin/goose", "exit 0")
        result = self.bash(str(script), str(mise), "goose")
        self.assert_ok(result)
        self.assertTrue((install / "2").exists())

    def test_retention_keeps_releases_held_by_running_processes(self):
        install = self.installs / "npm-goose"
        for version in ("1", "2", "3", "4", "5"):
            self.executable(install / version / "bin/goose", "exit 0")
        (install / "latest").symlink_to("5")
        mise = self.executable(self.local / "mise", 'printf "%s\\n" "$HOME/.local/share/mise/installs/npm-goose/latest/bin/goose"')
        mapped = install / "2/mapped-file"
        mapped.write_text("mapped")
        sleep = shutil.which("sleep", path=self.env["PATH"])
        self.assertIsNotNone(sleep)
        executable = install / "1/sleep"
        shutil.copy2(sleep, executable)
        processes = []
        try:
            processes.append(subprocess.Popen([str(executable), "60"]))
            for arguments, cwd in (
                (["import time; print('ready', flush=True); time.sleep(60)"], install / "3"),
                (["import mmap, sys, time; f = open(sys.argv[1], 'rb'); "
                  "mapping = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ); "
                  "print('ready', flush=True); time.sleep(60)", str(mapped)], self.home),
            ):
                process = subprocess.Popen(
                    [sys.executable, "-c", *arguments], cwd=cwd,
                    stdout=subprocess.PIPE, text=True,
                )
                processes.append(process)
                self.assertEqual(process.stdout.readline().strip(), "ready")
            result = self.bash(str(ROOT / "scripts/prune-agent-cli-versions.sh"), str(mise), "goose")
            self.assert_ok(result)
            for version, process in zip(("1", "3", "2"), processes):
                self.assertTrue((install / version).exists(), version)
                self.assertIn(f"pid {process.pid} holds", result.stderr)
        finally:
            for process in processes:
                process.terminate()
                process.wait(timeout=5)
                if process.stdout:
                    process.stdout.close()

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_refresh_prunes_only_after_success(self):
        install = self.installs / "npm-goose"
        for version in ("1", "2", "3"):
            self.executable(install / version / "bin/goose", "exit 0")
        (install / "latest").symlink_to("3")
        self.executable(
            self.local / "mise",
            r'''case "$1" in
  install) [ "${OFFLINE:-}" != 1 ] ;;
  upgrade) exit 0 ;;
  which) [ "$2" = goose ] || exit 1; printf "%s\n" "$HOME/.local/share/mise/installs/npm-goose/latest/bin/goose" ;;
esac''',

        )
        self.assert_ok(self.refresh(OFFLINE="1"))
        self.assertTrue((install / "1").exists())
        self.assert_ok(self.refresh())
        self.assertEqual({p.name for p in install.iterdir()}, {"2", "3", "latest"})

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_generated_dry_run_does_not_invoke_mise(self):
        self.executable(self.local / "mise", 'printf "%s\n" "$*" >> "$HOME/mise.log"')
        for name in ("linkManagedMise", "refreshAgentClis", "checkAgentCliPath"):
            with self.subTest(step=name):
                self.assert_ok(self.activation_step(name, DRY_RUN="1"))
                self.assertFalse((self.home / "mise.log").exists())

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_generated_refresh_warm_and_offline(self):
        log = self.home / "mise.log"
        self.executable(
            self.local / "mise",
            'printf "%s\n" "$*" >> "$HOME/mise.log"\n'
            'if [ "${OFFLINE:-}" = 1 ]; then exit 1; fi\n'
            'if [ "${OFFLINE:-}" = hang ]; then exec sleep 120; fi',
        )
        start = time.monotonic()
        result = self.refresh()
        self.assert_ok(result)
        self.assertLess(time.monotonic() - start, 3)
        self.assertEqual([line.split()[0] for line in log.read_text().splitlines()], ["install", "upgrade"] + ["which"] * len(TOOLS))
        log.unlink()
        result = self.refresh(OFFLINE="1")
        self.assert_ok(result)
        self.assertIn("refresh failed", result.stderr)
        self.assertEqual([line.split()[0] for line in log.read_text().splitlines()], ["install"])
        if os.environ.get("AGENT_CLI_TEST_TIMEOUT"):
            start = time.monotonic()
            result = self.refresh(OFFLINE="hang")
            self.assert_ok(result)
            self.assertIn("refresh failed", result.stderr)
            self.assertLess(time.monotonic() - start, 50)

    def run_launcher(self, path, *args, **env):
        return self.bash("-c", 'exec "$@"', "--", str(path), *args, **env)

    def test_mise_remote_versions_cache_keeps_fetch_timeout(self):
        settings = tomllib.loads(MISE_CONFIG.read_text())["settings"]
        self.assertEqual(settings["fetch_remote_versions_timeout"], "15s")
        self.assertEqual(settings.get("fetch_remote_versions_cache"), "24h")

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_generated_copilot_keeps_mise_npm_until_native_can_launch(self):
        generation = Path(GENERATION)
        config = self.home / ".config/mise/config.toml"
        config.parent.mkdir(parents=True)
        copilot = tomllib.loads(MISE_CONFIG.read_text())["tools"]["copilot"]
        config.write_text(f'[tools]\ncopilot = "{copilot}"\n')
        legacy = self.installs / "npm-github-copilot"
        (legacy / "1.0.117").mkdir(parents=True)
        (legacy / "latest").symlink_to("1.0.117")
        native = self.installs / "copilot"
        native.mkdir()
        (native / "latest").symlink_to("1.0.118")
        launcher = generation / "home-files" / AGENT_BIN / "copilot"
        self.local.mkdir(parents=True)
        for mise in filter(None, [generation / "home-path/bin/mise", MANAGED_MISE]):
            (self.local / "mise").unlink(missing_ok=True)
            (self.local / "mise").symlink_to(mise)
            for layout in ("node_modules/.bin", "bin"):
                npm_binary = self.executable(
                    legacy / "1.0.117" / layout / "copilot", r'printf "npm:<%s>\n" "$1"',
                )
                binary = native / "1.0.118/copilot"
                for body, expected in (
                    (None, "npm"),
                    ('[ "$1" != --version ] || exit 126\necho broken-native', "npm"),
                    (r'printf "aqua:<%s>\n" "$1"', "aqua"),
                ):
                    with self.subTest(mise=mise, layout=layout, expected=expected, body=body):
                        if body is None:
                            binary.unlink(missing_ok=True)
                        else:
                            self.executable(binary, body)
                        result = self.run_launcher(launcher, "example arg", MISE_OFFLINE="1", MISE_JOBS="1")
                        self.assert_ok(result)
                        self.assertEqual(result.stdout, f"{expected}:<example arg>\n")
                npm_binary.unlink()

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_interactive_shells_keep_wrappers_after_mise_hooks(self):
        self.executable(self.agents / "opencode", "echo pnpm-wrapper")
        self.executable(self.home / "bin/claude", "echo operator-wrapper")
        for version in ("2.4.2", "2.4.3"):
            directory = self.installs / "github-anomalyco-opencode" / version
            self.executable(directory / "opencode", "echo stale-opencode")
            self.executable(directory / "project-tool", f"echo {version}")
        self.executable(self.installs / "claude/2.1.333/claude", "echo stale-claude")
        config = self.home / ".config/mise/config.toml"
        config.parent.mkdir(parents=True)
        config.write_text('[tools]\n"github:anomalyco/opencode" = "2.4.2"\nclaude = "2.1.333"\n')
        for name in ("chpwd", "prompt"):
            (self.home / name).mkdir()
        (self.home / "prompt/mise.toml").write_text('[tools]\n"github:anomalyco/opencode" = "2.4.3"\n')
        # Source the real rc and PATH helper without loading live credentials or direnv.
        dotfiles = self.home / ".dotfiles"
        dotfiles.unlink()
        shell = dotfiles / "shell/bash"
        shell.mkdir(parents=True)
        for name in ("bashrc", "agent-cli-path.sh", "agent-cli-bin"):
            (shell / name).symlink_to(ROOT / "shell/bash" / name)

        mise = MANAGED_MISE or Path(GENERATION) / "home-path/bin/mise"
        self.local.mkdir(parents=True)
        (self.local / "mise").symlink_to(mise)
        env = dict(self.env, TERM="dumb", MISE_OFFLINE="1", MISE_AUTO_INSTALL="0",
                   MISE_TRUSTED_CONFIG_PATHS=str(self.home))
        commands = (
            '. "$HOME/.dotfiles/shell/bash/bashrc"; opencode; claude; project-tool\n'
            'cd chpwd; opencode; claude; project-tool\n'
            'builtin cd ../prompt\n'
            'opencode; claude; project-tool\n'
            'exit\n'
        )
        expected = [
            "existing-prompt", "pnpm-wrapper", "operator-wrapper", "2.4.2",
            "existing-prompt", "pnpm-wrapper", "operator-wrapper", "2.4.2",
            "existing-prompt", "existing-prompt", "pnpm-wrapper", "operator-wrapper", "2.4.3",
            "existing-prompt",
        ]
        for prompt in ('"echo existing-prompt;"', '("echo existing-prompt")'):
            with self.subTest(prompt=prompt):
                result = subprocess.run(
                    [TEST_BASH, "--noprofile", "--norc", "-i"],
                    input=f"PROMPT_COMMAND={prompt}\n{commands}",
                    env=env,
                    cwd=self.home, text=True, capture_output=True, timeout=30,
                )
                self.assert_ok(result)
                self.assertEqual(result.stdout.splitlines(), expected)

        result = subprocess.run(
            [Path(GENERATION) / "home-path/bin/zsh", "-fic",
             '. "$HOME/.dotfiles/shell/bash/bashrc"; opencode; claude; project-tool; '
             'cd chpwd; opencode; claude; project-tool'],
            env=env,
            cwd=self.home, text=True, capture_output=True, timeout=30,
        )
        self.assert_ok(result)
        self.assertEqual(result.stdout.splitlines(), [
            "pnpm-wrapper", "operator-wrapper", "2.4.2",
            "pnpm-wrapper", "operator-wrapper", "2.4.2",
        ])

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_generated_fish_path_keeps_wrappers_and_shim_only_tools(self):
        profile = Path(GENERATION) / "home-path"
        self.executable(self.agents / "opencode", "echo pnpm-wrapper")
        self.executable(self.shims / "opencode", "echo stale-opencode")
        self.executable(self.agents / "claude", "echo managed-claude")
        self.executable(self.shims / "claude", "echo stale-claude")
        self.executable(self.shims / "gcloud", "echo gcloud-shim")
        result = subprocess.run(
            [profile / "bin/fish", "--no-config", "-c",
             'source "$argv[1]"; and opencode; and claude; and gcloud',
             profile / "etc/profile.d/hm-session-vars.fish"],
            env=dict(self.env, PATH="/usr/bin:/bin"), cwd=self.home,
            text=True, capture_output=True, timeout=15,
        )
        self.assert_ok(result)
        self.assertEqual(result.stdout.splitlines(), ["pnpm-wrapper", "managed-claude", "gcloud-shim"])

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_generated_kimi_uses_packaged_node_and_falls_back_to_native(self):
        launcher = Path(GENERATION) / "home-files" / AGENT_BIN / "kimi"
        self.agents.mkdir(parents=True)
        (self.agents / "kimi").symlink_to(launcher)
        candidate = self.installs / "npm-moonshot-ai-kimi-code/1/node_modules/.bin/kimi"
        self.executable(self.local / "mise", rf"printf '%s\n' '{candidate}'")
        self.executable(
            candidate,
            'basedir=$(dirname "$0")\n'
            'if [ -x "$basedir/node" ]; then\n'
            '    exec "$basedir/node" "$basedir/../kimi.mjs" "$@"\n'
            'fi\n'
            'exec node "$basedir/../kimi.mjs" "$@"',
        )
        program = candidate.parent.parent / "kimi.mjs"
        program.write_text(
            'console.log(`cap=${process.env.KIMI_MODEL_MAX_COMPLETION_TOKENS}:${process.argv[2]}`);\n'
            'if (process.env.CHECK_CHILD) (await import("node:child_process")).execFileSync("node", ["--version"], {stdio:"inherit"});\n',
        )
        command = '! command -v node >/dev/null && kimi "example arg"'
        cap = tomllib.loads(MISE_CONFIG.read_text())["env"]["KIMI_MODEL_MAX_COMPLETION_TOKENS"]
        for env, expected in (({}, cap), ({"KIMI_MODEL_MAX_COMPLETION_TOKENS": "16384"}, "16384")):
            with self.subTest(env=env):
                result = self.bash("-c", command, PATH=str(self.agents), **env)
                self.assert_ok(result)
                self.assertEqual(result.stdout, f"cap={expected}:example arg\n")

        project_node = self.executable(
            self.home / "project/bin/node",
            '[ "$1" = --version ] || exit 1\necho v20.0.0',
        )
        result = self.bash(
            "-c", 'node --version && kimi "example arg" && node --version',
            PATH=f"{project_node.parent}:{self.agents}", CHECK_CHILD="1",
        )
        self.assert_ok(result)
        self.assertEqual(result.stdout.splitlines(), [
            "v20.0.0", f"cap={cap}:example arg", "v20.0.0", "v20.0.0",
        ])

        self.executable(
            self.home / ".kimi-code/bin/kimi",
            'echo "native:${KIMI_MODEL_MAX_COMPLETION_TOKENS:-missing}:$1"',
        )
        # A missing npm payload leaves the executable shim present.
        program.unlink()
        result = self.bash("-c", command, PATH=str(self.agents))
        self.assert_ok(result)
        self.assertEqual(result.stdout, f"native:{cap}:example arg\n")

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_generated_kimi_loads_telemetry_and_gateway_in_a_clean_environment(self):
        launcher = Path(GENERATION) / "home-files" / AGENT_BIN / "kimi"
        program = launcher.read_text()
        for name, value in (
            ("llm_gateway_api_key", "fixture-key"),
            ("llm_gateway_base_url", "https://gateway.test/v1"),
        ):
            secret = self.home / name
            secret.write_text(f"{value}\n")
            program = re.sub(rf'"[^"\n]*/{name}"', f'"{secret}"', program)
        fixture_launcher = self.home / "kimi"
        fixture_launcher.write_text(program)
        fixture_launcher.chmod(0o755)
        candidate = self.installs / "npm-moonshot-ai-kimi-code/1/bin/kimi"
        self.executable(self.local / "mise", rf"printf '%s\n' '{candidate}'")
        self.executable(
            candidate,
            'printf "%s\\n" "$OTEL_EXPORTER_OTLP_ENDPOINT" "$KIMI_HOOK_SESSION_START" '
            '"$LLM_MUX_BASE_URL" "$1"\n'
            '[ "$LLM_MUX_API_KEY" = "$EXPECTED_KEY" ]',
        )
        for env, key, url in (
            ({}, "fixture-key", "https://gateway.test/v1"),
            (
                {"LLM_MUX_API_KEY": "caller-key", "LLM_MUX_BASE_URL": "https://caller.test/v1"},
                "caller-key", "https://caller.test/v1",
            ),
        ):
            with self.subTest(env=env):
                result = self.run_launcher(fixture_launcher, "example arg", EXPECTED_KEY=key, **env)
                endpoint, hook, actual_url, argument = result.stdout.splitlines()
                self.assertTrue(endpoint)
                self.assertEqual(hook, str(self.home / ".kimi-code/hooks/otel-resource-attrs.sh"))
                self.assertEqual((actual_url, argument), (url, "example arg"))
                self.assert_ok(result)

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_generated_telemetry_and_gateway_wrappers_win_over_active_shims(self):
        files = Path(GENERATION) / "home-files"
        for tool in ("opencode", "goose", "vtcode"):
            self.executable(self.shims / tool, "echo stale-shim")
        self.local.mkdir(parents=True, exist_ok=True)
        self.agents.mkdir(parents=True, exist_ok=True)
        # Exercise the generated wrappers with fixture credentials.
        gateway_token = self.home / "fake-gateway-token"
        gateway_token.write_text("test-token\n")
        for tool in ("goose", "vtcode"):
            original = (files / self.agents.relative_to(self.home) / tool).read_text()
            wrapper, count = re.subn(
                r'cat "[^"]*/llm_gateway_api_key"', f'cat "{gateway_token}"', original,
            )
            self.assertEqual(count, 1)
            path = self.agents / tool
            path.write_text(wrapper)
            path.chmod(0o755)
        open_launcher = files / AGENT_BIN / "opencode"
        self.assertTrue(open_launcher.samefile(files / ".local/bin/opencode"))
        opentext = open_launcher.read_text()
        exa = self.home / "fake-exa"
        exa.write_text("test-key\n")
        opencode, count = re.subn(r'^exa_key_file="[^"]+"$', f'exa_key_file="{exa}"', opentext, flags=re.M)
        self.assertEqual(count, 1)
        path = self.agents / "opencode"
        path.write_text(opencode)
        path.chmod(0o755)
        self.executable(self.local / "pnpm", 'exit 1')
        self.executable(
            self.home / ".local/share/pnpm/global/v1/0123/node_modules/@opencode/cli/bin/opencode.exe",
            'echo "pnpm:$OTEL_SERVICE_NAME:$OPENCODE_ENABLE_EXA:$*"',
        )
        self.executable(
            self.local / "mise",
            'printf "%s/.local/share/mise/installs/%s/1/bin/%s\n" "$HOME" "$2" "$2"',
        )
        self.executable(self.local / "curl", 'test "$6" = "https://llm-gateway.svc/v1/models"')
        for tool in ("goose", "vtcode"):
            self.executable(
                self.installs / tool / "1/bin" / tool,
                'echo "$OTEL_SERVICE_NAME:$OPENAI_BASE_URL:$*"',
            )
        result = self.bash(
            "-ec", "opencode example; goose example; vtcode example",
            BASH_ENV=str(ROOT / "shell/bash/agent-shell-env.sh"),
            OTEL_SERVICE_NAME="opencode-fixture",
        )
        self.assert_ok(result)
        self.assertEqual(result.stdout.splitlines(), [
            "pnpm:opencode-fixture:1:example",
            "goose:https://llm-gateway.svc/v1:example",
            "vtcode:http://llm-gateway.svc/v1:--provider openai --model auto-glm --api-key-env OPENAI_API_KEY example",
        ])

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_generated_droid_runs_native_and_ignores_npm_copies(self):
        droid = Path(GENERATION) / "home-files/.local/bin/droid"
        native = self.home / ".local/share/factory-droid/bin/droid"
        self.executable(native, 'echo "native:$OTEL_SERVICE_NAME:$*"')
        # Copies that used to be fallbacks must not be chosen.
        self.executable(self.npm / "droid", 'echo "npm:$OTEL_SERVICE_NAME:$*"')
        self.executable(
            self.local / "mise",
            'printf "%s/.local/share/mise/installs/npm-goose/1/bin/goose\n" "$HOME"',
        )
        result = self.run_launcher(droid, "daemon", "--remote-control")
        self.assert_ok(result)
        self.assertEqual(result.stdout, "native:factory-droid:daemon --remote-control\n")

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_generated_droid_fails_loudly_when_native_is_missing(self):
        droid = Path(GENERATION) / "home-files/.local/bin/droid"
        self.executable(self.npm / "droid", 'echo "npm:$OTEL_SERVICE_NAME:$*"')
        result = self.run_launcher(droid, "daemon", "--remote-control")
        self.assertEqual(result.returncode, 127)
        self.assertIn("no npm fallback", result.stderr)
        install = re.search(r"Install it with: (\S+)$", result.stderr, re.M)
        self.assertIsNotNone(install, result.stderr)
        self.assertTrue(install[1].endswith("/bin/droid-bootstrap"), install[1])
        self.assertTrue(Path(install[1]).is_file())
        self.assertNotIn("npm:", result.stdout)

    def bootstrap(self, installer_text):
        script = Path(GENERATION) / "home-files/.local/bin/droid-bootstrap"
        installer = self.home / "installer.sh"
        installer.write_text(installer_text)
        return self.bash(str(script), FACTORY_DROID_INSTALLER_URL=installer.as_uri())

    FACTORY_INSTALLER = (
        '#!/bin/sh\nDST="$HOME/.local/bin"\nmkdir -p "$DST"\n'
        'printf "#!/bin/sh\\necho 9.9.9\\n" > "$DST/droid"\nchmod 755 "$DST/droid"\n'
    )

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_droid_bootstrap_installs_into_the_self_updating_directory(self):
        launcher = self.executable(self.local / "droid", "echo launcher")
        result = self.bootstrap(self.FACTORY_INSTALLER)
        self.assert_ok(result)
        native = self.home / ".local/share/factory-droid/bin/droid"
        self.assertTrue(os.access(native, os.X_OK))
        self.assertEqual(launcher.read_text(), "#!/bin/sh\necho launcher\n")
        self.assertIn("droid update", result.stdout)

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_droid_bootstrap_leaves_a_working_install_alone(self):
        self.executable(self.home / ".local/share/factory-droid/bin/droid", "echo 1.0.0")
        marker = self.home / "installer-ran"
        result = self.bootstrap(self.FACTORY_INSTALLER + f'touch "{marker}"\n')
        self.assert_ok(result)
        self.assertIn("already installed", result.stdout)
        self.assertFalse(marker.exists())

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_droid_bootstrap_refuses_an_installer_that_changed_its_destination(self):
        result = self.bootstrap('#!/bin/sh\nDST="$HOME/elsewhere"\ntouch "$DST"\n')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("refusing", result.stderr)
        self.assertFalse((self.home / ".local/share/factory-droid").exists())

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_generated_cursor_agent_and_agent_share_telemetry_and_fallback(self):
        files = Path(GENERATION) / "home-files/.local/bin"
        self.executable(
            self.local / "mise",
            'printf "%s/.local/share/mise/installs/cursor-agent/1/bin/cursor-agent\n" "$HOME"',
        )
        self.executable(
            self.home / ".local/share/cursor-agent/versions/1/cursor-agent",
            'echo "legacy:$OTEL_SERVICE_NAME:$*"',
        )
        for path in (files / "agent", files / "cursor-agent"):
            result = self.run_launcher(path, "example arg")
            self.assert_ok(result)
            self.assertEqual(result.stdout, "legacy:cursor-agent:example arg\n")
        self.executable(
            self.installs / "cursor-agent/1/bin/cursor-agent",
            'echo "mise:$OTEL_SERVICE_NAME:$*"',
        )
        for path in (files / "agent", files / "cursor-agent"):
            result = self.run_launcher(path, "example arg")
            self.assert_ok(result)
            self.assertEqual(result.stdout, "mise:cursor-agent:example arg\n")

    @unittest.skipUnless(SERVICE_GENERATION, "requires a built service profile")
    def test_generated_grok_entrypoint_runs_leader_with_and_without_mise(self):
        files = Path(SERVICE_GENERATION) / "home-files"
        units = files / ".config/systemd/user"
        leader = (units / "grok-leader.service").read_text()
        startup = re.search(r"^ConditionFileIsExecutable=%h/(.*)$", leader, re.M)
        self.assertIsNotNone(startup)
        managed = startup[1]
        self.assertNotEqual(managed, ".local/bin/grok")
        self.assertIn(f"ExecCondition=%h/{managed} --version", leader)
        droid = (units / "droid-remote-control.service").read_text()
        native = "%h/.local/share/factory-droid/bin/droid"
        self.assertIn(f"ExecStart={native} daemon --remote-control", droid)
        self.assertIn(f"ConditionFileIsExecutable={native}", droid)
        self.assertTrue((files / managed).exists())
        self.executable(self.agents / "grok", f'exec "{files / managed}" "$@"')
        supervisor = re.search(r"^ExecStart=(.*)$", leader, re.M)[1]
        health = re.search(r"^ExecStart=(.*)$", (units / "minimax-responses-compat-health.service").read_text(), re.M)[1]
        self.assertIn(f"$HOME/{managed}", Path(supervisor).read_text())
        self.assertIn(f"$HOME/{managed}", Path(health).read_text())
        self.assertNotIn("$HOME/.local/bin/grok", Path(supervisor).read_text())
        self.assertNotIn("$HOME/.local/bin/grok", Path(health).read_text())
        self.executable(self.local / "grok", 'echo "legacy:$*"')
        self.executable(
            self.local / "mise",
            'printf "%s/.local/share/mise/installs/grok/1/grok\n" "$HOME"',
        )
        launch = "agent leader --no-exit-on-disconnect"
        result = self.run_launcher(supervisor)
        self.assert_ok(result)
        self.assertTrue(result.stdout.startswith(f"legacy:{launch}"), result.stdout)
        candidate = self.installs / "grok/1/grok"
        self.executable(candidate, "exit 127")
        result = self.run_launcher(supervisor)
        self.assert_ok(result)
        self.assertTrue(result.stdout.startswith(f"legacy:{launch}"), result.stdout)
        (self.local / "grok").unlink()
        self.executable(
            candidate,
            'if [ "$*" = "leader list" ] && [ "${GROK_TEST_REACHABLE:-}" = 1 ]; then\n'
            '  echo "(Reachable) -- $HOME/.grok/leader.sock"\n'
            'else echo "mise:$*"; fi',
        )
        result = self.run_launcher(supervisor)
        self.assert_ok(result)
        self.assertTrue(result.stdout.startswith(f"mise:{launch}"), result.stdout)

        install = self.installs / "grok"
        self.executable(install / "2/grok", "exit 126")
        (install / "latest").symlink_to("2")
        self.executable(
            self.local / "mise",
            'printf "%s/.local/share/mise/installs/grok/latest/grok\n" "$HOME"',
        )
        result = self.run_launcher(self.home / managed, "--version")
        self.assert_ok(result)
        self.assertEqual(result.stdout, "mise:--version\n")
        result = self.run_launcher(supervisor)
        self.assert_ok(result)
        self.assertTrue(result.stdout.startswith(f"mise:{launch}"), result.stdout)

        # Exercise the generated probe with the proxy and user manager stubbed.
        systemctl = self.executable(
            self.home / "systemctl",
            'printf "%s\n" "$*" >> "$HOME/systemctl.log"',
        )
        python = self.executable(self.home / "proxy-check", "exit 0")
        health = Path(health).read_text()
        health = re.sub(r"/nix/store/[^\s]+/bin/systemctl", str(systemctl), health)
        health = re.sub(r"/nix/store/[^\s]+/bin/python3", str(python), health)
        result = self.bash("-ec", health, GROK_TEST_REACHABLE="1")
        self.assert_ok(result)
        log = self.home / "systemctl.log"
        self.assertEqual(log.read_text().splitlines(), [
            "--user is-active --quiet minimax-responses-compat.service",
        ])
        result = self.bash("-ec", health)
        self.assert_ok(result)
        self.assertEqual(log.read_text().splitlines()[-1], "--user start grok-leader.service")


class NativeDroidSourceTest(unittest.TestCase):
    """Source-level guards for the native, self-updating Factory droid."""

    NEEDLES = ("npm:droid", "npm-droid")

    def test_nothing_but_one_explanatory_comment_mentions_npm_droid(self):
        this_file = Path(__file__).resolve()
        hits = []
        for directory, names, files in os.walk(ROOT):
            names[:] = [n for n in names if n not in {".git", ".jj", "target", "node_modules", "result"}]
            for name in files:
                path = Path(directory) / name
                if path.resolve() == this_file:
                    continue
                try:
                    lines = path.read_text().splitlines()
                except (UnicodeDecodeError, OSError):
                    continue
                for number, line in enumerate(lines, 1):
                    if any(needle in line for needle in self.NEEDLES):
                        hits.append((path.relative_to(ROOT).as_posix(), number, line.strip()))
        self.assertEqual(1, len(hits), hits)
        path, _, line = hits[0]
        self.assertEqual("home/lib/agent-cli.nix", path)
        self.assertTrue(line.startswith("#"), line)

    def test_droid_is_not_installed_or_upgraded_by_mise(self):
        source = (ROOT / "home/lib/agent-cli.nix").read_text()
        self.assertNotRegex(source, r"^\s*droid\s*=", "droid must not be a mise-managed tool")
        self.assertNotIn("droid", tomllib.loads(MISE_CONFIG.read_text()).get("tools", {}))

    def test_remote_control_unit_runs_the_native_droid(self):
        source = (ROOT / "home/modules/droid-remote-control.nix").read_text()
        self.assertIn('nativeDroid = "%h/.local/share/factory-droid/bin/droid";', source)
        starts = re.findall(r'^\s*ExecStart = "(.*daemon.*)";$', source, re.M)
        self.assertEqual(["${nativeDroid} daemon --remote-control"] * 2, starts)
        self.assertEqual(2, source.count("ConditionFileIsExecutable = nativeDroid;"))
        self.assertNotIn(".local/bin/droid", source)

    def test_activation_installs_droid_only_when_missing(self):
        ai_tools = (ROOT / "home/modules/ai-tools.nix").read_text()
        self.assertIn("activation.ensureDroid = ensureDroid;", ai_tools)
        match = re.search(r"ensureDroid = lib\.hm\.dag\.entryAfter[^\n]*\n(.*?)\n  '';", ai_tools, re.S)
        self.assertIsNotNone(match)
        body = match[1]
        self.assertIn("if [ ! -x \"$native_droid\" ]", body)
        self.assertIn("droidBootstrap", body)
        self.assertNotIn("droid update", body)


if __name__ == "__main__":
    unittest.main()
