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


def verify(rows, expected):
    names = [m["name"] for _,m in rows]
    if sorted(names) != sorted(expected):
        raise ValueError(f"Missing or repeated module reading: {names}")
    catalogue = {c["name"].split(".")[-1] for _, m in rows for c in m["classes"]}
    for _, module in rows:
        name = module["name"]
        functions, classes = expected[name]
        recorded = [key for key, _ in module["functions"]]
        if sorted(recorded) != sorted(functions):
            raise ValueError(f"{name} function inventory changed: {recorded} != {sorted(functions)}")
        # Re-exported hierarchy classes have one reading at their public owner.
        # Compare rows, not dicts. A repeated class must not mask an omission.
        extra = sorted((k, sorted(v)) for k, v in classes.items() if k not in catalogue)
        slots = sorted((k, sorted(n for n, _ in ms)) for k, _, ms in module["additional"])
        if slots != extra:
            raise ValueError(f"{name} class inventory changed: {slots} != {extra}")


def controls():
    expected = inventory("""@Example
class Public.C t => Other t where
  op :: t -> t
class Public.C t where
  meth :: t -> t
newtype Box a = B {field :: a}
Data.Example.fun :: Int
""")
    module = dict(name="Example", classes=[dict(name="Public.C")],
                  functions=[("fun", []), ("field", [])], additional=[("Other", [], [("op", [])])])
    rows = [("example", module)]
    verify(rows, expected)
    changes = [dict(functions=module["functions"][:1]), dict(functions=module["functions"]*2),
               dict(additional=module["additional"]*2), dict(additional=[("Other", [], [])]),
               dict(additional=[("Other", [], [("meth", [])])]), dict(classes=[])]
    for bad in [[], rows*2] + [[("example", {**module, **change})] for change in changes]:
        try:
            verify(bad, expected)
        except ValueError:
            continue
        raise AssertionError(("accepted incomplete or duplicated readings", bad))


if __name__ == "__main__":
    controls()
    record = json.loads(Path("src/laws/readings.json").read_text())
    rows = [(r["package"], r["module"]) for r in record["readings"] if "module" in r]
    verify(rows, exports({m["name"]: p for p, m in rows}))
    print("Verified exported function and class slots against GHC")
