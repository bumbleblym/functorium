"""Exercise the frontend shell with just the files a contributor downloads."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


def check(root):
    assert os.environ.get("FUNCTORIUM_FRONTEND_ONLY") == "1"
    for folder in ("web", "test"):
        shutil.copytree(folder, root / folder)
    for path in [*Path().glob("*.mjs"), Path("package.json"), Path("LICENSE"), Path("THIRD_PARTY_NOTICES.txt")]:
        shutil.copyfile(path, root / path)
    site = Path("result/share/functorium")
    dist = root / "dist"
    dist.mkdir()
    files = ["catalogue.json", "operations.json", "guide.json", "comparisons.json", "revision.txt"]
    for name in files:
        shutil.copyfile(site / name, dist / name)
    # Even when the publisher moves on, this snapshot pins its own semantics.
    manifest = json.loads(Path("published/export.json").read_text())
    (root / "test/catalogue.sha256").write_text(manifest["semantic"] + "\n")
    revision = (dist / "revision.txt").read_text().strip()
    assert revision == subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()

    def run(*cmd, mode="1"):
        return subprocess.run(cmd, cwd=root, text=True, capture_output=True,
                              env={**os.environ, "FUNCTORIUM_FRONTEND_ONLY": mode})

    fresh = run("node", "test/exports.mjs")
    assert fresh.returncode == 0 and "stale" not in fresh.stderr, fresh.stderr
    # A drift in either public node field must independently break the pin.
    path = dist / "catalogue.json"
    original = path.read_bytes()
    def check_pin(field, edit):
        data = json.loads(original)
        edit(data)
        path.write_text(json.dumps(data))
        changed = run("node", "test/exports.mjs", mode="0")
        assert changed.returncode != 0 and "Catalogue content changed" in changed.stderr, field

    for field in ("name", "signature"):
        check_pin(field, lambda d: d["atlas"]["operations"][0].update({field: "changed"}))
    check_pin("version", lambda d: d["packages"].update(base="changed"))
    check_pin("expression", lambda d: d["lawBook"]["blocks"][0]["definitions"][0].update(expressions=[]))
    def facts(d):
        return d["lawBook"]["facts"]
    def work(d):
        return next(r["document"] for r in facts(d)["readings"] if "document" in r)
    def witness(d):
        return next(t for r in facts(d)["propositions"] for t in r["evidence"])
    check_pin("quotation", lambda d: work(d)["entries"][0][1][0].update(quotationTextAt="changed"))
    check_pin("unread target", lambda d: facts(d)["pending"].pop())
    check_pin("attribution", lambda d: facts(d)["propositions"][0]["attributions"].pop())
    def review(d):
        return next(a["review"] for r in facts(d)["propositions"] for _,a in r["attributions"]
                    if a.get("review",{}).get("reasons"))
    for form in ("raw", "rendered"):
        check_pin(form, lambda d: review(d).update({form: "changed"}))
    check_pin("reviewed rendering", lambda d: review(d).update(printed="changed"))
    check_pin("explanation", lambda d: review(d)["reasons"].pop())
    check_pin("reference", lambda d: work(d)["pin"].update(contents="changed"))
    check_pin("authors", lambda d: work(d)["citation"]["authors"].append("changed"))
    check_pin("location", lambda d: work(d)["entries"][0][0].update(contents="changed"))
    check_pin("generated trials", lambda d: d["lawBook"]["trials"].pop())
    check_pin("obligation", lambda d: d["lawAssessment"].pop())
    check_pin("hierarchy", lambda d: d["hierarchy"]["projection"]["assessments"].pop("edge/Apply/Applicative"))
    check_pin("proposal rename", lambda d: d["hierarchy"]["evidence"]["renames"].pop())
    check_pin("baseline", lambda d: d["hierarchy"]["evidence"]["previous"].update(revision="changed"))
    check_pin("observation", lambda d: witness(d).pop(0))
    check_pin("scope", lambda d: witness(d).pop())
    check_pin("interaction link", lambda d: d["atlas"]["interactions"][0]["unit"].pop("section"))
    check_pin("comparison", lambda d: d["hierarchy"]["projection"]["changes"].pop("class/Phantom"))
    path.write_bytes(original)
    # Model a newer checkout with a different authored-content pin.
    (root / "test/catalogue.sha256").write_text("0" * 64 + "\n")
    stale = run("npm", "test")
    print(stale.stdout, stale.stderr, sep="\n")
    assert stale.returncode == 0 and revision in stale.stdout and "stale" in stale.stderr
    for name in files:
        assert (dist / name).read_bytes() == (site / name).read_bytes(), name
    assert not (root / "dist-newstyle").exists()

    strict = run("node", "test/exports.mjs", mode="0")
    assert strict.returncode != 0 and "Catalogue content changed" in strict.stderr
    (dist / "revision.txt").unlink()
    assert "missing snapshot revision" in run("node", "test/exports.mjs").stderr
    (dist / "guide.json").unlink()
    missing = run("node", "build.mjs")
    assert missing.returncode != 0 and "Missing dist/guide.json" in missing.stderr


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        check(Path(folder))
    print("Verified downloaded snapshot, stale warning and strict generated exports")
