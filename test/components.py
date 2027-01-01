"""Inspect Nix's actual dependency edges without building any outputs."""
import json
import platform
from pathlib import Path
import re
import subprocess
from linux import inventory

def expected_edges(checks):
    # The installed target and check are typically identical. A check
    # validating a generated file instead depends on its producer.
    edges = {}
    for name, row in checks.items():
        target = row["rebuild"]
        edges[target] = set(row["requires"])
        if target != name:
            edges[name] = {target}
            edges[name + "-check"] = {name}
    return edges


def verify(graph, edges):
    for node, expected in edges.items():
        if graph[node] != expected:
            raise ValueError(f"{node}: expected {sorted(expected)}, got {sorted(graph[node])}")


def package(name, edges):
    if name == "functorium-catalogue-check":
        return "catalogue-check"
    tail = name.removeprefix("functorium-").split("-")[0]
    return {"source": "sources"}.get(tail, tail if tail in edges else "functorium")


def check_derivations(drvs, edges):
    names = {key: package(d["name"], edges) for key, d in drvs.items()}
    if len(names) != len(edges) or set(names.values()) != set(edges):
        raise ValueError(f"Expected shared package and check derivations, got {names}")
    graph = {names[key]: {names[k] for k in d["inputs"]["drvs"] if k in names}
             for key, d in drvs.items()}
    verify(graph, edges)
    for key, d in drvs.items():
        if names[key] in {"web", "sources"}:
            assert not any("-ghc-" in k for k in d["inputs"]["drvs"]), names[key]


def workflow_targets(text, shells):
    for line in text.splitlines():
        if 'nix develop ' not in line:
            continue
        name = re.search(r'\.#([\w-]+)', line)
        if name and name[1] not in shells:
            raise ValueError(f"Unknown development shell {name[1]}")
    for script in re.findall(r'\btest/[\w.-]+\.py\b', text):
        if not Path(script).is_file():
            raise ValueError(f"Missing test {script}")


def apple_workflow():
    shells = json.loads(subprocess.check_output([
        'nix', 'eval', '--no-update-lock-file', '--json',
        '.#devShells.aarch64-darwin', '--apply',
        'builtins.mapAttrs (_: shell: shell ? FUNCTORIUM_LOCATE)']))
    assert shells["laws"] and not (shells["core"] or shells["evidence"] or shells["web"]), shells
    workflow = Path('.github/workflows/macos.yml').read_text()
    workflow_targets(workflow, shells)


def main():
    apple_workflow()
    # Nix deduplicates identical derivations. Asking for both the packages and
    # their checks catches a new copy of a library even if its name is unchanged.
    system = platform.machine() + "-linux"
    checks = inventory(system)
    edges = expected_edges(checks)
    packages = [".#" + name for name in edges if not name.endswith("-check")]
    checks = [f".#checks.{system}.{name}" for name in checks]
    raw = subprocess.check_output(["nix", "derivation", "show", "--no-update-lock-file", *packages, *checks])
    drvs = json.loads(raw)["derivations"]
    check_derivations(drvs, edges)
    print("Shared native derivations, independent source and web checks and catalogue pin verified")


if __name__ == "__main__":
    main()
