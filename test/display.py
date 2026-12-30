"""Observe buffer submissions on the Linux WPE display, without video capture."""
from contextlib import contextmanager
from pathlib import Path
import re
import sys
from tempfile import TemporaryDirectory

# libwayland logs the low 32 bits of wall time in microseconds. A single
# surface can ask for multiple callbacks per buffer. Only count a commit
# with a new attachment. A headless commit is not a physical panel scan.
PERIOD = 1 << 32
EVENT = re.compile(r'^\[\s*(\d+)\.(\d{3})\]\s+wl_surface[@#](\d+)\.(attach|commit)\((.*)\)')


def submissions(lines, start, elapsed):
    pending = set()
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
                yield offset / 1000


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


class Display:
    def __init__(self, engine):
        self.engine = engine
        self.log = None

    @contextmanager
    def launch(self, *, env):
        # Playwright normally consumes browser stderr. Write the protocol
        # directly to a private file so Python never polls inside a frame.
        previous = self.log
        with TemporaryDirectory() as tmp:
            log = Path(tmp) / 'display.log'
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
        assert len(frames) >= 2, (label, 'missing WPE buffer submissions', frames)
        gaps = [round(y-x, 1) for x, y in zip(frames, frames[1:])]
        print(f'{label} WPE buffers={len(frames)} first={frames[0]:.1f}ms '
              f'last={frames[-1]:.1f}ms peak={max(gaps)}ms intervals={gaps}', flush=True)
