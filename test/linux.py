"""The Linux workflow and its local entry point. Run with exec, see TESTING.md."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import traceback


class Run:
    def __init__(self, directory):
        self.directory = directory
        self.records = {}
        self.started = time.monotonic()

    def task(self, name, *command):
        start = time.monotonic()
        record = self.records[name] = {}
        try:
            with (self.directory / (name + ".log")).open("wb") as log:
                with subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as proc:
                    record["pid"] = proc.pid
                    for line in proc.stdout:
                        log.write(line)
                        print(f"[{name}] {line.decode(errors='replace').rstrip()}", flush=True)
                record["status"] = proc.returncode
        except Exception:
            record["wrapper"] = traceback.format_exc()
        record["seconds"] = round(time.monotonic() - start, 3)
        print(name, record, flush=True)
        return record.get("status") == 0 and "wrapper" not in record

    def finish(self):
        failures = {}
        for name, record in self.records.items():
            if "wrapper" in record or "status" not in record:
                failures["wrapper/" + name] = record.get("wrapper", "missing completion")
            elif record["status"]:
                failures[name] = record["status"]
        if not self.records:
            failures["wrapper"] = "no tasks"
        summary = dict(tasks=self.records, failures=failures,
                       seconds=round(time.monotonic() - self.started, 3))
        (self.directory / "result.json").write_text(json.dumps(summary, indent=2) + "\n")
        print(self.directory, json.dumps(summary), flush=True)
        return int(bool(failures))


def frontend(run):
    with ThreadPoolExecutor(1) as pool:
        snapshot = pool.submit(run.task, "snapshot", "python3", "test/snapshot.py")
        for check in ("serve", "haddock", "workers", "ubuntu_test"):
            run.task(check, "python3", "-B", "test/" + check + ".py")
        snapshot.result()


def verify(run, arch):
    def nix(name, action, *args):
        return run.task(name, "nix", action, "--no-update-lock-file", *args)

    def shells():
        haskell = nix("haskell", "develop", ".#haskell", "-c", "cabal", "test", "--test-show-details=direct")
        combined = nix("combined", "develop", "-c", "bash", "-euc",
                       "npm test\n" + ("python3 test/dev.py" if arch == "X64" else ""))
        return haskell and combined

    with ThreadPoolExecutor(4) as pool:
        shell_result = pool.submit(shells)
        site = nix("package", "build", "-L")
        jobs = []
        jobs.append(pool.submit(run.task, "flake", "nix", "flake", "check", "--no-update-lock-file", "-L"))
        if site:
            rebuild = ("build", "--rebuild", "--no-link", "-L")
            if arch == "ARM64":
                jobs.append(pool.submit(nix, "library", *rebuild, ".#functorium"))
            jobs.append(pool.submit(nix, "site", *rebuild))
        if shell_result.result() and site:
            nix("frontend", "develop", ".#frontend", "-c", "python3", "-B", __file__,
                "--frontend", "--logs", str(run.directory / "frontend"))
            nested = run.directory / "frontend/result.json"
            if not nested.exists():
                run.records["frontend/result"] = {}
            else:
                for name, record in json.loads(nested.read_text())["tasks"].items():
                    run.records["frontend/" + name] = record
            run.task("wrapper-revision", "bash", "-ec",
                     'test "$(cat result/share/functorium/revision.txt)" = "$(git rev-parse HEAD)"')
            run.task("wrapper-compare", "diff", "-qr", "--exclude=revision.txt", "dist", "result/share/functorium")
        for job in jobs:
            job.result()
    run.task("wrapper-lock", "git", "diff", "--exit-code", "--", "flake.lock")
    run.task("wrapper-clean", "bash", "-ec", 'state=$(git status --porcelain); echo "$state"; test -z "$state"')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--logs", type=Path)
    parser.add_argument("--frontend", action="store_true")
    parser.add_argument("--arch", choices=["X64", "ARM64", "both"], default=os.getenv("RUNNER_ARCH", "both"))
    args = parser.parse_args()
    root = args.logs
    if root:
        root.mkdir(parents=True)
    else:
        root = Path(tempfile.mkdtemp(prefix="linux-"))
    print("Linux logs", root, flush=True)
    if args.frontend:
        run = Run(root)
        frontend(run)
        return run.finish()
    outer = Run(root)
    if args.arch == "both":
        for arch in ("ARM64", "X64"):
            outer.task(arch, sys.executable, "-B", __file__, "--arch", arch, "--logs", str(root / arch))
            path = root / arch / "result.json"
            if not path.exists() or json.loads(path.read_text())["failures"]:
                if not outer.records[arch].get("status"):
                    outer.records[arch]["wrapper"] = "missing or inconsistent branch completion"
    else:
        outer.task("wrapper-controls", "python3", "-B", "test/linux_test.py")
        verify(outer, args.arch)
    return outer.finish()


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        print("Linux wrapper failure", file=sys.stderr)
        raise
