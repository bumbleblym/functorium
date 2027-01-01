"""Offer previously published native outputs to Nix before running the ordinary checks."""
from io import BytesIO
import json
import os
from pathlib import Path
import platform
import re
import secrets
from shutil import copyfileobj
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile

import nix_origin


def command(*args, **kwargs):
    return subprocess.check_output(args, timeout=180, **kwargs)


def targets(system):
    """Evaluate the current locked inputs. Include every output of each derivation."""
    def select(group, expression):
        return json.loads(command("nix", "eval", "--json", "--no-update-lock-file",
                                  f".#{group}.{system}", "--apply", expression))

    describe = """d: { drv = d.drvPath; paths = map (o: d.${o}.outPath) d.outputs; }"""
    packages = select("packages", """p: let describe = """ + describe + """;
      in map describe ((builtins.filter (d: d ? cabalFile) (builtins.attrValues p))
          ++ [ p.catalogue p.testedCatalogue p.publication ])""")
    checks = select("checks", """cs: map (""" + describe + """)
      (builtins.filter (c: c.lane or "native" != "site") (builtins.attrValues cs))""")
    return {item["drv"]: sorted(item["paths"]) for item in packages + checks}


def nar_name(path):
    return Path(path).name.split("-", 1)[0] + ".nar"


def save(root, system, revision, builds):
    missing = set(command("nix-store", "--check-validity", "--print-invalid",
                          *(p for paths in builds.values() for p in paths)).decode().split())
    # In particular the independent sources check runs only on x64.
    builds = {d: ps for d, ps in builds.items() if not missing.intersection(ps)}
    paths = [path for group in builds.values() for path in group]
    if not paths:
        raise ValueError("No installed native outputs")

    # The authenticated Actions archive carries the public key. Keep the
    # one-use signing key outside the upload and Nix's ordinary trust set.
    label = "functorium-" + secrets.token_hex(12)
    with TemporaryDirectory() as tmp:
        key = Path(tmp) / "key"
        key.write_bytes(command("nix", "key", "generate-secret", "--key-name", label))
        public = command("nix", "key", "convert-secret-to-public", input=key.read_bytes()).decode().strip()
        command("nix", "store", "sign", "--key-file", str(key), *paths)
    metadata = json.loads(command("nix", "path-info", "--json", "--json-format", "1", *paths))
    rows = {}
    for drv, outputs in builds.items():
        for path in outputs:
            info = metadata[path]
            if info["deriver"] != drv:
                raise ValueError(f"Unexpected deriver of {path}")
            sig, = [s for s in info["signatures"] if s.startswith(label + ":")]
            rows[path] = dict(deriver=drv, references=info["references"], signature=sig,
                              narHash=info["narHash"], narSize=info["narSize"])
            with (root / nar_name(path)).open("xb") as stream:
                subprocess.run(["nix", "store", "dump-path", path], stdout=stream,
                               timeout=60, check=True)

    manifest = dict(system=system, revision=revision, key=public, outputs=rows)
    (root / "manifest.json").write_text(json.dumps(manifest, sort_keys=True))
    print(f"Prepared {len(rows)} native outputs for {system} at {revision}")


def field(pattern, value):
    if not re.fullmatch(pattern, value):
        raise ValueError("Invalid Nix cache field")
    return value


