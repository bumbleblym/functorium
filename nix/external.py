"""Networked source inspection. Its report is never a build input."""
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
from html.parser import HTMLParser
import json
from pathlib import Path
import re
import sys
from urllib.request import Request, urlopen

from windows import Audit, windows


def fetch(url):
    with urlopen(Request(url, headers={"User-Agent": "Functorium-source-review"}), timeout=25) as stream:
        return stream.read()


class Metadata(HTMLParser):
    pdf = None

    def handle_starttag(self, tag, attrs):
        data = dict(attrs)
        if tag == "meta" and data.get("name") == "citation_pdf_url":
            self.pdf = data["content"]


def verify_pin(content, expected):
    if expected and sha256(content).hexdigest() != expected:
        raise ValueError("edition digest differs")


def bodies(pin, load):
    kind, args = pin["kind"], pin["contents"]
    if kind in ("arXiv", "doi"):
        import pymupdf
        key, digest = args
        if kind == "doi":
            article = Metadata()
            article.feed(load("https://doi.org/" + key).decode())
            url = article.pdf
            if not url:
                raise ValueError("no citation PDF")
        else:
            url = "https://arxiv.org/pdf/" + key
        raw = load(url)
        verify_pin(raw, digest)
        with pymupdf.open(stream=raw, filetype="pdf") as doc:
            return [(url, "".join(p.get_text() for p in doc))], None
    if kind == "gitRevision":
        repo, rev, path = args
        url = repo + "/raw/" + rev + "/" + path
        if repo.startswith("https://github.com/"):
            url = repo.replace("https://github.com/", "https://raw.githubusercontent.com/") + "/" + rev + "/" + path
        return [(url, load(url).decode())], None
    if kind == "retrieved":
        url, _, archive, digest = args
        issue = re.fullmatch(r"https://github.com/([^/]+/[^/]+)/issues/(\d+)(?:#issuecomment-(\d+))?", url)
        if issue and not archive:
            repo, number, comment = issue.groups()
            api = "https://api.github.com/repos/" + repo + "/issues/"
            if comment:
                return [(url, json.loads(load(api+"comments/"+comment))["body"])], digest
            parts = [(url, json.loads(load(api+number))["body"])]
            page = 1
            while True:
                rows = json.loads(load(api+number+"/comments?per_page=100&page="+str(page)))
                parts.extend((r["html_url"], r["body"]) for r in rows)
                if len(rows) < 100:
                    break
                page += 1
            return parts, digest
        return [(archive or url, load(archive or url).decode())], digest
    if kind == "archived":
        return [(args[1], load(args[1]).decode())], None
    raise ValueError("Unrecognised external pin " + kind)


def read(doc, audit, load=fetch):
    rows = [(place, p) for place, ps in doc["entries"] for p in ps]
    try:
        sources, digest = bodies(doc["pin"], load)
        selected = {}
        for place, p in rows:
            line = p["site"]["firstLine"]
            hits = [(url, text) for url, text in sources
                    if (place["kind"] != "comment" or url.endswith("#issuecomment-"+str(place["contents"])))
                    and (place["kind"] != "issue" or url.endswith("/issues/"+str(place["contents"])))
                    and any(text.replace("\r\n","\n").count("\n", 0, m.start())+1 == line for m in
                            re.finditer(re.escape(p["quotationText"]), text.replace("\r\n","\n")))]
            if len(hits) != 1:
                audit.flag(p, f"{doc['documentId']}:{line} missing, moved or ambiguous passage")
                continue
            url, text = hits[0]
            selected[url] = text
            audit.inspect(p, text, url)
        if digest and len(selected):
            verify_pin("\n".join(selected.values()).encode(), digest)
    except (OSError, ValueError, KeyError, RuntimeError) as e:
        for _, p in rows:
            audit.flag(p, f"{doc['documentId']}: {e}")


def control():
    page = "https://github.com/example/name/issues/2"
    comment = page + "#issuecomment-7"
    p = dict(address="key", site=dict(firstLine=1), quotationText="claim")
    doc = dict(documentId="issue", pin=dict(kind="retrieved", contents=[page,"2026-12-31",None,None]),
               entries=[(dict(kind="comment", contents=7), [p])])
    def load(url):
        if "comments?" in url:
            return json.dumps([dict(html_url=comment,body="claim\nqualification")])
        return json.dumps(dict(body="claim"))
    first = Audit({})
    read(doc, first, load)
    assert first.observed.keys() == {"key"}
    ok = Audit(first.observed)
    read(doc, ok, load)
    assert not ok.awaiting
    read(doc, ok, lambda url: load(url).replace("qualification", "different"))
    assert "key" in ok.awaiting
    doc["entries"][0][0]["contents"] = 9
    bad = Audit(first.observed)
    read(doc, bad, load)
    assert "key" in bad.awaiting
    try:
        bodies(dict(kind="arXiv", contents=["1234.0000v1", "wrong"]), lambda _: b"changed")
    except ValueError as e:
        assert "digest" in str(e)
    else:
        raise AssertionError("Paper substitution accepted")


if __name__ == "__main__":
    control()
    documents = [r["document"] for r in json.loads(Path("src/laws/readings.json").read_text())["readings"]
                 if "document" in r and r["document"]["pin"]["kind"] not in ("release", "releaseFile", "moduleSource")]
    def inspect(doc):
        audit = Audit(windows())
        read(doc, audit)
        return audit
    with ThreadPoolExecutor(4) as pool:
        reports = list(pool.map(inspect, documents))
    for report in reports:
        report.report()
    if sys.argv[1:] == ["--observed"]:
        print(json.dumps({k: v for report in reports for k,v in report.observed.items()}, sort_keys=True))
