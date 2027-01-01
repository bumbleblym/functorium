"""Fault controls use small commands, never start a second Nix build."""
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from contextlib import chdir, redirect_stderr, redirect_stdout
import io
import json
from pathlib import Path
import platform
import tempfile
from threading import Event
import subprocess
from unittest import TestCase
from unittest.mock import patch

from linux import Run, verify, inventory, local_plan, check_revision, verify_candidate, main

checks = inventory(platform.machine() + "-linux")
extra = dict(lane="native", requires=["laws"], rebuild="extra")


def check(path):
    run = Run(path)
    with ThreadPoolExecutor(2) as pool:
        jobs = [pool.submit(run.task, name, "bash", "-c", f"exit {code}")
                for name, code in (("X64", 2), ("ARM64", 7))]
        assert [job.result() for job in jobs] == [False, False]
    run.task("changed-checkout", "true")
    check_revision(run, "changed-checkout", "wrong revision")
    run.task("wrapper-compare", "false")
    run.records["interrupted"] = {"pid": 123}
    run.task("bad-launch", str(path / "missing"))
    assert run.finish() == 1
    failures = json.loads((path / "result.json").read_text())["failures"]
    assert "FileNotFoundError" in failures.pop("wrapper/bad-launch")
    assert failures.pop("wrapper/changed-checkout") == "revision changed during verification"
    assert failures == {"X64": 2, "ARM64": 7, "wrapper-compare": 1,
                        "wrapper/interrupted": "missing completion"}, failures


def check_isolation(path):
    # Run against real Git metadata without changing the developer's checkout.
    dev, frozen = path / "dev", path / "frozen"
    dev.mkdir()

    def git(*args):
        return subprocess.check_output(["git", "-c", "user.name=Test", "-c", "user.email=test@example.com",
                                        *args], cwd=dev, text=True).strip()

    git("init", "-q")
    git("commit", "-qm", "candidate", "--allow-empty")
    revision = git("rev-parse", "HEAD")
    git("worktree", "add", "-q", "--detach", str(frozen), revision)
    git("commit", "-qm", "next", "--allow-empty")
    later = git("rev-parse", "HEAD")
    (dev / "editing").touch()
    verify_candidate(revision, frozen)
    reject = TestCase().assertRaisesRegex
    # A clean tree at another revision used to pass. Exercise the CLI so
    # skipping the identity check or accepting a partial schedule fails here.
    for expected, extra, reason in ((later, [], "revision"), (revision, ["--component", "core"], "complete")):
        args = ["linux.py", "--arch", "both", "--candidate", expected, *extra]
        errors = io.StringIO()
        with chdir(frozen), patch("sys.argv", args), redirect_stderr(errors), patch.object(Run, "task") as task:
            with TestCase().assertRaises(SystemExit):
                main()
            assert reason in errors.getvalue(), errors.getvalue()
            task.assert_not_called()
    # Inject an uncommitted change after a successful last branch.
    # HEAD still matches and each branch returned a complete result.
    logs = path / "during"

    def branch(run, arch, *command):
        target = logs / arch
        target.mkdir()
        (target / "result.json").write_text('{"failures": {}}')
        run.records[arch] = dict(status=0)
        if arch == local_plan(None)[-1][0]:
            (frozen / "editing").touch()

    args = ["linux.py", "--arch", "both", "--candidate", revision, "--logs", str(logs)]
    with chdir(frozen), patch("sys.argv", args), patch.object(Run, "task", branch):
        assert main() == 1
    report = json.loads((logs / "result.json").read_text())
    assert "clean" in str(report["failures"]) and all(report["tasks"][arch]["status"] == 0 for arch, _ in local_plan(None))
    with reject(ValueError, "clean"):
        verify_candidate(revision, frozen)
    (frozen / "editing").unlink()
    git("-C", str(frozen), "switch", "-qc", "editable")
    with reject(ValueError, "detached"):
        verify_candidate(revision, frozen)
    git("switch", "-q", "--detach")
    (dev / "editing").unlink()
    with reject(ValueError, "linked"):
        verify_candidate(later, dev)


