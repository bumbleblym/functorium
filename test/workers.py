"""Exercise the same process boundary as the browser jobs, without a browser."""

from itertools import zip_longest

from browser import run_all, run_batches


def reject(item):
    if item != "pass":
        raise AssertionError(item)


def batch(items):
    run_all(items, reject)


if __name__ == "__main__":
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
