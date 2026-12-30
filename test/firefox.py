"""Real refreshes in Firefox at phone width, independently of the worker pool."""
from contextlib import nullcontext
from itertools import accumulate
from math import isclose
import os
from pathlib import Path
from statistics import mean
from tempfile import TemporaryDirectory

from browser import run_all
from mobile import TRACE, motion_samples, trip
from timing import measurements
from outliers import Outliers, verify
from performance import LAUNCH_DEADLINE_MS, enforce
from render import site, sync_playwright


def budget(name, trace, observations=None):
    if observations is None:
        observations = Outliers(strict=True)
    gaps = trace['gaps']
    for i, end in enumerate(accumulate(gaps)):
        observations.frame(name, gaps, i, 60)
        observations.watch(name, end-gaps[i]/2, gaps[i])
    enforce(name + ' p90', gaps, 25)
    enforce(name + ' mean', [mean(gaps)], 21)
    motion_samples(name, trace, {'launch': 60, 'pick': 5}.get(name, 14))
    if name == 'launch':
        enforce(name + ' elapsed', [sum(gaps)], LAUNCH_DEADLINE_MS)
    if name != 'pick':
        motion = trace['motion']
        assert trace['firstChange'] in (1, 2) and motion is not None and motion > 0, (name, trace)
        # A single late callback can also delay the first visible motion.
        # Match by timestamp because coincident callbacks share a gap.
        at = next((i for i, t in enumerate(accumulate(gaps)) if isclose(t, motion)), None)
        observations.once(name, 'movement', motion, 80, i=at)


def journey(launch, mode, read, *, report=print):
    def sample():
        # A confirmation must pay the same startup costs as the original.
        with (TemporaryDirectory() as mesa, TemporaryDirectory() as xdg,
              launch(env={**os.environ, 'MESA_SHADER_CACHE_DIR': mesa, 'XDG_CACHE_HOME': xdg}) as browser):
            actions = read(browser)
        observations = Outliers()
        run_all(actions, lambda name: budget(name, actions[name], observations))
        return observations

    verify('Firefox ' + mode, sample, report=report)


def controls():
    good = dict(gaps=[17]*29, poses=27, firstChange=1, motion=17)
    budget('open', good)
    for change in [dict(gaps=[17]*i+[61]+[17]*(28-i)) for i in (0,14,28)] + [
            dict(gaps=[33]*3+[17]*26), dict(gaps=[22]*29), dict(poses=1), dict(firstChange=3),
            dict(motion=0), dict(motion=81)]:
        try:
            budget('open', {**good, **change})
        except AssertionError:
            continue
        raise AssertionError(('Firefox accepted a stalled opening', change))

    budget('launch', dict(good, gaps=[17]*77, poses=76))
    try:
        budget('launch', dict(good, gaps=[17]*122, poses=121))
    except AssertionError:
        pass
    else:
        raise AssertionError('Firefox accepted a smooth but overlong launch')

    def check(visits, *, fails=False):
        caches = []

        def launch(*, env):
            paths = [Path(env[key]) for key in ('MESA_SHADER_CACHE_DIR', 'XDG_CACHE_HOME')]
            assert all(not any(p.iterdir()) for p in paths)
            caches.extend(paths)
            return nullcontext(len(caches)//2 - 1)

        try:
            journey(launch, 'control', lambda i: {'open': visits[i]}, report=lambda *a, **kw: None)
        except* AssertionError:
            if not fails:
                raise
        else:
            assert not fails, ('Firefox accepted a recurring or severe stall', visits)
        assert len(caches) == len(set(caches)) == 2*len(visits)
        assert all(not p.exists() for p in caches)

    late = dict(good, gaps=[81]+[17]*28, motion=81)
    check([good])
    # A pause below the old maximum should count even when it does
    # not move the p90, and even if it slips one frame on replay.
    def paused(i):
        return dict(good, gaps=[17]*i+[45]+[17]*(28-i))
    check([paused(4), good, good])
    check([paused(4), paused(5)], fails=True)
    check([paused(4), paused(6)], fails=True)
    check([late, good, good])
    check([late, good, late], fails=True)
    check([dict(good, gaps=[61]*2+[17]*27)], fails=True)
    check([dict(good, gaps=[17]*14+[120]+[17]*14)], fails=True)


def visit(browser, url, mode):
    # Firefox doesn't implement Playwright's is_mobile emulation. Keep
    # its own UA and run the responsive layout with real touch support.
    page = browser.new_page(viewport=dict(width=390, height=664), device_scale_factor=2,
                            has_touch=True, reduced_motion='no-preference')
    errors = []
    page.on('pageerror', lambda e: errors.append(str(e)))
    page.goto(url + '#frontier=' + mode)
    page.locator('.begin').wait_for()
    page.evaluate('document.fonts.ready')

    def sample(name, selector):
        trace = page.evaluate(TRACE, selector)
        gaps = trace['gaps']
        print(f"Firefox {mode} {name} frames={len(gaps)} poses={trace['poses']} "
              f"first={gaps[0]}ms peak={max(gaps)}ms mean={mean(gaps):.1f}ms "
              f"gaps={gaps}", flush=True)
        return trace

    actions = trip(sample, cold=False)
    assert not errors, errors
    assert page.locator('#destinations [aria-current=true]').get_attribute('data-stop') == '2'
    assert page.locator('.position').get_attribute('aria-expanded') == 'false'
    return actions


if __name__ == '__main__':
    controls()
    with site() as url, sync_playwright() as pw, measurements():
        run_all(('mondrian', 'bifrost'), lambda mode:
                journey(pw.firefox.launch, mode, lambda browser: visit(browser, url, mode)))
    print('Firefox motion budgets complete', flush=True)
