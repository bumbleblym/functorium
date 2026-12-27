"""Review-time verification of the frozen source windows. No law book or readings input."""

from concurrent.futures import ThreadPoolExecutor
from functools import cache
from hashlib import sha256
from html.parser import HTMLParser
from io import BytesIO
import json
from pathlib import Path
import tarfile
from urllib.request import Request, urlopen


def download(url):
    with urlopen(Request(url, headers={"User-Agent": "Functorium source audit"}), timeout=60) as response:
        return response.read()


@cache
def distribution(name, version):
    release = name + "-" + version
    archive = download(f"https://hackage-content.haskell.org/package/{release}/{release}.tar.gz")
    with tarfile.open(fileobj=BytesIO(archive)) as tar:
        return {path.name.removeprefix(release + "/"): tar.extractfile(path).read()
                for path in tar if path.isfile()}


class Article(HTMLParser):
    pdf = None

    def handle_starttag(self, tag, attrs):
        fields = dict(attrs)
        if tag == "meta" and fields.get("name") == "citation_pdf_url":
            self.pdf = fields["content"]


def source_bytes(pin):
    kind, key = pin["kind"], pin["contents"]
    if kind in ("moduleSource", "release", "releaseFile"):
        name, version, *target = key
        files = distribution(name, version)
        if kind == "moduleSource":
            suffix = target[0].replace(".", "/") + ".hs"
            path, = [f for f in (suffix, "src/" + suffix) if f in files]
        else:
            path = target[0] if target else name + ".cabal"
        return files[path]
    if kind == "arXiv":
        return download("https://arxiv.org/pdf/" + key)
    if kind == "doi":
        article = Article()
        article.feed(download("https://doi.org/" + key).decode())
        if not article.pdf:
            raise ValueError(f"No PDF for {key}")
        return download(article.pdf)
    if kind == "gitRevision":
        repo, rev, path = key
        return download(f"{repo}/raw/{rev}/{path}")
    if kind == "retrieved":
        page, _, archive, digest = key
        raw = download(archive or page)
        if digest and digest.lower() != sha256(raw).hexdigest():
            raise ValueError(f"Digest mismatch for {page}")
        return raw
    raise ValueError(f"Unknown pin {pin}")


def verify(row):
    pin = row["sourcePin"]
    raw = source_bytes(pin)
    if raw.startswith(b"%PDF-"):
        import pymupdf
        with pymupdf.open(stream=raw, filetype="pdf") as doc:
            text = "".join(page.get_text() for page in doc)
    else:
        text = raw.decode("utf-8")
    lines = text.split("\n")
    for first, excerpt in row["windows"]:
        block = "\n".join(lines[first-1:first + excerpt.count("\n")])
        if first < 1 or not excerpt or block != excerpt:
            raise ValueError(f"Source changed at {pin} line {first}")


if __name__ == "__main__":
    sources = json.loads(Path("src/laws/sources.json").read_text())
    # Fetch each release once. PyMuPDF reads the papers on the main thread.
    packages = {tuple(s["sourcePin"]["contents"][:2]) for s in sources
                if s["sourcePin"]["kind"] in ("moduleSource", "release", "releaseFile")}
    with ThreadPoolExecutor(4) as pool:
        list(pool.map(lambda p: distribution(*p), sorted(packages)))
    for source in sources:
        verify(source)
    print(f"Verified {sum(len(s['windows']) for s in sources)} windows in {len(sources)} pinned sources")
