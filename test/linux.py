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

    def finish(self, report=None):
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
        if report:
            with open(report, "a") as out:
                print("| Check | Result | Seconds |\n|---|---|---:|", file=out)
                for name, record in self.records.items():
                    result = "passed"
                    if "wrapper/" + name in failures:
                        result = "wrapper failure"
                    elif name in failures:
                        result = f"exit {record['status']}"
                    print(f"| `{name}` | {result} | {record.get('seconds', '—')} |", file=out)
            for failure in failures:
                print(f"::error title={failure}::See [{failure.removeprefix('wrapper/')}] in the check log")
        return int(bool(failures))


def frontend(run):
    with ThreadPoolExecutor(1) as pool:
        snapshot = pool.submit(run.task, "snapshot", "python3", "test/snapshot.py")
        for check in ("serve", "workers", "ubuntu_test"):
            run.task(check, "python3", "-B", "test/" + check + ".py")
        snapshot.result()


# Dependency order. The catalogue check also validates the JSON hash, while
# its reproducibility target is the installed library and exporter.
LIBRARIES = {"core": "core", "evidence": "evidence", "laws": "laws", "catalogue": "functorium"}
COMPONENTS = ("web", "sources", *LIBRARIES)


def verify(run, arch, component):
    def nix(name, action, *args):
        return run.task(name, "nix", action, "--no-update-lock-file", *args)

    # Running both branches locally uses the host's native package set.
    system = os.uname().machine + "-linux"

    def build(name):
        target = f".#checks.{system}.{name}"
        link = [] if name == "web" else ["--no-link"]
        return nix(name, "build", "-L", *link, target)

    def libraries(names):
        # Forward builds use the preceding check's installed outputs. A
        # --rebuild compares a fresh build with those outputs without replacing
        # them. Bound the comparisons to one at a time alongside the next build.
        with ThreadPoolExecutor(1) as pool:
            comparisons = []
            for name in names:
                passed = build(name)
                if passed and arch == "ARM64":
                    comparisons.append(pool.submit(nix, name + "-rebuild", "build",
                                                   "--rebuild", "--no-link", "-L", ".#" + LIBRARIES[name]))
            for job in comparisons:
                job.result()

    def web():
        if build("web"):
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
        # The component checks already build every check target.
        run.task("flake", "nix", "flake", "check", "--no-build", "--no-update-lock-file", "-L")
        nix("haskell", "develop", ".#haskell", "-c", "cabal", "test", "all", "--test-show-details=direct")
        nix("combined", "develop", "-c", "bash", "-euc",
            'python3 -B test/module-inventory.py\nPATH="$FUNCTORIUM_CABAL_PATH" cabal test all --test-show-details=direct\nnpm test')

    if component in LIBRARIES:
        libraries([component])
    elif component == "integration":
        integration()
    elif component == "web":
        web()
    elif component == "sources":
        build("sources")
    else:
        # Cabal has a separate build tree but shares Nix's toolchain. When
        # running the whole workflow locally, serialize both writers to dist.
        with ThreadPoolExecutor(1) as pool:
            native = pool.submit(libraries, LIBRARIES)
            if component is None:
                web()
                build("sources")
            integration()
            native.result()
    run.task("wrapper-lock", "git", "diff", "--exit-code", "--", "flake.lock")
    run.task("wrapper-clean", "bash", "-ec", 'state=$(git status --porcelain); echo "$state"; test -z "$state"')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--logs", type=Path)
    parser.add_argument("--frontend", action="store_true")
    parser.add_argument("--component", choices=(*COMPONENTS, "integration", "native"))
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
    return outer.finish(os.getenv("GITHUB_STEP_SUMMARY"))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        print("Linux wrapper failure", file=sys.stderr)
        raise
