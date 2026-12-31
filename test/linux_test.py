"""Fault controls use small commands, never start a second Nix build."""
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import platform
import tempfile

from linux import Run, verify, inventory, schedule, local_plan, check_revision

checks = inventory(platform.machine() + "-linux")
extra = dict(lane="native", requires=["laws"], rebuild="extra")
assert "extra" in schedule({**checks, "extra": extra})["native"]


def check(path):
    run = Run(path)
    # Model an outer shell's failing teardown. exec must replace that shell.
    for status in (0, 19):
        assert run.task(f"logout-{status}", "bash", "-ec",
                        f"trap 'exit 1' EXIT; exec bash -c 'exit {status}'") == (status == 0)
        if status == 0:
            assert run.finish() == 0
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
    assert failures == {"logout-19": 19, "X64": 2, "ARM64": 7, "wrapper-compare": 1,
                        "wrapper/interrupted": "missing completion"}, failures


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
    report = path / "summary.md"
    report.write_text("")
    assert run.finish(report) == int(bool(failures))
    assert json.loads((path / "result.json").read_text())["failures"] == failures
    for name in calls:
        outcome = f"exit {failures[name]}" if name in failures else "passed"
        assert f"| `{name}` | {outcome} |" in report.read_text()

    # Check the real standalone targets, including the catalogue hash check
    # and the different target that rebuilds the exporter and documentation.
    names = ([k for k, row in checks.items() if row["lane"] == "native"]
             if component == "native" else [component])
    expected = names + ["wrapper-lock", "wrapper-clean"]
    if component == "native":
        if arch == "X64":
            for name, row in checks.items():
                if row["lane"] != "independent":
                    continue
                expected.append(name)
                assert f".#checks.{platform.machine()}-linux.{name}" in calls[name]
        expected += ["haskell", "combined", "flake", "wrapper-controls", "promotion-controls",
                     "haddock-controls", "dependency-controls", "versions-controls", "predecessor"]
        assert list(calls).index("haskell") < list(calls).index("combined")
    prefix = ("nix", "build", "--no-update-lock-file")
    for name in names:
        if component == "native":
            for dependency in checks[name]["requires"]:
                assert list(calls).index(dependency) < list(calls).index(name)
        target = f".#checks.{platform.machine()}-linux.{name}"
        assert calls[name] == (*prefix, "-L", "--no-link", target)
        if arch == "ARM64" and name not in failures:
            rebuild = name + "-rebuild"
            expected.append(rebuild)
            assert list(calls).index(name) < list(calls).index(rebuild)
            package = checks[name]["rebuild"]
            assert calls[rebuild] == (*prefix, "--rebuild", "--no-link", "-L", ".#" + package)
    assert set(calls) == set(expected), calls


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
            if name in ("haskell", "combined", "site_controls") or (name == "web-shell" and command[-1] == "npm test"):
                assert reference[name, command] == 2, name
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
        assert counts["site_controls"] == 1
        assert counts["haskell"] == counts["combined"] == 1
        assert counts["web-shell"] == 2
        develop = ("nix", "develop", "--no-update-lock-file")
        cabal = ("cabal", "test", "all", "--test-show-details=direct")
        assert actual["haskell", (*develop, ".#haskell", "-c", *cabal)] == 1
        combined, = (cmd for name, cmd in actual if name == "combined")
        assert combined[:-1] == (*develop, "-c", "bash", "-euc")
        assert 'PATH="$FUNCTORIUM_CABAL_PATH" ' + " ".join(cabal) in combined[-1].splitlines()
        assert "npm test" in combined[-1].splitlines()
        assert "python3 -B test/module-inventory.py" in combined[-1].splitlines()
        for line in ("npm test", "python3 test/dev.py"):
            assert actual["web-shell", (*develop, ".#web", "-c", "bash", "-euc", line)] == 1

    reference = commands([("ARM64", None), ("X64", None)])
    actual = commands(local_plan(None))
    check_plan(actual, reference)
    for name, command in actual:
        if name in ("site_controls", "web-shell", "haskell", "combined") or "--rebuild" in command:
            # Mutate the reference too. The independent contract must catch a
            # shared omission even when both schedules make the same mistake.
            broken, missing = actual.copy(), reference.copy()
            del broken[name, command], missing[name, command]
            try:
                check_plan(broken, missing)
            except AssertionError:
                pass
            else:
                raise AssertionError(f"Accepted missing task {name}")
    for component in ("native", "web", "integration"):
        assert commands(local_plan(component)) == commands([("ARM64", component), ("X64", component)])


with tempfile.TemporaryDirectory() as tmp, redirect_stdout(io.StringIO()):
    root = Path(tmp)
    check(root)
    check_local_plan(root)
    native(root, "X64", {})
    native(root, "ARM64", {})
    checks["extra"] = extra
    native(root, "ARM64", {"extra-rebuild": 1})
    del checks["extra"]
    native(root, "ARM64", {"core-rebuild": 7, "evidence": 3, "catalogue-rebuild": 8, "combined": 2})
    native(root, "ARM64", {}, component="laws")
    # The forward evidence tests can all pass and its installed bytes
    # still disagree. Keep this failure on the rebuild in both schedules.
    for component in ("native", "evidence"):
        native(root, "ARM64", {"evidence-rebuild": 1}, component=component)
print("Linux supervisor controls passed")
