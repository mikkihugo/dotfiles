"""Behaviour of the Shared Agent Board enrolment and hook merge.

Purpose: after activation every enrolled client (Codex, Claude, Factory,
Cursor, Opencode, Kimi, Muse) reaches the one board through the bridge, and a job
posts "started" and "finished" lifecycle messages. These checks fail when
Cursor enrolment is not idempotent, when the adapter does not hand its
arguments to the bridge, or when the hook merge duplicates, drops or follows
a symlink. Pure standard library; no board, bridge or Nix build is needed.
"""
from contextlib import closing
import json
import os
import pathlib
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import unittest
import uuid

ROOT = pathlib.Path(__file__).resolve().parents[1]
BOARD_DIR = ROOT / "home/modules/shared-agent-board"
ENROLL = BOARD_DIR / "enroll-cursor.py"
CONFIGURE = BOARD_DIR / "configure.py"
MERGE_CONFIG = BOARD_DIR / "configure-json.sh"
ACTIVATION = ROOT / "home/modules/activation.nix"
BOARD_ID = "11111111-1111-4111-8111-111111111111"


def load_enroll():
    namespace = {"__name__": "enroll_cursor"}
    exec(compile(ENROLL.read_text(), str(ENROLL), "exec"), namespace)
    return namespace["enroll"]


def make_state(state):
    state.mkdir(parents=True)
    (state / "participants.json").write_text(json.dumps(
        {"board": BOARD_ID, "port": 4100, "clients": {"codex": "codex-thread"}}))
    with closing(sqlite3.connect(state / "state_5.sqlite")) as db, db:
        db.execute("CREATE TABLE threads (id TEXT PRIMARY KEY, agent_path TEXT)")
        db.execute("CREATE TABLE thread_spawn_edges (parent_thread_id TEXT,"
                   " child_thread_id TEXT PRIMARY KEY)")
        db.execute("INSERT INTO threads VALUES (?, '/root')", (BOARD_ID,))


class EnrollCursorTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.state = pathlib.Path(self.directory.name) / "state"
        make_state(self.state)
        self.enroll = load_enroll()

    def participants(self):
        return json.loads((self.state / "participants.json").read_text())

    def test_enrols_one_stable_member_and_is_idempotent(self):
        member = str(uuid.uuid5(uuid.UUID(BOARD_ID), "cursor"))
        self.enroll(self.state)
        first = (self.state / "participants.json").read_bytes()
        self.enroll(self.state)
        self.assertEqual((self.state / "participants.json").read_bytes(), first)
        self.assertEqual(self.participants()["clients"], {"codex": "codex-thread", "cursor": member})
        with closing(sqlite3.connect(self.state / "state_5.sqlite")) as db:
            self.assertEqual(db.execute("SELECT COUNT(*) FROM threads WHERE agent_path = '/root/cursor'").fetchone(), (1,))
            self.assertEqual(db.execute("SELECT parent_thread_id FROM thread_spawn_edges WHERE child_thread_id = ?",
                                        (member,)).fetchall(), [(BOARD_ID,)])

    def test_refuses_duplicate_cursor_paths_before_publishing(self):
        member = str(uuid.uuid5(uuid.UUID(BOARD_ID), "cursor"))
        with closing(sqlite3.connect(self.state / "state_5.sqlite")) as db, db:
            for identity in (member, "other-cursor"):
                db.execute("INSERT INTO threads VALUES (?, '/root/cursor')", (identity,))
                db.execute("INSERT INTO thread_spawn_edges VALUES (?, ?)", (BOARD_ID, identity))
        before = (self.state / "participants.json").read_bytes()
        with self.assertRaises(ValueError):
            self.enroll(self.state)
        self.assertEqual((self.state / "participants.json").read_bytes(), before)

    def test_refuses_a_different_existing_identity(self):
        registry = self.participants()
        registry["clients"]["cursor"] = "someone-else"
        (self.state / "participants.json").write_text(json.dumps(registry))
        with self.assertRaises(ValueError):
            self.enroll(self.state)
        self.assertEqual(self.participants()["clients"]["cursor"], "someone-else")

    def test_refuses_to_reparent_an_existing_cursor_identity(self):
        member = str(uuid.uuid5(uuid.UUID(BOARD_ID), "cursor"))
        with closing(sqlite3.connect(self.state / "state_5.sqlite")) as db, db:
            db.execute("INSERT INTO threads VALUES (?, '/root/cursor')", (member,))
            db.execute("INSERT INTO thread_spawn_edges VALUES ('other-parent', ?)", (member,))
        before = (self.state / "participants.json").read_bytes()
        with self.assertRaisesRegex(ValueError, "not an unambiguous member"):
            self.enroll(self.state)
        self.assertEqual((self.state / "participants.json").read_bytes(), before)
        with closing(sqlite3.connect(self.state / "state_5.sqlite")) as db, db:
            self.assertEqual(db.execute(
                "SELECT parent_thread_id FROM thread_spawn_edges WHERE child_thread_id = ?", (member,)
            ).fetchone(), ("other-parent",))

    def test_missing_database_does_not_create_an_empty_registry(self):
        database = self.state / "state_5.sqlite"
        database.unlink()
        before = (self.state / "participants.json").read_bytes()
        with self.assertRaises(sqlite3.OperationalError):
            self.enroll(self.state)
        self.assertFalse(database.exists())
        self.assertEqual((self.state / "participants.json").read_bytes(), before)

    def test_refuses_symlinked_participants_without_writing(self):
        path = self.state / "participants.json"
        target = self.state / "linked-participants.json"
        path.rename(target)
        path.symlink_to(target)
        before = target.read_bytes()
        with self.assertRaisesRegex(ValueError, "symlink"):
            self.enroll(self.state)
        self.assertTrue(path.is_symlink())
        self.assertEqual(target.read_bytes(), before)
        with closing(sqlite3.connect(self.state / "state_5.sqlite")) as db, db:
            self.assertIsNone(db.execute(
                "SELECT id FROM threads WHERE agent_path = '/root/cursor'"
            ).fetchone())

    def test_enrolls_into_schema_with_additional_default_columns(self):
        with closing(sqlite3.connect(self.state / "state_5.sqlite")) as db, db:
            for table in ("threads", "thread_spawn_edges"):
                db.execute(f"ALTER TABLE {table} ADD COLUMN extra TEXT NOT NULL DEFAULT 'kept'")
        self.enroll(self.state)
        member = self.participants()["clients"]["cursor"]
        with closing(sqlite3.connect(self.state / "state_5.sqlite")) as db:
            self.assertEqual(db.execute("SELECT extra FROM threads WHERE id = ?", (member,)).fetchone(), ("kept",))
            self.assertEqual(db.execute(
                "SELECT extra FROM thread_spawn_edges WHERE child_thread_id = ?", (member,)
            ).fetchone(), ("kept",))

    def test_refuses_when_the_registry_root_is_not_the_board(self):
        with closing(sqlite3.connect(self.state / "state_5.sqlite")) as db, db:
            db.execute("UPDATE threads SET id = 'other-root'")
        before = (self.state / "participants.json").read_bytes()
        with self.assertRaises(ValueError):
            self.enroll(self.state)
        self.assertEqual((self.state / "participants.json").read_bytes(), before)


class ConfigureTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.home = pathlib.Path(self.directory.name)
        self.state = self.home / ".local/state/shared-agent-board"
        make_state(self.state)
        self.bridge = self.home / "bridge"
        self.bridge.write_text("#!/bin/sh\necho bridge \"$@\"\n")
        self.bridge.chmod(0o755)
        self.hook = self.home / "agent-board-job-event"

    def configure(self, extra_env=None):
        def server(client, stage):
            return {"command": f"{self.hook} {client} {stage}"}

        def client_hooks(client):
            return {"path": f".{client}/settings.json", "hooks": {
                event: {"hooks": [{"type": "command", "timeout": 5, **server(client, stage)}]}
                for event, stage in (("UserPromptSubmit", "started"), ("Stop", "finished"))
            }}

        fragment = self.home / "board-fragments.json"
        fragment.write_text(json.dumps([
            client_hooks("claude"),
            client_hooks("factory"),
            {"path": ".cursor/hooks.json", "version": 1, "hooks": {
                "beforeSubmitPrompt": server("cursor", "started"),
                "stop": server("cursor", "finished"),
            }},
            {"path": ".config/muse/settings.json", "existingOnly": True, "servers": {
                "shared_agent_board": {
                    "command": str(self.bridge),
                    "args": ["--client", "muse", "--state-dir", str(self.state)],
                    "type": "stdio",
                },
            }},
        ]))
        return subprocess.run(
            ["bash", str(MERGE_CONFIG), str(fragment), sys.executable, str(CONFIGURE),
             str(ENROLL), str(self.bridge)],
            env={**os.environ, "HOME": str(self.home), **(extra_env or {})},
            capture_output=True, text=True,
        )

    def test_adapter_hands_its_arguments_to_the_bridge(self):
        self.assertEqual(self.configure().returncode, 0)
        adapter = self.state / "adapter.py"
        result = subprocess.run([sys.executable, str(adapter), "--client", "codex"], capture_output=True, text=True)
        self.assertEqual(result.stdout.strip(), "bridge --client codex")

    def test_hooks_are_merged_once_and_existing_hooks_survive(self):
        claude = self.home / ".claude/settings.json"
        claude.parent.mkdir(parents=True)
        claude.write_text(json.dumps({"theme": "dark", "hooks": {"Stop": [
            {"hooks": [{"type": "command", "command": "echo mine"}]}]}}))
        self.assertEqual(self.configure().returncode, 0)
        snapshot = {p: p.read_bytes() for p in (claude, self.home / ".factory/settings.json", self.home / ".cursor/hooks.json")}
        self.assertEqual(self.configure().returncode, 0)
        for path, content in snapshot.items():
            self.assertEqual(path.read_bytes(), content, path)
        data = json.loads(claude.read_text())
        self.assertEqual(data["theme"], "dark")
        commands = [item["command"] for group in data["hooks"]["Stop"] for item in group["hooks"]]
        self.assertEqual(commands[0], "echo mine")
        self.assertEqual(sum(f"{self.hook} claude finished" == c for c in commands), 1)
        cursor = json.loads((self.home / ".cursor/hooks.json").read_text())
        self.assertEqual(cursor["version"], 1)
        self.assertEqual(cursor["hooks"]["beforeSubmitPrompt"], [{"command": f"{self.hook} cursor started"}])

    def muse_settings(self, **extra):
        path = self.home / ".config/muse/settings.json"
        path.parent.mkdir(parents=True)
        path.write_text(json.dumps({"schema_version": 1, "contributor_mode_enabled": False, **extra}))
        return path

    def test_muse_gets_the_board_server_and_keeps_its_other_settings(self):
        muse = self.muse_settings(mcpServers={"other": {"command": "x"}})
        self.assertEqual(self.configure().returncode, 0)
        first = muse.read_bytes()
        self.assertEqual(self.configure().returncode, 0)
        self.assertEqual(muse.read_bytes(), first)
        data = json.loads(first)
        self.assertIs(data["contributor_mode_enabled"], False)
        self.assertEqual(data["schema_version"], 1)
        self.assertEqual(data["mcpServers"]["other"], {"command": "x"})
        self.assertEqual(data["mcpServers"]["shared_agent_board"], {
            "command": str(self.bridge),
            "args": ["--client", "muse", "--state-dir", str(self.state)],
            "type": "stdio",
        })
        member = str(uuid.uuid5(uuid.UUID(BOARD_ID), "muse"))
        self.assertEqual(json.loads((self.state / "participants.json").read_text())["clients"]["muse"], member)
        self.assertIn('"muse"', (self.state / "adapter.py").read_text())

    def test_muse_settings_are_not_created_when_muse_has_none(self):
        self.assertEqual(self.configure().returncode, 0)
        self.assertFalse((self.home / ".config/muse").exists())

    def test_malformed_muse_settings_do_not_leave_partial_enrollment(self):
        muse = self.muse_settings()
        muse.write_text("{malformed")
        participants = self.state / "participants.json"
        before = participants.read_bytes()
        self.assertNotEqual(self.configure().returncode, 0)
        self.assertEqual(muse.read_text(), "{malformed")
        self.assertEqual(participants.read_bytes(), before)
        self.assertFalse((self.state / "adapter.py").exists())

    def test_symlinked_settings_are_refused_and_left_alone(self):
        target = self.home / "elsewhere.json"
        target.write_text("{}\n")
        claude = self.home / ".claude/settings.json"
        claude.parent.mkdir(parents=True)
        claude.symlink_to(target)
        result = self.configure()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("refusing to replace symlink", result.stderr)
        self.assertEqual(target.read_text(), "{}\n")

    def test_nothing_is_written_before_the_board_exists(self):
        (self.state / "participants.json").unlink()
        self.assertEqual(self.configure().returncode, 0)
        self.assertFalse((self.state / "adapter.py").exists())
        self.assertFalse((self.home / ".claude").exists())

    def test_malformed_factory_settings_do_not_leave_partial_enrollment(self):
        factory = self.home / ".factory/settings.json"
        factory.parent.mkdir()
        factory.write_text("{malformed")
        participants = self.state / "participants.json"
        before = participants.read_bytes()
        self.configure()
        self.assertEqual(factory.read_text(), "{malformed")
        self.assertEqual(participants.read_bytes(), before)
        self.assertFalse((self.state / "adapter.py").exists())
        self.assertFalse((self.home / ".claude/settings.json").exists())
        self.assertFalse((self.home / ".cursor/hooks.json").exists())
        with closing(sqlite3.connect(self.state / "state_5.sqlite")) as db, db:
            self.assertIsNone(db.execute(
                "SELECT id FROM threads WHERE agent_path = '/root/cursor'"
            ).fetchone())

    def test_invalid_hook_group_is_rejected_before_enrollment(self):
        claude = self.home / ".claude/settings.json"
        claude.parent.mkdir()
        original = json.dumps({"hooks": {"Stop": [{"hooks": {"handler": {
            "command": f"{self.hook} claude finished"
        }}}]}})
        claude.write_text(original)
        registry = self.state / "participants.json"
        before = registry.read_bytes()
        result = self.configure()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(claude.read_text(), original)
        self.assertEqual(registry.read_bytes(), before)
        self.assertFalse((self.state / "adapter.py").exists())

    def test_factory_parent_file_does_not_leave_partial_enrollment(self):
        factory = self.home / ".factory"
        factory.write_text("existing regular file")
        participants = self.state / "participants.json"
        before = participants.read_bytes()
        result = self.configure()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(factory.read_text(), "existing regular file")
        self.assertEqual(participants.read_bytes(), before)
        self.assertFalse((self.state / "adapter.py").exists())
        self.assertFalse((self.home / ".claude/settings.json").exists())
        self.assertFalse((self.home / ".cursor/hooks.json").exists())
        with closing(sqlite3.connect(self.state / "state_5.sqlite")) as db, db:
            self.assertIsNone(db.execute(
                "SELECT id FROM threads WHERE agent_path = '/root/cursor'"
            ).fetchone())

    def test_retry_after_a_late_hook_write_failure_converges(self):
        bin_dir = self.home / "bin"
        bin_dir.mkdir()
        mv = bin_dir / "mv"
        mv.write_text(
            f"#!{shutil.which('bash')}\n"
            'if [[ "${!#}" == "$HOME/.cursor/hooks.json" ]]; then\n'
            '  echo "injected late hook write failure" >&2\n'
            '  exit 1\n'
            'fi\n'
            'exec "$TEST_REAL_MV" "$@"\n'
        )
        mv.chmod(0o755)
        result = self.configure({
            "PATH": f"{bin_dir}:{os.environ['PATH']}",
            "TEST_REAL_MV": shutil.which("mv"),
        })
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("injected late hook write failure", result.stderr)
        cursor = self.home / ".cursor/hooks.json"
        self.assertFalse(cursor.exists())
        paths = [self.state / name for name in ("participants.json", "adapter.py")]
        paths += [self.home / name for name in (".claude/settings.json", ".factory/settings.json")]
        before = {path: path.read_bytes() for path in paths}
        retry = self.configure()
        self.assertEqual(retry.returncode, 0, retry.stderr)
        self.assertEqual({path: path.read_bytes() for path in paths}, before)
        hooks = json.loads(cursor.read_text())["hooks"]
        self.assertEqual(hooks["beforeSubmitPrompt"], [{"command": f"{self.hook} cursor started"}])
        self.assertEqual(hooks["stop"], [{"command": f"{self.hook} cursor finished"}])


