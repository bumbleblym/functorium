"""Exercise the same process boundary as the browser jobs, without a browser."""

from contextlib import redirect_stderr, redirect_stdout
from io import BytesIO, StringIO
from pathlib import Path
import os
import subprocess
import sys
import tempfile
from itertools import zip_longest
import json
from types import SimpleNamespace

from browsers import run_matrix
from browser import open_windows, run_all, run_batches, timed


def reject(item):
    if item != "pass":
        raise AssertionError(item)


def batch(items):
    run_all(items, reject)


def check_early_report():
    log = StringIO()

    def fail(case):
        if case == "second":
            # The first cause must already be visible while the worker
            # can still discover another independent failure.
            message = log.getvalue()
            assert f"engine/first pid={os.getpid()}" in message
            assert "Reproduce with run first" in message and "AssertionError: bad first" in message
        with timed(f"engine/{case}", f"run {case}"):
            raise AssertionError("bad " + case)

    with redirect_stdout(log):
        try:
            run_all(["first", "second"], fail)
        except ExceptionGroup as failures:
            assert [str(exc) for exc in failures.exceptions] == ["bad first", "bad second"]
        else:
            raise AssertionError("early logging swallowed browser failures")


def check_windows():
    def pipe(messages):
        data = b"".join(json.dumps(m).encode() + b"\0" for m in messages)
        return SimpleNamespace(stdin=BytesIO(), stdout=BytesIO(data))

    urls = ["http://localhost:1001/", "http://localhost:1002/"]
    browser = pipe([{"method": "Target.targetCreated"}] +
                   [{"id": 1, "result": result} for key in ["a", "b"]
                    for result in [{"browserContextId": key}, {"targetId": key}]])
    open_windows(browser, urls)
    commands = [json.loads(s) for s in browser.stdin.getvalue().split(b"\0") if s]
    assert [c["method"] for c in commands] == ["Target.createBrowserContext", "Target.createTarget"] * 2
    assert [c["params"] for c in commands[1::2]] == [
        dict(url=url, browserContextId=key, newWindow=True) for url, key in zip(urls, ["a", "b"])]
    for messages in [[], [{"id": 1, "error": "refused"}]]:
        try:
            open_windows(pipe(messages), urls)
        except RuntimeError:
            continue
        raise AssertionError("missing Chrome response went unnoticed")


def check_wrapper():
    def job(name, *lines, status=0):
        return name, [sys.executable, "-c", f"print({chr(10).join(lines)!r}); raise SystemExit({status})"]

    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        log = StringIO()
        with redirect_stderr(log):
            result = run_matrix(root, [
                job("broken", "Worker started broken/2 pid=42", "Worker failed broken/2 pid=42", status=7),
                job("killed", "Worker started killed/1 pid=43", status=9),
                job("post", "Worker started post/1 pid=44", *(f"Passed post/{n}" for n in range(150)),
                    "Worker finished post/1 pid=44", "Harness finished post", status=1),
                job("incomplete", "Passed incomplete/example"),
                ("launch", [str(root / "missing")]),
                job("last", "Harness finished last")])
        errors = log.getvalue()
        assert result == 1 and errors.count("FAILED ") == 5, errors
        for message in ["broken exit=7", "failed [broken/2 pid=42]", "unfinished [killed/1 pid=43]",
                        "post exit=1", "after harness completion", "incomplete exit=0",
                        "harness did not finish", "wrapper launch"]:
            assert message in errors, errors
        matrix = json.loads((root / "matrix.json").read_text())
        assert matrix["status"] == result
        assert {k: v["error"].split()[0] for k, v in matrix["engines"].items() if "error" in v} == {
            "broken": "worker", "killed": "worker", "post": "harness",
            "incomplete": "harness", "launch": "wrapper"}
        post = (root / "post.log").read_text()
        assert post.count("Passed post/") == 150 and "Wrapper post exit=1" in post
        assert (root / "last.log").read_text().startswith("Harness finished last\nWrapper last exit=0")
        assert run_matrix(root, [job("ok", "Harness finished ok")]) == 0


