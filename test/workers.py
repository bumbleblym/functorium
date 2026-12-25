"""Exercise the same process boundary as the browser jobs, without a browser."""

from io import BytesIO
from itertools import zip_longest
import json
from types import SimpleNamespace

from browser import open_windows, run_all, run_batches


def reject(item):
    if item != "pass":
        raise AssertionError(item)


def batch(items):
    run_all(items, reject)


def check_windows():
    def pipe(messages):
        data = b"".join(json.dumps(m).encode() + b"\0" for m in messages)
        return SimpleNamespace(stdin=BytesIO(), stdout=BytesIO(data))

    urls = ["http://localhost:1001/", "http://localhost:1002/"]
    browser = pipe([{"method": "Target.targetCreated"}] +
                   [{"id": 1, "result": result} for key in ["a", "b"]
                    for result in [{"browserContextId": key}, {"targetId": key}]])
    open_windows(browser, urls)
    commands = [json.loads(s) for s in browser.stdin.getvalue().split(b"\0") if s]
    assert [c["method"] for c in commands] == ["Target.createBrowserContext", "Target.createTarget"] * 2
    assert [c["params"] for c in commands[1::2]] == [
        dict(url=url, browserContextId=key, newWindow=True) for url, key in zip(urls, ["a", "b"])]
    for messages in [[], [{"id": 1, "error": "refused"}]]:
        try:
            open_windows(pipe(messages), urls)
        except RuntimeError:
            continue
        raise AssertionError("missing Chrome response went unnoticed")


if __name__ == "__main__":
    check_windows()
    run_batches(["pass"] * 3, 3, batch)
    for workers in (1, 3):
        items = ["a", "b", "pass", "c", "d", "e"]
        try:
            run_batches(items, workers, batch)
        except ExceptionGroup as failures:
            groups = [failures] if workers == 1 else failures.exceptions
            assert len(groups) == workers
            assert sorted(str(exc) for group in groups for exc in group.exceptions) == list("abcde")
        else:
            raise AssertionError("browser failures did not fail the run")
    # Include uneven batches. Each rejected input must reach the caller
    # exactly once, in the original order within its worker.
    for workers in (3, 4, 6):
        items = [str(i) for i in range(workers * 2 + 1)]
        try:
            run_batches(items, workers, batch)
        except ExceptionGroup as failures:
            actual = [[str(exc) for exc in group.exceptions] for group in failures.exceptions]
            assert len(actual) == workers, actual
            assert [x for row in zip_longest(*actual) for x in row if x is not None] == items, actual
        else:
            raise AssertionError("lost browser failures")
    print("Every failing browser batch and independent case reached the caller")
