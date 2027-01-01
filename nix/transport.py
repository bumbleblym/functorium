"""Network and PDF I/O. This adapter never sees a reading or a judgement."""
from html.parser import HTMLParser
import json
import sys
from urllib.request import Request, urlopen


class Metadata(HTMLParser):
    pdf = None

    def handle_starttag(self, tag, attrs):
        data = dict(attrs)
        if tag == "meta" and data.get("name") == "citation_pdf_url":
            self.pdf = data["content"]


mode, *args = sys.argv[1:]
if mode == "format":
    # Preserve the existing fixed-output byte format, including the
    # sorted canonical JSON key of each edition.
    print(json.dumps({json.dumps(pin, sort_keys=True, ensure_ascii=False): rows
                      for pin, rows in json.load(sys.stdin)}, sort_keys=True))
elif mode == "pdf":
    import pymupdf
    with pymupdf.open(args[0], filetype="pdf") as doc:
        sys.stdout.write("".join(p.get_text() for p in doc))
else:
    request = Request(args[0], headers={"User-Agent": "Functorium-source-review"})
    with urlopen(request, timeout=35) as response:
        raw = response.read()
    if mode == "metadata":
        page = Metadata()
        page.feed(raw.decode())
        if not page.pdf:
            raise ValueError("No citation PDF")
        sys.stdout.write(page.pdf)
    elif mode == "binary":
        with open(args[1], "wb") as output:
            output.write(raw)
    elif mode == "text":
        sys.stdout.write(raw.decode())
    else:
        raise ValueError(mode)