class ActivationWiringTest(unittest.TestCase):
    def test_board_wiring_is_scoped_to_the_board_host_and_keeps_existing_entries(self):
        source = ACTIVATION.read_text()
        self.assertIn('onBoardHost = hostname == "cc-fr-lau-devbox-01";', source)
        self.assertEqual(source.count("lib.mkIf onBoardHost"), 2)
        self.assertIn('mcp.clients.${destination} ? board', source)
        fragment_source = (ACTIVATION.parent / "mcp-client-fragments.nix").read_text()
        self.assertIn("preserveBoard = true", fragment_source)
        self.assertIn("timeout 4s", source)
        self.assertIn("|| true", source)


class BridgeSourceTest(unittest.TestCase):
    def test_bridge_has_no_user_specific_default_state_dir(self):
        source = (BOARD_DIR / "src/main.rs").read_text()
        self.assertNotIn("/home/", source)
        self.assertIn('"XDG_STATE_HOME"', source)
        self.assertIn('"HOME"', source)


    def test_bridge_accepts_every_client_the_adapter_lists(self):
        source = (BOARD_DIR / "src/main.rs").read_text()
        for client in ("codex", "claude", "grok", "opencode", "factory", "cursor", "muse"):
            self.assertIn(f'"{client}",', source)

    def test_bridge_is_built_from_the_committed_lock_without_ifd(self):
        activation = ACTIVATION.read_text()
        flake = (ROOT / "flake.nix").read_text()
        lock = json.loads((ROOT / "flake.lock").read_text())
        # `nix flake check` disables import-from-derivation while it evaluates
        # the flake, so the bridge must be built straight from the committed
        # Cargo.lock. The pinned crate2nix input stays for a later crate.
        self.assertIn("buildRustPackage", activation)
        self.assertIn("cargoLock", activation)
        self.assertNotIn("appliedCargoNix", activation)
        self.assertEqual([], list(BOARD_DIR.glob("Cargo.nix")))
        locked = lock["nodes"]["crate2nix"]
        self.assertIs(locked["flake"], False)
        self.assertEqual("crate2nix", lock["nodes"]["root"]["inputs"]["crate2nix"])
        self.assertEqual(locked["locked"]["rev"], locked["original"]["rev"])
        self.assertIn("github:nix-community/crate2nix/" + locked["locked"]["rev"], flake)
        self.assertRegex(locked["locked"]["narHash"], r"^sha256-[A-Za-z0-9+/]{43}=$")


if __name__ == "__main__":
    unittest.main()
