"""Phone-width Firefox WebRender draws and content thread CPU budgets."""
from contextlib import nullcontext
from datetime import datetime, timezone
from functools import cache
from itertools import accumulate
from math import isfinite
import os
from pathlib import Path
import re
from statistics import mean
from tempfile import TemporaryDirectory

from browser import run_all
from mobile import TRACE, trip
from timing import frame_target, measurements
from outliers import Outliers, verify
from performance import LAUNCH_DEADLINE_MS, deadline, frame_mean, frame_p90, frame_work, motion_samples
from webprocess import measure, page_thread
from display import intervals
from render import site, sync_playwright


# The headless compositor logs both scene updates and requests to draw.
# Count only RenderThread draws for this window, never callbacks or
# refresh notifications. These timestamps do not measure panel scanout.
DRAW = re.compile(r"D/RenderThread RenderThread::UpdateAndRender\(\) aWindowId (\d+) aRender 1$")


def draws(lines, start, elapsed):
    frames, windows = [], set()
    for line in lines:
        match = DRAW.search(line)
        if match:
            stamp = datetime.fromisoformat(line[:26]).replace(tzinfo=timezone.utc)
            offset = stamp.timestamp()*1000-start
            if 0 <= offset <= elapsed:
                windows.add(match[1])
                frames.append(offset)
    assert len(windows) == 1, ('missing or mixed Firefox windows', windows)
    return intervals(frames, elapsed)


def renderer_clock(log):
    # The Web Content process may descend through a forkserver. Use the
    # process that actually reports these draws.
    with log.open(errors="replace") as stream:
        parents = {m[1] for line in stream if DRAW.search(line)
                   and (m := re.search(r"\[Parent (\d+): Renderer\]", line))}
    assert len(parents) == 1, ("missing or mixed Firefox renderers", parents)
    clocks = []
    for task in Path("/proc", parents.pop(), "task").glob("*/comm"):
        try:
            if task.read_text().strip() == "Renderer":
                clocks.append(task.with_name("schedstat"))
        except (FileNotFoundError, ProcessLookupError):
            # Other threads can exit during discovery.
            continue
    assert len(clocks) == 1, ("expected one Firefox renderer thread", clocks)
    return clocks[0]


def budget(name, trace, observations=None):
    if observations is None:
        observations = Outliers(strict=True)
    native = name != 'pick'
    callbacks = trace['gaps']
    assert callbacks and all(isfinite(g) and g > 0 for g in callbacks), (name, 'bad callback trace')
    frame_work(name, trace['cpu'], len(callbacks))
    delivery = trace['display']
    assert len(delivery) >= 3 and abs(sum(delivery)-sum(callbacks)) < .001, (name, 'partial Firefox trace')
    minimum = {'launch': 60, 'pick': 5}.get(name, 14)
    motion_samples(name, trace["poses"], len(callbacks)-1, minimum, native=native)
    if native:
        assert trace['firstChange'] and (trace['motion'] or 0) > 0, (name, trace)
        frame_target(len(delivery)-1 >= minimum, (name, 'too few Firefox draws', len(delivery)-1, minimum))
    if name == 'launch':
        deadline(name + ' elapsed', sum(delivery), LAUNCH_DEADLINE_MS)
    clocks = {name+' draw': delivery}
    if not native:
        clocks[name+' callback'] = callbacks
    for label, gaps in clocks.items():
        for i, end in enumerate(accumulate(gaps)):
            observations.frame(label, gaps, i, 60)
            cruise = name != 'launch' and 2 <= i < len(gaps)-2
            observations.watch(label, end-gaps[i]/2, gaps[i], trigger=45 if native else 30,
                               confirm=30 if not native or cruise else 45)
        frame_p90(label, gaps, 25)
        frame_mean(label, gaps, 21)


def journey(launch, mode, read, *, report=print):
    def sample():
        # A confirmation must pay the same startup costs as the original.
        # Synchronous RenderThread logging runs inside every measured draw.
        # Keep its writes off the runner's disk and out of the cold caches.
        with (TemporaryDirectory() as mesa, TemporaryDirectory() as xdg,
              TemporaryDirectory(dir="/dev/shm") as logs,
              launch(env={**os.environ, 'MESA_SHADER_CACHE_DIR': mesa, 'XDG_CACHE_HOME': xdg,
                          'MOZ_LOG': 'sync,timestamp,RenderThread:5', 'MOZ_LOG_FILE': logs+'/draws'}) as browser):
            actions = read(browser, Path(logs)/'draws.moz_log')
        observations = Outliers()
        run_all(actions, lambda name: budget(name, actions[name], observations))
        return observations

    verify('Firefox ' + mode, sample, report=report)


