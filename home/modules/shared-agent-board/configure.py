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


def refuse_symlink(path):
    if path.is_symlink():
        raise ValueError(f"refusing to replace symlink: {path}")


def check_destination(path):
    refuse_symlink(path)
    if path.exists() and not path.is_file():
        raise ValueError(f"not a regular file: {path}")
    for parent in path.parents:
        if (parent.exists() or parent.is_symlink()) and not parent.is_dir():
            raise ValueError(f"not a directory: {parent}")


def replace(path, text):
    refuse_symlink(path)
    if path.exists() and path.read_text() == text:
        return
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


def merged_hooks(path, client, cursor=False):
    check_destination(path)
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
            entry = {"type": "command", "command": command, "timeout": 15}
            groups = hooks.setdefault(event, [])
            if not any(item.get("command") == command
                       for group in groups for item in group["hooks"]):
                groups.append({"hooks": [entry]})
    return json.dumps(data, indent=2) + "\n"


def merged_muse(path, adapter):
    """Add only the board server to Muse settings; every other key is kept."""
    check_destination(path)
    data = json.loads(path.read_text())
    if not isinstance(data, dict):
        raise ValueError(f"not a JSON object: {path}")
    servers = data.setdefault("mcpServers", {})
    if not isinstance(servers, dict):
        raise ValueError(f"mcpServers is not an object: {path}")
    servers["shared_agent_board"] = {
        "command": sys.executable,
        "args": [str(adapter), "--client", "muse", "--state-dir", str(state)],
        "type": "stdio",
    }
    return json.dumps(data, indent=2) + "\n"


if state.is_dir() and (state / "participants.json").is_file():
    with (state / ".enrollment.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        # Reject invalid client settings before publishing any enrollment changes.
        hook_updates = [
            (path, merged_hooks(path, client, cursor=client == "cursor"))
            for path, client in (
                (home / ".claude/settings.json", "claude"),
                (home / ".factory/settings.json", "factory"),
                (home / ".cursor/hooks.json", "cursor"),
            )
        ]
        adapter_path = state / "adapter.py"
        # Muse owns its settings file; merge only when Muse has created it.
        muse_path = home / ".config/muse/settings.json"
        muse_update = (
            (muse_path, merged_muse(muse_path, adapter_path)) if muse_path.exists() else None
        )
        check_destination(adapter_path)
        enroll(state)
        enroll(state, "muse")
        # Keep the mutable board directory and its existing DB, token, and relay.
        adapter = (
            "import os, sys\n"
            'CLIENTS = ("codex", "claude", "grok", "opencode", "factory", "cursor", "muse")\n'
            'REMOTE_CLIENT = "codex_remote"\n'
            f"if __name__ == '__main__':\n    os.execv({str(bridge)!r}, [{str(bridge)!r}, *sys.argv[1:]])\n"
        )
        replace(adapter_path, adapter)
        for path, text in hook_updates:
            replace(path, text)
        if muse_update is not None:
            replace(*muse_update)