def native(path, arch, failures, component="native"):
    run = Run(path)
    calls = {}

    def task(name, *command):
        assert name not in calls, name
        calls[name] = command
        code = failures.get(name, 0)
        run.records[name] = dict(status=code, seconds=1)
        return code == 0

    run.task = task
    verify(run, arch, component, checks)
    assert run.finish() == int(bool(failures))
    assert json.loads((path / "result.json").read_text())["failures"] == failures
    # Check the real standalone targets, including the catalogue hash check
    # and the different target that rebuilds the exporter and documentation.
    names = ([k for k, row in checks.items() if row["lane"] == "native"]
             if component == "native" else [component])
    expected = names + ["wrapper-lock", "wrapper-clean"]
    if component == "native":
        if arch == "X64":
            expected.extend(["catalogue-review", "review-rebuild"])
            assert calls["review-rebuild"] == ("nix", "build", "--no-update-lock-file", "--rebuild",
                                               "--cores", "1", "--no-link", "-L", ".#review")
            assert list(calls).index("catalogue-review") < list(calls).index("review-rebuild")
            for name, row in checks.items():
                if row["lane"] != "independent":
                    continue
                expected.append(name)
                assert f".#checks.{platform.machine()}-linux.{name}" in calls[name]
        expected += ["haskell", "combined", "flake", "wrapper-controls", "promotion-controls",
                     "browser-input-controls", "nix-output-controls", "haddock-controls", "dependency-controls",
                     "versions-controls", "predecessor", "documents", "reservations", "receipts"]
        assert calls["nix-output-controls"] == ("python3", "-B", "-m", "unittest", "discover",
                                                 "-s", "test", "-p", "nix_*_test.py")
        expected.append("pinned-editions")
        assert calls["pinned-editions"] == ("nix", "run", "--no-update-lock-file", ".#sources.fetch")
    assert not any("--external" in command for command in calls.values())
    prefix = ("nix", "build", "--no-update-lock-file")
    for name in names:
        target = f".#checks.{platform.machine()}-linux.{name}"
        assert calls[name] == (*prefix, "-L", "--no-link", target)
        if arch == "ARM64" and name not in failures:
            rebuild = name + "-rebuild"
            expected.append(rebuild)
            package = checks[name]["rebuild"]
            start = name
            if name in ("laws", "catalogue"):
                start = name + "-install"
                expected.append(start)
                assert calls[start] == (*prefix, "--no-link", "-L", ".#" + package)
            assert list(calls).index(start) < list(calls).index(rebuild)
            assert calls[rebuild] == (*prefix, "--rebuild", "--no-link", "-L", ".#" + package)
            if name == "catalogue":
                expected.extend(["tests-install", "tests-rebuild"])
                assert calls["tests-install"] == (*prefix, "--no-link", "-L", ".#tests")
                assert calls["tests-rebuild"] == (*prefix, "--rebuild", "--no-link", "-L", ".#tests")
    assert set(calls) == set(expected), calls



def overlap(path):
    # Hold a synthetic download and runtime check open until the
    # independent comparisons start. No assertion about host speed.
    run = Run(path)
    ready, compiling, tests = Event(), Event(), Event()

    def task(name, *command):
        if name == "pinned-editions":
            assert compiling.wait(5), "rebuild waited on the edition download"
            ready.set()
        if name == "core-rebuild":
            compiling.set()
        if name in ("laws", "catalogue", "haskell", "receipts", "combined"):
            assert ready.is_set(), "started a pinned consumer before fetching editions"
        if name == "catalogue":
            assert tests.wait(5), "rebuild waited on the entire catalogue check"
        if name == "tests-rebuild":
            tests.set()
        run.records[name] = dict(status=0)
        return True

    run.task = task
    verify(run, "ARM64", "native", checks)
    assert ready.is_set() and tests.is_set()


