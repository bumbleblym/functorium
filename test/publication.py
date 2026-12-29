"""Verify the publication with only the web inputs and the fixed-output archive."""

import gzip
import os
import json
from pathlib import Path
import shutil
import subprocess
import tempfile


def check(root):
    for folder in ("test", "published"):
        shutil.copytree(folder, root / folder)
    project = Path("publication.mjs")
    shutil.copyfile(project, root / project)
    site = Path("result/share/functorium")
    dist = root / "dist"

    def run(*cmd):
        return subprocess.run(cmd, cwd=root, text=True, capture_output=True)

    install = ["node", "--input-type=module", "-e",
               "import {installPublication} from './publication.mjs'; installPublication()"]
    payload = Path(os.environ['FUNCTORIUM_EXPORT']).read_bytes()
    streams = [gzip.compress(payload, compresslevel=l, mtime=0) for l in (1,9)]
    assert streams[0] != streams[1]
    for stream in streams:
        assert gzip.decompress(stream) == payload
    fresh = run(*install)
    assert fresh.returncode == 0, fresh.stderr
    assert (site / "revision.txt").read_text().strip() == subprocess.check_output(
        ["git", "rev-parse", "HEAD"], text=True).strip()
    for name in dist.iterdir():
        assert name.read_bytes() == (site / name.name).read_bytes()
    assert not (root / "dist-newstyle").exists()
    pin_check = run("node", "test/exports.mjs")
    assert pin_check.returncode == 0, pin_check.stderr
    # A drift in either public node field must independently break the pin.
    path = dist / "catalogue.json"
    original = path.read_bytes()
    def check_pin(field, edit):
        data = json.loads(original)
        edit(data)
        path.write_text(json.dumps(data))
        changed = run("node", "test/exports.mjs")
        assert changed.returncode != 0 and "Catalogue content changed" in changed.stderr, (field, changed.stderr)

    for field in ("name", "signature"):
        check_pin(field, lambda d: d["atlas"]["operations"][0].update({field: "changed"}))
    check_pin("version", lambda d: d["packages"].update(base="changed"))
    check_pin("term", lambda d: d["lawBook"]["blocks"][0]["definitions"][0].update(terms=[]))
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
    def local(d):
        return next(r["functorium"][0] for r in facts(d)["readings"] if "functorium" in r)
    check_pin("date", lambda d: local(d).update(date="2000-01-01"))
    check_pin("package set", lambda d: d.update(nixpkgs="0"*40))
    check_pin("baseline", lambda d: d["hierarchy"]["evidence"]["previous"].update(revision="changed"))
    check_pin("observation", lambda d: witness(d).pop(0))
    check_pin("scope", lambda d: witness(d).pop())
    check_pin("interaction link", lambda d: d["atlas"]["interactions"][0]["unit"].pop("section"))
    check_pin("comparison", lambda d: d["hierarchy"]["projection"]["changes"].pop("class/Phantom"))
    assert not (dist / "schema.json").exists()
    path.write_bytes(original)
    (dist / "guide.json").unlink()
    assert run(*install).returncode == 0
    assert (dist / "guide.json").read_bytes() == (site / "guide.json").read_bytes()
    pin = root / "published/export.json"
    manifest = json.loads(pin.read_bytes())
    for field, error in (("semantic", "Catalogue content changed"), ("sha256", "SHA-256 mismatch")):
        pin.write_text(json.dumps({**manifest, field: "0"*64}))
        result = run(*install)
        assert result.returncode and error in result.stderr, field


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        check(Path(folder))
    print("Verified publication integrity, semantic pin and all downloads")
