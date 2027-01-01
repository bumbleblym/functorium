"""Network and PDF I/O. This adapter never sees a reading or a judgement."""
from html.parser import HTMLParser
import os
from pathlib import Path
import ssl
import sys
from urllib.request import Request, urlopen


def tls():
    # Keep the pinned bundle even if a daemon or shell has replaced the
    # default trust path with a host file. Honour readable local additions.
    context = ssl.create_default_context(cafile=os.environ["FUNCTORIUM_CA"])
    for name in ("NIX_SSL_CERT_FILE", "SSL_CERT_FILE"):
        if path := os.environ.get(name):
            if Path(path).is_file() and os.access(path, os.R_OK) and Path(path).stat().st_size:
                context.load_verify_locations(cafile=path)
    return context


class Metadata(HTMLParser):
    pdf = None

    def handle_starttag(self, tag, attrs):
        data = dict(attrs)
        if tag == "meta" and data.get("name") == "citation_pdf_url":
            self.pdf = data["content"]


def run(mode, *args):
    if mode == "pdf":
        import pymupdf
        with pymupdf.open(args[0], filetype="pdf") as doc:
            sys.stdout.write("".join(p.get_text() for p in doc))
        return
    request = Request(args[0], headers={"User-Agent": "Functorium-source-review"})
    with urlopen(request, timeout=35, context=tls()) as response:
        raw = response.read()
    if mode == "metadata":
        page = Metadata()
        page.feed(raw.decode())
        if not page.pdf:
            raise ValueError("No citation PDF")
        sys.stdout.write(page.pdf)
    elif mode == "binary":
        Path(args[1]).write_bytes(raw)
    elif mode == "text":
        sys.stdout.write(raw.decode())
    else:
        raise ValueError(mode)


if __name__ == "__main__":
    run(*sys.argv[1:])
