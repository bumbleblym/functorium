"""Inspect Nix's actual dependency edges without building any outputs."""
import json
import platform
from pathlib import Path
from tempfile import TemporaryDirectory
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
    # Both consumers run the same packaged decoder and test binaries.
    edges["laws-check"] = {"laws"}
    edges["sources"] = {"laws"}
    edges["catalogue-check"].add("review")
    edges["review"] = {"laws", "functorium"}
    return edges


def verify(graph, edges):
    for node, expected in edges.items():
        if graph[node] != expected:
            raise ValueError(f"{node}: expected {sorted(expected)}, got {sorted(graph[node])}")


def package(name, edges):
    if name in {"functorium-catalogue-check", "functorium-laws-check"}:
        return name.removeprefix("functorium-")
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


def draft_control(system, drvs):
    # Alter just the expected hashes in a disposable checkout. The native
    # check must notice, but neither producer nor web download can change.
    def inputs(graph):
        check, = [key for key, drv in graph.items() if drv["name"] == "functorium-catalogue-check"]
        web, = [drv for drv in graph.values() if drv["name"].startswith("functorium-web-")]
        archive, = [d for d in web["inputs"]["drvs"] if d.endswith("-functorium-export.json.drv")]
        publication, = [d for d in graph[check]["inputs"]["drvs"] if d.endswith("-functorium-publication.drv")]
        return check, (publication, archive)

    with TemporaryDirectory() as root:
        subprocess.run(["git", "checkout-index", "--all", "--prefix=" + root + "/"], check=True)
        draft = Path(root, "review/draft.json")
        draft.write_text(json.dumps(dict(sha256="1"*64, semantic="2"*64)))
        raw = subprocess.check_output(["nix", "derivation", "show", "--no-update-lock-file",
                                      ".#web", f".#checks.{system}.catalogue"], cwd=root)
    before, dependencies = inputs(drvs)
    after, amended = inputs(json.loads(raw)["derivations"])
    assert before != after, "The native check ignored a draft"
    assert dependencies == amended, "A draft pin changed a build input or the site download"


def runtime_control(system):
    # Change a real reading without changing its schema. Both checks and
    # the actual export must change inputs, neither compiler may do so.
    def inputs(root):
        rows = [".#laws", ".#functorium", ".#catalogue", ".#sources",
                f".#checks.{system}.laws"]
        raw = subprocess.check_output(["nix", "derivation", "show",
                                       "--no-update-lock-file", *rows], cwd=root)
        return {d["name"]: k for k, d in json.loads(raw)["derivations"].items()}

    with TemporaryDirectory() as root:
        subprocess.run(["git", "checkout-index", "--all", "--prefix=" + root + "/"], check=True)
        before = inputs(root)
        with Path(root, "src/laws/readings.json").open("a") as out:
            out.write("\n")
        after = inputs(root)
    expected = {"functorium-laws-check", "functorium-source-check", "functorium-catalogue-json"}
    changed = {k for k, v in before.items() if after.get(k) != v}
    assert changed == expected and len(before) == 5, changed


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
    draft_control(system, drvs)
    runtime_control(system)
    print("Shared native derivations, independent source and web checks and catalogue pin verified")


if __name__ == "__main__":
    main()
