#!/usr/bin/env python3
"""Compare the build's package set with the head of its branch and Hackage."""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
from subprocess import check_output
from urllib.request import urlopen


def packages(value):
    """Include the original homes of re-exports and unread package pins."""
    names = set()
    if isinstance(value, dict):
        if "module" in value and "package" in value:
            names.add(value["package"])
        if value.get("kind") in ("release", "releaseFile", "moduleSource"):
            names.add(value["contents"][0])
        value = value.values()
    elif not isinstance(value, list):
        return names
    for part in value:
        names.update(packages(part))
    return names


def get(url):
    with urlopen(url, timeout=35) as r:
        return json.load(r)


def latest(releases):
    # A deprecated release is still a release. Compare numeric components.
    return max(releases, key=lambda v: tuple(map(int, v.split("."))))


def nixpkgs(ref, names):
    # Boot packages have no separate derivation. Consult the selected
    # compiler's own global package DB, independently for each revision.
    hs = f'(builtins.getFlake "{ref}").legacyPackages.${{builtins.currentSystem}}.haskellPackages'
    versions = json.loads(check_output([
        "nix", "eval", "--impure", "--json", "--expr",
        f"let hs = {hs}; in builtins.map (k: hs.${{k}}.version or null) {json.dumps(names).replace(',', ' ')}"
    ]))
    if None in versions:
        ghc = check_output(["nix", "build", "--no-link", "--print-out-paths",
                            "--impure", "--expr", hs + ".ghc"], text=True).splitlines()[0]
        for i, version in enumerate(versions):
            if version is None:
                versions[i] = check_output([ghc + "/bin/ghc-pkg", "--global", "--no-user-package-db",
                                            "field", names[i], "version", "--simple-output"], text=True).strip()
                if len(versions[i].split()) != 1:
                    raise ValueError(f"Ambiguous or absent package {names[i]} in {ref}")
    return versions


def main():
    root = Path(__file__).resolve().parent
    nodes = json.loads((root / "flake.lock").read_text())["nodes"]
    node = nodes[nodes["root"]["inputs"]["nixpkgs"]]
    orig = node["original"]
    repo = orig["owner"] + "/" + orig["repo"]
    locked = node["locked"]["rev"]
    current = get(f"https://api.github.com/repos/{repo}/commits/{orig['ref']}")["sha"]
    names = sorted(packages(json.loads((root / "src/laws/readings.json").read_text())))
    with ThreadPoolExecutor(5) as pool:
        hackage = [pool.submit(get, f"https://hackage-content.haskell.org/package/{n}.json") for n in names]
        revisions = {r: nixpkgs(f"github:{repo}/{r}", names) for r in dict.fromkeys((locked, current))}
        rows = list(zip(names, revisions[locked], revisions[current], [latest(x.result()) for x in hackage], strict=True))
    print(f"{repo} {orig['ref']}   locked {locked}   current {current}")
    rows.insert(0, ("Package", "Locked nixpkgs", "Current nixpkgs", "Hackage"))
    widths = [max(map(len, column)) for column in zip(*rows)]
    for row in rows:
        print("  ".join(item.ljust(width) for item, width in zip(row, widths)).rstrip())


if __name__ == "__main__":
    main()
