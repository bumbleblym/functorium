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

    def run(*cmd, **env):
        return subprocess.run(cmd, cwd=root, env={**os.environ, **env}, text=True, capture_output=True)

    install = ["node", "--input-type=module", "-e",
               "import {installPublication} from './publication.mjs'; installPublication()"]
    payload = Path(os.environ['FUNCTORIUM_EXPORT']).read_bytes()
    # Exercise the pinned fetcher's postFetch, then the real installer.
    # Each invocation gets its own output so stale bytes cannot hide a bad unpack.
    def unpack_and_install(label, stream):
        compressed = root / (label + ".gz")
        archive = root / (label + ".json")
        compressed.write_bytes(stream)
        unpack = run(os.environ["FUNCTORIUM_UNPACK"], downloadedFile=compressed, out=archive)
        assert unpack.returncode == 0, (label, unpack.stderr)
        return run(*install, FUNCTORIUM_EXPORT=archive)

    streams = [gzip.compress(payload, compresslevel=level, mtime=0) for level in (1, 9)]
    assert streams[0] != streams[1]
    for i, stream in enumerate(streams):
        fresh = unpack_and_install(f"stream-{i}", stream)
        assert fresh.returncode == 0, fresh.stderr
    # Whitespace changes the pinned bytes even when all semantic checks would pass.
    changed = unpack_and_install("changed", gzip.compress(payload + b" ", mtime=0))
    assert changed.returncode and "SHA-256 mismatch" in changed.stderr, changed.stderr
    assert (site / "revision.txt").read_text().strip() == subprocess.check_output(
        ["git", "rev-parse", "HEAD"], text=True).strip()
    for name in dist.iterdir():
        assert name.read_bytes() == (site / name.name).read_bytes()
    assert not (root / "dist-newstyle").exists()
    pin_check = run("node", "test/publication.mjs")
    assert pin_check.returncode == 0, pin_check.stdout + pin_check.stderr
    assert not (dist / "schema.json").exists()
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
