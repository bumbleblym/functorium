"""Earliest first-parent attestation of each inherited decision.

History can attest that the complete judgement already existed. It does
not identify the reader with Git's author or the observation's designer.
"""
import json
from datetime import datetime, timezone

from record_history import RECORD, release_versions
from record import migrate, passages


def provenance(history):
    earliest = {}
    for revision, stamp, snapshots in history:
        for address, identity in snapshots:
            earliest.setdefault(identity, {"kind": "repository", "contents": [revision, stamp]})
    return {address: earliest[identity] for address, identity in snapshots}


def dates(git, source, record):
    versions = release_versions(record)

    def historical():
        entries = git("log", "--first-parent", "--reverse", "--format=%H %ct",
                      source, "--", RECORD)
        for line in entries.splitlines():
            rev, seconds = line.split()
            raw = git("show", rev + ":" + RECORD)
            if '"attributions"' not in raw:
                # Earlier readings did not yet make these signed claims.
                continue
            old = json.loads(raw)
            for reading in old["readings"]:
                if "functorium" in reading:
                    # Before observation dates the same judgements were
                    # attached directly to the passages in the local log.
                    reading["functorium"] = [
                        row if "entry" in row else {"date": None, "entry": row}
                        for row in reading["functorium"]]
            windows, (batch,) = migrate(old, versions, {})
            identities = []
            for (slot, p), j in zip(passages(windows), batch["judgements"], strict=True):
                # Local chronology, numbering and design basis are not the
                # judgement. Require all statements, words and subject.
                if slot[0] == "functorium":
                    slot = ["functorium"]
                identity = json.dumps([slot, p.get("site"), p["quotationText"], j["statements"]],
                                      ensure_ascii=False, sort_keys=True)
                identities.append((p["address"], identity))
            when = datetime.fromtimestamp(int(seconds), timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
            yield rev, when, identities

    # Same quotation and a revised decision must give the new date.
    sample = provenance([("a", "earlier", [(1, "same"), (2, "before")]),
                         ("b", "later", [(3, "same"), (2, "after")])])
    if sample[3]["contents"] != ["a", "earlier"] or sample[2]["contents"] != ["b", "later"]:
        raise ValueError("Lost first attestation or dated a revised judgement by its predecessor")
    return provenance(historical())
