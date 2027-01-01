"""Replay the split from Git and protect both authored layers between releases."""
from copy import deepcopy
import json
from pathlib import Path
import sys
from subprocess import check_output
from unittest import TestCase

sys.path.insert(0, "nix")
from record import address, author, compact, join, local, migrate, passages, reviewed
from reviews import migrate_reviews

RECORD = "src/laws/readings.json"
LEDGER = "src/laws/judgements.json"


def edition(read):
    record = read(RECORD)
    if "archive" not in record:
        return record
    ledger = read(LEDGER)
    return local_edition(record, ledger) if compact(record) else join(record, ledger)


def local_edition(record, ledger):
    # Introduction checks only read the local chronology. They run during
    # promotion without a Nix store, package sources or a browser export.
    result = {"readings": [deepcopy(r) for r in record["readings"] if "functorium" in r], "archive": []}
    local(result, ledger)
    keys = {p["address"] for _, p in passages(result)}
    return join(result, [dict(b, judgements=[j for j in b["judgements"] if j["passage"] in keys])
                         for b in ledger])


def release_versions(record):
    versions = {}

    def collect(x):
        if isinstance(x, dict):
            if "module" in x and "package" in x:
                versions[x["package"]] = x["version"]
            if x.get("kind") in ("release", "moduleSource", "releaseFile"):
                package, version, *_ = x["contents"]
                versions[package] = version
            collect(list(x.values()))
        elif isinstance(x, list):
            for item in x:
                collect(item)
    collect(record)
    return versions


def relative(record):
    # Erase only the version fields that did not exist in the old syntax.
    def unpin(x):
        if isinstance(x, dict):
            if x.get("kind") in ("release", "moduleSource", "releaseFile"):
                del x["contents"][1]
            unpin(list(x.values()))
        elif isinstance(x, list):
            for item in x:
                unpin(item)
    data = deepcopy(record)
    if data.pop("archive"):
        raise ValueError("Unexpected archive in first migration")
    for r in data["readings"]:
        if "module" in r:
            del r["version"]
    unpin(data)
    return data


def extends(before, after):
    # The only pending lists in a reading are unvisited docs. A visit
    # may fill one, or append subjects or passages. An address, a pin,
    # a location and every existing quotation remain indivisible.
    if before is None:
        return after is None or isinstance(after, list)
    if isinstance(before, list):
        return (isinstance(after, list) and len(after) >= len(before)
                and all(extends(a, b) for a, b in zip(before, after)))
    if isinstance(before, dict) and not before.keys() & {"address", "kind"}:
        return (isinstance(after, dict) and before.keys() == after.keys()
                and all(extends(a, after[k]) for k, a in before.items()))
    return before == after


def preserve(old, prior, new, batches):
    if any(j.get("recorded", {}).get("kind") != "judged"
           for b in batches[len(prior):] for j in b["judgements"]):
        raise ValueError("New judgements need a judge and time")
    if batches[:len(prior)] != prior:
        raise ValueError("Edited judgement history. Append a superseding revision.")
    previous_keys = {p["address"] for slot, p in passages(old) if slot[0] == "functorium" and "address" in p}
    for slot, p in passages(new):
        if slot[0] == "functorium" and "address" in p and p["address"] not in previous_keys:
            if address(slot, None, p["quotationText"]) != p["address"]:
                raise ValueError("New local observation needs a stable content address")
    # Compare the actual authored trees including empty and pending slots.
    # An old edition may move intact into the archive.
    successors = new["readings"] + new["archive"]
    for before in old["readings"] + old["archive"]:
        if "functorium" in before:
            entries = before["functorium"]
            if any(r.get("functorium", [])[:len(entries)] == entries for r in new["readings"]):
                continue
        elif any(extends(before, after) for after in successors):
            continue
        raise ValueError("Edited or removed source reading. Retain the earlier edition.")
    documents = [(r["document"]["documentId"], r["document"]["pin"]) for r in successors if "document" in r]
    for name, pin in old["unread"]:
        if [name, pin] not in new["unread"] and (name, pin) not in documents:
            raise ValueError(f"Lost unread target {name}")


def qualify(record, batches):
    # The address commits to the name in the original source slot. Read
    # that edition's dictionary, never today's choice of display prefixes.
    classes = {}
    for r in record["readings"] + record["archive"]:
        module = r.get("module", {})
        for cls in module.get("classes", []):
            label = cls["name"]
            occurrence = label.split(".")[-1]
            key = "/".join(("class", r["package"], module["name"], occurrence))
            if classes.setdefault(label, key) != key:
                raise ValueError("Ambiguous historical dictionary " + label)
    data = json.dumps(dict(ledger=batches, classes=classes)).encode()
    return json.loads(check_output(["node", "review/references.mjs"], input=data))


