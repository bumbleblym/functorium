"""Correlate Linux WebKit callback gaps with the page thread's CPU clock."""
from bisect import bisect_left
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
from threading import Event
from time import time_ns, sleep


def page_thread():
    # This budget owns one Playwright driver, one WPE browser and one
    # page. Never sample a sibling test or a system-wide CPU counter.
    pages = []
    for path in Path("/proc").glob("[0-9]*"):
        try:
            if (path / "comm").read_text().strip() == "WPEWebProcess":
                parent = path
                while parent.name not in ("0", "1"):
                    pid = parent.joinpath("stat").read_text().rsplit(") ", 1)[1].split()[1]
                    if int(pid) == os.getpid():
                        pages.append(path)
                        break
                    parent = Path("/proc") / pid
        except (FileNotFoundError, ProcessLookupError, PermissionError):
            continue
    assert len(pages) == 1, ("expected one Linux WebKit content process", pages)
    return pages[0] / "schedstat"


def costs(samples, start, gaps):
    # Interpolate the two cumulative clocks at the same frame boundaries.
    # Include the first interval (the click) and the last (the handoff).
    times = [s[0] for s in samples]
    assert times[0] <= start < start+sum(gaps) <= times[-1], (times[0], start, sum(gaps), times[-1])

    def clocks(t):
        i = max(1, bisect_left(times, t))
        left, right = samples[i-1], samples[i]
        f = (t-left[0])/(right[0]-left[0])
        return [a+(b-a)*f for a,b in zip(left[1:],right[1:])]

    previous = clocks(start)
    for gap in gaps:
        start += gap
        current = clocks(start)
        yield tuple(y-x for x,y in zip(previous,current))
        previous = current


def measure(path, action):
    # Poll outside the page. A per-refresh Playwright round trip would
    # itself become part of the foreground rendering workload.
    done, ready = Event(), Event()
    samples = []
    end = 0

    def sample():
        with path.open() as clock:
            while True:
                # Take a final reading *after* the response. A busy
                # sampler may have missed the last one or two ticks.
                finished = done.is_set()
                clock.seek(0)
                cpu, wait, _ = map(int, clock.read().split())
                samples.append((time_ns()/1e6, cpu/1e6, wait/1e6))
                ready.set()
                if finished:
                    if samples[-1][0] >= end:
                        break
                    # Date.now and performance.now round independently.
                    assert end-samples[-1][0] < 4, "WebKit and host clocks diverged"
                    sleep(.001)
                else:
                    done.wait(.001)

    with ThreadPoolExecutor(1) as pool:
        worker = pool.submit(sample)
        try:
            assert ready.wait(2), "Web process sampler did not start"
            trace = action()
            end = trace["start"] + sum(trace["gaps"])
        finally:
            done.set()
            worker.result()
    rows = list(costs(samples, trace["start"], trace["gaps"]))
    cpu, wait = zip(*rows)
    assert max(cpu)>0 and min(cpu)>=0 and min(wait)>=0, ("bad Web process samples", rows)
    return dict(trace, cpu=cpu, wait=wait)
