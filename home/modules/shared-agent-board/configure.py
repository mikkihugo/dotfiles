"""Enroll board clients and maintain the adapter used by older external clients.

The caller holds the enrollment lock and validates its client files first.
"""

import os
from pathlib import Path
import runpy
import sys
import tempfile

enroll = runpy.run_path(sys.argv[1])["enroll"]
bridge = Path(sys.argv[2])
state = Path.home() / ".local/state/shared-agent-board"
adapter = state / "adapter.py"

if adapter.is_symlink() or (adapter.exists() and not adapter.is_file()):
    raise ValueError(f"refusing to replace non-regular file or symlink: {adapter}")

enroll(state)
enroll(state, "muse")

# Codex and other externally configured clients can still point at this file.
text = (
    "import os, sys\n"
    'CLIENTS = ("codex", "claude", "grok", "opencode", "factory", "cursor", "muse")\n'
    'REMOTE_CLIENT = "codex_remote"\n'
    f"if __name__ == '__main__':\n    os.execv({str(bridge)!r}, [{str(bridge)!r}, *sys.argv[1:]])\n"
)
if not adapter.exists() or adapter.read_text() != text:
    with tempfile.NamedTemporaryFile(mode="w", dir=state, delete=False) as pending:
        temporary = Path(pending.name)
        try:
            pending.write(text)
            pending.flush()
            os.fsync(pending.fileno())
            os.replace(temporary, adapter)
        finally:
            temporary.unlink(missing_ok=True)
