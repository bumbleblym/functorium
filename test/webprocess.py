"""Correlate Linux browser callback gaps with the page thread's CPU clock."""
from bisect import bisect_left
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
from threading import Event
from time import time_ns, sleep


def page_thread(process="WPEWebProcess"):
    # This budget owns one Playwright driver, one browser and one
    # page. Only this page thread contributes to its CPU budget.
    pages = []
    for path in Path("/proc").glob("[0-9]*"):
        try:
            if (path / "comm").read_text().strip() == process:
                parent = path
                while parent.name not in ("0", "1"):
                    pid = parent.joinpath("stat").read_text().rsplit(") ", 1)[1].split()[1]
                    if int(pid) == os.getpid():
                        pages.append(path)
                        break
                    parent = Path("/proc") / pid
        except (FileNotFoundError, ProcessLookupError, PermissionError):
            continue
    assert len(pages) == 1, ("expected one Linux browser content process", process, pages)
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


def accounting(process, machine, hz):
    # comm may itself contain spaces and parentheses. utime and stime
    # are fields 14 and 15, aggregated across the web process's threads.
    fields = process.rsplit(")", 1)[1].split()
    cpu = int(fields[11]) + int(fields[12])
    # Field 8 of the aggregate CPU counters is guest time lost to the
    # hypervisor, summed over all virtual CPUs, including unrelated work.
    steal = int(machine.split()[8])
    return cpu * 1000 / hz, steal * 1000 / hz


def native_costs(trace, samples, totals):
    # Keep the page thread's precise scheduler clocks separate from the
    # whole-process counters, which include parallel raster work.
    start, gaps = trace["start"], trace["display"]
    return list(zip(costs(samples, start, gaps), costs(totals, start, gaps), strict=True))


def measure(path, action, *, renderer=None, delivery=None):
    # Poll outside the page. A per-refresh Playwright round trip would
    # itself become part of the foreground rendering workload.
    done, ready = Event(), Event()
    samples, totals = [], []
    hz = os.sysconf("SC_CLK_TCK")
    end = 0

    def sample():
        with path.open() as clock, path.with_name("stat").open() as process, open("/proc/stat") as machine:
            while True:
                # Take a final reading *after* the response. A busy
                # sampler may have missed the last one or two ticks.
                finished = done.is_set()
                clock.seek(0)
                cpu, wait, _ = map(int, clock.read().split())
                reading = (time_ns()/1e6, cpu/1e6, wait/1e6)
                if renderer is not None:
                    renderer.seek(0)
                    work, delay, _ = map(int, renderer.read().split())
                    reading += (work/1e6, delay/1e6)
                samples.append(reading)
                # Keep the precise page clocks separate from these
                # coarser diagnostics. Never subtract either from a gap.
                if finished or not totals or samples[-1][0] - totals[-1][0] >= 5:
                    process.seek(0)
                    machine.seek(0)
                    totals.append((samples[-1][0], *accounting(process.read(), machine.readline(), hz)))
                ready.set()
                if finished:
                    if samples[-1][0] >= end:
                        break
                    # Date.now and performance.now round independently.
                    assert end-samples[-1][0] < 4, "Page and host clocks diverged"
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
    cpu, wait, *_ = zip(*costs(samples, trace["start"], trace["gaps"]))
    if renderer is not None:
        # Native draws and page callbacks need not share frame boundaries.
        trace["drawCosts"] = list(costs(samples, trace["start"], trace["display"]))
    assert max(cpu)>0 and min(cpu)>=0 and min(wait)>=0, ("bad Web process samples", cpu, wait)
    work, steal = zip(*costs(totals, trace["start"], trace["gaps"]))
    trace.update(cpu=cpu, wait=wait, work=work, steal=steal)
    if delivery is not None:
        # Decode only after sampling stops. Reading the trace must never
        # compete with the browser during a measured interval.
        trace["display"] = delivery(trace)
        trace["nativeCosts"] = native_costs(trace, samples, totals)
    return trace
