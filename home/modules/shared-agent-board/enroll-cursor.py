#!/usr/bin/env python3
"""Enroll a client (Cursor by default, Muse too) without changing the existing board or restarting it."""

import argparse
from contextlib import closing
import json
import os
from pathlib import Path
import sqlite3
import tempfile
import uuid

CLIENT = "cursor"


def enroll(state, client=CLIENT):
    """Publish a client binding only after the stable member is in the registry."""
    path = state / "participants.json"
    if path.is_symlink():
        raise ValueError(f"refusing to enroll through symlink: {path}")
    participants = json.loads(path.read_text())
    board = participants["board"]
    label = client.capitalize()
    member = str(uuid.uuid5(uuid.UUID(board), client))
    member_path = f"/root/{client}"
    existing = participants["clients"].get(client)
    if existing is not None and existing != member:
        raise ValueError(f"a different {label} identity is already enrolled")
    # The board authorises a caller by its participant row in the board's own
    # registry (state_5.sqlite: a `threads` row under the board root plus a
    # `thread_spawn_edges` edge). participants.json only maps a client to that
    # row, so enrolling a client needs the registry write; without it the bridge
    # would send a thread id the board does not know. The write is guarded:
    # it runs under BEGIN IMMEDIATE, refuses a registry whose root is not this
    # board, and publishes the binding only after the row is confirmed.
    database_uri = (state / "state_5.sqlite").absolute().as_uri() + "?mode=rw"
    with closing(sqlite3.connect(database_uri, uri=True)) as registry, registry:
        registry.execute("BEGIN IMMEDIATE")
        roots = registry.execute("SELECT id FROM threads WHERE agent_path = '/root'").fetchmany(2)
        if roots != [(board,)]:
            raise ValueError("registry root and configured board ID differ")
        registry.execute(
            "INSERT INTO threads (id, agent_path) VALUES (?, ?) ON CONFLICT(id) DO NOTHING",
            (member, member_path),
        )
        registry.execute(
            "INSERT INTO thread_spawn_edges (parent_thread_id, child_thread_id) VALUES (?, ?) "
            "ON CONFLICT(child_thread_id) DO NOTHING",
            (board, member),
        )
        found = registry.execute(
            """SELECT t.id, e.parent_thread_id FROM threads AS t
            LEFT JOIN thread_spawn_edges AS e ON t.id = e.child_thread_id WHERE t.agent_path = ?""",
            (member_path,),
        ).fetchmany(2)
        if found != [(member, board)]:
            raise ValueError(f"{label} participant is not an unambiguous member of this board")
    if existing is None:
        participants["clients"][client] = member
        with tempfile.NamedTemporaryFile(mode="w", dir=state, prefix=".participants-", delete=False) as pending:
            temporary = Path(pending.name)
            try:
                json.dump(participants, pending, indent=2)
                pending.write("\n")
                pending.flush()
                os.fsync(pending.fileno())
                os.replace(temporary, path)
            finally:
                temporary.unlink(missing_ok=True)
    print(f"Board {board}, {label} participant {member} ({member_path})")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("state", type=Path)
    args = parser.parse_args()
    enroll(args.state)


if __name__ == "__main__":
    main()
