"""Exercise the same process boundary as the browser jobs, without a browser."""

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
    print("Every failing browser batch and independent case reached the caller")
