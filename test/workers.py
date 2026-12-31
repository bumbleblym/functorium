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
from unittest.mock import Mock, patch

from browsers import BUDGETS, ENGINES, PLAYWRIGHT, diagnose, run_matrix
from performance import compositor, frame_intervals
from timing import PREFIX, measurements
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

        # WebKit can exit before reaching the worker barrier. Every
        # independent command, including Chromium, still has to run.
        interrupted = [job("chromium", "Budget started chromium", "Budget finished chromium",
                           "Worker started chromium/1 pid=8", "Worker finished chromium/1 pid=8",
                           "Harness finished chromium"),
                       job("webkit", "Budget started webkit", status=9),
                       job("last", "Harness finished last")]
        assert run_matrix(root, interrupted, isolate=True) == 1
        rows = json.loads((root / "matrix.json").read_text())["engines"]
        assert rows["webkit"]["error"] == "budget unfinished"
        assert rows["chromium"]["status"] == rows["last"]["status"] == 0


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
def event(phase):
    with open("order", "a") as out:
        print(phase, name, file=out)

event("budget")
print("Budget started", name)
print("Timing diagnostic: late frame")
print("Budget failed" if os.getenv("CONTROL_BUDGET_FAILURE") == name else "Budget finished", name)
if "--wait-for-workers" in sys.argv:
    print("Workers ready", flush=True)
    assert input() == "start"
event("worker")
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
            (repo / "order").write_text("")
            proc = subprocess.run(["bash", "--noprofile", "--norc", "-lec", command], cwd=repo,
                                  env=env, text=True, capture_output=True)
            return proc, json.loads((logs / "result.json").read_text())

        # A perfectly successful matrix used to be followed by exit 0 in
        # a waiting loop. Under errexit the failing logout hook wins.
        old, report = shell(launch.removeprefix("exec ") + "; exit 0")
        assert old.returncode == 1 and "LOGOUT" in old.stderr and report["status"] == 0, old
        passed, report = shell(launch)
        assert passed.returncode == report["status"] == 0 and "LOGOUT" not in passed.stderr, passed
        engines = report["wrapper"]["engines"]
        assert set(engines) == set(ENGINES)
        assert all(row["status"] == 0 for row in engines.values())
        assert all(row["timingDiagnostics"] == ["late frame"] for row in engines.values())

        def isolated(events):
            # Only the cold start and the build-release barrier depend on
            # order. Each engine must finish timing before any worker.
            budgets, workers = events[:len(engines)], events[len(engines):]
            assert sorted(budgets) == sorted("budget "+n for n in engines)
            assert sorted(workers) == sorted("worker "+n for n in engines)
            assert budgets[0] == "budget webkit" and budgets[-1] == "budget chromium"

        order = (repo / "order").read_text().splitlines()
        isolated(order)
        for bad in (order[:-1], order[1:]+order[:1], [order[0], *order[2:], order[1]]):
            try:
                isolated(bad)
            except AssertionError:
                continue
            raise AssertionError(("incomplete or overlapping browser run", bad))

        # A WebKit failure cannot release workers early, lose Chromium's
        # budget or be hidden by a successful worker process.
        env["CONTROL_BUDGET_FAILURE"] = "webkit"
        failed, report = shell(launch)
        assert failed.returncode == report["status"] == 1
        isolated((repo / "order").read_text().splitlines())
        assert report["wrapper"]["engines"]["webkit"]["error"] == "budget failed"
        del env["CONTROL_BUDGET_FAILURE"]

        # A zero exit and a harness footer alone cannot establish that any
        # browser work ran, or that each worker actually finished once.
        for name in engines:
            before = [f"Budget {phase} {name}" for phase in ("started", "finished")]
            footer = [f"Harness finished {name}"]
            start, end = (f"Worker {phase} {name}/1 pid=8" for phase in ("started", "finished"))
            for bad in ([], [end], [start], [start, start, end], [start, end, end],
                        [end, start], [start, *footer, end]):
                assert diagnose(name, 0, before + bad + footer), (name, bad)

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


