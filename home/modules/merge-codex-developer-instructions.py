"""Merge on activation only. Codex takes no lock: a save between the final
check and os.replace can be lost despite retries.
"""
import math
import os
import pathlib
import sys
import stat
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


def metadata(path):
    try:
        stat = path.lstat()
        return (stat.st_mtime_ns, stat.st_size, stat.st_ino)
    except FileNotFoundError:
        return None


def preserve_endings(original, updated):
    normalized = original.replace("\r\n", "\n")
    updated = updated.replace("\r\n", "\n")
    start = 0
    while start < min(len(normalized), len(updated)) and normalized[start] == updated[start]:
        start += 1
    end = 0
    while end < min(len(normalized) - start, len(updated) - start) and normalized[-end - 1] == updated[-end - 1]:
        end += 1
    def original_offset_limit(pos):
        i = j = 0
        while j < pos:
            i += 2 if original[i:i + 2] == "\r\n" else 1
            j += 1
        return i
    left = original_offset_limit(start)
    right = original_offset_limit(len(normalized) - end)
    line_end = original.find("\n", left)
    ending = ("\r\n" if line_end > 0 and original[line_end - 1] == "\r" else "\n") if line_end >= 0 else ("\r\n" if original.count("\r\n") > original.count("\n") - original.count("\r\n") else "\n")
    replacement = updated[start:len(updated) - end if end else len(updated)].replace("\n", ending)
    return original[:left] + replacement + original[right:]


def validate_path(config_path):
    home = pathlib.Path(os.path.abspath(os.environ["HOME"]))
    path = pathlib.Path(os.path.abspath(config_path))
    try:
        relative = path.relative_to(home)
    except ValueError:
        sys.exit(f"{path} is outside $HOME; left untouched")
    if not relative.parts or home.resolve() != home or path.resolve() != path:
        sys.exit(f"{path} has a symlinked path; left untouched")
    current = home
    for part in relative.parts:
        current = current / part
        try:
            mode = current.lstat().st_mode
        except FileNotFoundError:
            if current == path:
                break
            sys.exit(f"{current} is missing; left untouched")
        if current == path:
            valid = stat.S_ISREG(mode)
        else:
            valid = stat.S_ISDIR(mode)
        if not valid:
            sys.exit(f"{current} is not a real directory or regular file; left untouched")


def merge(config_path, instructions_path):
    validate_path(config_path)
    instructions = instructions_path.read_text().rstrip("\n")
    for _ in range(MAX_ATTEMPTS):
        original_metadata = metadata(config_path)
        original = snapshot(config_path)
        text = (original or b"").decode("utf-8")
        try:
            before = tomllib.loads(text)
            document = tomlkit.parse(text)
            document["developer_instructions"] = tomlkit.string("\n" + instructions + "\n", multiline=True)
            updated = tomlkit.dumps(document)
            updated = preserve_endings(text, updated)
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
            if snapshot(config_path) != original or metadata(config_path) != original_metadata:
                continue
            os.replace(temporary, config_path)
        finally:
            if os.path.exists(temporary):
                os.unlink(temporary)
        return
    sys.exit(f"{config_path} changed repeatedly; left untouched")


if __name__ == "__main__":
    merge(pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]))
