"""Local elapsed and CPU measurements are diagnostic. All other checks gate."""
from contextlib import contextmanager
from contextvars import ContextVar
import os
import sys

PREFIX = "Timing diagnostic: "
_diagnostic = ContextVar("diagnostic", default=False)


@contextmanager
def measurements(*, enabled=True):
    # Only opt in around real samples. Controls, including injected stalls
    # inside a live visit, must still be able to observe a rejection.
    token = _diagnostic.set(enabled and os.environ.get("GITHUB_ACTIONS") != "true")
    try:
        yield
    finally:
        _diagnostic.reset(token)


def require(condition, detail):
    """Apply a timing limit without intercepting assertions or exceptions."""
    if condition:
        return
    if not _diagnostic.get():
        raise AssertionError(detail)
    print(PREFIX + str(detail), file=sys.stderr, flush=True)
