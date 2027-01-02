"""Supervise a hosted browser job or the full local browser matrix."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import time

from browser_plan import BUDGETS, CHROME, PLAYWRIGHT as TOOLS
from timing import PREFIX


ENGINES = tuple(BUDGETS)
PLAYWRIGHT = tuple(sorted(name for name in ENGINES if name != "chrome"))


def worker_count(engine, playwright_workers=None):
    if engine == "chrome":
        return 6
    return 4 if playwright_workers is None else playwright_workers


def harness(engine, *, workers=None, playwright_python=None, chrome="google-chrome"):
    count = str(worker_count(engine, workers))
    if engine == "chrome":
        return [sys.executable, "-B", CHROME.runner, "--workers", count, chrome]
    if engine not in PLAYWRIGHT:
        raise ValueError(f"Unknown engine {engine}")
    return [playwright_python or sys.executable, "-B", TOOLS.runner, engine, "--workers", count]


def diagnose(engine, status, lines, diagnostics=None, *, expected_workers=None):
    """A success line for a case is not a batch or process exit status."""
    active = set()
    started = set()
    malformed = set()
    failed = set()
    budget = []
    early_worker = False
    finished = False
    for line in lines:
        if line.startswith(PREFIX) and diagnostics is not None:
            diagnostics.append(line.removeprefix(PREFIX).rstrip())
        words = line.split()
        if len(words) >= 4 and words[0] == "Worker":
            key = " ".join(words[2:4])
            if words[1] == "started":
                if key in started or finished:
                    malformed.add(key)
                started.add(key)
                active.add(key)
                if engine in BUDGETS and len(budget) < 2:
                    early_worker = True
            if words[1] in ("finished", "failed"):
                if key not in active or finished:
                    malformed.add(key)
                active.discard(key)
            if words[1] == "failed":
                failed.add(key)
        if len(words) >= 3 and words[0] == "Budget" and words[2] == engine:
            budget.append(words[1])
        if line.strip() == f"Harness finished {engine}":
            finished = True
    problems = []
    if engine in BUDGETS and budget != ["started", "finished"]:
        problems.append("budget failed" if "failed" in budget else
                        "budget unfinished" if budget == ["started"] else f"invalid budget record {budget}")
    if early_worker:
        problems.append("worker started before budget finished")
    if malformed:
        problems.append("worker unmatched events " + ", ".join(sorted(malformed)))
    if engine in BUDGETS and finished and not started:
        problems.append("no workers started")
    if expected_workers is not None:
        expected = [f"{engine}/{i}" for i in range(1, expected_workers + 1)]
        labels = [key.split()[0] for key in started]
        if sorted(labels) != sorted(expected):
            problems.append(f"expected workers {expected}, saw {sorted(labels)}")
    if failed or active:
        problems.append("worker " + " ".join(f"{reason} [{name}]" for reason, keys in
                        (("failed", failed), ("unfinished", active)) for name in sorted(keys)))
    if problems:
        return ", ".join(problems)
    if not finished:
        return "harness did not finish"
    if status:
        return "harness process exit after harness completion"
    return None


def hosted(engine):
    """Forward live output and check the transcript even on a zero exit."""
    command = harness(engine)
    with subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as child:
        lines = []
        for raw in child.stdout:
            sys.stdout.buffer.write(raw)
            sys.stdout.buffer.flush()
            lines.append(raw.decode(errors="replace"))
        status = child.wait()
    reason = diagnose(engine, status, lines, expected_workers=worker_count(engine))
    if reason:
        print(f"FAILED {engine} exit={status} — {reason}", file=sys.stderr)
        return status or 1
    return 0


def record(path, **fields):
    temp = path.with_suffix(".tmp")
    temp.write_text(json.dumps(dict(pid=os.getpid(), **fields), indent=2) + "\n")
    temp.replace(path)


def run_matrix(directory, commands, *, isolate=False):
    checkpoint = directory / "matrix.json"
    engines = {engine: {} for engine, _ in commands}
    errors = []
    record(checkpoint, engines=engines)

    def run(engine, command, between=None):
        log = directory / f"{engine}.log"
        start = time.monotonic()
        engine_run = engines[engine] = dict(log=str(log))
        try:
            with log.open("wb") as stream:
                pipes = dict(stdin=subprocess.PIPE, stdout=subprocess.PIPE) if between else dict(stdout=stream)
                with subprocess.Popen(command, **pipes, stderr=subprocess.STDOUT) as proc:
                    engine_run["pid"] = proc.pid
                    record(checkpoint, engines=engines)
                    if between:
                        # Each engine parks after its own budgets. Release
                        # in worker order, excluding time spent parked.
                        released = False
                        for line in proc.stdout:
                            stream.write(line)
                            stream.flush()
                            if line == b"Workers ready\n" and not released:
                                paused = time.monotonic()
                                isolated(between)
                                start += time.monotonic()-paused
                                proc.stdin.write(b"start\n")
                                proc.stdin.close()
                                released = True
                    engine_run["status"] = status = proc.wait()
            diagnostics = []
            with log.open(errors="replace") as stream:
                reason = diagnose(engine, status, stream, diagnostics)
            if diagnostics:
                engine_run["timingDiagnostics"] = diagnostics
                print(f"{engine} reported {len(diagnostics)} timing diagnostics in {log}", flush=True)
            if between and not released and not reason:
                reason = "wrapper missed worker barrier"
            engine_run["seconds"] = round(time.monotonic()-start, 3)
            report = f"{engine} exit={status} elapsed={engine_run['seconds']:.3f}s log={log}"
            with log.open("a") as stream:
                print(f"Wrapper {report}" + (f" — {reason}" if reason else ""), file=stream)
            print(report, flush=True)
            if reason:
                engine_run["error"] = reason
                errors.append(f"{report} — {reason}")
        except OSError as exc:
            engine_run["error"] = f"wrapper {engine} command={command!r} log={log} — {exc}"
            errors.append(engine_run["error"])
        record(checkpoint, engines=engines)

    def isolated(pending):
        *others, (engine, command) = pending
        if not others:
            run(engine, command)
            return
        # Chrome's executable and arguments are a positional remainder.
        # Insert the barrier flag before them.
        command = command.copy()
        command.insert(command.index("--workers") if engine == "chrome" else len(command),
                       "--wait-for-workers")
        run(engine, command, between=others)
        if not engines[others[-1][0]]:  # A harness died before reaching its barrier.
            isolated(others)

    if isolate:
        # Take the cold WebKit sample before any of the multi-page
        # load probes. Keep Chromium last at the build release barrier.
        pending = [c for c in commands if c[0] in BUDGETS]
        isolated(sorted(pending, key=lambda c: c[0] == "webkit"))
        commands = [c for c in commands if c[0] not in BUDGETS]
    for command in commands:
        run(*command)
    for error in errors:
        print(f"FAILED {error}", file=sys.stderr)
    status = int(bool(errors))
    record(checkpoint, engines=engines, status=status)
    return status


def launch(directory, command):
    """Observe the matrix from outside its interpreter or environment launcher."""
    checkpoint = directory / "matrix.json"
    result = directory / "result.json"
    checkpoint.unlink(missing_ok=True)
    record(result, command=command)
    child = {}
    errors = []
    start = time.monotonic()
    try:
        with subprocess.Popen(command) as proc:
            child["pid"] = proc.pid
            record(result, command=command, launcher=child)
            child["status"] = proc.wait()
    except OSError as exc:
        errors.append(f"outer launcher: {exc}")
    matrix = json.loads(checkpoint.read_text()) if checkpoint.exists() else {}
    if not matrix:
        errors.append("outer launcher did not start the matrix wrapper")
    elif "status" not in matrix:
        errors.append(f"wrapper pid={matrix['pid']} did not finish")
    elif matrix["status"] != child.get("status"):
        errors.append(f"outer launcher exit={child.get('status')} after wrapper exit={matrix['status']}")
    for message in errors:
        print(f"FAILED {message}", file=sys.stderr)
    status = child.get("status") or matrix.get("status") or int(bool(errors))
    if status < 0:
        status = 128 - status
    record(result, command=command, launcher=child, wrapper=matrix, errors=errors,
           status=status, seconds=round(time.monotonic()-start, 3))
    print(f"{result} wrapper={matrix.get('status')} launcher={child.get('status')} exit={status}", flush=True)
    return status


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", type=Path)
    parser.add_argument("--chrome", default="google-chrome")
    parser.add_argument("--playwright-python")
    parser.add_argument("--workers", type=int)
    parser.add_argument("--launcher", default=sys.executable, help="Python or a Python environment launcher")
    parser.add_argument("--matrix", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()
    args.logs.mkdir(parents=True, exist_ok=True)
    if not args.matrix:
        return launch(args.logs, [args.launcher, "-B", __file__, "--matrix", *sys.argv[1:]])
    # The timing sample must precede *all* worker pools, including other engines.
    commands = [(name, harness(name, workers=args.workers, playwright_python=args.playwright_python,
                               chrome=args.chrome))
                for name in (*PLAYWRIGHT, "chrome")]
    commands.extend((f"coordinates-{name}", ["node", "test/coordinates.mjs", name])
                    for name in PLAYWRIGHT)
    return run_matrix(args.logs, commands, isolate=True)


if __name__ == "__main__":
    if sys.argv[1:] == ["--engines"]:
        print("engines=" + json.dumps(ENGINES))
    elif len(sys.argv) == 3 and sys.argv[1] == "--hosted":
        sys.exit(hosted(sys.argv[2]))
    else:
        sys.exit(main())
