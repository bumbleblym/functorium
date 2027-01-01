"""Lossless migration from transferred judgements to addressed excerpts."""
from copy import deepcopy
from record import passages


def migrate_reviews(record, batches, dates):
    texts = {p["address"]: p["quotationText"] for _, p in passages(record)}
    migrated = deepcopy(batches)
    for batch in migrated:
        for row in batch["judgements"]:
            key = row["passage"]
            row["recorded"] = dates[key]
            for statement in row["statements"]:
                if statement["kind"] != "assertion":
                    continue
                prop, credit = statement["contents"]
                if "review" in credit:
                    review = credit["review"]
                    raw = review.pop("raw")
                    review.pop("rendered")
                    review.pop("printed")
                    text = texts[key]
                    if not raw or text.count(raw) != 1:
                        raise ValueError(f"Missing or ambiguous excerpt at {key}")
                    review["excerpt"] = [text.index(raw), len(raw)]
                if "disposition" in credit:
                    law, extent, precision = prop["contents"]
                    head, = extent["contents"]
                    verdict = credit.pop("disposition")
                    if (prop["kind"] != "lawAt" or extent["kind"] != "heads"
                            or precision != "Strictly"
                            or credit != {"polarity": "Fails", "attitude": "States"}):
                        raise ValueError(f"Unexpected judgement on {key}")
                    statement.update(kind="coverage", contents={
                        "kind": "judges", "contents": [law, head, verdict]})
    return migrated
