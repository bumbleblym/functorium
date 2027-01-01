"""Local files used by the browser commands, in addition to Python imports."""

from typing import NamedTuple


class Chrome(NamedTuple):
    runner: str = "test/browser.py"
    page: str = "test/browser.html"


class Playwright(NamedTuple):
    runner: str = "test/render.py"
    installer: str = "test/prepare-browser.cjs"
    requirements: str = "test/requirements-linux.txt"
    counts: str = "test/counts.mjs"
    pages: str = "test/count-pages.mjs"
    accessibility: str = "test/accessibility.mjs"


CHROME = Chrome()
PLAYWRIGHT = Playwright()
# Every engine probes load. Some also run a motion probe in its own process.
BUDGETS = {"webkit": "mobile.py", "chromium": "performance.py", "firefox": "firefox.py", "chrome": None}


def probes(engine, chrome=()):
    motion = BUDGETS[engine]
    return ([[motion]] if motion else []) + [["load.py", engine, *chrome]]
