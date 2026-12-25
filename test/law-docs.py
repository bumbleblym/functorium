"""Compare the audit to installed Haddock. Use --dump for the full GHCi review."""
from argparse import ArgumentParser
from functools import cache
from html import unescape
import json
from pathlib import Path
import re
import subprocess


@cache
def database():
    # One invocation for every package in the shell. Read the pinned
    # compiler's package database, never a Hackage "latest" URL.
    dump = subprocess.check_output(["ghc-pkg", "dump", "--expand-pkgroot"], text=True)
    result = {}
    for unit in dump.split("\n---\n"):
        fields = dict(re.findall(r"^(name|version|haddock-html):\s+(\S+)", unit, re.M))
        if "haddock-html" in fields:
            result[fields["name"]] = fields["version"], Path(fields["haddock-html"])
    return result


@cache
def module_html(pkg, module):
    return (database()[pkg][1] / (module.replace(".", "-") + ".html")).read_text()


def rendered(fragment):
    # Keep visible punctuation, including operators. Ignore only markup
    # and the placement of line breaks in Haddock's HTML.
    blocks = re.sub(r"</?(?:p|pre|li|dt|dd|h[1-6]|br)\b[^>]*>", "\n", fragment)
    return unescape(re.sub(r"<[^>]*>", "", blocks)).strip()


def declaration(html, name, is_method):
    anchor = ("v:" if is_method else "t:") + re.sub(
        r"[^a-zA-Z0-9_.]", lambda m: f"-{ord(m[0])}-", name)
    start = html.index(f'id="{anchor}"')
    start = html.index("</p>", start) + 4
    # Only the declaration's own doc block, never its methods or instances.
    if not html.startswith('<div class="doc">', start):
        return ""
    depth = 0
    for tag in re.finditer(r"</?div\b", html[start:]):
        depth += -1 if tag[0] == "</div" else 1
        if depth == 0:
            return rendered(html[start:start + tag.start()])
    raise ValueError(f"Missing end of documentation for {name}")


def ghci(queries):
    imports = "".join(f'import qualified "semigroupoids" Data.Functor.Contravariant.{m}\n'
                      for m in ("Divise", "Conclude", "Decide"))
    commands = "".join(f":! echo DOCUMENT{i}\n:doc {q}\n" for i, q in enumerate(queries))
    result = subprocess.run(["ghci", "-XPackageImports", "-ignore-dot-ghci", "-v0"],
                            input=imports + commands, text=True, capture_output=True, check=True)
    if result.stderr.strip():
        raise ValueError(result.stderr)
    blocks = re.split(r"^DOCUMENT\d+\n", result.stdout, flags=re.M)[1:]
    if any(not doc.strip() for doc in blocks):
        raise ValueError("Empty :doc response")
    return dict(zip(queries, blocks, strict=True))


def review(catalogue, dump):
    docs, queries, failures = [], [], []
    reviewed = set()
    readings = json.loads(Path("src/laws/readings.json").read_text())
    if catalogue.get("lawReadings") != readings:
        failures.append("Exported readings differ from src/laws/readings.json")
    for reading in readings:
        source = reading["source"]
        pkg, version, location = source["contents"]
        if source["kind"] == "citation":
            docs.append((version, None, location))
            continue
        installed, _ = database()[pkg]
        if installed != version or installed != catalogue["packages"][pkg]:
            failures.append(f"{pkg} installed {installed}, reviewed {version}")
        loc = location["contents"]
        query = None
        if location["kind"] == "moduleSection":
            module, anchor = loc
            html = module_html(pkg, module)
            reviewed.add((pkg, module, anchor))
            offset = html.index(f'id="{anchor}"')
            body = rendered(html[html.index(">", offset)+1:].split("<h1>", 1)[0])
            label = module + "#" + anchor
        else:
            method = location["kind"] == "methodDoc"
            cls, name = loc if method else (loc, loc.split(".")[-1])
            module = catalogue["concepts"][cls]["module"]
            if cls == "Profunctor" and name in ("#.", ".#"):
                module = "Data.Profunctor.Unsafe"
            query = module + "." + name
            queries.append(query)
            body = declaration(module_html(pkg, module), name, method)
            label = cls + ("." + name if method else "")
        docs.append((f"{pkg}-{installed} {label}", query, body))
        for entry in reading["entries"]:
            if entry["passage"] not in " ".join(body.split()):
                failures.append(f"{label} missing {entry['passage']!r}")
    for (pkg, module), html in module_htmls(catalogue):
        for heading in re.finditer(r"<h1>[^<]*laws?[^<]*</h1>", html, re.I):
            section = html[heading.end():].split("<h1>", 1)[0]
            if not any(f'id="{a}"' in section for p, m, a in reviewed if (p, m) == (pkg, module)):
                failures.append(f"Unreviewed laws section in {pkg} {module}")
    if dump:
        raw = ghci(queries)
        for label, query, body in docs:
            print("##", label)
            if query:
                print(":doc", query)
                print(raw[query].strip())
            print(body, "\n")
    if failures:
        raise SystemExit("\n".join(failures))
    print(f"Checked {len(queries)} declarations and {len(docs)-len(queries)-1} module sections. Review the paper separately.")


def module_htmls(catalogue):
    modules = {(c["package"], c["module"]) for c in catalogue["concepts"].values() if c["kind"] == "class"}
    for pkg, module in sorted(modules):
        yield (pkg, module), module_html(pkg, module)


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--dump", action="store_true", help="include GHCi :doc, rendered passages and paper links")
    args = parser.parse_args()
    review(json.loads(Path("dist/catalogue.json").read_text()), args.dump)
