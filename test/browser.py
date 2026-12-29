"""Run the responsive UI checks against dist/ with a local Chrome or Chromium."""

import argparse
from concurrent.futures import ProcessPoolExecutor
from contextlib import ExitStack, contextmanager
import errno
import faulthandler
import functools
import json
import os
import sys
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from queue import Empty, Queue
import re
import shutil
import subprocess
import tempfile
import threading
import time
import traceback
from urllib.parse import urlencode, urlsplit

from browsers import BUDGETS


class Handler(SimpleHTTPRequestHandler):
    # Reuse connections for the page and its module graph.
    protocol_version = "HTTP/1.1"
    disable_nagle_algorithm = True

    def translate_path(self, path):
        # Serve the harness alongside the read-only Pages archive.
        if urlsplit(path).path == "/__test.html":
            return str(Path(__file__).with_name("browser.html").resolve())
        return super().translate_path(path)

    def do_POST(self):
        if self.path != "/__result":
            self.send_error(404)
            return
        report = self.rfile.read(int(self.headers["Content-Length"])).decode()
        self.send_response(204)
        self.end_headers()
        self.server.reports.put(report)


@contextmanager
def browser_directory():
    # Chrome children can still be replacing a profile file after exit.
    # Depending on the platform, the directory gains a file or an
    # enumerated temporary name disappears before rmtree unlinks it.
    tmp = tempfile.mkdtemp()
    try:
        yield tmp
    finally:
        for attempt in range(6):
            try:
                shutil.rmtree(tmp)
                break
            except OSError as exc:
                if exc.errno == errno.ENOENT and not Path(tmp).exists():
                    break
                if exc.errno not in (errno.ENOENT, errno.ENOTEMPTY, errno.EEXIST) or attempt == 5:
                    raise
                time.sleep(0.1 * (attempt + 1))


def viewport(value):
    if not re.fullmatch(r"[1-9][0-9]*x[1-9][0-9]*", value):
        raise argparse.ArgumentTypeError("expected WIDTHxHEIGHT, e.g. 320x568")
    return value


def worker_option(parser):
    parser.add_argument("--workers", type=int, default=1, metavar="N",
                        help="run independent batches in N browsers on this machine")


@contextmanager
def timed(label, command):
    print(f"Start {label}", flush=True)
    start = time.monotonic()
    # page.evaluate can otherwise wait forever on a stalled animation frame.
    faulthandler.dump_traceback_later(120, exit=True)
    try:
        yield
    except Exception as exc:
        # Other groups keep running. Show the cause now and retain the
        # exception and its full traceback for the final aggregate.
        detail = "".join(traceback.format_exception(exc, limit=-1, chain=False))
        print(f"Failed after {time.monotonic()-start:.1f}s. Reproduce with {command}\n"
              f"{label} pid={os.getpid()}\n{detail[:1200]}", flush=True)
        raise
    else:
        print(f"Passed {label} in {time.monotonic()-start:.1f}s", flush=True)
    finally:
        faulthandler.cancel_dump_traceback_later()


def run_all(items, check, label=str):
    """Visit every independent case, retaining tracebacks and reproduction labels."""
    failures = []
    for item in items:
        try:
            check(item)
        except Exception as exc:
            exc.add_note(label(item))
            failures.append(exc)
    if failures:
        raise ExceptionGroup("Browser checks failed", failures)


def worker(label, items, check, description=None):
    """Report the entire lifetime of one batch, including driver teardown."""
    key = f"{label} pid={os.getpid()}"
    print(f"Worker started {key} {description or items}", flush=True)
    try:
        check(items)
    except BaseException as exc:
        exc.add_note(key)
        print(f"Worker failed {key} {type(exc).__name__}", file=sys.stderr, flush=True)
        raise
    print(f"Worker finished {key}", flush=True)


def run_batches(items, workers, check, engine="browser"):
    """Partition once and propagate every worker failure to CI."""
    if workers < 1:
        raise ValueError("--workers must be positive")
    count = min(len(items), workers)
    if count == 1:
        return worker(f"{engine}/1", items, check)
    with ProcessPoolExecutor(max_workers=count) as pool:
        futures = {}
        for i in range(count):
            batch = items[i::count]
            label = f"{engine}/{i+1}"
            futures[pool.submit(worker, label, batch, check)] = f"{label} {batch}"
        run_all(futures, lambda future: future.result(), futures.get)


