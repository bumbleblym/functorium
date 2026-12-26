"""Local browser matrix. Preserve each child's status and full combined log."""

import argparse
from pathlib import Path
import subprocess
import sys
import time


def diagnose(engine, status, lines):
    """A success line for a case is not a batch or process exit status."""
    active = set()
    failed = set()
    finished = False
    for line in lines:
        words = line.split()
        if len(words) >= 4 and words[0] == "Worker":
            key = " ".join(words[2:4])
            if words[1] == "started":
                active.add(key)
            if words[1] in ("finished", "failed"):
                active.discard(key)
            if words[1] == "failed":
                failed.add(key)
        if line.strip() == f"Harness finished {engine}":
            finished = True
    if failed or active:
        return " ".join(f"{reason} [{name}]" for reason, keys in
                        (("failed", failed), ("unfinished", active)) for name in sorted(keys))
    if not finished:
        return "harness did not finish"
    if status:
        return "wrapper or process exit after harness completion"
    return None


def run_matrix(directory, commands):
    errors = []
    for engine, command in commands:
        log = directory / f"{engine}.log"
        start = time.monotonic()
        try:
            with log.open("wb") as stream:
                status = subprocess.run(command, stdout=stream, stderr=subprocess.STDOUT).returncode
            with log.open(errors="replace") as stream:
                reason = diagnose(engine, status, stream)
            report = f"{engine} exit={status} elapsed={time.monotonic()-start:.3f}s log={log}"
            # Persist the child exit even if the calling shell drops stdout.
            with log.open("a") as stream:
                print(f"Wrapper {report}" + (f" — {reason}" if reason else ""), file=stream)
            print(report, flush=True)
            if reason:
                errors.append(f"{report} — {reason}")
        except OSError as exc:
            errors.append(f"wrapper {engine} command={command!r} log={log} — {exc}")
    for error in errors:
        print(f"FAILED {error}", file=sys.stderr)
    return int(bool(errors))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", type=Path)
    parser.add_argument("--chrome", default="google-chrome")
    parser.add_argument("--playwright-python", default=sys.executable)
    parser.add_argument("--workers", default="4")
    args = parser.parse_args()
    args.logs.mkdir(parents=True, exist_ok=True)
    commands = [("chrome", [sys.executable, "-B", "test/browser.py", "--workers", "6", args.chrome])]
    commands += [(name, [args.playwright_python, "-B", "test/render.py", name, "--workers", args.workers])
                 for name in ("webkit", "firefox", "chromium")]
    return run_matrix(args.logs, commands)


if __name__ == "__main__":
    sys.exit(main())
