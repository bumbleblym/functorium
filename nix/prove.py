"""Run source proofs locally. Use the checkout's pinned tools and host TLS roots."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from source_proofs import audit, command, digest, encoded, partition, read, checksum, source_name


def run(*args, **kw):
    return subprocess.check_output(args, **kw).decode().strip()


def write(name, data):
    Path(name).write_text(json.dumps(data, sort_keys=True, indent=2, ensure_ascii=False) + "\n")


def store(body):
    with TemporaryDirectory() as tmp:
        path = Path(tmp, "external-edition.json")
        path.write_bytes(encoded(body) + b"\n")
        actual = sha256(path.read_bytes()).hexdigest()
        return actual, run("nix-store", "--add-fixed", "sha256", path)


def collect(plan, pin, urls):
    data = encoded(dict(pin=pin, urls=urls))
    with TemporaryDirectory() as tmp:
        spec = Path(tmp, "pin.json")
        spec.write_bytes(data)
        return json.loads(run(plan / "reader", "--collect", spec,
                              env=dict(os.environ, FUNCTORIUM_FETCH=str(plan / "transport"))))


def external(plan, pin, edition, fresh):
    expected = run("nix-store", "--print-fixed-path", "sha256", edition["sha256"], "external-edition.json")
    if not fresh and Path(expected).is_file() and sha256(Path(expected).read_bytes()).hexdigest() == edition["sha256"]:
        return expected
    actual, path = store(collect(plan, pin, edition.get("urls", [])))
    if path != expected or actual != edition["sha256"]:
        raise ValueError("Edition digest changed for " + source_name(pin))
    return path


def changed(part, key, positions, checksums):
    try:
        return checksums.get(key) != checksum(part, positions)
    except ValueError:
        return True


def expression(path, observed):
    # Only the selected source enters each derivation. Read the list at
    # evaluation time to keep it out of the build inputs.
    return f"""
          let
            project = builtins.getFlake {json.dumps("git+" + Path.cwd().as_uri())};
            sources = project.packages.${{builtins.currentSystem}}.sources;
          in map (sources.proofFor {json.dumps(observed)})
            (builtins.fromJSON (builtins.readFile {json.dumps(str(path))}))
        """


def proofs(rows, observed, recheck):
    with TemporaryDirectory() as tmp:
        path = Path(tmp, "requests.json")
        path.write_bytes(encoded(rows))
        expr = expression(path, observed)
        records = json.loads(run("nix", "build", "--impure", "--no-update-lock-file", "--expr", expr,
                                 "--json", "--out-link", Path(tmp, "result")))
        outputs = {}
        for record in records:
            out = record["outputs"]["out"]
            if recheck:
                run("nix", "build", "--no-link", "--rebuild", record["drvPath"] + "^out")
            if observed:
                print(Path(out, "positions.json").read_text())
                continue
            key = Path(out, "key").read_text().strip()
            if key in outputs:
                raise ValueError("Duplicate proof")
            outputs[key] = read(Path(out, "positions.json"))
            root = Path("result-proofs", key)
            root.parent.mkdir(exist_ok=True)
            run("nix-store", "--realise", out, "--add-root", root.absolute())
        return outputs


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("source", nargs="*", help="source identifiers, default all stale proofs")
    action = cli.add_mutually_exclusive_group()
    action.add_argument("--pin", action="store_true", help="record an external edition before window review")
    action.add_argument("--observed", action="store_true", help="report observed context hashes without writing")
    action.add_argument("--recheck", action="store_true", help="independently fetch and prove submitted proof checksums")
    cli.add_argument("--url", action="append", default=[], help="selected issue or comment URL when pinning")
    args = cli.parse_args()
    plan = Path(run("nix", "build", "--no-update-lock-file", "--print-out-paths", "--no-link", ".#sources.plan"))
    subjects, footprint = read(plan / "subjects.json"), read(plan / "footprint.json")
    if args.pin:
        if len(args.source) != 1:
            cli.error("Specify one source from the missing edition diagnostic")
        key, = args.source
        pin, = [r["pin"] for r in subjects if digest(r["pin"]) == key]
        body = collect(plan, pin, args.url)
        sha, _ = store(body)
        index = footprint["external"]
        index[key] = {"sha256": sha, **({"urls": args.url} if args.url else {})}
        write("nix/editions.json", index)
        return
    checksums = read("nix/source-proofs.json")
    positions = read("nix/positions.json")
    windows = read("nix/windows.json")
    parts = partition(subjects, footprint, windows)
    if set(args.source) - parts.keys():
        cli.error("Unknown source")
    todo = []
    for key, part in parts.items():
        if args.source and key not in args.source:
            continue
        if not (args.observed or args.recheck or changed(part, key, positions, checksums)):
            continue
        pin = part["subject"]["pin"]
        print("Checking", source_name(pin), flush=True)
        data = dict(part, key=key)
        if "package" not in part["edition"]:
            data["file"] = external(plan, pin, part["edition"], args.recheck)
        todo.append(data)
    if not todo:
        audit(parts, windows, positions, checksums)
        return
    results = proofs(todo, args.observed, args.recheck)
    if args.observed:
        return
    if set(results) != {r["key"] for r in todo}:
        raise ValueError("Incomplete source proof")
    for key, lines in results.items():
        part = parts[key]
        if lines.keys() != part["windows"].keys():
            raise ValueError("Wrong proof coverage for " + command(key))
        positions.update(lines)
        if args.recheck and checksum(part, lines) != checksums.get(key):
            raise ValueError("Reproved output differs from submitted proof checksum for " + command(key))
        checksums[key] = checksum(part, lines)
    if not args.source or args.recheck:
        audit(parts, windows, positions, checksums)
    if not args.recheck:
        write("nix/positions.json", positions)
        write("nix/source-proofs.json", checksums)


if __name__ == "__main__":
    main()
