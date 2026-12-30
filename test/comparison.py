"""Compare only marginal WebKit callback misses on the same host."""
from statistics import mean

from outliers import Outliers, REFRESH_MS, SEVERE_MS
from performance import frame_work


class Visit(Outliers):
    """One phone-density visit. Only callbacks can be referred for comparison."""

    def __init__(self, stage, mode):
        super().__init__()
        self.journey = (stage, mode)
        self.data = {}
        self.slow = set()
        self.pace = None

    def rate(self, gaps):
        # Bound marginal misses at 25 callbacks per second. Keep
        # the independent 30 Hz submission and movement floors absolute.
        if mean(gaps) > 40:
            return False
        self.pace = mean(gaps)
        return True

    def pending(self):
        return self.pace is not None or self.slow

    def compare(self, main, *, report=print):
        # Pair visits in their original order. A single slow reference
        # frame cannot excuse two different gaps in the candidate.
        if self.pace is not None:
            baseline = mean(main['launch']['gaps'])
            report(self.journey, 'mean callback ms candidate/main', self.pace, baseline, flush=True)
            assert self.pace <= baseline, ('slower launch', self.journey, self.pace, baseline)
        for action in sorted({name for name, _ in self.slow}):
            available = intervals(main[action])
            for _, at in sorted(pair for pair in self.slow if pair[0] == action):
                gap = intervals(self.data[action])[at]
                phase = segment(action, self.data[action], at)
                matches = [t for t in available if abs(at-t) <= 3*REFRESH_MS and available[t] >= gap
                           and segment(action, main[action], t) == phase]
                assert matches, ('unmatched callback delay', self.journey, action, at, gap, available)
                t = min(matches, key=lambda t: abs(at-t))
                report(self.journey, action, 'callback ms candidate/main', (at, gap), (t, available.pop(t)), flush=True)


def segment(action, trace, at):
    if action == 'launch':
        return 'launch'
    gaps = trace['gaps']
    if at < sum(gaps[:2]):
        return 'start'
    if at >= sum(gaps[:-2]):
        return 'handoff'
    return 'cruise'


def intervals(trace):
    start = 0
    result = {}
    for gap in trace['gaps']:
        result[start+gap/2] = gap
        start += gap
    return result


def defer(action, matches):
    # No display, consecutive-gap, press, pick, low-density, peak or CPU
    # check can enter this path. A 60 ms callback always stays absolute.
    if action not in ('launch', 'open', 'reopen', 'confirm', 'cancel'):
        return False
    if not all(isinstance(v, Visit) and 30 <= intervals(v.data[action])[at] < 60
               for v, at in matches):
        return False
    for v, at in matches:
        v.slow.add((action, at))
    return True


def reference(action, data):
    # Refuse a broken comparison clock or a suspended reference page.
    gaps = data['gaps']
    frame_work(action, data['cpu'], len(gaps))
    assert data['poses'] >= 2 and data['motion'] is not None, ('stationary reference', action)
    assert min(gaps) > 0 and max(gaps + data['display']) < SEVERE_MS, ('invalid reference', action)
    assert abs(sum(data['display']) - sum(gaps)) < .001, ('partial reference', action)


def controls():
    def reject(call):
        try:
            call()
        except AssertionError:
            return
        raise AssertionError('accepted an unsubstantiated same-runner comparison')

    def trip(gap):
        v = Visit('cold', 'mondrian')
        v.data['launch'] = dict(gaps=[17, gap, 17, 17], display=[17,gap,17,17],
                                cpu=[1]*4, poses=3, motion=17)
        return v

    sample = trip(49)
    assert sample.rate([37]*36)
    quiet = lambda *a, **kw: None
    reject(lambda: sample.compare(trip(17).data, report=quiet))
    sample.compare({'launch':dict(gaps=[38]*34)}, report=quiet)
    assert not trip(49).rate([41]*32)
    a, b = trip(45), trip(48)
    assert defer('launch', [(a, 39.5), (b, 41)])
    assert a.pending() and b.pending()
    assert not defer('launch display', [(a, 39.5), (b, 41)])
    assert not defer('launch', [(a, 39.5), (trip(60), 47)])
    assert not defer('launch', [(a, 39.5), (Outliers(), 41)])
    b.compare(trip(49).data, report=quiet)
    reject(lambda: b.compare(trip(47).data, report=quiet))
    reject(lambda: b.compare({'launch':dict(gaps=[17]*6+[49])}, report=quiet))
    # A slow third callback on main cannot clear the candidate's tap,
    # even with both midpoints inside the three-refresh drift window.
    tap = Visit('cold', 'bifrost')
    tap.data['open'] = dict(gaps=[49,17,17,17,17])
    tap.slow.add(('open',24.5))
    tap.compare(dict(open=dict(gaps=[50,17,17,17,17])), report=quiet)
    reject(lambda: tap.compare(dict(open=dict(gaps=[17,17,50,17,17])), report=quiet))
    ref = a.data['launch']
    reference('launch', ref)
    for changes in (dict(cpu=[31]*4), dict(poses=1), dict(display=[17]*4), dict(gaps=[120])):
        reject(lambda: reference('launch', dict(ref, **changes)))
