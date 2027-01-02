"""Exercise the same process boundary as the browser jobs, without a browser."""

from contextlib import redirect_stderr, redirect_stdout
from io import StringIO
from pathlib import Path
import os
import subprocess
import sys
import tempfile
import json
from types import SimpleNamespace
from unittest.mock import patch

from browsers import BUDGETS, diagnose, run_matrix
from performance import frame_intervals
from timing import measurements
from browser import run_all, run_batches


def reject(item):
    if item != "pass":
        raise AssertionError(item)


def batch(items):
    run_all(items, reject)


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
                job("post", "Worker started post/1 pid=44", "Passed post/example",
                    "Worker finished post/1 pid=44", "Harness finished post", status=1),
                job("incomplete", "Passed incomplete/example"),
                ("launch", [str(root / "missing")]),
                job("last", "Harness finished last")])
        assert result == 1, log.getvalue()
        matrix = json.loads((root / "matrix.json").read_text())
        assert matrix["status"] == result
        assert {k: v["error"].split()[0] for k, v in matrix["engines"].items() if "error" in v} == {
            "broken": "worker", "killed": "worker", "post": "harness",
            "incomplete": "harness", "launch": "wrapper"}
        assert matrix["engines"]["last"]["status"] == 0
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
    # An error from the outer launcher must survive a successful matrix.
    with tempfile.TemporaryDirectory() as tmp:
        home = Path(tmp)
        repo = home / "repo"
        test = repo / "test"
        test.mkdir(parents=True)
        (test / "browsers.py").symlink_to(Path(__file__).with_name("browsers.py").resolve())
        for script in ("browser.py", "render.py"):
            (test / script).write_text("""
import os, sys
name = "chrome" if __file__.endswith("browser.py") else sys.argv[1]
print("Budget started", name)
print("Budget finished", name)
if "--wait-for-workers" in sys.argv:
    print("Workers ready", flush=True)
    assert input() == "start"
key = f"{name}/1 pid={os.getpid()}"
print("Worker started", key)
print("Passed", name)
print("Worker finished", key)
print("Harness finished", name)
""")
        (test / "coordinates.mjs").write_text("console.log('Harness finished coordinates-' + process.argv[2])")
        logs = home / "browser-logs"
        launch = 'exec python3 -B test/browsers.py ../browser-logs'
        def shell(command):
            proc = subprocess.run(["bash", "-ec", command], cwd=repo,
                                  env=dict(os.environ, HOME=tmp), text=True, capture_output=True)
            return proc, json.loads((logs / "result.json").read_text())

        # A real failure outside the matrix must survive even with a
        # complete success record from every harness.
        shim = home / "python-launcher"
        shim.write_text("#!/usr/bin/env bash\npython3 \"$@\" || exit $?\nexit 17\n")
        shim.chmod(0o700)
        failed, report = shell(launch + ' --launcher "$HOME/python-launcher"')
        assert report["wrapper"]["status"] == 0
        assert set(report["wrapper"]["engines"]) == set(BUDGETS) | {
            "coordinates-webkit", "coordinates-chromium", "coordinates-firefox"}
        assert failed.returncode == report["launcher"]["status"] == report["status"] == 17
        # A stale matrix.json cannot stand in for a wrapper that never ran.
        missing, report = shell(launch + ' --launcher "$HOME/absent"')
        assert missing.returncode and not report["wrapper"] and "outer launcher" in missing.stderr
        shim.write_text("""#!/usr/bin/env bash
printf '{"pid":%d,"engines":{}}' "$$" > ../browser-logs/matrix.json
exit 19
""")
        killed, report = shell(launch + ' --launcher "$HOME/python-launcher"')
        assert killed.returncode == report["status"] == 19


def check_budget_phases():
    # Use the real argument parser, batch lifetime, and a child interpreter.
    # The Linux site checks don't need the browser binaries or Python bindings.
    with patch.dict(sys.modules, {'PIL': SimpleNamespace(Image=None, ImageChops=None),
                                  'playwright.sync_api': SimpleNamespace(sync_playwright=None)}):
        import render
    check_focus(render)
    check_watchdogs(render)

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

            def batch(name, groups):
                with events.open('a') as out:
                    print(name, *groups, file=out)
                if worker_error:
                    raise AssertionError('worker control')

            chrome = args[:1] == ('chrome',)
            if chrome:
                args = args[1:]
            with patch.object(browser, '__file__', str(Path(tmp) / 'browser.py')), \
                 patch.object(browser, 'run_chrome', lambda cmd, sizes, n: browser.worker('chrome/1', cmd, lambda c: batch('chrome', c))), \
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

        for engine, script in BUDGETS.items():
            arguments = ['chrome', 'local-chrome', '--flag'] if engine=='chrome' else [engine]
            full, log = run(*arguments)
            probes = [script, 'load.py'] if script else ['load.py']
            assert [r.split()[1] for r in full[:-1]] == probes
            if engine != 'chrome':
                assert sorted(full[-1].split()[1:]) == sorted(render.GROUPS)
            assert diagnose(engine, 0, log) is None
            # Independently lose a worker, the load probe or the motion
            # probe. A successful sibling must not hide that failure.
            cases = [(0, 0, True), (0, 7, False)]
            if script:
                cases.extend([(7, 0, False), (7, 7, True)])
            for budget, load, worker_error in cases:
                rows, log = run(*arguments, budget=budget, load=load, worker_error=worker_error)
                assert [r.split()[1] for r in rows[:-1]] == probes and rows[-1]==full[-1]
                cause = diagnose(engine, 1, log)
                assert ('budget failed' in cause) == bool(budget or load), cause
                assert ('worker' in cause) == worker_error, cause


