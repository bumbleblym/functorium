"""Identify the files served to the browser and the harness that exercises them."""

import ast
import hashlib
from io import BytesIO
import json
from pathlib import Path
import re
import stat
import subprocess
import sys

from browser_plan import CHROME, PLAYWRIGHT, probes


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


WORKFLOW = ".github/workflows/ci.yml"


def _workflow(data):
    """Only plain, two-space job headings are supported by the CI contract."""
    front, jobs = data.decode().split("\njobs:\n")
    blocks = {}
    for line in jobs.splitlines(keepends=True):
        # Retain the entire job body, including blank and comment lines
        # inside multiline shell scripts.
        if blocks and (line.startswith("    ") or not line.strip()):
            blocks[job].append(line)
        elif not line.strip() or line.lstrip().startswith("#"):
            continue
        elif match := re.fullmatch(r"  ([\w-]+):\n", line):
            job = match[1]
            if job in blocks:
                raise ValueError("Duplicate workflow job")
            blocks[job] = []
        else:
            raise ValueError("Ambiguous workflow structure")
    body = "".join(blocks["browser"])
    # The matrix comes from browsers.py. The upstream web job's product
    # has its own digest. Reject references that could reach other inputs.
    if (not body or re.search(r"[*&][\w-]|needs\s*\[|uses:\s*['\"]?\.", front + body)
            or set(re.findall(r"test/[^\s]+", body)) != {"test/browser_reuse.py", "test/ubuntu.py"}
            or set(re.findall(r"needs\.([\w.-]+)", body)) != {"web.outputs.engines", "web.result"}):
        raise ValueError("Unsupported browser job dependency")
    return (front + "\njobs:\n  browser:\n" + body).encode()


def _committed(revision):
    tree = subprocess.check_output(
        ["git", "ls-tree", "-rz", revision, "--", "test", WORKFLOW])
    objects = []
    for record in tree.split(b"\0")[:-1]:
        header, name = record.split(b"\t", 1)
        mode, kind, oid = header.split()
        if kind != b"blob" or mode not in (b"100644", b"100755"):
            raise ValueError(f"Expected a regular file at {name!r}")
        objects.append((name.decode(), "exec" if mode == b"100755" else "file", oid))

    # Read exact bytes from the historical tree without running its code.
    blobs = BytesIO(subprocess.check_output(
        ["git", "cat-file", "--batch"], input=b"".join(oid + b"\n" for _, _, oid in objects)))
    for path, mode, oid in objects:
        found, kind, size = blobs.readline().split()
        data = blobs.read(int(size))
        if found != oid or kind != b"blob" or len(data) != int(size) or blobs.read(1) != b"\n":
            raise ValueError(f"Missing browser input {path}")
        yield path, (mode, data)


def _imports(path, data, tree):
    """Follow local imports, including ones inside a worker or a probe."""
    for node in ast.walk(ast.parse(data, filename=path)):
        if isinstance(node, ast.Import):
            names = [alias.name for alias in node.names]
        elif isinstance(node, ast.ImportFrom):
            if node.level or not node.module:
                raise ValueError(f"Relative import in {path}")
            names = [node.module]
        elif isinstance(node, ast.Name) and node.id in {"__import__", "eval", "exec"}:
            raise ValueError(f"Dynamic code in {path}")
        else:
            continue
        for name in names:
            root = name.partition(".")[0]
            local = f"test/{root}.py"
            # Runner modules are flat. Do not guess at package resolution,
            # dynamic loading or a checkout that shadows the interpreter.
            if (root in {"importlib", "runpy"} or f"test/{root}/__init__.py" in tree
                    or f"test/{root}.pyc" in tree
                    or any(p.startswith(f"test/{root}.") and p.endswith(".so") for p in tree)):
                raise ValueError(f"Ambiguous import {name} in {path}")
            if root in sys.stdlib_module_names or root in {"PIL", "playwright"}:
                if local in tree:
                    raise ValueError(f"Shadowed module {root}")
            elif name == root and local in tree:
                yield local
            else:
                raise ValueError(f"Unresolved import {name} in {path}")


def _requirements(path, data):
    for line in data.decode().splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if match := re.fullmatch(r"(?:-r|--requirement|-c|--constraint)\s+([\w./-]+)", line):
            yield str(Path(path).parent / match[1])
        elif not re.fullmatch(r"[\w.-]+==[\w.]+(?: --hash=sha256:[\da-f]{64})*", line):
            raise ValueError(f"Unresolved dependency in {path}")


def _harness(engine, tree):
    # The launch plan also drives the actual commands and fixture reads.
    # Never import or execute anything from a previous revision.
    files = CHROME if engine == "chrome" else PLAYWRIGHT
    pending = [*files, *("test/" + script[0] for script in probes(engine)), "test/browser_reuse.py"]
    locks = set()
    if engine != "chrome":
        pending.append("test/ubuntu.py")
        locks.add(PLAYWRIGHT.requirements)
    mode, data = tree[WORKFLOW]
    yield WORKFLOW, mode, _workflow(data)
    seen = set()
    while pending:
        path = pending.pop()
        if path in seen:
            continue
        seen.add(path)
        if not path.startswith("test/") or ".." in Path(path).parts or path not in tree:
            raise ValueError(f"Missing or ambiguous browser dependency {path}")
        mode, data = tree[path]
        yield path, mode, data
        if path.endswith(".py"):
            pending.extend(_imports(path, data, tree))
        elif path in locks:
            for dep in _requirements(path, data):
                locks.add(dep)
                pending.append(dep)


def harness_digest(engine, revision=None):
    if revision is not None and not re.fullmatch("[0-9a-f]{40}", revision):
        raise ValueError("Expected a full commit ID")
    expected = _digest(_harness(engine, dict(_committed(revision or "HEAD"))))
    if revision is None:
        checkout = {path.as_posix(): (mode, path.read_bytes())
                    for path, mode in _tree(Path("test")) if mode != "dir"}
        workflow = Path(WORKFLOW)
        info = workflow.lstat()
        if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
            raise ValueError("Ambiguous workflow")
        checkout[WORKFLOW] = ("exec" if info.st_mode & stat.S_IXUSR else "file", workflow.read_bytes())
        if _digest(_harness(engine, checkout)) != expected:
            raise ValueError("Browser inputs differ from HEAD")
    return expected


def stage(engine, expected, directory):
    """Give a fresh suite exactly the local files for which it can earn a receipt."""
    files = list(_harness(engine, dict(_committed("HEAD"))))
    if _digest(files) != expected:
        raise ValueError("Browser inputs changed before launch")
    for name, mode, data in files:
        if name == WORKFLOW:
            continue
        path = directory / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        path.chmod(0o755 if mode == "exec" else 0o644)
    (directory / "dist").symlink_to(Path("dist").resolve(strict=True), target_is_directory=True)
