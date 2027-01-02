"""Inspect Nix's actual dependency edges without building any outputs."""
import json
import platform
from pathlib import Path
from tempfile import TemporaryDirectory
import re
import subprocess
from nix_outputs import targets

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
    edges["tests"] = {"functorium", "evidence"}
    edges["testedCatalogue"] = {"catalogue", "functorium", "tests"}
    edges["publication"] = {"catalogue", "review", "sources"}
    edges["catalogue-check"] = {"testedCatalogue", "publication", "review"}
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
    # A dependent's derivation changes with its inputs even if its own
    # package database missed the hook exercised by the registration check.
    hook = "postSetupCompilerEnvironment"
    order, = (d["env"][hook] for k, d in drvs.items() if names[k] == "registration")
    assert order.strip()
    for key, d in drvs.items():
        if setup := d["env"].get("setupCompilerEnvironmentPhase"):
            assert d["env"].get(hook) == order, names[key]
            _, recache, after = setup.rpartition("recache")
            assert recache and f"runHook {hook}" in after, names[key]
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


def input_controls(system, edges):
    # Mutate the actual files in an unstamped checkout. Compare Nix's
    # derivation identities, including the publication and the site download.
    def inputs():
        rows = [f".#checks.{system}.{k.removesuffix('-check')}" if k.endswith("-check")
                else ".#" + k for k in edges]
        raw = subprocess.check_output(["nix", "derivation", "show", "--no-update-lock-file",
                                       *rows], cwd=root)
        graph = json.loads(raw)["derivations"]
        keys = {package(d["name"], edges): k for k, d in graph.items()}
        web = graph[keys["web"]]
        keys["download"], = (k for k in web["inputs"]["drvs"] if k.endswith("-functorium-export.json.drv"))
        assert set(keys) == set(edges) | {"download"}, keys
        return keys

    def expect(file, changed, replacement=None):
        path = Path(root, file)
        original = path.read_bytes()
        path.write_bytes(replacement or original + b"\n")
        after = inputs()
        path.write_bytes(original)
        actual = {k for k in before if before[k] != after[k]}
        assert actual == changed, (file, actual, changed)

    with TemporaryDirectory() as root:
        subprocess.run(["git", "checkout-index", "--all", "--prefix=" + root + "/"], check=True)
        before = inputs()
        checked = {"testedCatalogue", "catalogue-check"}
        produced = {"catalogue", "publication"} | checked
        expect("README.md", set())
        gate = {"sources", "publication", "catalogue-check"}
        expect("nix/windows.json", gate)
        expect("nix/source-proofs.json", gate)
        expect("nix/fetch.sh", gate)
        expect("nix/extract.sh", gate)
        expect("nix/source-tools.mjs", gate)
        expect("nix/PackageDb.hs", set(edges) - {"web"})
        expect("test/package-order.sh", {"registration"})
        expect("test/Checked.hs", {"tests"} | checked)
        expect("test/runtime.sh", checked)
        expect("src/laws/readings.json", {"laws-check", "sources"} | produced)
        expect("app/Main.hs", {"functorium", "tests", "review"} | produced)
        expect("published/export.json", {"catalogue-check", "web", "download"},
               json.dumps(dict(sha256="1"*64, semantic="2"*64)).encode())


def main():
    apple_workflow()
    # Nix deduplicates identical derivations. Asking for both the packages and
    # their checks catches a new copy of a library even if its name is unchanged.
    system = platform.machine() + "-linux"
    checks = json.loads(subprocess.check_output(["nix", "eval", "--no-update-lock-file", "--json",
        f".#checks.{system}", "--apply", Path("nix/checks.nix").read_text()]))
    edges = expected_edges(checks)
    packages = [".#" + name for name in edges if not name.endswith("-check")]
    checks = [f".#checks.{system}.{name}" for name in checks]
    raw = subprocess.check_output(["nix", "derivation", "show", "--no-update-lock-file", *packages, *checks])
    drvs = json.loads(raw)["derivations"]
    check_derivations(drvs, edges)
    # Indirect dependencies count too. None of the hosted derivations may
    # bring an edition into an otherwise empty store.
    roots = ["/nix/store/" + name for name in drvs]
    shells = json.loads(subprocess.check_output(["nix", "eval", "--no-update-lock-file", "--json",
        f".#devShells.{system}", "--apply", "s: map (d: d.drvPath) (builtins.attrValues s)"]))
    closure = subprocess.check_output(["nix-store", "--query", "--requisites", *roots, *shells], text=True)
    assert not any("external-edition" in path for path in closure.splitlines()), "Hosted source fetch"
    # Independently enumerate every output, including documentation, from
    # the actual native build and check graph. The site is revision-stamped.
    expected = {f"/nix/store/{drv}": sorted("/nix/store/" + o["path"] for o in d["outputs"].values())
                for drv, d in drvs.items() if package(d["name"], edges) != "web"}
    builds = targets(system)
    assert builds == expected, (builds, expected)
    input_controls(system, edges)
    print("Shared native derivations, independent source and web checks and catalogue pin verified")


if __name__ == "__main__":
    main()
