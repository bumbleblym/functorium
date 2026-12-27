from runpy import run_path

v = run_path("versions.py")
assert v["latest"]({"2.9": "normal", "2.10.1": "deprecated"}) == "2.10.1"
assert v["packages"]({"readings": [{"package": "p", "module": {
    "header": [{"site": {"via": {"kind": "moduleSource", "contents": ["q", "M"]}}}]}}],
    "unread": [["u", {"kind": "releaseFile", "contents": ["r", "README"]}]]}) == {"p", "q", "r"}
