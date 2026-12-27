"""Inspect Nix's actual dependency edges without building any outputs."""
import json
import platform
import subprocess

edges = {
    "core": set(),
    "evidence": {"core"},
    "laws": {"core", "evidence"},
    "functorium": {"core", "evidence", "laws"},
    "catalogue": {"functorium"},
    "catalogue-check": {"catalogue"},
    "web": set(),
    "sources": set(),
}


def verify(graph):
    for node, expected in edges.items():
        if graph[node] != expected:
            raise ValueError(f"{node}: expected {sorted(expected)}, got {sorted(graph[node])}")


def package(name):
    if name == "functorium-catalogue-check":
        return "catalogue-check"
    tail = name.removeprefix("functorium-").split("-")[0]
    return {"source": "sources"}.get(tail, tail if tail in edges else "functorium")


def check_derivations(drvs):
    names = {key: package(d["name"]) for key, d in drvs.items()}
    if len(names) != len(edges) or set(names.values()) != set(edges):
        raise ValueError(f"Expected shared package and check derivations, got {names}")
    graph = {names[key]: {names[k] for k in d["inputs"]["drvs"] if k in names}
             for key, d in drvs.items()}
    verify(graph)
    for key, d in drvs.items():
        if names[key] in {"web", "sources"}:
            assert not any("-ghc-" in k for k in d["inputs"]["drvs"]), names[key]
    return graph


def main():
    # Nix deduplicates identical derivations. Asking for both the packages and
    # their checks catches a new copy of a library even if its name is unchanged.
    system = platform.machine() + "-linux"
    packages = [".#" + name for name in edges if name != "catalogue-check"]
    checks = [f".#checks.{system}.{name}" for name in ("core", "evidence", "laws", "catalogue", "web", "sources")]
    raw = subprocess.check_output(["nix", "derivation", "show", "--no-update-lock-file", *packages, *checks])
    drvs = json.loads(raw)["derivations"]
    graph = check_derivations(drvs)
    copy = next(d for d in drvs.values() if package(d["name"]) == "core")
    try:
        check_derivations({**drvs, "second-core.drv": copy})
    except ValueError:
        pass
    else:
        raise AssertionError("Separate core build for component check accepted")
    for name, dependency in [("web", "catalogue"), ("sources", "laws"), ("evidence", "functorium")]:
        try:
            verify({**graph, name: graph[name] | {dependency}})
        except ValueError:
            continue
        raise AssertionError((name, dependency))
    print("Shared native derivations, independent source and web checks and catalogue pin verified")


if __name__ == "__main__":
    main()
