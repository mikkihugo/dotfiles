"""Enroll Cursor and merge Shared Agent Board hooks into client-owned files."""

import fcntl
import json
import os
from pathlib import Path
import runpy
import shlex
import sys
import tempfile

enroll = runpy.run_path(sys.argv[1])["enroll"]
bridge = Path(sys.argv[2])
hook = Path(sys.argv[3])
home = Path.home()
state = home / ".local/state/shared-agent-board"


def replace(path, text):
    if path.exists() and path.read_text() == text:
        return
    if path.is_symlink():
        raise ValueError(f"refusing to replace symlink: {path}")
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as pending:
        temporary = Path(pending.name)
        try:
            pending.write(text)
            pending.flush()
            os.fsync(pending.fileno())
            os.replace(temporary, path)
        finally:
            temporary.unlink(missing_ok=True)


def merge_hooks(path, client, cursor=False):
    data = json.loads(path.read_text()) if path.exists() else {}
    hooks = data.setdefault("hooks", {})
    if cursor:
        data.setdefault("version", 1)
    events = ("beforeSubmitPrompt", "stop") if cursor else ("UserPromptSubmit", "Stop")
    for event, stage in zip(events, ("started", "finished")):
        command = shlex.join([str(hook), client, stage])
        if cursor:
            entry = {"command": command}
            handlers = hooks.setdefault(event, [])
            if entry not in handlers:
                handlers.append(entry)
        else:
            entry = {"type": "command", "command": command, "timeout": 5}
            groups = hooks.setdefault(event, [])
            if not any(item.get("command") == command
                       for group in groups for item in group["hooks"]):
                groups.append({"hooks": [entry]})
    replace(path, json.dumps(data, indent=2) + "\n")


if state.is_dir() and (state / "participants.json").is_file():
    with (state / ".enrollment.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        enroll(state)
        # Keep the mutable board directory and its existing DB, token, and relay.
        adapter = (
            "import os, sys\n"
            'CLIENTS = ("codex", "claude", "grok", "opencode", "factory", "cursor")\n'
            'REMOTE_CLIENT = "codex_remote"\n'
            f"if __name__ == '__main__':\n    os.execv({str(bridge)!r}, [{str(bridge)!r}, *sys.argv[1:]])\n"
        )
        replace(state / "adapter.py", adapter)
    merge_hooks(home / ".claude/settings.json", "claude")
    merge_hooks(home / ".factory/settings.json", "factory")
    merge_hooks(home / ".cursor/hooks.json", "cursor", cursor=True)