def check_watchdogs(render):
    # Exercise the actual timer boundaries without launching a browser.
    group = 'frontier_controls'
    armed, visited = [], []
    page = SimpleNamespace(emulate_media=lambda **opts: None, close=lambda: None)

    def probe(action):
        def visit(context, url):
            assert len(armed) == len(visited) + 1
            visited.append(action)
        visit.__name__ = action.__name__
        return visit

    # Fresh four-worker runs of the same site. Keys are Actions run IDs.
    # See TESTING.md for the sample selection and spread calculation.
    cases = ('corners', 'mobile_globe', 'flight_search', 'wheel_header')
    samples = {
        'webkit': {
            53154397905: (63.4, 19.9, 17.2, 13.8),
            53159665500: (40.2, 11.9,  8.9,  8.8),
            53162661599: (54.0, 16.4, 14.2, 13.1),
            53168992373: (39.3, 12.1,  8.8,  9.2),
            53180556815: (40.4, 12.6, 10.1, 10.3),
            53181480089: (50.2, 14.9, 12.7, 11.5),
        },
        'firefox': {
            53154397905: (39.4,  8.1,  8.6, 10.0),
            53159665500: (55.2, 11.5, 12.7, 16.0),
            53162661599: (47.7,  9.4, 10.8, 15.1),
            53164866765: (41.2,  8.2,  9.3, 10.6),
            53165639688: (44.9,  9.4, 10.2, 12.4),
            53180556815: (39.9,  7.9,  8.6, 10.9),
            53181480089: (50.0,  9.2, 11.0, 12.9),
        },
        'chromium': {
            53154397905: (33.6,  7.3,  7.2,  7.9),
            53159665500: (27.9,  6.4,  5.9,  6.6),
            53162661599: (31.8,  7.3,  7.5,  7.8),
            53168992373: (22.4,  5.0,  4.2,  5.1),
            53180556815: (32.6,  7.3,  6.9,  7.8),
            53181480089: (28.3,  6.0,  5.8,  6.1),
        },
    }
    assert samples.keys() == set(render.PLAYWRIGHT)
    actions = render.GROUPS[group]
    for engine, runs in samples.items():
        armed.clear()
        visited.clear()
        browser = SimpleNamespace(browser_type=engine, version='fixture')
        with patch.object(render, 'frontier_page', return_value=page), \
             patch.dict(render.GROUPS, {group: tuple(map(probe, actions))}), \
             patch('browser.faulthandler.dump_traceback_later', lambda delay, exit: armed.append((delay, exit))), \
             redirect_stdout(StringIO()):
            render.run_group(browser, '', engine, group, None)
        assert tuple(visited) == actions
        assert tuple(action.__name__.removeprefix('check_') for action in visited) == cases
        assert len(runs) >= 6
        # Require enough headroom for the observed ratio at the slow end,
        # including the half-tenth lost to logging. Reject loose timers too.
        for case, (deadline, kills), elapsed in zip(cases, armed, zip(*runs.values(), strict=True), strict=True):
            slow, fast = max(elapsed) + 0.05, min(elapsed) - 0.05
            assert kills and deadline % 5 == 0
            assert (deadline - 5) / slow < slow / fast <= deadline / slow, (engine, case, deadline, elapsed)