def controls():
    def reject(call):
        try:
            call()
        except AssertionError:
            return
        raise AssertionError('Firefox accepted a missing draw or stalled frame')

    def record(t, window=1, render=1):
        return (f'1970-01-01 00:00:00.{t:03d}000 UTC - [Parent 1: Renderer]: '
                f'D/RenderThread RenderThread::UpdateAndRender() aWindowId {window} aRender {render}\n')
    lines = [record(1),record(17),record(23,render=0),record(81),record(114)]
    assert draws(lines, 3, 100)==[14,64,22]
    reject(lambda: draws(lines+[record(98,window=2)], 3, 100))
    reject(lambda: draws(lines[:3], 3, 100))
    with TemporaryDirectory() as tmp:
        log = Path(tmp) / 'draws'
        log.write_text(record(1) + record(2).replace("Parent 1", "Parent 2"))
        reject(lambda: renderer_clock(log))

    def trace(gaps):
        return dict(gaps=gaps, display=gaps, cpu=[2]*len(gaps),
                    poses=len(gaps)-1, firstChange=1, motion=17)

    good = trace([17]*29)
    late_callback = dict(good, gaps=[170]+[17]*19, cpu=[2]*20, poses=19, motion=170, firstChange=3)
    budget('open',late_callback)
    reject(lambda: budget('pick',late_callback))
    for i in (0,14,28):
        delayed = [17]*i+[61]+[17]*(28-i)
        reject(lambda: budget('open',dict(good,cpu=[2]*i+[30]+[2]*(28-i))))
        reject(lambda: budget('open',dict(good, display=delayed, gaps=[sum(delayed)/29]*29)))
    for bad in (trace([33]*3+[17]*26),trace([22]*29),dict(good,poses=1),
                dict(good,firstChange=None),dict(good,motion=0),dict(good,display=[17])):
        reject(lambda: budget('open',bad))
    reject(lambda: budget('open',trace([17]*14)))
    budget('launch',trace([17]*77))
    reject(lambda: budget('launch',trace([17]*122)))

    def check(visits, *, fails=False):
        caches = []

        def launch(*, env):
            paths = [Path(env[key]) for key in ('MESA_SHADER_CACHE_DIR', 'XDG_CACHE_HOME')]
            log = Path(env['MOZ_LOG_FILE']).parent
            assert log.parent == Path('/dev/shm') and log not in paths
            assert all(not any(p.iterdir()) for p in [*paths, log])
            caches.extend(paths)
            return nullcontext(len(caches)//2 - 1)

        try:
            journey(launch, 'control', lambda i, _: {'open': visits[i]}, report=lambda *a, **kw: None)
        except* AssertionError:
            if not fails:
                raise
        else:
            assert not fails, ('Firefox accepted a recurring or severe stall', visits)
        assert len(caches) == len(set(caches)) == 2*len(visits)
        assert all(not p.exists() for p in caches)

    late = trace([81]+[17]*28)
    check([late_callback])
    check([good])
    # A pause below the old maximum should count even when it does
    # not move the p90, and even if it slips one frame on replay.
    def paused(i):
        return trace([17]*i+[45]+[17]*(28-i))
    check([paused(4), good, good])
    check([paused(4), paused(5)], fails=True)
    check([paused(4), paused(6)], fails=True)
    check([late, good, good])
    check([late, good, late], fails=True)
    check([trace([61]*2+[17]*27)], fails=True)
    check([trace([17]*14+[120]+[17]*14)], fails=True)
    # A severe native stall on confirmation still rejects a cheap page.
    near = trace([17]*4+[31.8]+[17]*24)
    stalled = trace([17]*5+[125.6]+[16]*18)
    assert mean(stalled["display"]) < 21
    check([near, stalled], fails=True)


def visit(browser, url, mode, log):
    # Firefox doesn't implement Playwright's is_mobile emulation. Keep
    # its own UA and run the responsive layout with real touch support.
    page = browser.new_page(viewport=dict(width=390, height=664), device_scale_factor=2,
                            has_touch=True, reduced_motion='no-preference')
    errors = []
    page.on('pageerror', lambda e: errors.append(str(e)))
    page.goto(url + '#frontier=' + mode)
    page.locator('.begin').wait_for()
    page.evaluate('document.fonts.ready')

    thread = page_thread('Web Content')

    @cache
    def renderer():
        return renderer_clock(log)

    def sample(name, selector):
        def capture():
            trace = page.evaluate(TRACE, selector)
            if name != 'idle':
                with log.open(errors='replace') as stream:
                    trace['display'] = draws(stream, trace['start'], sum(trace['gaps']))
            return trace

        with (renderer().open() if name != 'idle' else nullcontext()) as clock:
            trace = measure(thread, capture, renderer=clock)
        gaps = trace['gaps']
        if name != 'idle':
            peak = max(range(len(trace['display'])), key=trace['display'].__getitem__)
            cpu, wait, work, delay = trace['drawCosts'][peak]
            print(f"Firefox {mode} {name} longest draw interval {trace['display'][peak]:.1f}ms "
                  f"page CPU/wait {cpu:.1f}/{wait:.1f}ms, renderer CPU/wait {work:.1f}/{delay:.1f}ms",
                  flush=True)
            print(f"Firefox {mode} {name} WebRender intervals ms {[round(g,1) for g in trace['display']]} "
                  f"peak CPU {max(trace['cpu']):.1f}ms, peak runnable wait {max(trace['wait']):.1f}ms", flush=True)
        print(f"Firefox {mode} {name} callbacks={len(gaps)} poses={trace['poses']} "
              f"first={gaps[0]}ms peak={max(gaps)}ms mean={mean(gaps):.1f}ms "
              f"movement_ms={trace['motion']} first_change={trace['firstChange']} gaps={gaps}", flush=True)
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
                journey(pw.firefox.launch, mode, lambda browser, log: visit(browser, url, mode, log)))
    print('Firefox motion budgets complete', flush=True)
