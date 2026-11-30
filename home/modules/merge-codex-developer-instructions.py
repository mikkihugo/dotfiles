import math
import os
import pathlib
import sys
import tempfile
import tomllib

import tomlkit

MAX_ATTEMPTS = 3


def equal(left, right):
    if isinstance(left, float) and isinstance(right, float):
        return left == right or (math.isnan(left) and math.isnan(right))
    if isinstance(left, dict) and isinstance(right, dict):
        return left.keys() == right.keys() and all(equal(left[k], right[k]) for k in left)
    if isinstance(left, list) and isinstance(right, list):
        return len(left) == len(right) and all(equal(a, b) for a, b in zip(left, right))
    return left == right


def snapshot(path):
    if path.is_symlink():
        sys.exit(f"{path} is a symlink; left untouched")
    try:
        return path.read_bytes()
    except FileNotFoundError:
        return None


def merge(config_path, instructions_path):
    instructions = instructions_path.read_text().rstrip("\n")
    for _ in range(MAX_ATTEMPTS):
        original = snapshot(config_path)
        text = (original or b"").decode("utf-8")
        try:
            before = tomllib.loads(text)
            document = tomlkit.parse(text)
            document["developer_instructions"] = tomlkit.string("\n" + instructions + "\n", multiline=True)
            updated = tomlkit.dumps(document)
            if "\r\n" in text:
                updated = updated.replace("\r\n", "\n").replace("\n", "\r\n")
            after = tomllib.loads(updated)
        except (tomllib.TOMLDecodeError, ValueError) as exc:
            sys.exit(f"{config_path} does not parse; left untouched: {exc}")
        others = lambda parsed: {key: value for key, value in parsed.items() if key != "developer_instructions"}
        if not equal(others(after), others(before)):
            sys.exit("merge would change keys other than developer_instructions; left untouched")
        if after["developer_instructions"].strip("\n") != instructions:
            sys.exit("developer_instructions does not round-trip; left untouched")
        data = updated.encode("utf-8")
        if data == original:
            descriptor = os.open(config_path, os.O_RDONLY | os.O_NOFOLLOW)
            try:
                os.fchmod(descriptor, 0o600)
            finally:
                os.close(descriptor)
            return
        descriptor, temporary = tempfile.mkstemp(dir=config_path.parent, prefix=".config.toml.")
        try:
            with os.fdopen(descriptor, "wb") as temporary_file:
                temporary_file.write(data)
            if snapshot(config_path) != original:
                continue
            os.replace(temporary, config_path)
        finally:
            if os.path.exists(temporary):
                os.unlink(temporary)
        return
    sys.exit(f"{config_path} changed repeatedly; left untouched")


if __name__ == "__main__":
    merge(pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]))