def stage(archive, root, system, revision, inputs):
    """Create a private binary cache containing only matching output groups."""
    files = archive.infolist()
    names = {f.filename for f in files}
    if (len(names) != len(files) or sum(f.file_size for f in files) > nix_origin.MAX_ARCHIVE
            or archive.getinfo("manifest.json").file_size > 1024 * 1024):
        raise ValueError("Ambiguous or oversized archive")
    manifest = json.loads(archive.read("manifest.json"))
    if set(manifest) != {"system", "revision", "key", "outputs"}:
        raise ValueError("Unexpected manifest fields")
    if manifest["revision"] != revision or manifest["system"] != system:
        raise ValueError("Mismatched native release")
    public = field(r"functorium-[a-f0-9]+:[A-Za-z0-9+/]{43}=", manifest["key"])
    rows = manifest["outputs"]
    if names != {"manifest.json", *map(nar_name, rows)}:
        raise ValueError("Unexpected archive members")

    # Never unpack archive paths or accept a supplied substituter URL.
    selected = []
    (root / "nix-cache-info").write_text("StoreDir: /nix/store\n")
    for path, row in rows.items():
        field(r"/nix/store/[a-z0-9]{32}-[A-Za-z0-9+._?=-]+", path)
        drv = field(r"/nix/store/[a-z0-9]{32}-[A-Za-z0-9+._?=-]+\.drv", row["deriver"])
        filename = nar_name(path)
        size = archive.getinfo(filename).file_size
        if row["narSize"] != size:
            raise ValueError(f"Wrong NAR size for {path}")
        digest = field(r"sha256-[A-Za-z0-9+/]{43}=", row["narHash"])
        sig = field(public.split(":")[0] + r":[A-Za-z0-9+/]{86}==", row["signature"])
        refs = [Path(field(r"/nix/store/[a-z0-9]{32}-[a-zA-Z0-9+._?=-]+", p)).name
                for p in row["references"]]
        with archive.open(filename) as source, (root / filename).open("xb") as dest:
            copyfileobj(source, dest)
        (root / (filename + "info")).write_text(
            f"StorePath: {path}\nURL: {filename}\nCompression: none\n"
            f"NarHash: {digest}\nNarSize: {size}\nReferences: {' '.join(refs)}\n"
            f"Deriver: {Path(drv).name}\nSig: {sig}\n")
    for drv, paths in inputs.items():
        if all(p in rows and rows[p]["deriver"] == drv for p in paths):
            selected.extend(paths)
    # Nix may realise siblings concurrently. Verify all bytes and signatures
    # first so one bad entry cannot leave a partially imported group.
    if rows:
        command("nix", "store", "verify", "--store", root.as_uri(), "--sigs-needed", "1",
                "--option", "extra-trusted-public-keys", public, *rows)
    for path in rows.keys() - set(selected):
        (root / nar_name(path)).unlink()
        (root / (nar_name(path) + "info")).unlink()
    return selected, public


def restore(system, revision, blob, inputs):
    # Limit the key and substituter to the restore step. No builders or
    # workflow commands run under the temporary trust configuration.
    with TemporaryDirectory() as tmp:
        root = Path(tmp)
        with ZipFile(BytesIO(blob)) as archive:
            paths, key = stage(archive, root, system, revision, inputs)
        if paths:
            command("nix-store", "--realise", "--max-jobs", "0", "--option", "builders", "",
                    "--option", "extra-substituters", root.as_uri(),
                    "--option", "extra-trusted-public-keys", key, *paths)
        print(f"Restored {len(paths)} matching native outputs from {revision}")


def main(action):
    system = platform.machine() + "-" + platform.system().lower()
    if action == "restore":
        if not nix_origin.eligible():
            return
        try:
            source = nix_origin.fetch(system)
        except nix_origin.Unreachable as exc:
            print(f"::notice::Native archive unreachable ({exc}). Building locally.")
            return
        if source is None:
            print("::notice::No native archive on the prior release. Building locally.")
            return
        revision, blob = source
        os.environ.pop("GH_TOKEN", None)
        restore(system, revision, blob, targets(system))
    elif action == "save":
        if not nix_origin.eligible():
            return
        revision = nix_origin.candidate_revision()
        name = nix_origin.name(system, revision)
        root = Path(os.environ["RUNNER_TEMP"]) / "nix-outputs"
        root.mkdir()
        save(root, system, revision, targets(system))
        with open(os.environ["GITHUB_OUTPUT"], "a") as out:
            print(f"artifact={name}", file=out)
    else:
        raise ValueError("Expected restore or save")


if __name__ == "__main__":
    main(sys.argv[1])
