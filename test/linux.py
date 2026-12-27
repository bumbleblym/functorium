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
        for check in ("serve", "workers", "ubuntu_test"):
            run.task(check, "python3", "-B", "test/" + check + ".py")
        snapshot.result()


COMPONENTS = ("web", "sources", "core", "evidence", "laws", "catalogue")
LIBRARIES = {"core": "core", "evidence": "evidence", "laws": "laws", "catalogue": "functorium"}


def verify(run, arch, component):
    def nix(name, action, *args):
        return run.task(name, "nix", action, "--no-update-lock-file", *args)

    # Running both branches locally uses the host's native package set.
    system = os.uname().machine + "-linux"

    def check(name):
        target = f".#checks.{system}.{name}"
        link = [] if name == "web" else ["--no-link"]
        if not nix(name, "build", "-L", *link, target):
            return
        if name in LIBRARIES and arch == "ARM64":
            nix(name + "-rebuild", "build", "--rebuild", "--no-link", "-L", ".#" + LIBRARIES[name])
        if name == "web":
            nix("site-rebuild", "build", "--rebuild", "--no-link", "-L", ".#web")
            nix("web-shell", "develop", ".#web", "-c", "bash", "-euc",
                "npm test" + ("\npython3 test/dev.py" if arch == "X64" else ""))
            nix("frontend", "develop", ".#frontend", "-c", "python3", "-B", __file__,
                "--frontend", "--logs", str(run.directory / "frontend"))
            nested = run.directory / "frontend/result.json"
            if not nested.exists():
                run.records["frontend/result"] = {}
            else:
                for key, record in json.loads(nested.read_text())["tasks"].items():
                    run.records["frontend/" + key] = record
            run.task("wrapper-revision", "bash", "-ec",
                     'test "$(cat result/share/functorium/revision.txt)" = "$(git rev-parse HEAD)"')
            run.task("wrapper-compare", "diff", "-qr", "--exclude=revision.txt", "dist", "result/share/functorium")

    def integration():
        run.task("wrapper-controls", "python3", "-B", "test/linux_test.py")
        run.task("haddock-controls", "python3", "-B", "test/haddock.py")
        run.task("dependency-controls", "python3", "-B", "test/components.py")
        # Each flake check builds in its own component job.
        run.task("flake", "nix", "flake", "check", "--no-build", "--no-update-lock-file", "-L")
        nix("haskell", "develop", ".#haskell", "-c", "cabal", "test", "all", "--test-show-details=direct")
        nix("combined", "develop", "-c", "bash", "-euc",
            'python3 -B test/module-inventory.py\nPATH="$FUNCTORIUM_CABAL_PATH" cabal test all --test-show-details=direct\nnpm test')

    if component == "integration":
        integration()
    elif component:
        check(component)
    else:
        # Only one writer to dist at a time. Share installed dependencies locally.
        with ThreadPoolExecutor(2) as pool:
            libraries = pool.submit(lambda: [check(name) for name in LIBRARIES])
            check("web")
            check("sources")
            integration()
            libraries.result()
    run.task("wrapper-lock", "git", "diff", "--exit-code", "--", "flake.lock")
    run.task("wrapper-clean", "bash", "-ec", 'state=$(git status --porcelain); echo "$state"; test -z "$state"')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--logs", type=Path)
    parser.add_argument("--frontend", action="store_true")
    parser.add_argument("--component", choices=(*COMPONENTS, "integration"))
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
        choose = ["--component", args.component] if args.component else []
        for arch in ("ARM64", "X64"):
            outer.task(arch, sys.executable, "-B", __file__, "--arch", arch, "--logs", str(root / arch), *choose)
            path = root / arch / "result.json"
            if not path.exists() or json.loads(path.read_text())["failures"]:
                if not outer.records[arch].get("status"):
                    outer.records[arch]["wrapper"] = "missing or inconsistent branch completion"
    else:
        verify(outer, args.arch, args.component)
    return outer.finish()


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        print("Linux wrapper failure", file=sys.stderr)
        raise
