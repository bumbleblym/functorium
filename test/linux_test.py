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
    names = list(schedule(checks)["native"]) if component == "native" else [component]
    expected = names + ["wrapper-lock", "wrapper-clean"]
    if component == "native":
        if arch == "X64":
            for name in schedule(checks)["independent"]:
                expected.append(name)
                assert f".#checks.{platform.machine()}-linux.{name}" in calls[name]
        expected += ["haskell", "combined", "flake", "wrapper-controls", "promotion-controls",
                     "haddock-controls", "dependency-controls", "versions-controls", "predecessor"]
        assert list(calls).index("haskell") < list(calls).index("combined")
    prefix = ("nix", "build", "--no-update-lock-file")
    assert [k for k in calls if k in names] == names
    for name in names:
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
                calls[(name, command)] += 1
                run.records[name] = dict(status=0)
                return True

            run.task = task
            verify(run, arch, component, checks)
        return calls

    reference = commands([("ARM64", None), ("X64", None)])
    actual = commands(local_plan(None))
    assert actual.keys() == reference.keys(), actual.keys() ^ reference.keys()
    for (name, command), count in actual.items():
        if "--rebuild" in command:
            assert count == reference[name, command], name
        if name in ("haskell", "combined"):
            assert count == 1 and reference[name, command] == 2
    assert any("test/dev.py" in arg for _, cmd in actual for arg in cmd)
    assert sum(n for (key, _), n in actual.items() if key == "site-rebuild") == 2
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
