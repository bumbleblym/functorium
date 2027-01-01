"""Identify the files served to the browser and the harness that exercises them."""

import hashlib
from io import BytesIO
import json
from pathlib import Path
import re
import stat
import subprocess


def _tree(root):
    if not stat.S_ISDIR(root.lstat().st_mode):
        raise ValueError(f"Expected a directory at {root}")
    for path in root.iterdir():
        info = path.lstat()
        if stat.S_ISDIR(info.st_mode):
            yield path, "dir"
            yield from _tree(path)
        elif stat.S_ISREG(info.st_mode) and info.st_nlink == 1:
            yield path, "exec" if info.st_mode & stat.S_IXUSR else "file"
        else:
            raise ValueError(f"Ambiguous browser input {path}")


def _digest(files):
    # Frame paths independently of file contents, including embedded newlines.
    rows = sorted((name, mode, hashlib.sha256(data).hexdigest()) for name, mode, data in files)
    if not rows:
        raise ValueError("Empty browser inputs")
    return hashlib.sha256(json.dumps(rows).encode()).hexdigest()


def check_revision(root: Path, revision: str) -> Path:
    marker = root / "revision.txt"
    try:
        info = marker.lstat()
    except FileNotFoundError as exc:
        raise ValueError("Missing Pages revision") from exc
    if (not re.fullmatch("[0-9a-f]{40}", revision)
            or not stat.S_ISREG(info.st_mode) or info.st_nlink != 1
            or marker.read_bytes() != (revision + "\n").encode()):
        raise ValueError(f"Expected {revision} in {marker}")
    return marker


def site_digest(root: Path, revision: str) -> str:
    marker = check_revision(root, revision)
    files = dict(_tree(root))
    return _digest((path.relative_to(root).as_posix(), mode, b"" if mode == "dir" else path.read_bytes())
                   for path, mode in files.items() if path != marker)


# Include fixtures and future transitive dependencies regardless of extension.
# Only Haskell tests are independent of the hosted browser workflow.
_ROOTS = ("test", ".github")


def _included(path):
    return not (path.parts[0] == "test" and path.suffix == ".hs")


def _committed(revision):
    tree = subprocess.check_output(
        ["git", "ls-tree", "-rz", revision, "--", *_ROOTS])
    objects = []
    for record in tree.split(b"\0")[:-1]:
        header, name = record.split(b"\t", 1)
        mode, kind, oid = header.split()
        if kind != b"blob" or mode not in (b"100644", b"100755"):
            raise ValueError(f"Expected a regular file at {name!r}")
        path = Path(name.decode())
        if _included(path):
            objects.append((path, "exec" if mode == b"100755" else "file", oid))
    if {path.parts[0] for path, _, _ in objects} != set(_ROOTS):
        raise ValueError("Missing browser setup or tests")

    # Read exact bytes from the historical tree without running its code.
    blobs = BytesIO(subprocess.check_output(
        ["git", "cat-file", "--batch"], input=b"".join(oid + b"\n" for _, _, oid in objects)))
    for path, mode, oid in objects:
        found, kind, size = blobs.readline().split()
        data = blobs.read(int(size))
        if found != oid or kind != b"blob" or len(data) != int(size) or blobs.read(1) != b"\n":
            raise ValueError(f"Missing browser input {path}")
        yield path.as_posix(), mode, data


def harness_digest(revision=None) -> str:
    if revision is not None:
        if not re.fullmatch("[0-9a-f]{40}", revision):
            raise ValueError("Expected a full commit ID")
        return _digest(_committed(revision))

    expected = _digest(_committed("HEAD"))
    actual = _digest((path.as_posix(), mode, path.read_bytes())
                     for root in _ROOTS for path, mode in _tree(Path(root))
                     if mode != "dir" and _included(path))
    if actual != expected:
        raise ValueError("Browser inputs differ from HEAD")
    return expected
