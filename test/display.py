"""Observe buffer submissions on the Linux WPE display, without video capture."""
from contextlib import contextmanager
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory

# libwayland logs the low 32 bits of wall time in microseconds. A single
# surface can ask for multiple callbacks per buffer. Only count a commit
# with a new attachment. A headless commit is not a physical panel scan.
PERIOD = 1 << 32
EVENT = re.compile(r'^\[\s*(\d+)\.(\d{3})\]\s+wl_surface[@#](\d+)\.(attach|commit)\((.*)\)')


def submissions(lines, start, elapsed):
    pending = set()
    active = None
    for line in lines:
        match = EVENT.match(line)
        if not match:
            continue
        ms, us, surface, kind, args = match.groups()
        if kind == 'attach':
            pending.discard(surface)
            if args.startswith('wl_buffer'):
                pending.add(surface)
        elif surface in pending:
            pending.remove(surface)
            offset = ((int(ms) - start) * 1000 + int(us)) % PERIOD
            if offset <= 1000 * elapsed:
                assert active is None or active == surface, "mixed WPE surfaces"
                active = surface
                yield offset / 1000


def intervals(frames, elapsed):
    assert len(frames) >= 2, ('missing WPE buffer submissions', frames)
    # Include the time from the tap and through the final callback.
    # Neither boundary counts as a buffer. Do not round for budgets.
    bounds = [0, *frames, elapsed]
    assert all(x <= y for x, y in zip(bounds, bounds[1:])), bounds
    return [y-x for x, y in zip(bounds, bounds[1:]) if y > x]


def controls():
    # An empty commit, another surface, two callbacks for the same
    # attachment, a clock wrap, then a real 42 ms hole in delivery.
    lines = [
        '[4294966.000] wl_surface#1.attach(wl_buffer#2, 0, 0)',
        '[4294966.100] wl_surface#2.commit()',
        '[4294966.200] wl_surface#1.frame(new id wl_callback#3)',
        '[4294966.220] wl_surface#1.frame(new id wl_callback#4)',
        '[4294966.296] wl_surface#1.commit()',
        '[      1.000] wl_surface#1.commit()',
        '[     40.000] wl_surface@1.attach(wl_buffer@2, 0, 0)',
        '[     41.000] wl_surface@1.commit()',
        '[     41.500] wl_surface@1.attach(nil, 0, 0)',
        '[     42.000] wl_surface@1.commit()',
    ]
    at = list(submissions(lines, 4294965, 80))
    assert at == [1.296, 43.296] and at[1] - at[0] == 42, at
    assert list(submissions(lines, 4294965, 26)) == at[:1]
    try:
        list(submissions(lines + ['[      43.000] wl_surface#2.attach(wl_buffer#6, 0, 0)',
                                  '[      44.000] wl_surface#2.commit()'], 4294965, 80))
    except AssertionError as error:
        assert 'mixed WPE surfaces' in str(error)
    else:
        raise AssertionError('accepted a second surface filling a stall')
    assert intervals([34, 65, 82], 132) == [34, 31, 17, 50]
    assert intervals([0, 17, 34], 34) == [17, 17]
    for invalid in ([], [2], [21, 20], [16, 41]):
        try:
            intervals(invalid, 40)
        except AssertionError:
            continue
        raise AssertionError(('accepted incomplete display trace', invalid))

    # Exercise the wrapper as well as the decoder. A cold confirmation
    # must write its own trace and leave the original stream intact.
    class Engine:
        executable_path = "/bin/sh"

        @contextmanager
        def launch(self, *, executable_path, env):
            path = Path(env["WPE_LOG"])
            assert path.parent.parent == Path("/dev/shm"), "synchronous WPE logging on disk"
            assert env["WAYLAND_DEBUG"] == "server" and not path.exists()
            subprocess.run([executable_path, "-c", 'echo "$1" >&2', "webkit",
                            "\n".join(lines)], env=env, check=True)
            yield path

    screen = Display(Engine())
    with screen.launch(env={}) as original:
        with screen.launch(env={}) as other:
            assert screen.log == other != original
            assert list(submissions(other.read_text().splitlines(), 4294965, 80)) == at
        assert screen.log == original and not other.exists()
        assert list(submissions(original.read_text().splitlines(), 4294965, 80)) == at
    assert screen.log is None and not original.exists()


class Display:
    def __init__(self, engine):
        self.engine = engine
        self.log = None

    @contextmanager
    def launch(self, *, env):
        # Playwright normally consumes browser stderr. Write the protocol
        # directly to a private file so Python never polls inside a frame.
        previous = self.log
        # Wayland writes synchronously during delivery. Keep those writes
        # off disk. Only the launcher needs an executable filesystem.
        with TemporaryDirectory() as tmp, TemporaryDirectory(dir="/dev/shm") as logs:
            log = Path(logs) / 'display.log'
            self.log = log
            script = Path(tmp) / 'webkit'
            script.write_text('#!/bin/sh\nexec "$WPE_BROWSER" "$@" 2>> "$WPE_LOG"\n')
            script.chmod(0o700)
            try:
                with self.engine.launch(executable_path=script,
                        env={**env, 'WAYLAND_DEBUG': 'server', 'WPE_LOG': str(log),
                             'WPE_BROWSER': self.engine.executable_path}) as browser:
                    yield browser
            finally:
                self.log = previous
                if log.exists():
                    for line in log.read_text(errors='replace').splitlines():
                        if not re.match(r'^\[\s*\d+\.\d{3}\]', line):
                            print(line, file=sys.stderr)

    def report(self, label, trace):
        elapsed = sum(trace['gaps'])
        with self.log.open(errors='replace') as stream:
            frames = list(submissions(stream, trace['start'], elapsed))
        gaps = intervals(frames, elapsed)
        print(f'{label} WPE buffers={len(frames)} first={frames[0]:.1f}ms '
              f'last={frames[-1]:.1f}ms peak={max(gaps):.1f}ms '
              f'process CPU per buffer ~{sum(trace["work"])/len(frames):.1f}ms '
              f'intervals={[round(g, 1) for g in gaps]}', flush=True)
        return gaps
