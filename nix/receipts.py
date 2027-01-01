"""Check the input commitment of a local quotation proof without its editions."""
from copy import deepcopy
from hashlib import sha256
import json
from pathlib import Path
import sys


def digest(data):
    return sha256(json.dumps(data, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def receipt(footprint, subjects, windows, positions):
    keys = [key for entry in subjects for _, _, key in entry["quotes"]]
    if len(keys) != len(set(keys)) or set(keys) != windows.keys() or windows.keys() != positions.keys():
        raise ValueError("Missing or unreviewed quotation window or position")
    return digest([footprint, subjects, windows, positions])


def check(expected, *args):
    if receipt(*args) != expected:
        raise ValueError("Source proof out of date. Run nix build .#sources.proof -o result-proof")


def controls(inputs):
    expected = receipt(*inputs)
    source = next(i for i, row in enumerate(inputs[1]) if row["quotes"])
    key = inputs[1][source]["quotes"][0][2]
    for path in [(0, "prover"), (0, "editions"), (1, source, "pin"),
                 (1, source, "quotes", 0, 1, "quotationText"), (2, key), (3, key)]:
        copy = deepcopy(inputs)
        item = copy
        for part in path[:-1]:
            item = item[part]
        item[path[-1]] = "changed"
        try:
            check(expected, *copy)
        except ValueError as e:
            if "Source proof out of date" not in str(e):
                raise
        else:
            raise AssertionError(f"Stale source receipt accepted at {path}")


if __name__ == "__main__":
    mode, data, subjects, windows, positions, target = sys.argv[1:]
    inputs = [json.loads(Path(f).read_bytes()) for f in (data, subjects, windows, positions)]
    if mode == "check":
        controls(inputs)
        check(json.loads(Path(target).read_bytes()), *inputs)
    elif mode == "record":
        if inputs[-1] != json.loads(Path(target).read_bytes()):
            raise ValueError("Proved positions differ from citation metadata")
        print(json.dumps(receipt(*inputs)))
    else:
        raise ValueError(mode)