def open_windows(browser, urls):
    """Use Chrome's private pipe to open fresh profiles, one window per worker."""
    def command(method, **params):
        # There is one outstanding command. Skip unsolicited events.
        message = {"id": 1, "method": method, "params": params}
        browser.stdin.write(json.dumps(message).encode() + b"\0")
        browser.stdin.flush()
        while True:
            line = bytearray()
            while (byte := browser.stdout.read(1)) != b"\0":
                if not byte:
                    raise RuntimeError("Chrome closed its debugging pipe")
                line.extend(byte)
            response = json.loads(line)
            if "error" in response:
                raise RuntimeError(response)
            if "id" in response:
                return response["result"]

    for url in urls:
        profile = command("Target.createBrowserContext")["browserContextId"]
        command("Target.createTarget", url=url, newWindow=True, browserContextId=profile)


@contextmanager
def chrome_session(chrome, timeout):
    with browser_directory() as tmp:
        # POSIX dup on exec gives Chrome its protocol descriptors 3 and 4.
        # No listening port, shared storage or background tabs.
        args = ["sh", "-c", 'exec "$@" 3<&0 4>&1 </dev/null >&2', "chrome", *chrome,
                "--headless", "--no-first-run", f"--user-data-dir={tmp}/profile",
                "--remote-debugging-pipe", "about:blank"]
        with subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as browser:
            watchdog = threading.Timer(timeout, browser.kill)
            watchdog.start()
            try:
                yield browser
            finally:
                watchdog.cancel()
                browser.terminate()
                try:
                    browser.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    browser.kill()
                    raise


def run_chrome(chrome, sizes, workers):
    if workers < 1:
        raise ValueError("--workers must be positive")
    count = min(workers, len(sizes))
    batches = [sizes[i::count] for i in range(count)]
    with ExitStack() as stack:
        jobs = {}
        for batch in batches:
            handler = functools.partial(Handler, directory="dist")
            http = stack.enter_context(ThreadingHTTPServer(("127.0.0.1", 0), handler))
            http.reports = Queue()
            threading.Thread(target=http.serve_forever, args=(0.05,), daemon=True).start()
            stack.callback(http.shutdown)
            url = f"http://127.0.0.1:{http.server_port}/__test.html"
            jobs[url + "?" + urlencode({"viewport": batch}, doseq=True)] = (http.reports, batch)

        timeout = max(120, 20 + 15 * len(batches[0]))
        with chrome_session(chrome, timeout) as browser:
            deadline = time.monotonic() + timeout
            open_windows(browser, jobs)

            def check(job):
                reports, batch = job
                try:
                    report = reports.get(timeout=max(0, deadline - time.monotonic()))
                except Empty:
                    raise RuntimeError(f"No browser report, process status {browser.poll()}") from None
                if report != "OK":
                    raise AssertionError(report)
                print("Browser checks passed for", ", ".join(batch))

            batches = dict(enumerate(jobs.values(), 1))
            run_all(batches, lambda i: worker(f"chrome/{i}", batches[i], check, batches[i][1]),
                    lambda i: f"chrome/{i} {batches[i][1]}")


def performance(engine, root, chrome=()):
    # Use fresh standalone interpreters. A failed motion budget must
    # neither mask load regressions nor prevent the worker groups.
    scripts = []
    if BUDGETS[engine]:
        scripts.append([BUDGETS[engine]])
    scripts.append(["load.py", engine, *chrome])

    def launch(args):
        subprocess.run([sys.executable, "-B", root / args[0], *args[1:]], check=True)

    print(f"Budget started {engine}", flush=True)
    try:
        run_all(scripts, launch)
    except Exception as exc:
        print(f"Budget failed {engine} {exc}", file=sys.stderr, flush=True)
        raise
    print(f"Budget finished {engine}", flush=True)


def worker_barrier():
    print("Workers ready", flush=True)
    if sys.stdin.readline() != "start\n":
        raise RuntimeError("Missing worker release")


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False,
                                     usage="%(prog)s [--workers N] [--viewport WIDTHxHEIGHT]... [browser [args...]]")
    worker_option(parser)
    parser.add_argument("--wait-for-workers", action="store_true", help=argparse.SUPPRESS)
    parser.add_argument("--viewport", action="append", type=viewport, default=[],
                        help="run only this size (repeat for multiple sizes)")
    parser.add_argument("browser", nargs=argparse.REMAINDER, help="browser executable and flags")
    options = parser.parse_args()
    chrome = options.browser or ["google-chrome"]
    sizes = options.viewport or ["1440x900", "1024x768", "660x850", "390x844", "320x568", "568x320"]

    def workers():
        if options.wait_for_workers:
            worker_barrier()
        run_chrome(chrome, sizes, options.workers)

    phases = {} if options.viewport else {"load": lambda: performance("chrome", Path(__file__).parent, chrome)}
    phases["workers"] = workers
    run_all(phases, lambda name: phases[name]())
    print("Harness finished chrome", flush=True)


if __name__ == "__main__":
    main()
