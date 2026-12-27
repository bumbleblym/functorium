"""Check public function and class names with GHCi. Never request documentation."""

import json
from pathlib import Path
import re
import subprocess


def exports(modules):
    # :browse nests class methods under their declaration. :browse! flattens
    # them, so use the former to distinguish functions and record selectors.
    commands = [":set -dppr-cols=100000"]
    for name in modules:
        commands.extend([f'putStrLn "@{name}"', f":browse {name}"])
    flags = ["-hide-all-packages"]
    for package in sorted(set(modules.values())):
        names = [m for m, p in modules.items() if p == package]
        flags.extend(["-package", package if package == "base" else f"{package} ({', '.join(names)})"])
    run = subprocess.run(["ghci", "-v0", "-ignore-dot-ghci", *flags], text=True,
                         input="\n".join(commands) + "\n", capture_output=True, check=True)
    if "error:" in run.stderr.lower():
        raise RuntimeError(run.stderr)
    return inventory(run.stdout)


def unqualified(label):
    name = re.sub(r"^[(]?[a-z][a-zA-Z0-9._-]*:(?=[A-Z])", "", label)
    return re.sub(r"^(?:[A-Z][A-Za-z0-9_']*\.)+", "", name.strip("()"))


def inventory(output):
    result = {}
    methods = None
    for line in output.splitlines():
        if not line.startswith(" "):
            methods = None
        if line.startswith("@"):
            found, classes = result[line[1:]] = (set(), {})
            continue
        if line.startswith("class "):
            name = line[6:].rsplit("=> ", 1)[-1].split()[0]
            methods = classes[unqualified(name)] = set()
        method = re.match(r"^  (\S+) ::", line)
        if method and methods is not None:
            methods.add(unqualified(method[1]))
        fields = re.findall(r"[{,] *([^,{} ]+) ::", line) if line.startswith(("data ", "newtype ")) else []
        value = re.match(r"^(\S+) ::", line)
        for label in fields + ([value[1]] if value else []):
            name = unqualified(label)
            if name and not name[0].isupper() and not name.startswith(":"):
                found.add(name)
    return result


if __name__ == "__main__":
    record = json.loads(Path("src/laws/readings.json").read_text())
    rows = [(r["package"], r["module"]) for r in record["readings"] if "module" in r]
    modules = {m["name"]: m for _, m in rows}
    catalogue = {c["name"].split(".")[-1] for m in modules.values() for c in m["classes"]}
    expected = exports({m["name"]: p for p, m in rows})
    for name, module in modules.items():
        functions, classes = expected[name]
        recorded = [key for key, _ in module["functions"]]
        if sorted(recorded) != sorted(functions):
            raise SystemExit(f"{name} function inventory changed {set(recorded) ^ functions}")
        # Re-exported hierarchy classes have one reading at their public owner.
        extra = {k: sorted(v) for k, v in classes.items() if k not in catalogue}
        slots = {k: sorted(n for n, _ in ms) for k, _, ms in module["additional"]}
        if slots != extra:
            raise SystemExit(f"{name} class inventory changed {slots} != {extra}")
    print("Verified exported function and class slots against GHC")
