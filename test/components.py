"""Inspect Nix's actual dependency edges without building any outputs."""
import json
import subprocess

edges = {
    "core": set(),
    "evidence": {"core"},
    "laws": {"core", "evidence"},
    "functorium": {"core", "evidence", "laws"},
    "catalogue": {"functorium"},
    "web": set(),
    "sources": set(),
}


def verify(graph):
    for node, expected in edges.items():
        if graph[node] != expected:
            raise ValueError(f"{node}: expected {sorted(expected)}, got {sorted(graph[node])}")


def package(name):
    tail = name.removeprefix("functorium-").split("-")[0]
    return {"source": "sources"}.get(tail, tail if tail in edges else "functorium")


def main():
    # No matching on flake text, and no reference to a particular store hash.
    raw = subprocess.check_output(["nix", "derivation", "show", "--no-update-lock-file",
                                   *(".#" + name for name in edges)])
    drvs = json.loads(raw)["derivations"]
    names = {key: package(d["name"]) for key, d in drvs.items()}
    assert len(names) == len(edges) and set(names.values()) == set(edges)
    graph = {names[key]: {names[k] for k in d["inputs"]["drvs"] if k in names}
             for key, d in drvs.items()}
    verify(graph)
    for key, d in drvs.items():
        if names[key] in {"web", "sources"}:
            assert not any("-ghc-" in k for k in d["inputs"]["drvs"]), names[key]
    for name, dependency in [("web", "catalogue"), ("sources", "laws"), ("evidence", "functorium")]:
        try:
            verify({**graph, name: graph[name] | {dependency}})
        except ValueError:
            continue
        raise AssertionError((name, dependency))
    print("Independent source and web checks, layered library and catalogue inputs verified")


if __name__ == "__main__":
    main()
