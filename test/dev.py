"""Check live reload against a disposable copy of the local npm build."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from urllib.request import urlopen


def check(project):
    # Start warm, exactly as after npm test. A second export would rewrite
    # the JSON and require a Cabal compilation in this isolated directory.
    for name in ("src", "app", "web", "dist"):
        shutil.copytree(name, project / name)
    stamp = Path("dist-newstyle/functorium-exports.sha256")
    (project / stamp.parent).mkdir()
    for name in ("build.mjs", "catalogue.mjs", "dev.mjs", "functorium.cabal",
                 "LICENSE", "THIRD_PARTY_NOTICES.txt", stamp, *Path(".").glob("cabal.project*")):
        shutil.copyfile(name, project / name)
    catalogue = project / "dist/catalogue.json"
    before = catalogue.stat().st_mtime_ns
    with subprocess.Popen(["node", "dev.mjs"], cwd=project, env={**os.environ, "PORT": "0"},
                          stdout=subprocess.PIPE, text=True) as server:
        try:
            message = server.stdout.readline().strip()
            assert message.startswith("Watching "), message
            origin = message.removeprefix("Watching ")
            with urlopen(origin, timeout=10) as page:
                assert b"EventSource" in page.read()
            assert b"EventSource" not in (project / "dist/index.html").read_bytes()
            with urlopen(origin + "events", timeout=10) as events:
                with (project / "web/style.css").open("a") as css:
                    css.write("\n/* live reload */\n")
                assert any(line.startswith(b"data: reload") for line in events)
            with urlopen(origin + "style.css", timeout=10) as css:
                assert b"live reload" in css.read()
            assert before == catalogue.stat().st_mtime_ns
        finally:
            server.terminate()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as root:
        check(Path(root))
    print("Verified automatic reload and catalogue reuse")
