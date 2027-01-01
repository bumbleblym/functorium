"""The Linux workflow and its local entry point. Run with exec, see README.md#verification."""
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

    def finish(self, report=None, *, candidate=None):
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
        if candidate is not None:
            summary["candidate"] = candidate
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


def site_controls(run):
    with ThreadPoolExecutor(1) as pool:
        publication = pool.submit(run.task, "publication", "python3", "test/publication.py")
        for check in ("serve", "workers", "ubuntu_test"):
            run.task(check, "python3", "-B", "test/" + check + ".py")
        publication.result()


def inventory(system):
    project = """checks: builtins.mapAttrs (name: c: {
      lane = c.lane or "native";
      rebuild = c.rebuild or name;
      alsoRebuild = c.alsoRebuild or [];
      separate = c ? rebuild;
      requires = c.requires or [];
    }) checks"""
    return json.loads(subprocess.check_output(
        ["nix", "eval", "--no-update-lock-file", "--json", f".#checks.{system}", "--apply", project]))


def schedule(checks):
    lanes = {lane: {} for lane in ("site", "independent", "native")}
    todo = dict(checks)
    while todo:
        ready = [k for k, v in todo.items() if set(v["requires"]) <= lanes["native"].keys()]
        if not ready:
            raise ValueError(f"Unsatisfied component dependencies: {todo}")
        for name in ready:
            row = todo.pop(name)
            lanes[row["lane"]][name] = row["rebuild"]
    return lanes


def verify(run, arch, component, checks=None):
    def nix(name, action, *args):
        return run.task(name, "nix", action, "--no-update-lock-file", *args)

    # Running both branches locally uses the host's native package set.
    system = os.uname().machine + "-linux"

    checks = inventory(system) if checks is None else checks
    lanes = schedule(checks)
    native_targets = lanes["native"]
    site, = lanes["site"]

    def build(name):
        target = f".#checks.{system}.{name}"
        link = [] if name == site else ["--no-link"]
        return nix(name, "build", "-L", *link, target)

    def compare_package(label, target, installed):
        # A check may run tests against a separate installed package.
        # Request that derivation directly, without waiting for runtime tests.
        if installed or nix(label + "-install", "build", "--no-link", "-L", ".#" + target):
            nix(label + "-rebuild", "build", "--rebuild", "--no-link", "-L", ".#" + target)

    def libraries(names, editions=None):
        # Keep one deliberate rebuild in flight alongside forward progress.
        # The compiler and evidence can start before the pinned texts arrive.
        with ThreadPoolExecutor(1) as pool:
            comparisons = []
            for name in names:
                row = checks[name]
                target = native_targets[name]
                separate = row.get("separate", False)
                if separate:
                    if arch == "ARM64":
                        comparisons.append(pool.submit(compare_package, name, target, False))
                        for other in row["alsoRebuild"]:
                            comparisons.append(pool.submit(compare_package, other, other, False))
                    if editions:
                        editions.result()
                passed = build(name)
                if passed and arch == "ARM64" and not separate:
                    comparisons.append(pool.submit(compare_package, name, target, True))
            for job in comparisons:
                job.result()

    def readings(editions):
        editions.result()
        if component is None or arch == "X64":
            independent()
            output = Path(os.environ.get("RUNNER_TEMP", run.directory)) / "catalogue-review"
            nix("catalogue-review", "develop", ".#review", "-c", "node", "review/compare.mjs", str(output))
            # Compare the installed reviewer with a single-core rebuild.
            # Its object order varied with the builder's worker count.
            nix("review-rebuild", "build", "--rebuild", "--cores", "1", "--no-link", "-L", ".#review")
        nix("receipts", "run", ".#history")

    def web(recheck=False):
        if not build(site):
            return
        nix("site-rebuild", "build", "--rebuild", "--no-link", "-L", ".#" + site)
        commands = [] if recheck else ["npm test"]
        if arch == "X64":
            commands.append("python3 test/dev.py")
        nix("web-shell", "develop", ".#" + site, "-c", "bash", "-euc", "\n".join(commands))
        if not recheck:
            nix("site_controls", "develop", ".#web", "-c", "python3", "-B", __file__,
                "--site-controls", "--logs", str(run.directory / "site_controls"))
            nested = run.directory / "site_controls/result.json"
            if not nested.exists():
                run.records["site_controls/result"] = {}
            else:
                for key, record in json.loads(nested.read_text())["tasks"].items():
                    run.records["site_controls/" + key] = record
        run.task("wrapper-revision", "bash", "-ec",
                 'test "$(cat result/share/functorium/revision.txt)" = "$(git rev-parse HEAD)"')
        run.task("wrapper-compare", "diff", "-qr", "--exclude=revision.txt", "dist", "result/share/functorium")

    def integration(editions=None):
        run.task("wrapper-controls", "python3", "-B", "test/linux_test.py")
        run.task("promotion-controls", "python3", "-B", "test/promote_test.py")
        run.task("browser-input-controls", "python3", "-B", "-m", "unittest", "discover",
                 "-s", "test", "-p", "browser_*_test.py")
        run.task("nix-output-controls", "python3", "-B", "-m", "unittest", "discover",
                 "-s", "test", "-p", "nix_*_test.py")
        run.task("haddock-controls", "python3", "-B", "test/haddock.py")
        run.task("dependency-controls", "python3", "-B", "test/components.py")
        run.task("predecessor", "python3", "-B", "test/release_range.py")
        run.task("reservations", "python3", "-B", "test/reservations.py")
        run.task("documents", "python3", "-B", "test/documents.py")
        # The component checks already build every check target.
        run.task("flake", "nix", "flake", "check", "--no-build", "--no-update-lock-file", "-L")
        if editions:
            editions.result()
        else:
            nix("receipts", "run", ".#history")
        nix("versions-controls", "develop", ".#sources", "-c", "functorium-sources", "--version-controls")
        nix("haskell", "develop", ".#haskell", "-c", "cabal", "test", "all", "--test-show-details=direct")
        nix("combined", "develop", "-c", "bash", "-euc",
            '"$FUNCTORIUM_SOURCES" --inventory\npython3 -B test/public_homes.py\nPATH="$FUNCTORIUM_CABAL_PATH" cabal test all --test-show-details=direct\nnpm test')

    def independent():
        for name in lanes["independent"]:
            build(name)

    if component in native_targets:
        libraries([component])
    elif component == "integration":
        integration()
    elif component in ("site", site):
        web()
    elif component == "site-recheck" and arch == "X64":
        # Only the second local pass. dist now comes from the combined
        # shell, so check those bytes independently against the Nix site.
        web(recheck=True)
    elif component == "independent":
        independent()
    elif component in checks:
        build(component)
    elif component not in (None, "native"):
        raise ValueError(f"Unknown component {component}")
    else:
        # Cabal has a separate build tree but shares Nix's toolchain. When
        # running the whole workflow locally, serialize both writers to dist.
        with ThreadPoolExecutor(3) as pool:
            editions = pool.submit(nix, "pinned-editions", "run", ".#sources.fetch")
            native = pool.submit(libraries, native_targets, editions)
            review = pool.submit(readings, editions)
            if component is None:
                web()
            integration(editions)
            native.result()
            review.result()
    run.task("wrapper-lock", "git", "diff", "--exit-code", "--", "flake.lock")
    run.task("wrapper-clean", "bash", "-ec", 'state=$(git status --porcelain); echo "$state"; test -z "$state"')


