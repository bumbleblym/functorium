"""Exercise browser provisioning without changing the host's package database."""

from pathlib import Path
from subprocess import CalledProcessError, CompletedProcess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import ubuntu


class Provisioning(unittest.TestCase):
    def exercise(self, *, timeout=None, fail=None, missing=False, ready=False):
        self.calls = []
        self.sources = []
        installed = False

        def run(command, **kwargs):
            nonlocal installed
            args = list(map(str, command))
            self.calls.append(args)
            if "--no-download" in args:
                installed = True
            if "update" in args:
                self.sources.append(Path(args[args.index("-c") + 1]).read_text())
            if fail in args:
                raise CalledProcessError(100, args)
            if timeout in args and (len(self.sources) == 1 or fail == "both mirrors"):
                raise CalledProcessError(124, args)
            if "--dry-run" in args:
                if installed and fail == "second probe":
                    raise CalledProcessError(100, args)
                if not ready and (missing or not installed):
                    return CompletedProcess(args, 1, "Missing system dependencies (2):\n  font\n  libx:amd64\n")
                return CompletedProcess(args, 0, "All system dependencies are installed.\n")
            self.assertTrue(kwargs["check"])

        with TemporaryDirectory() as tmp, patch.object(Path, "is_file", return_value=True), \
                patch("ubuntu.subprocess.run", side_effect=run), patch("builtins.print"):
            with patch("ubuntu.prefetch_lists"):
                ubuntu.install("webkit", Path("venv"), Path(tmp))

    def test_locked_install(self):
        # Even the ready-host and mirror-fallback paths must use the
        # locked wheels and finish Playwright host validation.
        for ready, timeout in [(True, None), (False, "update"), (False, "--download-only")]:
            with self.subTest(ready=ready, timeout=timeout):
                self.exercise(ready=ready, timeout=timeout)
                self.assertTrue(any("pip" in args and "--require-hashes" in args
                                    for args in self.calls))
                self.assertTrue(any("playwright" in args and "install" in args and "webkit" in args
                                    for args in self.calls))

    def test_failures(self):
        for fail in ["pip", "update", "--download-only", "--no-download", "test/prepare-browser.cjs",
                     "second probe", "--only-shell"]:
            with self.subTest(fail=fail), self.assertRaises(CalledProcessError):
                self.exercise(fail=fail)
        with self.assertRaises(ubuntu.MirrorTimeout):
            self.exercise(timeout="--download-only", fail="both mirrors")
        with self.assertRaisesRegex(RuntimeError, "Unmet"):
            self.exercise(missing=True)

    def test_incomplete_or_unsafe_plan(self):
        for body in ["", "  libx", "  libx\n  libx", "  libx\n  --option"]:
            result = CompletedProcess([], 1, "Missing system dependencies (2):\n" + body)
            with patch("ubuntu.subprocess.run", return_value=result), self.assertRaises(RuntimeError):
                ubuntu.dependencies([], Path("config"))


if __name__ == "__main__":
    unittest.main()