def check_layers(git):
    def read(rev, path):
        return json.loads(git("show", rev + ":" + path))

    # Start from the introducing commit, so even deleting an entire batch
    # between two releases cannot evade the comparison to the old record.
    history = git("log", "--first-parent", "--reverse", "--format=%H", "--", RECORD, LEDGER).splitlines()
    start = git("log", "--first-parent", "--reverse", "--diff-filter=A", "--format=%H", "--", LEDGER).splitlines()
    if start:
        first = start[0]
        old = read(first + "^", RECORD)
        record, ledger = read(first, RECORD), read(first, LEDGER)
        revisions = history[history.index(first)+1:]
    else:  # Reviewing the staged migration before its first commit.
        old = read("HEAD", RECORD)
        record, ledger = (json.loads(Path(p).read_text()) for p in (RECORD, LEDGER))
        revisions = []
    review = {k: v for k, v in ledger[0].items() if k != "judgements"}
    # The parent of the split contains the last inline edition. Each
    # individual decision is dated from its first appearance up to it.
    source = first + "^" if start else "HEAD"
    if migrate(old, release_versions(record), review) != (record, ledger):
        raise ValueError("Migration does not reproduce the authored layers")
    if relative(join(record, ledger)) != old:
        raise ValueError("Lost a verbatim field or disposition in migration")
    controls(record, ledger)
    for rev in revisions + [None]:
        current, batches = (read(rev, p) if rev else json.loads(Path(p).read_text()) for p in (RECORD, LEDGER))
        # Address the same historical target before comparing append-only
        # editions. Only this migration knows about ordinal references.
        for r in record["readings"]:
            log = r.get("functorium", [])
            for row in log:
                if isinstance(row.get("supersedes"), int):
                    row["supersedes"] = log[row["supersedes"] - 1]["entry"]["address"]
        # Only the representation changes. Replay the signed decisions
        # and derive their commit receipts from the original repository.
        if ("recorded" not in ledger[0]["judgements"][0] and batches and
                batches[0]["judgements"] and "recorded" in batches[0]["judgements"][0]):
            from judgement_dates import dates
            ledger = migrate_reviews(record, ledger, dates(git, source, record))
            altered = deepcopy(ledger)
            altered[0]["judgements"][0]["recorded"]["contents"][1] = "1900-01-01T00:00:00Z"
            with TestCase().assertRaisesRegex(ValueError, "Edited judgement"):
                preserve(record, ledger, record, altered)
            with TestCase().assertRaisesRegex(ValueError, "New judgements"):
                preserve(record, ledger, record, ledger * 2)
        # The old batch-level pointer was superseded by individual receipts.
        if "inheritedFrom" in ledger[0] and batches and "inheritedFrom" not in batches[0]:
            del ledger[0]["inheritedFrom"]
        if batches[:len(ledger)] != ledger:
            # Permit only the lossless transition. Even one unrelated
            # edit to a signed decision remains an amendment.
            qualified = qualify(record, ledger)
            if qualified != ledger:
                altered = deepcopy(qualified)
                altered[0]["judgements"][0]["statements"].clear()
                with TestCase().assertRaisesRegex(ValueError, "Edited judgement"):
                    preserve(record, qualified, current, altered)
                ledger = qualified
        if compact(current):
            if not compact(record):
                # Replay the exact migration including every source position.
                # The live producer computes positions from the pinned files.
                sources = [(p["quotationText"], p.get("site"), p["address"][:16])
                           for _, p in passages(record)]
                reduced = author(record)
                if reviewed(reduced, ledger, sources) != record:
                    raise ValueError("Reading reduction lost a passage or source position")
                with TestCase().assertRaisesRegex(ValueError, "published position"):
                    reviewed(reduced, ledger, sources[1:])
                record = reduced
            # The source checker, splice and publication review independently
            # require a valid ledger join. Check all stored bytes here.
            local_edition(current, batches)
        else:
            join(current, batches)
        preserve(record, ledger, current, batches)
        record, ledger = current, batches
    print(f"Verified {sum(1 for _ in passages(record))} passage addresses and judgement histories")


def controls(record, ledger):
    rejects = TestCase().assertRaisesRegex
    appended = deepcopy(record)
    log = next(r["functorium"] for r in appended["readings"] if "functorium" in r)
    key = address(["functorium","2030-01-01"], None, "a new observation")
    log.append(dict(date="2030-01-01",entry=dict(address=key,quotationText="a new observation")))
    preserve(record, ledger, appended, ledger)
    log[-1]["entry"]["address"] = address(["functorium",len(log),"2030-01-01"], None, "a new observation")
    with rejects(ValueError, "stable content address"):
        preserve(record, ledger, appended, ledger)
    # A pending visit can be completed, even when it finds no law.
    pending = deepcopy(record)
    slot = next(f for r in pending["readings"] if "module" in r
                for f in r["module"]["functions"] if f[1] is None)
    slot[1] = []
    preserve(record, ledger, pending, ledger)
    with rejects(ValueError, "Edited or removed"):
        preserve(pending, ledger, record, ledger)
    changed = deepcopy(record)
    _, p = next(passages(changed))
    p["quotationText"] += " "
    with rejects(ValueError, "Review judgements"):
        join(changed, ledger)
    with rejects(ValueError, "Edited or removed"):
        preserve(record, ledger, changed, ledger)
    revised = deepcopy(ledger)
    latest = revised[0]["judgements"]
    latest[0]["statements"].pop()
    with rejects(ValueError, "Edited judgement"):
        preserve(record, ledger, record, revised)
    with rejects(ValueError, "unjudged"):
        join(record, [])
    with rejects(ValueError, "supersede"):
        join(record, ledger * 2)
    duplicate = deepcopy(record)
    duplicate["readings"].append(record["readings"][0])
    with rejects(ValueError, "Duplicate"):
        join(duplicate, ledger)
