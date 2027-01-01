"""The hosted gate checks commitments. Only local proof reads editions."""
from hashlib import sha256
import json
from pathlib import Path
import shlex
import sys


def encoded(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode()


def digest(value):
    return sha256(encoded(value)).hexdigest()


def read(path):
    return json.loads(Path(path).read_bytes())


def source_name(pin):
    return " ".join([pin["kind"], *(str(v) for v in pin["contents"] if v is not None)])


def command(key):
    return f"python3 -B nix/prove.py {shlex.quote(key)}"


def partition(subjects, footprint, windows):
    """Bind each typed source to its own edition and reviewed context only."""
    external = footprint["external"]
    used = set()
    parts = {}
    for subject in subjects:
        pin = subject["pin"]
        key = digest(pin)
        if key in parts:
            raise ValueError(f"Duplicate source {source_name(pin)}")
        addresses = [k for _, _, k in subject["quotes"]]
        if pin["kind"] in ("moduleSource", "release", "releaseFile"):
            edition = {"package": pin["contents"][0], "sha256": footprint["packages"][pin["contents"][0]]}
        else:
            if key not in external:
                raise ValueError(f"Missing edition for {source_name(pin)}. Run {command(key)} --pin")
            edition = external[key]
            used.add(key)
        parts[key] = dict(subject=subject, edition=edition, prover=footprint["prover"],
                          windows={k: windows[k] for k in addresses if k in windows})
    if external.keys() - used:
        raise ValueError(f"Unreferenced edition pins: {sorted(external.keys() - used)}")
    return parts


def checksum(part, positions):
    """Commit also to the proved line numbers used by the catalogue for links."""
    keys = [k for _, _, k in part["subject"]["quotes"]]
    if len(keys) != len(set(keys)) or set(keys) != part["windows"].keys():
        raise ValueError("Missing or unreviewed quotation window")
    if any(type(positions.get(k)) is not int or positions[k] < 1 for k in keys):
        raise ValueError("Missing quotation position")
    return digest([part, {k: positions[k] for k in keys}])


def audit(parts, windows, positions, checksums):
    errors = []
    keys = set()
    for key, part in parts.items():
        keys.update(part["windows"])
        try:
            if checksums.get(key) != checksum(part, positions):
                raise ValueError("Missing or stale source proof checksum")
        except ValueError as e:
            errors.append(f"{e} for {source_name(part['subject']['pin'])}. Run {command(key)}")
    if errors:
        raise ValueError("\n".join(errors))
    if positions.keys() != keys or windows.keys() != keys or checksums.keys() != parts.keys():
        raise ValueError("Unmatched source proof metadata")


if __name__ == "__main__":
    subjects, footprint, windows, positions, checksums = map(read, sys.argv[1:])
    parts = partition(subjects, footprint, windows)
    audit(parts, windows, positions, checksums)
    print(f"Verified {len(parts)} source proof checksums for {len(windows)} quotations")
