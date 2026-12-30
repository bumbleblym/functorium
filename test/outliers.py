"""Bound isolated wall-clock misses, independently for each measured action."""
from math import isfinite

from timing import require

# A visible freeze, even once. Never apply the exception to CPU work,
# navigation, aggregate budgets, missing measurements or motion itself.
SEVERE_MS = 120


class Outliers:
    def __init__(self, *, strict=False):
        self.strict = strict
        self.failed = False
        self.measured = set()
        self.misses = {}
        self.warnings = {}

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
        if self.strict:
            raise AssertionError(detail)
        if value >= SEVERE_MS:
            self.failed = True
            require(False, detail)
            return
        # One interval may cross both the general and the transition
        # limit. Count the interval once, retaining both diagnostics.
        key = i if i is not None else metric
        events = self.misses.setdefault(name, {})
        events.setdefault(key, []).append(detail)
        if len(events) > 1:
            self.failed = True
            require(False, (name, 'multiple wall stalls', events))


def recurring(first, other):
    # Compare with the original midpoint so successive shifts cannot drift.
    return {key: [x for x in times if any(abs(x-y) <= 1000/60 for y in other.get(key, []))]
            for key, times in first.items()}


def verify(label, sample, *, report=print):
    """Measure once. A peak exception needs two other clean observations."""
    seen = set()
    late = {}
    for visit in range(3):
        trace = sample()
        if visit == 0:
            expected = trace.measured
        else:
            assert trace.measured == expected, (label, 'unmatched actions', expected, trace.measured)
        # A conclusive timing failure needs no more visits. In diagnostic
        # mode the sample still ran every structural check before returning.
        if trace.failed:
            return
        if trace.misses:
            report(label, 'wall misses on visit', visit + 1, trace.misses, flush=True)
        # Include new misses on confirmation visits. The same action
        # missing twice fails even if the slow interval moved in time.
        repeated = seen.intersection(trace.misses)
        if repeated:
            require(False, (label, 'recurring wall miss', sorted(repeated)))
            return
        seen.update(trace.misses)
        if visit == 0:
            late = trace.warnings
        else:
            late = recurring(late, trace.warnings)
        if not seen and not any(late.values()):
            return
        if visit < 2:
            report(label, 'checking wall timing again', sorted(seen), late, flush=True)
    require(not any(late.values()), (label, 'recurring wall stall (ms)', late))


def controls():
    def exercise(*visits):
        stream = iter(visits)

        def sample():
            obs = Outliers()
            for action, gaps in next(stream).items():
                for i in range(len(gaps)):
                    obs.frame(action, gaps, i, 80)
            return obs

        verify('control', sample, report=lambda *a, **kw: None)
        if list(stream):
            raise RuntimeError('unused confirmation')

    clean = dict(open=[17, 17, 17])
    one = dict(open=[81, 17, 17])
    other = dict(open=[17, 17, 82])
    exercise(clean)
    exercise(one, clean, clean)
    paired = dict(one, pick=[17])
    replay = dict(clean, pick=[88])
    exercise(paired, replay, dict(clean, pick=[17]))
    for visits in [(one, other), (one, clean, one), (one, {}, clean), (paired, replay, replay),
                   (dict(open=[81, 81]),), (dict(open=[120]),), (one, dict(pick=[120]))]:
        try:
            exercise(*visits)
        except AssertionError:
            continue
        else:
            raise AssertionError(('accepted recurring or severe stall', visits))
