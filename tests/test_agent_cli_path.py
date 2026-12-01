import os
from pathlib import Path
import re
import subprocess
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/check-agent-cli-path.sh"
TOOLS = "claude copilot cursor-agent grok droid kimi gemini goose vtcode kilocode".split()
GENERATION = os.environ.get("AGENT_CLI_TEST_GENERATION")
SERVICE_GENERATION = os.environ.get("AGENT_CLI_TEST_SERVICE_GENERATION")


class AgentPathTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.local = self.home / ".local/bin"
        self.npm = self.home / ".npm-global/bin"
        self.agents = self.home / ".local/share/agent-cli/bin"
        self.shims = self.home / ".local/share/mise/shims"
        self.installs = self.shims.parent / "installs"
        self.profile = self.home / ".nix-profile/bin"
        (self.home / ".dotfiles").symlink_to(ROOT)
        self.env = {
            "HOME": tmp.name,
            "PATH": f"{self.shims}:{self.profile}:{self.local}:{self.npm}:/usr/bin:/bin:/usr/bin",
            "XDG_DATA_HOME": str(self.home / ".local/share"),
        }

    def executable(self, path, body):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(f"#!/bin/sh\n{body}\n")
        path.chmod(0o755)
        return path

    def bash(self, *args, **env):
        return subprocess.run(
            ["/bin/bash", *args], env=dict(self.env, **env), cwd=self.home,
            text=True, capture_output=True, timeout=65,
        )

    def assert_ok(self, result):
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_nested_shell_keeps_non_agent_tools_and_wrappers(self):
        for tool in ("ruff", "uv", "starship", "zellij"):
            self.executable(self.profile / tool, "echo profile")
            self.executable(self.shims / tool, "echo shim")
        for tool in ("opencode", "goose", "vtcode"):
            self.executable(self.shims / tool, "echo active-stale-mise")
            self.executable(self.local / tool, "echo wrapper")
        self.executable(self.agents / "claude", "echo managed-agent")
        self.executable(self.local / "claude", "echo legacy")
        result = self.bash(
            "-c", """printf '%s\n' "$PATH"; bash -c '
              printf "%s\n" "$PATH"
              ruff; uv; starship; zellij; opencode; goose; vtcode; claude
            '""",
            BASH_ENV=str(ROOT / "shell/bash/noninteractive-path.sh"),
        )
        self.assert_ok(result)
        parent, child, *selected = result.stdout.splitlines()
        self.assertEqual(parent, child)
        entries = child.split(":")
        self.assertEqual(len(entries), len(set(entries)))
        self.assertEqual(selected, ["profile"] * 4 + ["wrapper"] * 3 + ["managed-agent"])

    def test_checker_detects_shadow_and_inactive_install(self):
        for tool in TOOLS:
            self.executable(self.agents / tool, "echo managed")
            if tool != "gemini":
                self.executable(self.installs / tool / "1/bin" / tool, "echo installed")
        self.executable(self.local / "opencode", "echo wrapper")
        self.executable(self.npm / "codex", "echo npm")
        self.executable(self.local / "goose", "echo gateway")
        self.executable(
            self.local / "mise",
            'printf "%s/.local/share/mise/installs/%s/1/bin/%s\n" "$HOME" "$2" "$2"',
        )
        result = self.bash(str(SCRIPT), *TOOLS, PATH=f"{self.agents}:{self.local}:{self.npm}:/usr/bin:/bin")
        self.assertEqual(result.returncode, 1)
        self.assertIn("no active install for gemini", result.stderr)
        self.assertIn(str(self.local / "goose"), result.stderr)
        self.executable(self.shims / "opencode", "echo stale")
        result = self.bash(str(SCRIPT), *TOOLS, PATH=f"{self.shims}:{self.agents}:{self.local}:{self.npm}:/usr/bin:/bin")
        self.assertIn("opencode resolves to", result.stderr)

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
        self.assertEqual([line.split()[0] for line in log.read_text().splitlines()], ["install", "upgrade"])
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
        opentext = (files / ".local/bin/opencode").read_text()
        exa = self.home / "fake-exa"
        exa.write_text("test-key\n")
        opencode, count = re.subn(r'^exa_key_file="[^"]+"$', f'exa_key_file="{exa}"', opentext, flags=re.M)
        self.assertEqual(count, 1)
        path = self.local / "opencode"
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
            BASH_ENV=str(ROOT / "shell/bash/noninteractive-path.sh"),
            OTEL_SERVICE_NAME="opencode-fixture",
        )
        self.assert_ok(result)
        self.assertEqual(result.stdout.splitlines(), [
            "pnpm:opencode-fixture:1:example",
            "goose:https://llm-gateway.svc/v1:example",
            "vtcode:http://llm-gateway.svc/v1:--provider openai --model auto-glm --api-key-env OPENAI_API_KEY example",
        ])

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_generated_droid_keeps_legacy_until_mise_can_launch(self):
        files = Path(GENERATION) / "home-files"
        droid = files / ".local/bin/droid"
        self.assertTrue(droid.samefile(files / self.agents.relative_to(self.home) / "droid"))
        self.executable(self.npm / "droid", 'echo "npm:$OTEL_SERVICE_NAME:$*"')
        self.executable(
            self.local / "mise",
            '\n'.join((
                'candidate="$HOME/.local/share/mise/installs/npm-droid/1/bin/droid"',
                'case "$1" in',
                'install)',
                '  [ "${OFFLINE:-}" != 1 ] || exit 1',
                '  install -Dm755 "$HOME/ready-droid" "$candidate" ;;',
                'which) printf "%s\\n" "$candidate" ;;',
                'esac',
            )),
        )
        args = ("daemon", "--remote-control")
        expected = "npm:factory-droid:daemon --remote-control\n"
        result = self.run_launcher(droid, *args)
        self.assert_ok(result)
        self.assertEqual(result.stdout, expected)
        candidate = self.installs / "npm-droid/1/bin/droid"
        self.executable(candidate, "exit 127")
        result = self.run_launcher(droid, *args)
        self.assert_ok(result)
        self.assertEqual(result.stdout, expected)
        result = self.refresh(OFFLINE="1")
        self.assert_ok(result)
        self.assertIn("refresh failed", result.stderr)
        result = self.run_launcher(droid, *args)
        self.assert_ok(result)
        self.assertEqual(result.stdout, expected)

        (self.npm / "droid").unlink()
        candidate.unlink()
        self.executable(self.home / "ready-droid", 'echo "mise:$OTEL_SERVICE_NAME:$*"')
        self.assert_ok(self.refresh())
        result = self.run_launcher(droid, *args)
        self.assert_ok(result)
        self.assertEqual(result.stdout, "mise:factory-droid:daemon --remote-control\n")

    @unittest.skipUnless(GENERATION, "requires a built activation package")
    def test_generated_droid_executes_version_that_passed_its_launch_check(self):
        droid = Path(GENERATION) / "home-files/.local/bin/droid"
        install = self.installs / "npm-droid"
        self.executable(
            self.local / "mise",
            'printf "%s/.local/share/mise/installs/npm-droid/latest/bin/droid\n" "$HOME"',
        )
        self.executable(install / "2/bin/droid", "echo unverified")
        self.executable(
            install / "1/bin/droid",
            'if [ "$1" = --version ]; then\n'
            '  ln -sfn 2 "$HOME/.local/share/mise/installs/npm-droid/latest"\n'
            'else echo verified; fi',
        )
        (install / "latest").symlink_to("1")
        result = self.run_launcher(droid, "daemon", "--remote-control")
        self.assert_ok(result)
        self.assertEqual(result.stdout, "verified\n")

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
        self.assertIn("ExecStart=%h/.local/bin/droid daemon --remote-control", droid)
        self.assertIn("ConditionPathExists=%h/.local/bin/droid", droid)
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
            'printf "%s/.local/share/mise/installs/grok/1/bin/grok\n" "$HOME"',
        )
        launch = "agent leader --no-exit-on-disconnect"
        result = self.run_launcher(supervisor)
        self.assert_ok(result)
        self.assertTrue(result.stdout.startswith(f"legacy:{launch}"), result.stdout)
        candidate = self.installs / "grok/1/bin/grok"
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


if __name__ == "__main__":
    unittest.main()
