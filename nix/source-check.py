"""Compare literal excerpts to the package set's files, independently of the build."""
import json
from pathlib import Path
import os
import subprocess
import re
import sys
import tarfile
from record import address, locations


def files(path):
    if path.is_dir():  # Boot libraries live in the compiler source tree.
        return {str(p.relative_to(path)): p.read_bytes() for p in path.rglob("*")
                if p.is_file() and ("tests" not in p.parts)}
    with tarfile.open(path) as archive:
        return {m.name.split("/", 1)[1]: archive.extractfile(m).read()
                for m in archive if m.isfile() and "/" in m.name}


def readme(path):
    return "/" not in path and path.split(".")[0].lower() == "readme"


def package(name, path):
    contents = files(Path(path))
    cabal = name + ".cabal"
    if cabal not in contents:
        contents[cabal] = contents.pop(cabal + ".in")
    contents[cabal] = contents[cabal].replace(b"@ProjectVersionForLib@", os.environ["projectVersion"].encode())
    version = re.search(rb"(?im)^version:\s*([0-9.]+)", contents[cabal])[1].decode()
    return version, contents


def extract(mode, data):
    return subprocess.check_output(["source-info", mode], input=data).decode()


def comments(data):
    for chunk in extract("comments", data).split("\0\n"):
        if chunk:
            line, kind, body = chunk.split("\t", 2)
            yield int(line), kind, body


def passages(node):
    if isinstance(node, dict):
        if "quotationText" in node:
            yield node
        else:
            yield from passages(list(node.values()))
    elif isinstance(node, list):
        for child in node:
            yield from passages(child)


def check(record, packages):
    roots = {(name, path) for name, (_, fs) in packages.items()
             if any(r.get("package") == name for r in record["readings"])
             for path in fs if path == name + ".cabal" or readme(path)}
    directories, modules = {}, {}
    seen = set()
    failures = []
    checked = 0

    def resolve(pin, code=False):
        kind, args = pin["kind"], pin["contents"]
        if kind not in ("moduleSource", "release", "releaseFile"):
            return None
        name, expected, *rest = args
        version, fs = packages[name]
        if version != expected or len(rest) != int(kind != "release"):
            raise ValueError(f"{name}-{expected} must follow the package set's version {version}")
        if kind == "moduleSource":
            suffix = rest[0].replace(".", "/") + ".hs"
            if name not in directories:
                directories[name] = extract("directories", fs[name + ".cabal"]).splitlines()
            paths = [str(Path(root) / suffix) for root in directories[name] if str(Path(root) / suffix) in fs]
            if len(paths) != 1:
                raise ValueError(f"{name}-{version} cannot locate module {rest[0]}")
            path, = paths
            if (name, path) not in modules:
                try:
                    modules[name, path] = list(comments(fs[path]))
                except subprocess.CalledProcessError as e:
                    raise ValueError(f"Cannot lex {name}/{path}") from e
            bodies = [(line, body) for line, tag, body in modules[name, path] if tag == "doc" or code]
            return f"{name}-{version}/{path}", bodies
        else:
            path = rest[0] if rest else name + ".cabal"
            if path not in fs:
                raise ValueError(f"{name}-{version} missing {path}")
            if path == name + ".cabal" or readme(path):
                seen.add((name, path))
        return f"{name}-{version}/{path}", [(1, fs[path].decode("utf-8"))]

    for _, pin in record["unread"]:
        try:
            resolve(pin)
        except (KeyError, ValueError) as e:
            failures.append(f"Unread target {pin}: {e}")
    for reading in record["readings"]:
        slots = {id(p): key for key, rows in locations(reading) for p in rows or []}
        for p in passages(reading):
            if p["address"] != address(slots[id(p)], p.get("site"), p["quotationText"]):
                failures.append(f"Review judgements for {p['address']}: changed passage or subject at {slots[id(p)]}")
        if "functorium" in reading:
            continue
        if "module" in reading:
            default = dict(kind="moduleSource", contents=[reading["package"], reading["version"], reading["module"]["name"]])
        else:
            default = reading["document"]["pin"]
        try:
            resolve(default)
        except (KeyError, ValueError) as e:
            failures.append(f"Source {default}: {e}")
        implementations = list(passages(reading.get("module", {}).get("instances", [])))
        for p in passages(reading):
            text, site = p["quotationText"], p["site"]
            line = site["firstLine"]
            try:
                target = resolve(site.get("via", default), p in implementations)
            except (KeyError, ValueError) as e:
                failures.append(f"Review judgements for {p['address']}: {e} at line {line}: {text!r}")
                continue
            if target is None:  # Reviewed at a non-package pin, including papers.
                continue
            path, bodies = target
            windows = [(start + source.count("\n", 0, m.start()), m.group()) for start, source in bodies
                       for m in re.finditer(re.escape(text), source)] if text.strip() else []
            where = [n for n, _ in windows]
            if not any(n == line and address(slots[id(p)], site, window) == p["address"]
                       for n, window in windows):
                reason = "changed" if line in where else f"moved to line(s) {where}" if where else "missing"
                failures.append(f"{path}:{line} {reason}: {text!r}. Review judgements for {p['address']}")
            checked += 1
    for name, path in sorted(roots - seen):
        failures.append(f"Unrecorded package root {name}/{path}")
    return checked, failures


if __name__ == "__main__":
    data, inputs = (json.loads(Path(f).read_text()) for f in sys.argv[1:])
    count, errors = check(data, {k: package(k, path) for k, path in inputs.items()})
    if errors:
        raise SystemExit("\n".join(errors))
    print(f"Checked {count} package quotations against {len(inputs)} pinned distributions")