def check_publication(render):
    # Fresh groups in one worker can read the same input. A second run
    # at the same path must observe a replacement, even in one interpreter.
    seen = []
    def inspect(browser, url):
        assert not browser.errors
        seen.append(browser.publication()["revision"])
    engine = Mock(name="driver")
    engine.name = "test"
    with patch.object(render, "GROUPS", {"first": (inspect,), "second": (inspect,)}), \
         patch.object(Path, "read_bytes", side_effect=[b'{"revision":1}', b'{"revision":2}']*2) as read, \
         redirect_stdout(StringIO()):
        for _ in range(2):
            render.run(engine, "example", ["first", "second"], [])
        assert seen == [1, 1, 2, 2] and read.call_count == 2, seen


def check_budget_phases():
    # Use the real argument parser, batch lifetime, and a child interpreter.
    # The Linux site checks don't need the browser binaries or Python bindings.
    with patch.dict(sys.modules, {'PIL': SimpleNamespace(Image=None, ImageChops=None),
                                  'playwright.sync_api': SimpleNamespace(sync_playwright=None)}):
        import render

    check_publication(render)
    plan = render.pool_order()
    render.check_partition(plan)
    render.reject(render.check_partition, plan[:-1])
    render.reject(render.check_partition, plan[:-1] + [plan[-2]])
    render.reject(render.check_partition, plan[1:] + plan[:1])
    import browser
    with tempfile.TemporaryDirectory() as tmp:
        events = Path(tmp) / 'events'
        for script in {'load.py', *filter(None, BUDGETS.values())}:
            (Path(tmp) / script).write_text("""
import os
from pathlib import Path
with Path(__file__).with_name('events').open('a') as log:
    import sys
    print('budget', Path(__file__).name, os.getpid(), *sys.argv[1:], file=log)
raise SystemExit(int(os.environ['LOAD_EXIT' if Path(__file__).name=='load.py' else 'BUDGET_EXIT']))
""")

        # The hosted development probe uses the full WebKit budgets
        # in isolation. An early failure must still produce load data.
        tests = Path(__file__).resolve().parent
        probe = Path(tmp) / 'probe.py'
        probe.write_bytes((tests / probe.name).read_bytes())
        for motion, loading in [(0, 0), (1, 0), (0, 1)]:
            events.write_text('')
            result = subprocess.run([sys.executable, '-B', probe], capture_output=True,
                env=dict(os.environ, PYTHONPATH=str(tests), BUDGET_EXIT=str(motion), LOAD_EXIT=str(loading)))
            assert bool(result.returncode) == bool(motion or loading), result
            rows = [line.split() for line in events.read_text().splitlines()]
            assert [(r[1], *r[3:]) for r in rows] == [(BUDGETS['webkit'],), ('load.py', 'webkit')]

        def run(*args, budget=0, load=0, worker_error=False):
            events.write_text('')
            log = StringIO()

            def batch(name, sizes, groups):
                with events.open('a') as out:
                    print(name, *groups, file=out)
                if worker_error:
                    raise AssertionError('worker control')

            chrome = args[:1] == ('chrome',)
            if chrome:
                args = args[1:]
            with patch.object(browser, '__file__', str(Path(tmp) / 'browser.py')), \
                 patch.object(browser, 'run_chrome', lambda cmd, sizes, n: browser.worker('chrome/1', cmd, lambda c: batch('chrome', sizes, c))), \
                 patch.object(render, '__file__', str(Path(tmp) / 'render.py')), \
                 patch.object(render, 'batch', batch), patch.object(sys, 'argv', ['render.py', *args]), \
                 patch.dict(os.environ, BUDGET_EXIT=str(budget), LOAD_EXIT=str(load)), redirect_stdout(log), redirect_stderr(log):
                try:
                    (browser if chrome else render).main()
                except ExceptionGroup as failures:
                    assert budget or load or worker_error, failures
                    assert 'Harness finished' not in log.getvalue()
                else:
                    assert not (budget or load or worker_error), 'failed phase passed'
            return events.read_text().splitlines(), log.getvalue().splitlines()

        # Capture the real parser's plan without forking a test double.
        # Explicit groups and shard membership must never inherit a full
        # pool's ordering, even with the same number of workers.
        def planned(groups, workers, check, engine):
            assert workers == 4
            browser.worker(engine + '/1', groups, check)

        with patch.object(render, 'run_batches', planned):
            def selection(*options):
                rows, _ = run(PLAYWRIGHT[0], '--workers', '4', *options)
                return rows[-1].split()[1:]

            assert selection() == plan
            requested = list(reversed(render.GROUPS))
            assert selection(*(arg for g in requested for arg in ('--group', g))) == requested
            assert selection('--shard', '2/2') == list(render.GROUPS)[1::2]

        rows, _ = run()
        probes, batches = rows[:-len(PLAYWRIGHT)], rows[-len(PLAYWRIGHT):]
        assert probes[0].split()[1] == BUDGETS['webkit']
        assert sorted(row.split()[1] for row in probes) == sorted(
            phase for engine in PLAYWRIGHT for phase in (BUDGETS[engine], 'load.py') if phase)
        assert sorted(row.split()[0] for row in batches) == sorted(PLAYWRIGHT)
        for engine, script in BUDGETS.items():
            arguments = ['chrome', 'local-chrome', '--flag'] if engine=='chrome' else [engine]
            full, log = run(*arguments)
            probes = [script, 'load.py'] if script else ['load.py']
            assert [r.split()[1] for r in full[:-1]] == probes
            for record in full[:-1]:
                phase, filename, pid, *params = record.split()
                assert phase == 'budget' and int(pid) != os.getpid()
                assert params == (arguments if filename=='load.py' else [])
            worker = 'chrome local-chrome --flag' if engine=='chrome' else engine+' '+' '.join(render.GROUPS)
            assert full[-1] == worker
            assert diagnose(engine, 0, log) is None
            assert diagnose(engine, 1, ['Budget started ' + engine]) == 'budget unfinished'
            late = [f'Budget started {engine}', 'Worker started pool/1 pid=42',
                    f'Budget finished {engine}', 'Worker finished pool/1 pid=42', f'Harness finished {engine}']
            assert 'before budget finished' in diagnose(engine, 0, late)
            for records in ([], ['started', 'finished'] * 2):
                messages = [f'Budget {s} {engine}' for s in records] + ['Harness finished ' + engine]
                assert 'invalid budget record' in diagnose(engine, 0, messages)
            if engine=='chrome':
                assert run('chrome','--viewport','400x800')[0]==['chrome google-chrome']
            else:
                for options in (['--group', 'counts'], ['--viewport', '400x800'], ['--typography']):
                    rows, _ = run(engine, *options)
                    assert len(rows) == 1 and rows[0].startswith(engine + ' ')
                first, _ = run(engine, '--shard', '1/2')
                second, _ = run(engine, '--shard', '2/2')
                assert [r.split()[1] for r in first[:-1]] == probes and len(second) == 1
                parts = [batch.split()[1:] for batch in (first[-1], second[0])]
                assert all(parts) and sorted(sum(parts, [])) == sorted(render.GROUPS)
            cases = [(0, 0, True), (0, 7, False), (0, 7, True)]
            if script:
                cases += [(7, 0, False), (7, 0, True), (7, 7, True)]
            for budget, load, worker_error in cases:
                rows, log = run(*arguments, budget=budget, load=load, worker_error=worker_error)
                assert [r.split()[1] for r in rows[:-1]] == probes and rows[-1]==worker
                cause = diagnose(engine, 1, log)
                assert ('budget failed' in cause) == bool(budget or load), cause
                assert ('worker' in cause) == worker_error, cause


