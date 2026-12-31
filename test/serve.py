"""Check which assets the installed loopback server actually delivers."""

from pathlib import Path
import re
import subprocess
from urllib.request import urlopen


def contents(required, packaged):
    assert required == packaged, (required - packaged, packaged - required)


def response_for(file, body, mime):
    # The Linux wrapper separately compares the installed tree with
    # the development build and its revision with the checked-out commit.
    assert body == file.read_bytes(), file
    expected = {".js": "javascript", ".json": "json", ".html": "html", ".css": "css"}
    if file.suffix in expected:
        assert mime.split("/")[-1].removeprefix("x-") == expected[file.suffix], (file, mime)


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
            # Compare the full package with the tracked web sources and
            # generated outputs, including modules loaded only on some pages.
            tracked = subprocess.check_output(['git', 'ls-files', 'web/'], text=True)
            required = {Path(path).name for path in tracked.splitlines()} | {
                'revision.txt', 'polaris.html', 'licences.html', 'LICENSE', 'THIRD_PARTY_NOTICES.txt',
                'orion.json', 'views.json', 'frontier.json', 'catalogue.json', 'operations.json', 'guide.json', 'comparisons.json',
            }
            packaged = {file.name for file in assets}
            contents(required, packaged)
            for file in assets:
                path = "" if file.name == "index.html" else file.name
                with urlopen(origin + path, timeout=10) as response:
                    assert response.status == 200, path
                    response_for(file, response.read(), response.headers.get_content_type())
            print(f"Verified {len(assets)} static assets on loopback")
        finally:
            server.terminate()


if __name__ == "__main__":
    main()
