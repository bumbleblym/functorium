"""Cold mobile load budgets shared by Playwright and installed Chrome."""
import argparse
from contextlib import ExitStack
import gzip
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import mimetypes
import os
from pathlib import Path
from queue import Queue
from threading import Event, Lock, Thread
from time import monotonic, sleep
from urllib.parse import urlsplit

from browser import chrome_session, open_windows, run_all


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
LIMIT_MS = 4200
LIMIT_BYTES = 615_000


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
  let seen=false
  while(performance.now()-start<10000){
    await new Promise(requestAnimationFrame)
    const w=frame.contentWindow
    const ready=Array.from(w.document.querySelectorAll(selector)).some(visible)
    if(ready && seen){
      if(w.innerWidth!==390)throw Error('Expected phone width, got '+w.innerWidth)
      return report({elapsed:w.performance.now()})
    }
    seen=ready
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
    frontier = route.startswith('#frontier=')
    assert ('frontier.json' in delivered) == frontier, (route, delivered)
    assert 'catalogue.json' not in delivered, 'Loaded full publication'
    return 'views.json' in delivered


def check(elapsed, size, delivered):
    # Reject a cached catalogue, a probe that stops at the shell and a
    # bypassed throttle. Bound payload growth even on a fast renderer.
    assert delivered, "Content reported before cold catalogue transfer"
    assert 0 < size <= LIMIT_BYTES, ("compressed bytes", size, LIMIT_BYTES)
    assert elapsed >= size/RATE*1000 - 2, ("missing network time", elapsed, size)
    assert elapsed <= LIMIT_MS, ("navigation to content (ms)", elapsed, LIMIT_MS)


def controls():
    link = Link()
    first = link.reserve(0, BLOCK)
    assert link.reserve(0, BLOCK) == first*2
    assert link.bytes == 2*BLOCK
    check(3600, 600_000, True)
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
    for sample in [(3600, LIMIT_BYTES+1, True), (LIMIT_MS+1, 600_000, True),
                   (100, 600_000, True), (100, 5000, False)]:
        try:
            check(*sample)
        except AssertionError:
            continue
        raise AssertionError(("accepted load regression", sample))


def check_load(engine, chrome=None):
    controls()
    root = Path("dist")
    files = {f.relative_to(root).as_posix(): gzip.compress(f.read_bytes(), compresslevel=5, mtime=0)
             for f in root.rglob("*") if f.is_file()}
    ready = Event()
    with ExitStack() as stack:
        urls, phones = [], {}
        for i, (name, target) in enumerate(VIEWS.items()):
            phone = stack.enter_context(ThreadingHTTPServer(("127.0.0.1", 0), Phone))
            phone.link, phone.report = Link(), Queue()
            phone.driver = DRIVER.replace("VIEW", json.dumps(target)).encode()
            # Overlap downloads. Stagger parse and rendering to avoid
            # benchmarking competing views of the site on a single CPU.
            phone.files, phone.ready, phone.delay = files, ready, i*.5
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
            print(f"{engine} {name} mobile load {elapsed:.0f} ms, {size} compressed bytes", flush=True)
            check(elapsed, size, projection(VIEWS[name][0], delivered))

        run_all(phones, result)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine", choices=["chromium", "firefox", "webkit", "chrome"])
    parser.add_argument("chrome", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    check_load(args.engine, args.chrome or ["google-chrome"])