def check_timing_policy():
    from load import check, controls, LIMIT_BYTES
    from outliers import Outliers, verify
    from performance import deadline, frame_p90, frame_work, motion_samples, wheel_budget
    with patch.dict(sys.modules, {'PIL': SimpleNamespace(Image=None, ImageChops=None),
                                  'playwright.sync_api': SimpleNamespace(sync_playwright=None)}):
        from mobile import budget, wall
        from firefox import budget as firefox_budget

    def late():
        check('chrome', 'Atlas', 9000, 1200, 400_000, True)

    def repeat():
        def sample():
            trace = Outliers()
            trace.frame('open', [81], 0, 80)
            return trace
        verify('example', sample, report=lambda *a, **kw: None)

    def wheel_pair():
        # First cold Bifrost opening on the EPYC 7763, then a fresh visit.
        # Neither individual gap reaches 45 ms. The adjacent pair recurs.
        starts = iter(([3.2, 31.4, 37.7], [2.1, 32.5, 36.0]))
        def sample():
            trace = Outliers()
            wall('open', next(starts) + [25]*18, trace)
            return trace
        verify('cold bifrost', sample, report=lambda *a, **kw: None)
        assert not list(starts)

    def sparse(draw):
        intervals = [draw]*11
        return dict(gaps=intervals, display=intervals, cpu=[2]*11,
                    poses=10, motion=draw, firstChange=1)

    # One missed deadline in an otherwise fast series is invisible at p90.
    def boundary(delay):
        draws = [(delay + i*17)*1000 for i in range(24)]
        wheel_budget('boundary', 0, draws, draws[-1]+17000)

    # Eight real draws across a complete close, including a 197 ms gap.
    # A short series alone does not establish dropped frames.
    frames = [14, 36, 233, 303, 426, 438, 455, 472]
    def closing(times=frames, losses=21):
        wheel_budget('close', 0, [t*1000 for t in times], 480000, dropped=losses)

    def slow(poses=6, *, missing=False):
        # A lost refresh shortens the series. The poses and CPU readings
        # that did arrive must still be valid, even after a severe stall.
        data = dict(gaps=[200]+[17]*6, cpu=[2]*7, poses=poses, motion=200, firstChange=1)
        if not missing:
            data['display'] = [200]+[17]*6
        budget('open', data, Outliers())

    def rejects(operation, reason=None):
        try:
            operation()
        except AssertionError as error:
            assert reason is None or reason in str(error), (reason, error)
            return
        raise AssertionError(f'Unexpected success for {operation}')

    # The same real limit predicates run in both environments. A slow
    # sample must not mask a broken input later in the very same probe.
    for hosted in (False, True):
        log = StringIO()
        with patch.dict(os.environ, GITHUB_ACTIONS=str(hosted).lower()), redirect_stderr(log):
            with measurements():
                wheel_pair()
                repeat()
                budget('open', sparse(42), Outliers())
                firefox_budget('open', sparse(42), Outliers())
                motion_samples("launch", 31, 31, 32, native=True)
                rejects(lambda: motion_samples("launch", 30, 31, 32, native=True))
                rejects(lambda: motion_samples("launch", 31, 40, 32, native=True))
                rejects(lambda: motion_samples("launch", 1, 1, 32, native=True))
                boundary(119.9)
                frame_p90("switch", [51]*48, 50)
                for overrun, reason in [
                    (late, 'first byte'), (slow, 'worst gap'), (closing, 'severe wall stall'),
                    (lambda: boundary(120), 'severe wall stall'),
                    (lambda: frame_work('test', [30]), 'stalled thread'),
                    (lambda: deadline('launch', 1601, 1600), 'launch'),
                    (lambda: frame_p90('pan', [17]*47+[120], 35), 'severe wall stall'),
                ]:
                    if hosted:
                        rejects(overrun, reason)
                    else:
                        overrun()
                rejects(lambda: slow(1))
                rejects(lambda: slow(missing=True))
                # The same late observation with continuous delivery
                # should never reject native motion or trigger a replay.
                before = log.tell()
                budget('open', dict(gaps=[200]+[17]*6, display=[16]*18+[14],
                                    cpu=[2]*7, poses=6, motion=200, firstChange=1))
                assert log.tell() == before
                rejects(lambda: closing(losses=0), 'incomplete draw evidence')
                rejects(lambda: closing(times=[]))
                rejects(lambda: closing(times=frames[::-1]))
                rejects(lambda: frame_work('test', [None]))
                rejects(lambda: check('chrome', 'Atlas', 9000, 10, LIMIT_BYTES+1, True))
                rejects(lambda: check('chrome', 'Atlas', 9000, 10, 400_000, False))
                rejects(lambda: check('chrome', 'Atlas', 1, 1, 400_000, True))
                rejects(lambda: check('chrome', 'Atlas', float('inf'), 1, 400_000, True))
                with measurements(enabled=False):
                    controls()
                    rejects(late)
                    rejects(wheel_pair, "consecutive gaps")
            rejects(late)
            warnings = log.getvalue()
            for issue in ('cold bifrost', 'consecutive gaps', 'recurring wall miss',
                          'too few submitted frames', 'too few Firefox draws',
                          'display mean gap', 'draw p90', 'switch p90'):
                assert any(issue in line and line.startswith('::warning ' if hosted else PREFIX)
                           for line in warnings.splitlines()), (issue, warnings)
            if hosted:
                assert 'stalled thread' not in warnings and 'first byte' not in warnings, warnings
            else:
                for issue in ('first byte', 'navigation to content', 'worst gap', 'too few submitted frames',
                              'stalled thread', 'recurring wall miss', 'too few draws'):
                    assert any(s.startswith(PREFIX) and issue in s for s in warnings.splitlines()), warnings


