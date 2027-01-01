"""A reviewed source window and a fresh observation are distinct inputs."""
from hashlib import sha256
import json
from pathlib import Path


def digest(source, start, lines):
    # Include the lines on either side, including markup and adjacent
    # qualifications. Bound the window to the source file.
    body = source.split("\n")
    return sha256("\n".join(body[max(0, start-3):start+lines+1]).encode()).hexdigest()


class Audit:
    def __init__(self, baseline):
        self.baseline = baseline
        self.observed = {}
        self.awaiting = {}

    def flag(self, p, detail):
        self.awaiting[p["address"]] = str(detail)

    def inspect(self, p, source, path):
        key, line = p["address"], p["site"]["firstLine"]
        fingerprint = digest(source, line, 1+p["quotationText"].count("\n"))
        self.observed[key] = fingerprint
        if self.baseline.get(key) != fingerprint:
            self.flag(p, f"{path}:{line} changed or unreviewed source window")

    def report(self):
        for key, detail in sorted(self.awaiting.items()):
            print(f"::warning::Judgement {key} awaiting review — {detail}")
        print(json.dumps({"checked": len(self.observed), "awaitingReview": self.awaiting}, sort_keys=True))


def windows():
    return json.loads(Path(__file__).with_name("windows.json").read_text())