def check_launcher():
    # Reproduce the real failure without touching the user's login profile.
    # Use the documented command with tiny harnesses and the real supervisor.
    with tempfile.TemporaryDirectory() as tmp:
        home = Path(tmp)
        (home / ".bash_logout").write_text("echo LOGOUT >&2\nfalse\n")
        repo = home / "repo"
        test = repo / "test"
        test.mkdir(parents=True)
        (test / "browsers.py").symlink_to(Path(__file__).with_name("browsers.py").resolve())
        for script in ("browser.py", "render.py"):
            (test / script).write_text("""
import os, sys
name = "chrome" if __file__.endswith("browser.py") else sys.argv[1]
key = f"{name}/1 pid={os.getpid()}"
print("Worker started", key)
print("Passed", name)
print("Worker finished", key)
print("Harness finished", name)
""")
        logs = home / "browser-logs"
        launch, = (line for line in Path("TESTING.md").read_text().splitlines()
                   if "test/browsers.py ../browser-logs" in line)
        assert launch.startswith("exec ")
        env = dict(os.environ, HOME=tmp, SHLVL="0", BASH_ENV="")

        def shell(command):
            proc = subprocess.run(["bash", "--noprofile", "--norc", "-lec", command], cwd=repo,
                                  env=env, text=True, capture_output=True)
            return proc, json.loads((logs / "result.json").read_text())

        # A perfectly successful matrix used to be followed by exit 0 in
        # a waiting loop. Under errexit the failing logout hook wins.
        old, report = shell(launch.removeprefix("exec ") + "; exit 0")
        assert old.returncode == 1 and "LOGOUT" in old.stderr and report["status"] == 0, old
        passed, report = shell(launch)
        assert passed.returncode == report["status"] == 0 and "LOGOUT" not in passed.stderr, passed
        assert all(row["status"] == 0 for row in report["wrapper"]["engines"].values())

        # A real failure outside the matrix must survive even with a
        # complete success record from every harness.
        shim = home / "python-launcher"
        shim.write_text("#!/usr/bin/env bash\npython3 \"$@\" || exit $?\nexit 17\n")
        shim.chmod(0o700)
        failed, report = shell(launch + ' --launcher "$HOME/python-launcher"')
        assert report["wrapper"]["status"] == 0
        assert failed.returncode == report["launcher"]["status"] == report["status"] == 17
        assert "outer launcher exit=17 after wrapper exit=0" in failed.stderr, failed
        # A stale matrix.json cannot stand in for a wrapper that never ran.
        missing, report = shell(launch + ' --launcher "$HOME/absent"')
        assert missing.returncode and not report["wrapper"] and "outer launcher" in missing.stderr
        shim.write_text("""#!/usr/bin/env bash
printf '{"pid":%d,"engines":{}}' "$$" > ../browser-logs/matrix.json
exit 19
""")
        killed, report = shell(launch + ' --launcher "$HOME/python-launcher"')
        assert killed.returncode == 19 and "wrapper pid=" in killed.stderr and "did not finish" in killed.stderr


if __name__ == "__main__":
    check_early_report()
    check_windows()
    check_wrapper()
    check_launcher()
    run_batches(["pass"] * 3, 3, batch)
    for workers in (1, 3):
        items = ["a", "b", "pass", "c", "d", "e"]
        try:
            run_batches(items, workers, batch, "negative-control")
        except ExceptionGroup as failures:
            groups = [failures] if workers == 1 else failures.exceptions
            assert len(groups) == workers
            for index, group in enumerate(groups, 1):
                assert any(f"negative-control/{index} pid=" in note for note in group.__notes__)
            assert sorted(str(exc) for group in groups for exc in group.exceptions) == list("abcde")
        else:
            raise AssertionError("browser failures did not fail the run")
    # Include uneven batches. Each rejected input must reach the caller
    # exactly once, in the original order within its worker.
    for workers in (3, 4, 6):
        items = [str(i) for i in range(workers * 2 + 1)]
        try:
            run_batches(items, workers, batch, "negative-control")
        except ExceptionGroup as failures:
            actual = [[str(exc) for exc in group.exceptions] for group in failures.exceptions]
            assert len(actual) == workers, actual
            assert [x for row in zip_longest(*actual) for x in row if x is not None] == items, actual
        else:
            raise AssertionError("lost browser failures")
    print("Every failing browser batch and independent case reached the caller")