def check_focus(render):
    from focus import BEHAVIOURS, plan, run

    # The previous sheet and startup regressions escaped narrower groups.
    def selection(*changes, groups=()):
        commands = list(plan(changes, groups, "chromium", 3, ["chrome-test"]))
        *probes, ui = commands
        assert ui[:2] == ["test/render.py", "chromium"]
        names = [ui[i+1] for i, arg in enumerate(ui) if arg == "--group"]
        assert len(names) == len(set(names)) and set(names) <= render.GROUPS.keys()
        assert "counts" in names
        return probes, set(names)

    reachable = set().union(*(selection(key)[1] for key in BEHAVIOURS))
    assert reachable == render.GROUPS.keys(), render.GROUPS.keys() - reachable
    plain, text = selection("text")
    assert plain == [["test/coordinates.mjs", "chromium"]]
    assert {"sheets", "typography", "layout"} <= text
    probes, startup = selection("startup")
    assert {"appearance", "catalogue"} <= startup
    assert any(c[0] == "test/browser.py" and c[-1] == "chrome-test" and "--viewport" not in c
               for c in probes), probes
    assert probes.count(["test/load.py", "webkit"]) == 1
    assert ["test/load.py", "chromium"] in probes
    assert not any(c[:2] == ["test/load.py", "chrome"] for c in probes)
    assets, _ = selection("assets")
    assert ["test/load.py", "chrome", "chrome-test"] in assets
    assert ["test/load.py", "webkit"] in assets
    cold = list(plan(["motion", "assets"], [], "webkit", 1, ["chrome-test"]))
    assert cold[0] == ["test/mobile.py"] and cold.count(["test/load.py", "webkit"]) == 1
    combined, ui = selection("startup", "assets", "text", "motion", groups=["sheets", "formula"])
    assert combined[0] == ["test/performance.py"] and combined[1:] == probes + plain
    assert ui >= text | startup | {"formula"}
    assert selection(groups=["branches"])[1] == {"counts", "branches"}

    # A diagnostic survives a successful command. A real failure still
    # reaches the caller and cannot suppress another independent check.
    log = StringIO()
    warn = ["-c", "print('Timing diagnostic: cold load')"]
    with redirect_stdout(log):
        run([warn])
        assert "Review before submission" in log.getvalue() and "cold load" in log.getvalue()
        try:
            run([["-c", "raise SystemExit(7)"], warn])
        except ExceptionGroup as errors:
            failure, = errors.exceptions
            assert failure.returncode == 7
        else:
            raise AssertionError("Focused check failure lost")
    assert log.getvalue().count("Review before submission") == 2


def check_load_start():
    from threading import Event
    from load import Phone, release_drivers

    # Chrome acknowledged both windows, but only the first reached /start.
    # Expire the deadline without sleeping. No load may have been released.
    ready = Event()
    phones = {name: SimpleNamespace(arrived=Event()) for name in ('early', 'late')}
    phones['early'].arrived.set()
    try:
        release_drivers(phones, ready, 0)
    except TimeoutError as error:
        assert 'late' in str(error) and not ready.is_set()
    else:
        raise AssertionError('Started cold loads before every driver arrived')
    phones['late'].arrived.set()
    release_drivers(phones, ready, 0)
    assert ready.is_set() and phones["early"].start == phones["late"].start

    # Execute the actual request handler at and beyond a shared deadline.
    # Time spent waiting for a handler must come out of its stagger.
    phone = Phone.__new__(Phone)
    phone.path = "/start"
    phone.server = SimpleNamespace(start=10, delay=3, arrived=Event(), ready=ready)
    for now, remaining in [(11, 2), (15, 0)]:
        with patch("load.monotonic", return_value=now), patch("load.sleep") as wait, \
                patch.object(phone, "send_response") as status, patch.object(phone, "end_headers"):
            phone.do_GET()
            wait.assert_called_once_with(remaining)
            status.assert_called_once_with(204)


def check_timing_policy():
    from load import check, LIMIT_BYTES
    from outliers import Outliers
    from performance import deadline, frame_p90, frame_work, motion_samples, wheel_budget
    with patch.dict(sys.modules, {'PIL': SimpleNamespace(Image=None, ImageChops=None),
                                  'playwright.sync_api': SimpleNamespace(sync_playwright=None)}):
        from mobile import budget

    def late():
        check('chrome', 'Atlas', 9000, 1200, 400_000, True)

    # The catalogue can wait for an HTTP connection behind scripts and
    # still finish well inside both the transfer and total budgets.
    def queued():
        check('firefox', 'Errata', 2714, 972, 480301, True)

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
                rejects(lambda: motion_samples("launch", 30, 31, 32, native=True))
                rejects(lambda: motion_samples("launch", 31, 40, 32, native=True))
                rejects(lambda: motion_samples("launch", 1, 1, 32, native=True))
                for overrun, reason in [
                    (late, 'first byte'), (queued, 'first byte'), (slow, 'worst gap'), (closing, 'severe wall stall'),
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
                rejects(lambda: closing(losses=0), 'incomplete draw evidence')
                rejects(lambda: closing(times=[]))
                rejects(lambda: closing(times=frames[::-1]))
                rejects(lambda: frame_work('test', [None]))
                rejects(lambda: check('chrome', 'Atlas', 9000, 10, LIMIT_BYTES+1, True))
                rejects(lambda: check('chrome', 'Atlas', 9000, 10, 400_000, False))
                rejects(lambda: check('chrome', 'Atlas', 1, 1, 400_000, True))
                rejects(lambda: check('chrome', 'Atlas', float('inf'), 1, 400_000, True))
                with measurements(enabled=False):
                    rejects(late)
            rejects(late)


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

if __name__ == "__main__":
    check_load_start()
    check_timing_policy()
    check_budget_phases()
    check_frame_clocks()
    check_wrapper()
    check_launcher()
    # An uneven batch must not lose the last failure when a sibling fails.
    items = ['a', 'pass', 'c', 'd', 'e']
    try:
        run_batches(items, 2, batch, 'negative-control')
    except ExceptionGroup as failures:
        assert sorted(str(exc) for group in failures.exceptions for exc in group.exceptions) == list('acde')
    else:
        raise AssertionError("failed browser groups passed")
    print("Every failing browser batch and independent case reached the caller")
