"""Compare literal excerpts to the package set's files, independently of the build."""
import json
from pathlib import Path
import os
import subprocess
import re
import sys
import tarfile
from record import address, locations, locate, local
from windows import Audit, windows as baseline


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


def check(record, packages, audit=None, *, derive=False, documents=None):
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
            return f"{name}-{version}/{path}", bodies, fs[path].decode("utf-8")
        else:
            path = rest[0] if rest else name + ".cabal"
            if path not in fs:
                raise ValueError(f"{name}-{version} missing {path}")
            if path == name + ".cabal" or readme(path):
                seen.add((name, path))
        return f"{name}-{version}/{path}", [(1, fs[path].decode("utf-8"))], fs[path].decode("utf-8")

    for _, pin in record["unread"]:
        try:
            resolve(pin)
        except (KeyError, ValueError) as e:
            failures.append(f"Unread target {pin}: {e}")
    for reading in record["readings"] + (record.get("archive", []) if documents is not None else []):
        if "functorium" in reading:
            continue
        slots = {id(p): key for key, rows in locations(reading) for p in rows or []}
        for p in passages(reading):
            if not derive and p["address"] != address(slots[id(p)], p.get("site"), p["quotationText"]):
                failures.append(f"Review judgements for {p['address']}: changed passage or subject at {slots[id(p)]}")
        if "module" in reading:
            default = dict(kind="moduleSource", contents=[reading["package"], reading["version"], reading["module"]["name"]])
        else:
            default = reading["document"]["pin"]
        try:
            resolve(default)
        except (KeyError, ValueError) as e:
            if audit is None or not any(passages(reading)):
                failures.append(f"Source {default}: {e}")
        implementations = list(passages(reading.get("module", {}).get("instances", [])))
        for p in passages(reading):
            text, site = p["quotationText"], p.get("site", {})
            slot = slots[id(p)]
            try:
                target = resolve(site.get("via", default), p in implementations)
            except (KeyError, ValueError) as e:
                if derive:
                    failures.append(f"Cannot locate quotation at {slot}: {e}")
                elif audit is not None:
                    audit.flag(p, f"{e} at line {site['firstLine']}")
                else:
                    failures.append(f"Review judgements for {p['address']}: {e} at line {site['firstLine']}: {text!r}")
                continue
            if target is None:  # Reviewed independently by external.py
                if documents is not None:
                    from external import candidates, edition
                    sources = documents[edition(default)]
                    locate(slot, p, candidates(slot[-1], sources), audit.baseline)
                continue
            path, bodies, source = target
            if derive:
                try:
                    locate(slot, p, ((path, start, body) for start, body in bodies), audit.baseline)
                except ValueError as e:
                    failures.append(str(e))
                    continue
                site = p["site"]
            line = site["firstLine"]
            where = [start + body.count("\n", 0, match.start()) for start, body in bodies
                     for match in re.finditer(re.escape(text), body)] if text.strip() else []
            if line not in where:
                reason = f"moved to line(s) {where}" if where else "missing"
                if audit is not None:
                    audit.flag(p, f"{path}:{line} {reason}")
                else:
                    failures.append(f"{path}:{line} {reason}: {text!r}")
            elif audit is not None:
                audit.inspect(p, source, path)
            checked += 1
    for name, path in sorted(roots - seen):
        failures.append(f"Unrecorded package root {name}/{path}")
    return checked, failures


def project(directory, packages, external):
    data = json.loads((directory/"readings.json").read_text())
    local(data, json.loads((directory/"judgements.json").read_text()))
    _, errors = check(data, {k: package(k, path) for k, path in packages.items()},
                      Audit(baseline()), derive=True, documents=external)
    if errors:
        raise SystemExit("\n".join(errors))
    return data


if __name__ == "__main__":
    if sys.argv[1:2] == ["--locate"]:
        record = project(Path(sys.argv[2]), *(json.loads(Path(f).read_text()) for f in sys.argv[3:]))
        print(json.dumps(record, ensure_ascii=False))
        sys.exit(0)
    data, inputs = (json.loads(Path(f).read_text()) for f in sys.argv[1:3])
    audit = Audit(baseline())
    count, errors = check(data, {k: package(k, path) for k, path in inputs.items()}, audit, derive=True)
    if errors:
        raise SystemExit("\n".join(errors))
    audit.report()
    print(f"Checked {count} package quotations against {len(inputs)} pinned distributions")
    if sys.argv[3:] == ["--observed"]:
        print(json.dumps(audit.observed, sort_keys=True))
