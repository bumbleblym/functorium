"""Stable passage addresses and the one-time split of the inline reading."""
from copy import deepcopy
from hashlib import sha256
import json


def locations(reading):
    """A slot's subject is independent of its neighbours and their order."""
    if "functorium" in reading:
        for row in reading["functorium"]:
            yield ["functorium", row["date"]], [row["entry"]]
    elif "document" in reading:
        d = reading["document"]
        for where, ps in d["entries"]:
            yield [d["pin"], d["documentId"], where], ps
    else:
        m = reading["module"]
        home = [reading["package"], reading["version"], m["name"]]
        yield home + ["header"], m["header"]
        for kind in ("sections", "instances", "functions"):
            for subject, ps in m[kind]:
                yield home + [kind, subject], ps
        for cls in m["classes"]:
            who = home + ["class", cls["name"]]
            yield who, cls["doc"]
            for name, ps in cls["methods"]:
                yield who + [name], ps
        for name, docs, methods in m["additional"]:
            who = home + ["additional", name]
            yield who, docs
            for method, ps in methods:
                yield who + [method], ps


def address(slot, site, window):
    coordinates = json.dumps([slot, site], sort_keys=True, ensure_ascii=False, separators=(",", ":"))
    return sha256((coordinates + "\0" + window).encode()).hexdigest()


def passages(record):
    for reading in record["readings"] + record["archive"]:
        for slot, ps in locations(reading):
            for p in ps or ():
                yield slot, p


def migrate(inline, versions, review):
    """Move every disposition, including references and coverage, without parsing prose."""
    record = deepcopy(inline)
    record["archive"] = []
    decisions = []

    def pin(value):
        if isinstance(value, dict):
            if value.get("kind") in ("moduleSource", "releaseFile", "release"):
                args = value["contents"]
                args.insert(1, versions[args[0]])
            for part in value.values():
                pin(part)
        elif isinstance(value, list):
            for part in value:
                pin(part)

    pin(record)
    for r in record["readings"]:
        if "module" in r:
            r["version"] = versions[r["package"]]
    # Only the first split allocated local keys with a sequence number.
    # Replay its allocation exactly once. Later links store the resulting
    # address, and new addresses are independent of their neighbours.
    ordinal = 0
    for slot, p in passages(record):
        if slot[0] == "functorium":
            ordinal += 1
            slot = [slot[0], ordinal, slot[1]]
        key = address(slot, p.get("site"), p["quotationText"])
        p["address"] = key
        statements = [{"kind": tag, "contents": value}
                      for field, tag in KINDS.items() for value in p.pop(field)]
        decisions.append({"passage": key, "statements": statements})
    return record, [dict(review, judgements=decisions)]


KINDS = {"attributions": "assertion", "references": "reference", "notes": "coverage"}


def join(record, ledger):
    """Independent inverse for migration and provenance checks, never a writer."""
    result = deepcopy(record)
    current = {}
    for batch in ledger:
        for row in batch["judgements"]:
            key = row["passage"]
            if row.get("supersedes") != current.get(key, (None,))[0]:
                raise ValueError(f"Judgement does not supersede the current revision for {key}")
            current[key] = (row.get("supersedes", 0) + 1, row["statements"])
    for slot, p in passages(result):
        key = p.pop("address")
        # Local log keys are checked at allocation and then frozen by
        # preserve(). They are never recomputed from today's log order.
        if slot[0] != "functorium" and address(slot, p.get("site"), p["quotationText"]) != key:
            raise ValueError(f"Changed window at {slot}. Review judgements for {key}")
        if key not in current:
            raise ValueError(f"Duplicate or unjudged passage at {slot}: {key}")
        _, statements = current.pop(key)
        for field, tag in KINDS.items():
            p[field] = [s["contents"] for s in statements if s["kind"] == tag]
        if not statements or sum(len(p[f]) for f in KINDS) != len(statements):
            raise ValueError(f"Lost statement at {slot}")
    if current:
        raise ValueError(f"Orphan judgements: {list(current)}")
    return result


def author(record):
    """Lossless input to location. Strip only the two computed fields."""
    raw = deepcopy(record)
    for _, p in passages(raw):
        p.pop("address")
        if "site" in p:
            p["site"].pop("firstLine")
            if not p["site"]:
                del p["site"]
    return raw


def locate(slot, p, candidates, reviewed):
    """Match literal occurrences, including identical words at different sites."""
    site = p.get("site", {})
    if "address" in p or "firstLine" in site:
        raise ValueError(f"Stored passage coordinates at {slot}")
    hits = {}
    for source, start, body in candidates:
        quote = p["quotationText"]
        if not quote.strip():
            raise ValueError(f"Blank passage at {slot}")
        offset = body.find(quote)
        while offset != -1:
            line = start + body.count("\n", 0, offset)
            at = dict(site, firstLine=line)
            hits[source, line] = (address(slot, at, quote), at, source)
            offset = body.find(quote, offset + 1)
    choices = list(hits.values())
    if len(choices) > 1:
        accepted = [h for h in choices if h[0] in reviewed]
        if len(accepted) != 1:
            raise ValueError(f"Ambiguous quotation at {slot}: {list(hits)}")
        choices = accepted
    if not choices:
        raise ValueError(f"Missing quotation at {slot}: {p['quotationText']!r}")
    (p["address"], p["site"], source), = choices
    return source


def local(record, ledger):
    # Preserve the original sequence-based allocation only for inherited
    # receipts. Later entries are independent of their log position.
    inherited = {j["passage"] for b in ledger for j in b["judgements"]
                 if j.get("recorded", {}).get("kind") == "repository"}
    for reading in record["readings"]:
        for i, row in enumerate(reading.get("functorium", []), 1):
            p = row["entry"]
            if "address" in p or "site" in p:
                raise ValueError("Stored coordinates on a local observation")
            day, text = row["date"], p["quotationText"]
            legacy = address(["functorium", i, day], None, text)
            p["address"] = legacy if legacy in inherited else address(["functorium", day], None, text)


def compact(record):
    return "address" not in next(p for _, p in passages(record))


def reviewed(record, ledger, rows):
    """Reconstruct a review from the verified publication, without a GHC build.

    Published positions are candidates only. Each must reproduce the exact
    subject + site + text identity in the signed ledger and its abbreviation.
    """
    if not compact(record):
        return record
    result = deepcopy(record)
    local(result, ledger)
    by_text = {}
    for quote, at, key in rows:
        if at:
            by_text.setdefault(quote, []).append((at, key))
    for slot, p in passages(result):
        if slot[0] == "functorium":
            continue
        candidates = {}
        for at, short in by_text.get(p["quotationText"], []):
            if at.get("via") != p.get("site", {}).get("via"):
                continue
            key = address(slot, at, p["quotationText"])
            if key[:16] == short:
                candidates[key] = at
        if len(candidates) != 1:
            raise ValueError(f"Missing or ambiguous published position at {slot}")
        (p["address"], p["site"]), = candidates.items()
    join(result, ledger)
    if author(result) != record:
        raise ValueError("Projection changed the authored record")
    return result


if __name__ == "__main__":
    import sys
    print(json.dumps(reviewed(*json.load(sys.stdin)), ensure_ascii=False))
