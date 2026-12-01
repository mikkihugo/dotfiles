import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "scripts/check-agent-cli-path.sh"
TOOLS = "claude copilot cursor-agent grok droid kimi gemini goose vtcode kilocode".split()


class AgentPathTest(unittest.TestCase):
    def test_detects_shadow_and_inactive_shim(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            shims = home / ".local/share/mise/shims"
            local = home / ".local/bin"
            npm = home / ".npm-global/bin"
            for directory in (shims, local, npm):
                directory.mkdir(parents=True)
            for tool in TOOLS:
                (shims / tool).write_text("#!/bin/sh\n")
                (shims / tool).chmod(0o755)
            for path in (local / "opencode", npm / "codex"):
                path.write_text("#!/bin/sh\n")
                path.chmod(0o755)
            mise = local / "mise"
            mise.write_text('#!/bin/sh\n[ "$2" != gemini ] || exit 1\necho "$HOME/.local/share/mise/installs/$2/latest/bin/$2"\n')
            mise.chmod(0o755)
            (local / "goose").write_text("stale")
            env = dict(os.environ, HOME=tmp, PATH=f"{shims}:{local}:{npm}:/usr/bin:/bin", BASH_ENV="")
            result = subprocess.run(["bash", str(SCRIPT)], env=env, text=True, capture_output=True)
            self.assertEqual(result.returncode, 1)
            self.assertIn("no active install for gemini", result.stderr)
            self.assertIn(str(local / "goose"), result.stderr)
            (shims / "opencode").write_text("#!/bin/sh\n")
            (shims / "opencode").chmod(0o755)
            result = subprocess.run(["bash", str(SCRIPT)], env=env, text=True, capture_output=True)
            self.assertIn("opencode resolves to", result.stderr)


if __name__ == "__main__":
    unittest.main()
