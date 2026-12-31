"""Check live reload against a disposable copy of the local npm build."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from urllib.request import urlopen


def check(project):
    for name in ("web", "dist"):
        shutil.copytree(name, project / name)
    for name in ("build.mjs", "polaris.mjs", "PHILOSOPHY.md", "publication.mjs", "dev.mjs",
                 "LICENSE", "THIRD_PARTY_NOTICES.txt"):
        shutil.copyfile(name, project / name)
    shutil.copytree("published", project / "published")
    (project / "test").mkdir()
    shutil.copyfile("test/semantic-hash.mjs", project / "test/semantic-hash.mjs")
    catalogue = project / "dist/catalogue.json"
    before = catalogue.stat().st_mtime_ns
    env = {**os.environ, "PORT": "0"}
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
            with urlopen(origin + "events", timeout=10) as events:
                with (project / "PHILOSOPHY.md").open("a") as article:
                    article.write("\nA change from the author.\n")
                assert any(line.startswith(b"data: reload") for line in events)
            with urlopen(origin + "polaris.html", timeout=10) as page:
                assert b"<p>A change from the author.</p>" in page.read()
            assert before == catalogue.stat().st_mtime_ns
        finally:
            server.terminate()
    archive = project / "functorium-export.json"
    original = Path(env["FUNCTORIUM_EXPORT"]).read_bytes()
    env["FUNCTORIUM_EXPORT"] = str(archive)
    archive.write_bytes(original + b"tamper")
    rejected = subprocess.run(["node", "build.mjs"], cwd=project, env=env, capture_output=True)
    assert rejected.returncode and b"SHA-256 mismatch" in rejected.stderr
    archive.write_bytes(original)
    catalogue.write_bytes(b"stale")
    subprocess.run(["node", "build.mjs"], cwd=project, env=env, check=True)
    assert catalogue.read_bytes() == Path("dist/catalogue.json").read_bytes()
    assert not (project / "dist-newstyle").exists()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as root:
        check(Path(root))
    print("Verified automatic reload and catalogue reuse")
