"""Run the responsive UI checks against dist/ with a local Chrome or Chromium."""

import argparse
from concurrent.futures import ProcessPoolExecutor
from contextlib import contextmanager
import errno
import functools
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from queue import Empty, Queue
import re
import shutil
import subprocess
import tempfile
import threading
import time
from urllib.parse import urlencode, urlsplit


class Handler(SimpleHTTPRequestHandler):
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


def run_batches(items, workers, check):
    """Partition once and propagate every worker failure to CI."""
    if workers < 1:
        raise ValueError("--workers must be positive")
    count = min(len(items), workers)
    if count == 1:
        return check(items)
    with ProcessPoolExecutor(max_workers=count) as pool:
        batches = [items[i::count] for i in range(count)]
        futures = {pool.submit(check, batch): batch for batch in batches}
        run_all(futures, lambda future: future.result(), lambda future: str(futures[future]))


def run_chrome(chrome, sizes):
    with browser_directory() as tmp:
        handler = functools.partial(Handler, directory="dist")
        with ThreadingHTTPServer(("127.0.0.1", 0), handler) as http:
            http.reports = Queue()
            threading.Thread(target=http.serve_forever, daemon=True).start()
            url = f"http://127.0.0.1:{http.server_port}/__test.html"
            url += "?" + urlencode({"viewport": sizes}, doseq=True)
            with subprocess.Popen([*chrome, "--headless", "--no-first-run",
                                   f"--user-data-dir={tmp}/profile", url]) as browser:
                try:
                    # A cold Chrome launch can take 18s on hosted runners.
                    # Each viewport then plays real transitions.
                    report = http.reports.get(timeout=max(120, 20 + 15 * len(sizes)))
                    if report != "OK":
                        raise AssertionError(report)
                    print("Browser checks passed for", ", ".join(sizes))
                except Empty:
                    raise RuntimeError(f"No browser report, process status {browser.poll()}") from None
                finally:
                    browser.terminate()
                    http.shutdown()


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False,
                                     usage="%(prog)s [--workers N] [--viewport WIDTHxHEIGHT]... [browser [args...]]")
    worker_option(parser)
    parser.add_argument("--viewport", action="append", type=viewport, default=[],
                        help="run only this size (repeat for multiple sizes)")
    parser.add_argument("browser", nargs=argparse.REMAINDER, help="browser executable and flags")
    options = parser.parse_args()
    chrome = options.browser or ["google-chrome"]
    sizes = options.viewport or ["1440x900", "1024x768", "660x850", "390x844", "320x568", "568x320"]
    run_batches(sizes, options.workers, functools.partial(run_chrome, chrome))


if __name__ == "__main__":
    main()