def check_local_plan(path):
    # Compare commands, not branch labels. Any new difference between the
    # two schedules must also appear in the local run. Even identical rebuild
    # comparisons are deliberate, so compare those with multiplicity.
    def commands(plan):
        calls = Counter()
        for arch, component in plan:
            run = Run(path)

            def task(name, *command):
                # A standalone web shell may run npm and reload together.
                if name == "web-shell":
                    for line in command[-1].splitlines():
                        calls[name, (*command[:-1], line)] += 1
                else:
                    calls[name, command] += 1
                run.records[name] = dict(status=0)
                return True

            run.task = task
            verify(run, arch, component, checks)
        return calls

    def check_plan(actual, reference):
        assert actual.keys() == reference.keys(), actual.keys() ^ reference.keys()
        for (name, command), count in actual.items():
            if "--rebuild" in command:
                assert count == reference[name, command], name
        # Independently require all three environments and the distinct
        # checks. Comparing with verify() alone would miss a shared omission.
        counts = Counter()
        for (name, cmd), count in actual.items():
            counts[name] += count
        for check, row in checks.items():
            if row["lane"] == "native":
                assert counts[check + "-rebuild"] == 1
        for name in ("site-rebuild", "wrapper-revision", "wrapper-compare"):
            assert counts[name] == 2, name
        assert not any("--external" in command for _, command in actual)
        assert counts["pinned-editions"] == 1
        assert counts["tests-rebuild"] == 1
        assert counts["site_controls"] == 1
        assert counts["catalogue-review"] == 1
        command, = (cmd for name, cmd in actual if name == "catalogue-review")
        assert command[-5:-1] == (".#review", "-c", "node", "review/compare.mjs")
        assert actual["receipts", ("nix", "run", "--no-update-lock-file", ".#history")] == 1
        assert counts["haskell"] == counts["combined"] == 1
        assert counts["web-shell"] == 2
        develop = ("nix", "develop", "--no-update-lock-file")
        cabal = ("cabal", "test", "all", "--test-show-details=direct")
        assert actual["haskell", (*develop, ".#haskell", "-c", *cabal)] == 1
        combined, = (cmd for name, cmd in actual if name == "combined")
        assert combined[:-1] == (*develop, "-c", "bash", "-euc")
        assert 'PATH="$FUNCTORIUM_CABAL_PATH" ' + " ".join(cabal) in combined[-1].splitlines()
        assert "npm test" in combined[-1].splitlines()
        assert '"$FUNCTORIUM_SOURCES" --inventory' in combined[-1].splitlines()
        assert "python3 -B test/public_homes.py" in combined[-1].splitlines()
        for line in ("npm test", "python3 test/dev.py"):
            assert actual["web-shell", (*develop, ".#web", "-c", "bash", "-euc", line)] == 1

    hosted = [(arch, component) for arch in ("ARM64", "X64") for component in ("native", "site")]
    reference = commands(hosted)
    assert sum(count for (name, _), count in reference.items() if name == "catalogue-review") == 1
    actual = commands(local_plan(None))
    check_plan(actual, reference)
    for component in ("native", "web", "integration"):
        assert commands(local_plan(component)) == commands([("ARM64", component), ("X64", component)])


with tempfile.TemporaryDirectory() as tmp, redirect_stdout(io.StringIO()):
    root = Path(tmp)
    check(root)
    check_isolation(root)
    check_local_plan(root)
    overlap(root)
    native(root, "X64", {})
    native(root, "X64", {"catalogue-review": 1})
    native(root, "X64", {"review-rebuild": 1})
    native(root, "X64", {"sources": 1})
    native(root, "X64", {"pinned-editions": 2})
    native(root, "ARM64", {})
    checks["extra"] = extra
    native(root, "ARM64", {"extra-rebuild": 1})
    del checks["extra"]
    native(root, "ARM64", {"core-rebuild": 7, "evidence": 3, "catalogue-rebuild": 8, "tests-rebuild": 4, "combined": 2})
    native(root, "ARM64", {}, component="laws")
    # The forward evidence tests can all pass and its installed bytes
    # still disagree. Keep this failure on the rebuild in both schedules.
    for component in ("native", "evidence"):
        native(root, "ARM64", {"evidence-rebuild": 1}, component=component)
print("Linux supervisor controls passed")