def check_frame_clocks():
    def tick(ms, cpu=None, pid=1, tid=1):
        event = dict(name='DrawFrame', ts=ms*1000, pid=pid, tid=tid)
        if cpu is not None:
            event['tts'] = cpu*1000
        return event

    # The renderer can be descheduled or waiting on other work. Never mix
    # clocks across threads, credit missing CPU time, or discount a slow draw.
    events = [tick(0, 1), tick(65, 10), tick(16, 8), tick(30, 100, pid=2),
              tick(32, 200, tid=2), tick(81), tick(140, 90)]
    rows = list(frame_intervals(events, 'DrawFrame', 10_000, 90_000))
    assert rows == [(6, 49, 2), (55, 16, None)], rows

    # An in-page assertion used to bypass Tracing.end and lose the clocks.
    page = Mock()
    cdp = page.context.new_cdp_session.return_value
    callbacks = {}
    cdp.on.side_effect = callbacks.__setitem__

    def send(method, *_):
        if method == 'Tracing.end':
            callbacks['Tracing.dataCollected'](dict(value=[
                dict(name='flight-launch-start', ts=10_000), *events,
                dict(name='flight-launch-end', ts=90_000)]))
            callbacks['Tracing.tracingComplete']({})
        return dict(root=dict(nodeId=1), nodeId=2, node=dict(backendNodeId=3))

    cdp.send.side_effect = send
    failure = RuntimeError('failed trajectory')
    page.evaluate.side_effect = failure
    log = StringIO()
    with redirect_stdout(log):
        try:
            compositor(page, 'mondrian', 'sample', None)
        except RuntimeError as cause:
            assert cause is failure
        else:
            raise AssertionError('lost the trajectory failure')
    assert 'mondrian launch DrawFrame at 6.0 ms, wall 49.0 ms, thread CPU 2.0 ms' in log.getvalue()
    cdp.detach.assert_called_once()


if __name__ == "__main__":
    check_timing_policy()
    check_budget_phases()
    check_frame_clocks()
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
