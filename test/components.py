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
    return graph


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
        '.#devShells.aarch64-darwin', '--apply', 'builtins.attrNames']))
    workflow = Path('.github/workflows/macos.yml').read_text()
    workflow_targets(workflow, shells)
    for broken in ['nix develop .#missing', 'python3 test/missing.py']:
        try:
            workflow_targets(workflow + '\n' + broken, shells)
        except ValueError:
            continue
        raise AssertionError(f"Accepted stale workflow command {broken}")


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
    graph = check_derivations(drvs, edges)
    copy = next(d for d in drvs.values() if package(d["name"], edges) == "core")
    try:
        check_derivations({**drvs, "second-core.drv": copy}, edges)
    except ValueError:
        pass
    else:
        raise AssertionError("Separate core build for component check accepted")
    for name, dependency in [("web", "catalogue"), ("sources", "laws"), ("evidence", "functorium")]:
        try:
            verify({**graph, name: graph[name] | {dependency}}, edges)
        except ValueError:
            continue
        raise AssertionError((name, dependency))
    print("Shared native derivations, independent source and web checks and catalogue pin verified")


if __name__ == "__main__":
    main()