def local_plan(component):
    # Both labels use the same host, checkout, Nix store and Cabal tree.
    # The full ARM schedule includes the independent checks and all native
    # rebuilds. The second site job has its own comparison and reload test.
    # Keep explicit component requests and the two real CI runners intact.
    return (("ARM64", component), ("X64", component or "site-recheck"))


def verify_candidate(revision, checkout=Path(".")):
    def git(*args):
        return subprocess.check_output(["git", *args], cwd=checkout, text=True).strip()

    if git("rev-parse", "HEAD") != revision:
        raise ValueError("Candidate revision does not match HEAD")
    local, common, branch = git("rev-parse", "--path-format=absolute", "--git-dir",
                                "--git-common-dir", "--abbrev-ref", "HEAD").splitlines()
    if local == common:
        raise ValueError("Use a separate linked worktree for candidate verification")
    if branch != "HEAD":
        raise ValueError("Candidate worktree must be detached")
    if git("status", "--porcelain"):
        raise ValueError("Candidate worktree must be clean")


def check_revision(run, branch, head):
    if subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip() != head:
        run.records[branch]["wrapper"] = "revision changed during verification"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--logs", type=Path)
    parser.add_argument("--site-controls", action="store_true")
    parser.add_argument("--component")
    parser.add_argument("--arch", choices=["X64", "ARM64", "both"], default=os.getenv("RUNNER_ARCH", "both"))
    parser.add_argument("--candidate", metavar="SHA", help="verify a frozen release in its own worktree")
    args = parser.parse_args()
    if args.candidate is not None:
        if args.arch != "both" or args.component or args.site_controls:
            parser.error("--candidate requires the complete --arch both workflow")
        try:
            verify_candidate(args.candidate)
        except ValueError as error:
            parser.error(str(error))
    root = args.logs
    if root:
        root.mkdir(parents=True)
    else:
        root = Path(tempfile.mkdtemp(prefix="linux-"))
    print("Linux logs", root, flush=True)
    if args.site_controls:
        run = Run(root)
        site_controls(run)
        return run.finish()
    outer = Run(root)
    if args.arch == "both":
        head = args.candidate or subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
        for arch, component in local_plan(args.component):
            choose = ["--component", component] if component else []
            outer.task(arch, sys.executable, "-B", __file__, "--arch", arch, "--logs", str(root / arch), *choose)
            path = root / arch / "result.json"
            if not path.exists() or json.loads(path.read_text())["failures"]:
                if not outer.records[arch].get("status"):
                    outer.records[arch]["wrapper"] = "missing or inconsistent branch completion"
            check_revision(outer, arch, head)
        if args.candidate:
            try:
                verify_candidate(args.candidate)
            except (ValueError, OSError, subprocess.CalledProcessError) as error:
                outer.records["candidate"] = {"wrapper": str(error)}
    else:
        verify(outer, args.arch, args.component)
    return outer.finish(os.getenv("GITHUB_STEP_SUMMARY"), candidate=args.candidate)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        print("Linux wrapper failure", file=sys.stderr)
        raise
