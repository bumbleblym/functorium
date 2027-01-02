"""Run focused checks against a built dist/. Combine behaviours and extra render groups."""

import argparse
import shlex
import subprocess
import sys

from browser import run_all, worker_option
from browsers import BUDGETS, PLAYWRIGHT
from timing import PREFIX


BEHAVIOURS = {
    "text": ("coordinates", "sheets", "typography", "layout"),
    "startup": ("appearance", "catalogue"),
    "assets": ("appearance",),
    "motion": ("selectors", "feedback"),
    "frontier": ("frontier_controls", "frontier_phone", "frontier_desktop"),
    "hierarchy": ("branches", "settings"),
    "cube": ("camera", "nested"),
    "operations": ("formula", "catalogue"),
}


def plan(changes, groups, engine, workers, chrome):
    # Take cold motion samples before any multi-page loads or workers.
    if "motion" in changes:
        yield ["test/" + BUDGETS[engine]]
    selected = ["counts"]
    for change in changes:
        selected.extend(BEHAVIOURS[change])
    if "assets" in changes or "startup" in changes:
        for target in dict.fromkeys(["webkit", engine]):
            yield ["test/load.py", target]
        if "startup" in changes:
            # The full native harness already runs Chrome's load probe.
            yield ["test/browser.py", "--workers", str(workers), *chrome]
        else:
            yield ["test/load.py", "chrome", *chrome]
    names = dict.fromkeys([*selected, *groups])
    if "coordinates" in names:
        del names["coordinates"]
        yield ["test/coordinates.mjs", engine]
    yield ["test/render.py", engine, "--workers", str(workers),
           *(arg for name in names for arg in ("--group", name))]


def run(commands, preview=False):
    warnings = []

    def check(args):
        command = ["node", *args] if args[0].endswith(".mjs") else [sys.executable, "-B", *args]
        print(shlex.join(command), flush=True)
        if preview:
            return
        with subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, errors="replace") as child:
            for line in child.stdout:
                print(line, end="", flush=True)
                if line.startswith(PREFIX):
                    warnings.append(shlex.join(args) + " — " + line.removeprefix(PREFIX).rstrip())
            if child.wait():
                raise subprocess.CalledProcessError(child.returncode, command)

    try:
        run_all(commands, check, shlex.join)
    finally:
        if warnings:
            print("Review before submission", *warnings, sep="\n", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("changes", nargs="*", metavar="BEHAVIOUR", help=", ".join(BEHAVIOURS))
    parser.add_argument("--group", action="append", default=[], help="additional browser group (repeatable)")
    parser.add_argument("--engine", choices=PLAYWRIGHT, default="chromium")
    worker_option(parser)
    parser.set_defaults(workers=3)
    parser.add_argument("--plan", action="store_true", help="show commands without running them")
    parser.add_argument("--chrome", nargs=argparse.REMAINDER, help="Chrome executable and flags, last")
    args = parser.parse_args()
    if not (args.changes or args.group) or set(args.changes).difference(BEHAVIOURS):
        parser.error("select " + ", ".join(BEHAVIOURS) + " or a --group")
    if args.workers < 1:
        parser.error("--workers must be positive")
    run(plan(args.changes, args.group, args.engine, args.workers, args.chrome or ["google-chrome"]), args.plan)
