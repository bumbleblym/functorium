"""Cold mobile load budgets shared by Playwright and installed Chrome."""
import argparse
from contextlib import ExitStack
import gzip
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from math import isfinite
import mimetypes
import os
from pathlib import Path
from queue import Queue
from threading import Event, Lock, Thread
from time import monotonic, sleep
from urllib.parse import urlsplit

from browser import chrome_session, open_windows, run_all
from browsers import BUDGETS, PLAYWRIGHT
from timing import measurements, require


# Probe data rendered by the view, never the static navigation shell.
VIEWS = {
    "Atlas": ("#atlas", "#vertices .chosen"),
    "Table": ("#slice=base", "#sliceContent tr[data-row] code"),
    "Orion": ("#orion=functor", "#nodes .node:not(.offstage)"),
    "Gemini": ("#gemini=1", "#gemini .contrast"),
    "Mondrian": ("#frontier=mondrian", ".mondrian .launchTitle p"),
    "Bifrost": ("#frontier=bifrost", ".bifrost .launchTitle p"),
    "Errata": ("#frontier=errata", ".errata article[data-finding] h2"),
}

# A single 1.6 Mbit/s downlink per phone. Charge every response body,
# including module preloads, across all concurrent HTTP connections.
RATE = 1_600_000 / 8
LATENCY = .060
BLOCK = 8192
LIMIT_BYTES = 615_000

# Cold profiles from the six hosted runs with the document import
# (39c9d9a through 2e3c3fc). Group similar costs in 50–100 ms steps
# near the faster observations. Never fit a limit to the run under test.
# WebKit's initial software paints differ substantially between views.
WEBKIT_POST_MS = dict(Atlas=700, Table=150, Orion=250, Gemini=200,
                       Mondrian=1000, Bifrost=750, Errata=450)
MARGIN_MS = 500
# Other transfers can fill the link while views.json waits. Its first
# byte costs at least two latencies (document and data) even on an idle
# phone. Bound it separately from time to visible content.
SHARED_MS = 700


def frontier(route):
    return route.startswith('#frontier=')


def profile(engine, name):
    # Navigation through receipt of views.json, then populated content
    # through its next refresh. The latter includes any remaining
    # Frontier transfers sharing the link.
    if frontier(VIEWS[name][0]):
        download, after = (2600, 150) if engine == 'firefox' else (2450, 400)
    else:
        download, after = 2200, 100
    return download, WEBKIT_POST_MS[name] if engine == 'webkit' else after


class Link:
    def __init__(self):
        self.lock = Lock()
        self.free = 0
        self.bytes = 0
        self.completed = set()

    def reserve(self, now, size):
        with self.lock:
            self.bytes += size
            self.free = max(self.free, now) + size / RATE
            return self.free


# Same-origin iframe so Chrome can run this without a Playwright install.
# Each frame has a fresh origin and browser context. Count from navigation,
# through the first refresh after populated content intersects the viewport.
DRIVER = """<!doctype html><link rel="icon" href="data:,">
<body style="margin:0"><script>
const [hash, selector]=VIEW
const report=data=>fetch('/report',{method:'POST',body:JSON.stringify(data)})
async function run(){
  await fetch('/start')
  const frame=document.createElement('iframe')
  frame.width=390
  frame.height=844
  frame.style.border='none'
  frame.src='/'+hash
  document.body.append(frame)
  const visible=node=>{
    const r=node.getBoundingClientRect()
    return node.textContent.trim() && r.width && r.height && r.bottom>0 && r.right>0 &&
      r.top<844 && r.left<390 && node.checkVisibility({opacityProperty:true,visibilityProperty:true})
  }
  const start=performance.now()
  let seen=0
  while(performance.now()-start<10000){
    await new Promise(requestAnimationFrame)
    const w=frame.contentWindow
    const ready=Array.from(w.document.querySelectorAll(selector)).some(visible)
    if(ready && seen){
      if(w.innerWidth!==390)throw Error('Expected phone width, got '+w.innerWidth)
      const elapsed=w.performance.now()
      const [shared]=w.performance.getEntriesByName(w.location.origin+'/views.json', 'resource')
      // Retire the measured page, including any running sky or cube.
      // Only one phone at a time should be painting its main content.
      const phases={elapsed,shared:shared.responseStart,download:shared.responseEnd,visible:seen}
      frame.remove()
      return report(phases)
    }
    seen=ready?w.performance.now():0
  }
  throw Error('Missing visible content: '+selector)
}
run().catch(error=>report({error:String(error)}))
</script>"""


