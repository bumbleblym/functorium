"""Check each tracked Markdown tree and its links against the checkout."""

import os
from pathlib import Path
import re
from subprocess import check_output
from urllib.parse import unquote, urlsplit


RELEASE_COMMAND = "\x00candidate command"


def prose(path, source):
    """Keep link labels containing code, but ignore links and headings inside it."""
    lines = []
    fence = None
    for line in source.splitlines():
        if fence:
            if fence.fullmatch(line):
                fence = None
            elif re.search(r"(?:--candidate\b|refs/heads/candidate/)", line):
                lines.append(RELEASE_COMMAND)
        elif start := re.match(r"^ {0,3}(`{3,}|~{3,})", line):
            token = start[1]
            fence = re.compile(rf" {{0,3}}{token[0]}{{{len(token)},}}\s*")
        elif not line.startswith("    "):
            lines.append(line)
    if fence:
        raise ValueError(f"{path}: unclosed code fence")
    return re.sub(r"(?<!`)(`+)(?!`).*?(?<!`)\1(?!`)", "_", "\n".join(lines), flags=re.S)


def slug(title):
    return title.lower().replace(" ", "-")


def link(title):
    return f"[{title}](#{slug(title)})"


def tree(path, text):
    """Derive the family from heading depth alone, then check the signposts."""
    stack, anchors = [], set()
    ancestors, bodies = {}, {}
    for line in text.splitlines():
        if not line.strip():
            continue
        if match := re.match(r"^ {0,3}(#{1,6})\s+(.*)$", line):
            depth, title = len(match[1]), match[2]
            if not re.fullmatch(r"[A-Za-z0-9]+(?: [A-Za-z0-9]+)*", title):
                raise ValueError(f"{path}: use a simple heading for {title!r}")
            if slug(title) in anchors:
                raise ValueError(f"{path}: duplicate heading address for {title}")
            if depth > len(stack) + 1 or (depth == 1 and stack):
                raise ValueError(f"{path}: wrong heading depth for {title}")
            anchors.add(slug(title))
            del stack[depth - 1:]
            ancestors[title] = stack.copy()
            stack.append(title)
            bodies[title] = []
        elif stack:
            bodies[stack[-1]].append(line)
        else:
            raise ValueError(f"{path}: content before root heading")
    if not anchors:
        raise ValueError(f"{path}: missing root heading")
    for title, parents in ancestors.items():
        if not parents:
            continue
        parent = parents[-1]
        if link(title) not in " ".join(bodies[parent]):
            raise ValueError(f"{path}: {parent} must link to {link(title)}")
        expected = " › ".join([*map(link, parents), title])
        opening = bodies[title][:2]
        if opening and " › " not in opening[0] and not opening[0].startswith("In ["):
            opening = opening[1:]  # One opening line may summarise the branch.
        if not opening or opening[0] != expected:
            raise ValueError(f"{path}: {title} should start with {expected} or a summary followed by it")
    if path == Path("README.md"):
        # Readers can land directly on either half of the release commands.
        for section, body in bodies.items():
            if RELEASE_COMMAND in body and "](AGENTS.md#deliver-the-release)" not in " ".join(body):
                raise ValueError(f"{path}: {section} must link to the release rules in AGENTS.md")
    return anchors


def check(sources, tracked):
    if not sources:
        raise ValueError("No documents to check")
    texts = {path: prose(path, source) for path, source in sources.items()}
    anchors = {path: tree(path, text) for path, text in texts.items()}
    targets = set(tracked)
    targets.update(parent for path in tracked for parent in path.parents)
    # Inline links (including images) and link definitions, relative to their file.
    for path, text in texts.items():
        for match in re.finditer(r"(?:\]\(|^ {0,3}\[[^\]]+\]:)\s*<?([^)\s>]+)", text, re.M):
            url = urlsplit(match[1])
            if url.scheme or url.netloc:
                continue
            target = Path(os.path.normpath(path.parent / unquote(url.path))) if url.path else path
            if target not in targets:
                raise ValueError(f"{path}: missing file {match[1]}")
            if url.fragment and unquote(url.fragment) not in anchors.get(target, set()):
                raise ValueError(f"{path}: missing section {match[1]}")


def controls():
    # Detect the commands even under a new section name. Another section
    # with a valid link cannot cover a reader landing directly here.
    for command in ("node test/linux.mjs --candidate rev", "git push origin rev:refs/heads/candidate/rev"):
        page = Path("README.md")
        source = ("# Commands\n[Guide](#guide)\n## Guide\n[Commands](#commands) › Guide\n"
                  "[Rules](AGENTS.md#deliver-the-release)\n```sh\n" + command + "\n```\n")
        tree(page, prose(page, source))
        try:
            tree(page, prose(page, source.replace("[Rules](AGENTS.md#deliver-the-release)", "Rules")))
        except ValueError as error:
            if "link to the release rules" not in str(error):
                raise
        else:
            raise AssertionError("Missing release link next to " + command)

    chapter = Path("guide/start.md")
    book = {
        Path("book.md"): "# Book\n[Start](guide/start.md#one)\n",
        chapter: """# Guide
[One](#one) and [Two](#two). [Book](../book.md#book)
## One
[Guide](#guide) › One
[Detail](#detail)
`[sample](missing)`
```sh
# Duplicate
# Duplicate
[sample](missing)
```
### Detail
[Guide](#guide) › [One](#one) › Detail
## Two
[Guide](#guide) › Two
""",
    }
    check(book, book)
    # An article can lead with its point before showing the path.
    lead = "## One\n\nA one-line summary.\n\n"
    article = {**book, chapter: book[chapter].replace("## One\n", lead)}
    check(article, article)
    for old, new, diagnostic in [
        ("## Two", "## ONE", "duplicate heading"),
        ("## One", "### One", "wrong heading depth"),
        ("## One\n", "## One\nSummary.\nBuried beneath detail.\n", "should start"),
        ("## One\n", "## One\n[Guide](#guide) › Two\n", "should start"),
        ("[One](#one)", "`[One](#one)`", "must link"),
        ("[Guide](#guide) › One", "In [Guide](#guide) · Next [Two](#two)", "should start"),
        ("[Guide](#guide) › Two", "[Guide](#guide) › One", "should start"),
        ("[Guide](#guide) › [One]", "[One]", "should start"),
        ("[One](#one) › Detail", "[Two](#two) › Detail", "should start"),
        ("[One](#one) › Detail", "[One](#two) › Detail", "should start"),
        ("[Detail](#detail)", "Detail", "must link"),
        ("../book.md#book", "../missing.md", "missing file"),
        ("../book.md#book", "../book.md#one", "missing section"),
    ]:
        damaged = {**book, chapter: book[chapter].replace(old, new, 1)}
        try:
            check(damaged, book)
        except ValueError as error:
            if diagnostic not in str(error):
                raise
        else:
            raise AssertionError(f"Accepted {old!r} changed to {new!r}")


def verify():
    controls()
    paths = check_output(["git", "ls-files", "-z"], text=True).split("\0")
    tracked = [Path(name) for name in paths if name]
    docs = {p: p.read_text() for p in tracked if p.suffix.lower() == ".md"}
    check(docs, tracked)
    print(f"Checked navigation and links in {len(docs)} documents")


if __name__ == "__main__":
    verify()
