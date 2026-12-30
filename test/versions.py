from runpy import run_path

v = run_path("versions.py")
assert v["latest"]({"2.9": "normal", "2.10.1": "deprecated"}) == "2.10.1"
assert v["packages"]({"readings": [{"package": "p", "module": {
    "header": [{"site": {"via": {"kind": "moduleSource", "contents": ["q", "M"]}}}]}}],
    "unread": [["u", {"kind": "releaseFile", "contents": ["r", "README"]}]]}) == {"p", "q", "r"}

# Empty and malformed feeds must fail instead of producing a plausible
# release, and a link or a name alone must never invent a dependency.
for bad in ({}, {"1.1": "normal", "1.preview": "normal"}):
    try:
        v["latest"](bad)
    except ValueError:
        continue
    raise AssertionError(("invalid release feed accepted", bad))
assert not v["packages"]({"package": "decoy", "kind": "page", "contents": ["url"]})
