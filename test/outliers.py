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


def verify(label, sample, *, report=print):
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
            report(label, 'wall misses on visit', visit + 1, trace.misses, flush=True)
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
            report(label, 'checking wall timing again', sorted(seen), late,
                   trace.suspects, trace.confirmations, flush=True)
    frame_target(not any(late.values()), (label, 'recurring wall stall at offsets (ms)', late))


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

    # A long frame can move the next sample by a refresh. Count only
    # independent visits and compare like actions, not neighbouring phases.
    def delays(*visits, fails=False):
        calls = []
        def sample():
            obs = Outliers()
            for key, times in visits[len(calls)].items():
                for at in times:
                    obs.watch(key, at, 45, trigger=30, confirm=30)
            calls.append(obs)
            return obs
        try:
            verify("phase control", sample, report=lambda *a, **kw: None)
        except AssertionError:
            if not fails:
                raise
        else:
            assert not fails, ('missed recurring slow frame', visits)
        assert len(calls)==len(visits)

    first = {'open':[80]}
    shifted = {'open':[103]}
    delays(first, shifted, fails=True)
    delays(first, {'open':[114]}, fails=True)
    delays(first, {'open':[124]}, fails=True)
    delays(first, {}, shifted, fails=True)
    delays(first, {'open':[160]}, {'open':[179]}, fails=True)
    delays(first, {'close':[80]}, {'open':[160]})
    delays({'open':[80,91]}, {}, {})
