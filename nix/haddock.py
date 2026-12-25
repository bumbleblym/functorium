"""Give Haddock's page-local binder links stable IDs in declaration order."""

from pathlib import Path
import re
import sys


# Hyperlinked source uses GHC uniques for local binders, even with -j1.
# Keep exported anchors, visible text, annotations and all other links intact.
anchor = re.compile(rb' id="local-(\d+)"')
attribute = re.compile(rb' (?:id="|href="#)local-(\d+)"')


def stable_source(page):
    definitions = anchor.findall(page)
    names = {old: str(i).encode() for i, old in enumerate(definitions, 1)}
    if len(names) != len(definitions):
        raise ValueError("duplicate local binder")
    if re.search(rb' href="[^"#]+#local-\d+"', page):
        raise ValueError("cross-page reference to a local binder")

    def rename(source, table):
        def replace(match):
            key = match[1]
            if key not in table:
                raise ValueError(f"missing local binder {key!r}")
            return match[0].replace(key, table[key])

        return attribute.sub(replace, source)

    result = rename(page, names)
    if rename(result, {v: k for k, v in names.items()}) != page:
        raise ValueError("local anchor renaming changed the link structure")
    return result


if __name__ == "__main__":
    for path in Path(sys.argv[1]).rglob("src/*.html"):
        source = path.read_bytes()
        stable = stable_source(source)
        if stable != source:
            path.write_bytes(stable)
