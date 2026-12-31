"""Separate delivery targets from hard limits on live browser samples."""
from contextlib import contextmanager
from contextvars import ContextVar
import os
import sys

PREFIX = "Timing diagnostic: "
_sample = ContextVar("sample", default=None)


@contextmanager
def measurements(*, enabled=True):
    # Synthetic controls, including injected stalls inside a real visit,
    # must still prove that every detector recognises its negative case.
    host = "hosted" if os.environ.get("GITHUB_ACTIONS") == "true" else "local"
    token = _sample.set(host if enabled else None)
    try:
        yield
    finally:
        _sample.reset(token)


def require(condition, detail):
    """Gate CPU, severe stalls, loading and action deadlines on Actions."""
    if condition:
        return
    if _sample.get() != "local":
        raise AssertionError(detail)
    print(PREFIX + str(detail), file=sys.stderr, flush=True)


def frame_target(condition, detail):
    """Keep real-time cadence visible without making host speed a release gate."""
    if condition:
        return
    if _sample.get() == "hosted":
        message = str(detail).replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
        print("::warning title=Frame delivery::" + message, file=sys.stderr, flush=True)
    else:
        require(False, detail)
