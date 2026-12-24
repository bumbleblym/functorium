"""Check live reload against a disposable copy of the local npm build."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from urllib.request import urlopen


def check(project, frontend_only):
    # The frontend shell needs only the snapshot. The combined shell must
    # recognise a warm export without invoking Cabal a second time.
    for name in ("web", "dist"):
        shutil.copytree(name, project / name)
    for name in ("build.mjs", "catalogue.mjs", "dev.mjs", "LICENSE", "THIRD_PARTY_NOTICES.txt"):
        shutil.copyfile(name, project / name)
    if not frontend_only:
        for name in ("src", "app"):
            shutil.copytree(name, project / name)
        stamp = Path("dist-newstyle/functorium-exports.sha256")
        (project / stamp.parent).mkdir()
        for name in ("functorium.cabal", "flake.nix", "flake.lock", stamp, *Path(".").glob("cabal.project*")):
            shutil.copyfile(name, project / name)
    catalogue = project / "dist/catalogue.json"
    before = catalogue.stat().st_mtime_ns
    env = {**os.environ, "PORT": "0", "FUNCTORIUM_FRONTEND_ONLY": "1" if frontend_only else "0"}
    with subprocess.Popen(["node", "dev.mjs"], cwd=project, env=env,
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
    if os.environ.get("FUNCTORIUM_FRONTEND_ONLY") != "1":
        with tempfile.TemporaryDirectory() as root:
            check(Path(root), frontend_only=False)
    with tempfile.TemporaryDirectory() as root:
        check(Path(root), frontend_only=True)
    print("Verified automatic reload and catalogue reuse")
