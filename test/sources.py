"""Independent bad readings, never substitute a window authored with the quote."""
from runpy import run_path
import sys
sys.path.insert(0, "nix")
from record import address, locations
verify = run_path("nix/source-check.py")["check"]


def check(record, packages):
    for reading in record["readings"]:
        for key, rows in locations(reading):
            for row in rows or []:
                row["address"] = address(key, row["site"], row["quotationText"])
    return verify(record, packages)

def package(name, root):
    return f"name: {name}\nversion: 1\nlibrary\n hs-source-dirs: {root}\n".encode()


inputs = {"a": ("2", {"lib/A.hs": b"-- | new source\n-- other\ninstance C T where\n  f = id\n", "src/A.hs": b"-- | wrong root",
                      "a.cabal": package("a", "lib"), "README.md": b"intro"}),
          "owner": ("3", {"Module.hs": b"-- | theorem\n", "owner.cabal": package("owner", ".")})}
via = {"kind": "moduleSource", "contents": ["owner", "3", "Module"]}
module = {"name": "A", "header": [], "sections": [], "classes": [], "functions": [], "instances": [], "additional": []}
data = {"readings": [{"package": "a", "version": "2", "module": module}],
        "unread": [["pkg", {"kind": "release", "contents": ["a", "2"]}],
                   ["manual", {"kind": "releaseFile", "contents": ["a", "2", "README.md"]}]]}
p = {"quotationText": "theorem", "site": {"firstLine": 1, "via": via}}
module["header"].append(p)
assert check(data, inputs) == (1, [])
original = p["address"]
p["quotationText"] = "theo"  # Still present, on exactly the pinned line.
assert any(original in problem and "Review judgements" in problem for problem in verify(data, inputs)[1])
p["quotationText"] = "new source"
module["header"].append({"quotationText": "other", "site": {"firstLine": 1}})
count, errors = check(data, inputs)
assert count == 2 and len(errors) == 2
assert "owner-3/Module.hs:1 missing" in errors[0] and "new source" in errors[0]
assert "a-2/lib/A.hs:1 moved to line(s) [2]" in errors[1] and "other" in errors[1]
p["site"].pop("via")
module["header"][1]["site"]["firstLine"] = 2
assert check(data, inputs) == (2, [])
p["quotationText"] = "new source\n other"
assert check(data, inputs) == (2, [])
for wrong in ("wrong root", "new source\n-- other", "-- |"):
    p["quotationText"] = wrong
    assert "missing" in check(data, inputs)[1][0]
p["quotationText"] = "instance C T where\n  f = id"
assert "missing" in check(data, inputs)[1][0]
module["instances"] = [["C T", [module["header"].pop(0)]]]
p["site"]["firstLine"] = 3
assert check(data, inputs) == (2, [])
data["unread"].clear()
assert check(data, inputs)[1] == ["Unrecorded package root a/README.md", "Unrecorded package root a/a.cabal"]
print("Verified missing, moved, re-exported and unrecorded sources")

# Keep a changed source separate from corruption of an authored layer.
# A changed qualifier leaves the quotation verbatim on the same line.
from windows import Audit
data["unread"] = [["pkg", {"kind": "release", "contents": ["a", "2"]}],
                  ["manual", {"kind": "releaseFile", "contents": ["a", "2", "README.md"]}]]
first = Audit({})
assert verify(data, inputs, first)[1] == []
assert len(first.observed) == 2
baseline = Audit(first.observed)
assert verify(data, inputs, baseline)[1] == [] and not baseline.awaiting
for source in (b"-- | different qualification\n-- other\n", b"\n-- | new source\n-- other\n",
               b"-- | new source\n-- gone\n"):
    changed = Audit(first.observed)
    files = {**inputs["a"][1], "lib/A.hs": source}
    assert verify(data, {**inputs, "a": ("2", files)}, changed)[1] == []
    assert module["header"][0]["address"] in changed.awaiting
print("A change beside, before or inside a quotation returns it for review")

# One edit outside the quote, inside its reviewed context. Both excerpts
# still match the GHC lexer, and the other window remains valid.
from contextlib import redirect_stdout
from io import StringIO
import json
source = b"-- | Up to 2 values.\n-- other\n\n\n\ninstance C T where\n  f = id\n"
p["site"]["firstLine"] = 6
def inspect(body, audit):
    packages = {**inputs, "a": ("2", {**inputs["a"][1], "lib/A.hs": body})}
    assert check(data, packages) == (2, [])
    assert verify(data, packages, audit) == (2, [])

original = Audit({})
inspect(source, original)
change = Audit(original.observed)
inspect(source.replace(b"2", b"3"), change)
target = module["header"][0]["address"]
with redirect_stdout(StringIO()) as log:
    change.report()
diagnostic, report = log.getvalue().splitlines()
assert "Judgement " + target + " awaiting review" in diagnostic
assert set(json.loads(report)["awaitingReview"]) == {target}
print("Drift control passed. Changing 2 to 3 on the preceding line flags only",
      target, "for review. Both quotes still match.")

# Derive both coordinates from the pinned body. The same words also
# appear above the method. Only the second occurrence was reviewed.
from copy import deepcopy
from unittest import TestCase
from record import author, locate
slot = ["a", "2", "A", "header"]
raw = {"quotationText": "other"}
expected = address(slot, {"firstLine": 3}, "other")
duplicate = [("source", 1, "other\nfirst\nother")]
rejects = TestCase().assertRaisesRegex
with rejects(ValueError, "Ambiguous quotation"):
    locate(slot, deepcopy(raw), duplicate, {})
locate(slot, raw, duplicate, {expected})
assert raw == {"address": expected, "site": {"firstLine": 3}, "quotationText": "other"}
with rejects(ValueError, "Stored passage coordinates"):
    locate(slot, raw, duplicate, {expected})
with rejects(ValueError, "Stored passage coordinates"):
    locate(slot, {"quotationText": "other", "site": {"firstLine": 3}}, duplicate, {expected})
with rejects(ValueError, "Missing quotation"):
    locate(slot, {"quotationText": "missing"}, duplicate, {expected})
moved = {"quotationText": "other"}
locate(slot, moved, [("source", 4, "intro\nother")], {expected})
assert moved["site"]["firstLine"] == 5 and moved["address"] != expected

# A re-export must locate the words at the exposing package's pin and
# preserve the re-export in the resulting hash.
probe = author(dict(data, archive=[]))
probe["readings"][0]["module"].update(header=[{"quotationText": "theorem", "site": {"via": via}}],
                                       instances=[])
assert verify(probe, inputs, Audit({}), derive=True) == (1, [])
located, = probe["readings"][0]["module"]["header"]
assert located["site"] == {"firstLine": 1, "via": via}
assert located["address"] == address(slot, {"firstLine": 1, "via": via}, "theorem")
