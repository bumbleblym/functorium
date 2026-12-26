"""Fault controls use small commands, never start a second Nix build."""
from concurrent.futures import ThreadPoolExecutor
from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import tempfile

from linux import Run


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
    run.task("wrapper-compare", "false")
    run.records["interrupted"] = {"pid": 123}
    run.task("bad-launch", str(path / "missing"))
    assert run.finish() == 1
    failures = json.loads((path / "result.json").read_text())["failures"]
    assert "FileNotFoundError" in failures.pop("wrapper/bad-launch")
    assert failures == {"logout-19": 19, "X64": 2, "ARM64": 7, "wrapper-compare": 1,
                        "wrapper/interrupted": "missing completion"}, failures


with tempfile.TemporaryDirectory() as tmp, redirect_stdout(io.StringIO()):
    check(Path(tmp))
print("Linux supervisor controls passed")
