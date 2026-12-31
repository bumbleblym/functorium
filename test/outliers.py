"""Detect isolated and recurring wall-clock misses for each measured action."""
from math import isfinite

from timing import frame_target, require

# A visible freeze blocks the hosted run, even once.
SEVERE_MS = 120
REFRESH_MS = 1000/60


class Outliers:
    def __init__(self, *, strict=False):
        self.strict = strict
        self.conclusive = False
        self.measured = set()
        self.misses = {}
        self.warnings = {}
        self.suspects = {}
        self.confirmations = {}

    def watch(self, action, midpoint, gap, *, trigger=30, confirm=30):
        # A shorter stall on another visit can confirm the original.
        # A near miss alone warrants one comparison, not two.
        if gap >= confirm:
            self.confirmations.setdefault(action, []).append(midpoint)
        if gap >= trigger:
            self.suspects.setdefault(action, []).append(midpoint)

    def warn(self, action, elapsed):
        self.warnings.setdefault(action, []).append(elapsed)

    def frame(self, name, gaps, i, limit, metric='worst gap'):
        gap = gaps[i]
        assert gap > 0, (name, metric, gap)
        self.once(name, metric, gap, limit, i=i)

    def once(self, name, metric, value, limit, *, i=None):
        assert isfinite(value) and value >= 0, (name, metric, value)
        self.measured.add(name)
        if value <= limit:
            return
        detail = f'{name} {metric} {value:.1f} ms exceeds {limit} ms'
        if value >= SEVERE_MS:
            self.conclusive = True
            require(False, detail)
            return
        if self.strict:
            frame_target(False, detail)
            return
        # One interval may cross both the general and the transition
        # limit. Count the interval once, retaining both diagnostics.
        key = i if i is not None else metric
        events = self.misses.setdefault(name, {})
        events.setdefault(key, []).append(detail)
        if len(events) == 2 and len(events[key]) == 1:
            self.conclusive = True
            frame_target(False, (name, 'multiple wall stalls', events))


def recurring(first, other):
    # Allow two lost refreshes of drift plus one for the midpoint.
    # Even two 17 ms callbacks exceed two ideal 60 Hz periods.
    return {key: [x for x in times if any(abs(x-y) <= 3*REFRESH_MS for y in other.get(key, []))]
            for key, times in first.items()}


def verify(label, sample):
    """Classify a suspect using at most three visits. No result clears a failure."""
    seen = set()
    late = {}
    earlier = []
    for visit in range(3):
        trace = sample()
        if visit == 0:
            expected = trace.measured
        else:
            assert trace.measured == expected, (label, 'unmatched actions', expected, trace.measured)
        # A severe freeze or multiple misses are already conclusive.
        # The rest of this visit still has to pass its hard checks.
        if trace.conclusive:
            return
        if trace.misses:
            print(label, 'wall misses on visit', visit + 1, trace.misses, flush=True)
        # Include new misses on confirmation visits. Report a second
        # miss on the same action even if the interval moved in time.
        repeated = seen.intersection(trace.misses)
        if repeated:
            frame_target(False, (label, 'recurring wall miss', sorted(repeated)))
            return
        seen.update(trace.misses)
        # Any two visits count, including a new phase first seen on
        # confirmation. Never match two gaps within a single trace.
        for prior in earlier:
            for first, second in ((prior, trace), (trace, prior)):
                common = recurring(first.suspects, second.confirmations)
                if any(common.values()):
                    frame_target(False, (label, 'recurring wall stall at offsets (ms)', common))
                    return
        earlier.append(trace)
        # Secondary warnings on the software rasterizer require all
        # three visits. Keep the first timestamp as the fixed anchor.
        late = trace.warnings if not visit else recurring(late, trace.warnings)
        if (not seen and not any(late.values()) and not any(v.suspects for v in earlier)
                and not (visit == 0 and trace.confirmations)):
            return
        if visit < 2:
            print(label, 'checking wall timing again', sorted(seen), late,
                   trace.suspects, trace.confirmations, flush=True)
    frame_target(not any(late.values()), (label, 'recurring wall stall at offsets (ms)', late))
