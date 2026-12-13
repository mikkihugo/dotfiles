"""Post a Factory finish only after an acknowledged start in the same session."""

import fcntl
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys


def report(bridge, phase):
    events = {"started": "UserPromptSubmit", "finished": "Stop"}
    if phase not in events:
        return
    limit = 8 * 1024 * 1024
    raw = sys.stdin.buffer.read(limit + 1)
    if len(raw) > limit:
        return
    event = json.loads(raw)
    if not isinstance(event, dict) or event.get("hook_event_name") != events[phase]:
        return
    session = event.get("session_id")
    if not isinstance(session, str) or not 1 <= len(session) <= 256:
        return
    # ponytail: Factory shares a session ID across the hooks. Pair by turn ID when both events provide one.
    key = hashlib.sha256(session.encode()).hexdigest()
    state = Path.home() / ".local/state/shared-agent-board"
    jobs = state / "factory-jobs"
    os.umask(0o077)
    jobs.mkdir(exist_ok=True)
    with (jobs / key).open("a+") as job:
        fcntl.flock(job, fcntl.LOCK_EX | fcntl.LOCK_NB)
        job.seek(0)
        if phase == "finished" and job.read() != "started":
            return
        job.seek(0)
        job.truncate()
        job.flush()
        result = subprocess.run(
            [bridge, "--state-dir", str(state), "--client", "factory", "--lifecycle", phase],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            timeout=3, check=False,
        )
        if phase == "started" and result.returncode == 0:
            job.write("started")
            job.flush()


if __name__ == "__main__":
    try:
        report(*sys.argv[1:])
    except (OSError, ValueError, subprocess.TimeoutExpired):
        pass
