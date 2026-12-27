"""Independent bad readings, never substitute a window authored with the quote."""
from runpy import run_path
check = run_path("nix/source-check.py")["check"]
inputs = {"a": ("2", {"src/A.hs": b"new source\n-- other\n", "a.cabal": b"description", "README.md": b"intro"}),
          "owner": ("3", {"Module.hs": b"-- theorem\n"})}
via = {"kind": "moduleSource", "contents": ["owner", "Module"]}
module = {"name": "A", "header": []}
data = {"readings": [{"package": "a", "module": module}],
        "unread": [["pkg", {"kind": "release", "contents": ["a"]}],
                   ["manual", {"kind": "releaseFile", "contents": ["a", "README.md"]}]]}
p = {"quotationText": "theorem", "site": {"firstLine": 1, "via": via}}
module["header"].append(p)
assert check(data, inputs) == (1, [])
p["quotationText"] = "new source"
module["header"].append({"quotationText": "other", "site": {"firstLine": 1}})
count, errors = check(data, inputs)
assert count == 2 and len(errors) == 2
assert "owner-3/Module.hs:1 missing" in errors[0] and "new source" in errors[0]
assert "a-2/src/A.hs:1 moved to line(s) [2]" in errors[1] and "other" in errors[1]
p["site"].pop("via")
module["header"][1]["site"]["firstLine"] = 2
assert check(data, inputs) == (2, [])
data["unread"].clear()
assert check(data, inputs)[1] == ["Unrecorded package root a/README.md", "Unrecorded package root a/a.cabal"]
print("Verified missing, moved, re-exported and unrecorded sources")
