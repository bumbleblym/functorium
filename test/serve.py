"""Compare the installed, loopback-only server with a development build."""

from pathlib import Path
import re
import subprocess
from urllib.request import urlopen


def main():
    with subprocess.Popen(
        ["result/bin/functorium", "0"], stdout=subprocess.PIPE, text=True
    ) as server:
        try:
            line = server.stdout.readline()
            match = re.search(r"Serving HTTP on 127\.0\.0\.1 port (\d+)", line)
            if not match:
                raise RuntimeError(f"Unexpected startup message: {line!r}")
            origin = f"http://127.0.0.1:{match[1]}/"
            assets = sorted(Path("result/share/functorium").iterdir())
            required = {
                "revision.txt", "index.html", "licences.html", "app.js", "catalogue.json", "operations.json", "operations.css",
                "operations.js", "formula.js", "coordinates.js", "toggles.js", "sheet.js", "space.js", "labels.js", "surfaces.js",
                "camera.js", "graph.js", "branches.js", "preferences.js", "LICENSE", "THIRD_PARTY_NOTICES.txt",
            }
            assert required.issubset({file.name for file in assets})
            for file in assets:
                path = "" if file.name == "index.html" else file.name
                with urlopen(origin + path, timeout=10) as response:
                    assert response.status == 200, path
                    if path == "revision.txt":
                        revision = response.read().decode().strip()
                        head = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
                        assert revision == head, (revision, head)
                        continue
                    assert response.read() == (Path("dist") / file.name).read_bytes(), path
                    if file.suffix in (".js", ".json"):
                        expected = "javascript" if file.suffix == ".js" else "json"
                        assert expected in response.headers.get_content_type(), path
            print(f"Verified {len(assets)} static assets on loopback")
        finally:
            server.terminate()


if __name__ == "__main__":
    main()