class Phone(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    disable_nagle_algorithm = True

    def log_message(self, *args):
        pass

    def do_POST(self):
        data = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        link = self.server.link
        self.server.report.put((data, link.bytes, link.completed.copy()))
        self.send_response(204)
        self.end_headers()

    def do_GET(self):
        name = urlsplit(self.path).path.lstrip("/") or "index.html"
        if name == "start":
            self.server.ready.wait(30)
            sleep(self.server.delay)
            self.send_response(204)
            self.end_headers()
            return
        driver = name == "driver.html"
        if driver:
            body = self.server.driver
        elif name in self.server.files:
            body = self.server.files[name]
            sleep(LATENCY)
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", mimetypes.guess_type(name)[0] or "application/octet-stream")
        self.send_header("Content-Length", str(len(body)))
        if not driver:
            self.send_header("Content-Encoding", "gzip")
        self.end_headers()
        if driver:
            self.wfile.write(body)
            return
        for offset in range(0, len(body), BLOCK):
            chunk = body[offset:offset+BLOCK]
            at = self.server.link.reserve(monotonic(), len(chunk))
            sleep(max(0, at-monotonic()))
            self.wfile.write(chunk)
        self.server.link.completed.add(name)


def projection(route, delivered):
    assert ('frontier.json' in delivered) == frontier(route), (route, delivered)
    assert 'catalogue.json' not in delivered, 'Loaded full publication'
    return 'views.json' in delivered


def check(engine, name, elapsed, shared, size, delivered):
    # Reject a cached catalogue, a probe that stops at the shell and a
    # bypassed throttle. Bound payload growth even on a fast renderer.
    assert delivered, "Content reported before cold catalogue transfer"
    assert 0 < size <= LIMIT_BYTES, ("compressed bytes", size, LIMIT_BYTES)
    assert elapsed >= size/RATE*1000 - 2, ("missing network time", elapsed, size)
    assert isfinite(elapsed) and isfinite(shared) and shared > 0, (name, elapsed, shared)
    require(shared <= SHARED_MS, (name, "navigation to views.json first byte (ms)", shared, SHARED_MS))
    limit = sum(profile(engine, name)) + MARGIN_MS
    require(elapsed <= limit, (name, "navigation to content (ms)", elapsed, limit))


def check_report(engine, name, report, size, delivered):
    elapsed = report["elapsed"]
    check(engine, name, elapsed, report["shared"], size, delivered)
    # A quick transfer can hide a slow render inside the total budget.
    after = elapsed - report["download"]
    _, expected = profile(engine, name)
    limit = expected + MARGIN_MS
    require(after <= limit, (name, "views.json receipt to content (ms)", after, limit))


def schedule(engine):
    # Downloads can overlap on the independent links. A navigation
    # during another phone's first paint competes for the renderer,
    # delaying the shared request even if both paints are far apart.
    paints = []
    start = finish = 0
    for name in VIEWS:
        download, after = profile(engine, name)
        start = max(start, finish + max(MARGIN_MS, 600 - after) - download)
        # Keep the entire first-byte window clear of prior paints.
        # Ends are increasing, so a single pass handles overlaps.
        for paint, release in paints:
            if start < release and start + SHARED_MS > paint:
                start = release
        yield name, start / 1000
        finish = start + download + after
        paints.append((start + download, finish + MARGIN_MS))
        start += 500


def intervals(report):
    first, last, visible, end = (report[k] for k in ("shared", "download", "visible", "elapsed"))
    assert 0 < first <= last <= visible <= end, ("inconsistent load trace", report)
    return first, last-first, visible-last, end-visible


def timings(report):
    first, transfer, render, refresh = intervals(report)
    return (f"views.json first byte {first:.0f} ms, transfer {transfer:.0f} ms, "
            f"then visible in {render:.0f} ms, next refresh {refresh:.0f} ms")


def check_delays(engine, name, first_byte):
    download, after = profile(engine, name)

    def sample(transfer=0, render=0, first=0, failure=None):
        end = download + transfer + after + render
        trace = dict(shared=first_byte + first, download=download + transfer,
                     visible=end - 16, elapsed=end)
        timings(trace)
        try:
            check_report(engine, name, trace, 360_000, True)
        except AssertionError as error:
            if failure and failure in str(error):
                return
            raise
        assert failure is None, ("accepted delay", engine, name, trace, failure)

    sample()
    sample(render=MARGIN_MS)
    sample(transfer=MARGIN_MS + 1, failure="navigation to content")
    sample(transfer=-200, render=MARGIN_MS + 1, failure="receipt to content")
    sample(first=SHARED_MS-first_byte+1, failure="first byte")


def check_schedule(engine, visits):
    # Every view loads once. Independent downloads should overlap, but
    # another phone's navigation or paint must not delay a first paint.
    assert sorted(name for name, _ in visits) == sorted(VIEWS)
    starts, windows = [], []
    for name, seconds in sorted(visits, key=lambda v: v[1]):
        start = round(seconds * 1000)
        download, after = profile(engine, name)
        paint = start + download
        starts.append(start)
        windows.append((paint, paint + after + MARGIN_MS))
    assert starts[0] == 0 and len(set(starts)) == len(starts)
    assert any(t < paint for t, (paint, _) in zip(starts[1:], windows)), "serial downloads"
    for i,(paint, end) in enumerate(windows):
        for other, _ in windows[i+1:]:
            assert other >= end, (engine, "overlapping paints", end, other)
        for t in starts:
            assert t + SHARED_MS <= paint or t >= end, (engine, "navigation competing with paint", t, paint, end)


def controls():
    phases = dict(shared=147, download=2174, visible=2415, elapsed=2433)
    from itertools import accumulate
    assert list(accumulate(intervals(phases))) == list(phases.values())
    for key, value in dict(shared=0, download=120, visible=125, elapsed=2100).items():
        try:
            intervals({**phases, key:value})
        except AssertionError:
            continue
        raise AssertionError(("accepted out-of-order load trace", key))
    link = Link()
    first = link.reserve(0, BLOCK)
    assert link.reserve(0, BLOCK) == first*2
    assert link.bytes == 2*BLOCK
    assert projection('#atlas', {'views.json'})
    assert not projection('#atlas', set())
    for route, files in [('#atlas', {'views.json', 'frontier.json'}),
                         ('#frontier=mondrian', {'views.json'}),
                         ('#atlas', {'views.json', 'catalogue.json'})]:
        try:
            projection(route, files)
        except AssertionError:
            continue
        raise AssertionError(('accepted wrong projection', route, files))

    def reject(*sample):
        try:
            check(*sample)
        except AssertionError:
            return
        raise AssertionError(("accepted load regression", sample))

    assert WEBKIT_POST_MS.keys() == VIEWS.keys()
    first_byte = 2 * LATENCY * 1000
    for engine in BUDGETS:
        visits = list(schedule(engine))
        check_schedule(engine, visits)
        for bad in (visits[:-1], visits + visits[:1], [(name, 0) for name, _ in visits],
                    [(name, i*10) for i,(name,_) in enumerate(visits)]):
            try:
                check_schedule(engine, bad)
            except AssertionError:
                continue
            raise AssertionError(("accepted lost, competing or serial downloads", bad))
        for name in VIEWS:
            check_delays(engine, name, first_byte)
    check("webkit", "Mondrian", 3600, first_byte, 600_000, True)
    reject("webkit", "Mondrian", 3600, first_byte, LIMIT_BYTES + 1, True)
    reject("webkit", "Mondrian", 100, first_byte, 600_000, True)
    reject("webkit", "Mondrian", 200, first_byte, 5000, False)


def coverage(available, configured):
    # A green job for every configured engine could still omit one driver.
    assert available and set(configured) == set(available), (available, configured)
    assert all(BUDGETS[name] for name in available), "missing motion probe"


def check_drivers(pw):
    from playwright.sync_api import BrowserType
    available = {name for name, field in vars(type(pw)).items()
                 if isinstance(field, property) and isinstance(getattr(pw, name), BrowserType)}
    coverage(available, PLAYWRIGHT)
    for omitted in available:
        try:
            coverage(available, available - {omitted})
        except AssertionError:
            continue
        raise AssertionError(("accepted a missing browser", omitted))


def check_load(engine, chrome=None):
    controls()
    root = Path("dist")
    files = {f.relative_to(root).as_posix(): gzip.compress(f.read_bytes(), compresslevel=5, mtime=0)
             for f in root.rglob("*") if f.is_file()}
    ready = Event()
    with ExitStack() as stack:
        urls, phones = [], {}
        for name, delay in schedule(engine):
            target = VIEWS[name]
            phone = stack.enter_context(ThreadingHTTPServer(("127.0.0.1", 0), Phone))
            phone.link, phone.report = Link(), Queue()
            phone.driver = DRIVER.replace("VIEW", json.dumps(target)).encode()
            # Overlap downloads. Stagger parse and rendering to avoid
            # benchmarking competing views of the site on a single CPU.
            phone.files, phone.ready, phone.delay = files, ready, delay
            Thread(target=phone.serve_forever, args=(.05,), daemon=True).start()
            stack.callback(phone.shutdown)
            phones[name] = phone
            urls.append(f"http://127.0.0.1:{phone.server_port}/driver.html")
        if engine == "chrome":
            flags = [*chrome, "--window-size=500,1000"]
            session = stack.enter_context(chrome_session(flags, 45))
            open_windows(session, urls)
        else:
            from playwright.sync_api import sync_playwright
            pw = stack.enter_context(sync_playwright())
            check_drivers(pw)
            session = stack.enter_context(getattr(pw, engine).launch(executable_path=os.getenv(engine.upper())))
            for url in urls:
                page = session.new_page(viewport={"width": 500, "height": 1000})
                page.goto(url, wait_until="domcontentloaded")
        ready.set()
        deadline = monotonic() + 20

        def result(name):
            phone = phones[name]
            report, size, delivered = phone.report.get(timeout=max(0, deadline-monotonic()))
            assert "error" not in report, (name, report)
            elapsed = report["elapsed"]
            print(f"{engine} {name} mobile load {elapsed:.0f} ms, {size} compressed bytes, "
                  f"{timings(report)}", flush=True)
            check_report(engine, name, report, size, projection(VIEWS[name][0], delivered))

        with measurements():
            run_all(phones, result)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine", choices=BUDGETS)
    parser.add_argument("chrome", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    check_load(args.engine, args.chrome or ["google-chrome"])
