"""Exercise browser provisioning without changing the host's package database."""

from pathlib import Path
from subprocess import CalledProcessError, CompletedProcess
from tempfile import TemporaryDirectory
from threading import Event
import os
import unittest
from unittest.mock import patch

import ubuntu


class Provisioning(unittest.TestCase):
    def exercise(self, *, timeout=None, fail=None, missing=False, ready=False):
        self.calls = []
        self.sources = []
        started, installing, validating = Event(), Event(), Event()

        def run(command, **kwargs):
            args = list(map(str, command))
            self.calls.append(args)
            if "test/prepare-browser.cjs" in args:
                self.assertEqual(args[-1], "webkit")
                self.assertTrue(args[0].endswith("/playwright/driver/node"))
                started.set()
                if fail not in ("--download-only", "both mirrors"):
                    self.assertTrue(installing.wait(5))
            if "--download-only" in args:
                self.assertTrue(started.wait(5))
            if "--only-shell" in args:
                self.assertTrue(ready or installing.is_set())
                validating.set()
            if "--no-download" in args:
                installing.set()
                self.assertTrue(started.wait(5))
            if "update" in args:
                self.sources.append(Path(args[args.index("-c") + 1]).read_text())
            if fail in args:
                raise CalledProcessError(100, args)
            if timeout in args and (len(self.sources) == 1 or fail == "both mirrors"):
                raise CalledProcessError(124, args)
            if "--dry-run" in args:
                self.assertEqual(args[-3:], ["install-deps", "--dry-run", "webkit"])
                if installing.is_set() and fail != "test/prepare-browser.cjs":
                    self.assertTrue(validating.wait(5))
                    if fail == "second probe":
                        raise CalledProcessError(100, args)
                if not ready and (missing or not installing.is_set()):
                    return CompletedProcess(args, 1, "Missing system dependencies (2):\n  font\n  libx:amd64\n")
                return CompletedProcess(args, 0, "All system dependencies are installed.\n")
            self.assertTrue(kwargs["check"])

        with TemporaryDirectory() as tmp, patch.object(Path, "is_file", return_value=True), \
                patch("ubuntu.subprocess.run", side_effect=run), patch("builtins.print"):
            with patch("ubuntu.prefetch_lists") as prefetch:
                ubuntu.install("webkit", Path("venv"), Path(tmp))
                self.assertEqual(prefetch.call_count, 0 if ready else 1)

    def test_readahead_only_hints_at_file_lists(self):
        with TemporaryDirectory() as tmp, patch("ubuntu.os.posix_fadvise") as hint:
            directory = Path(tmp)
            for name in ("a.list", "b.list", "c.postinst"):
                (directory / name).write_text(name)
            ubuntu.prefetch_lists(directory)
            self.assertEqual(hint.call_count, 2)
            for call in hint.call_args_list:
                self.assertEqual(call.args[1:], (0, 0, os.POSIX_FADV_WILLNEED))
            hint.side_effect = OSError("unsupported")
            ubuntu.prefetch_lists(directory)
            self.assertEqual(hint.call_count, 3)

    def test_download_retry(self):
        for timeout in [None, "update", "--download-only"]:
            with self.subTest(timeout=timeout):
                self.exercise(timeout=timeout)
                self.assertIn("ubuntu.sources", self.sources[0])
                self.assertTrue(all("--error-on=any" in call for call in self.calls if "update" in call))
                self.assertEqual(len(self.sources), 2 if timeout else 1)
                if timeout:
                    self.assertIn("archive.sources", self.sources[1])
                native = [args for args in self.calls if "--no-download" in args]
                self.assertEqual(sum("--dry-run" in args for args in self.calls),
                                 3 if timeout == "--download-only" else 2)
                self.assertEqual(len(native), 1)
                self.assertEqual(sum("test/prepare-browser.cjs" in call for call in self.calls), 1)
                self.assertNotIn("timeout", native[0])
                self.assertEqual(native[0][-4:], ["--no-install-recommends", "font", "libx:amd64", "--no-download"])
                self.assertEqual(sum("--require-hashes" in args for args in self.calls), 1)
                final = [args for args in self.calls if "--only-shell" in args]
                self.assertEqual(len(final), 1)
                self.assertEqual(final[0][-3:], ["install", "--only-shell", "webkit"])
                self.assertLess(self.calls.index(native[0]), self.calls.index(final[0]))
                self.assertLess(self.calls.index(native[0]), max(i for i,a in enumerate(self.calls) if "--dry-run" in a))

    def test_ready_host_still_installs_browser(self):
        self.exercise(ready=True)
        self.assertFalse(any("--no-download" in args for args in self.calls))
        self.assertFalse(any("test/prepare-browser.cjs" in args for args in self.calls))
        self.assertEqual(self.calls[-1][-3:], ["install", "--only-shell", "webkit"])

    def test_failures(self):
        for fail in ["pip", "update", "--download-only", "--no-download", "test/prepare-browser.cjs",
                     "second probe", "--only-shell"]:
            with self.subTest(fail=fail), self.assertRaises(CalledProcessError):
                self.exercise(fail=fail)
            self.assertEqual(len(self.sources), 1)
        with self.assertRaises(ubuntu.MirrorTimeout):
            self.exercise(timeout="--download-only", fail="both mirrors")
        self.assertEqual(len(self.sources), 2)
        with self.assertRaisesRegex(RuntimeError, "Unmet"):
            self.exercise(missing=True)

    def test_incomplete_or_unsafe_plan(self):
        for body in ["", "  libx", "  libx\n  libx", "  libx\n  --option"]:
            result = CompletedProcess([], 1, "Missing system dependencies (2):\n" + body)
            with patch("ubuntu.subprocess.run", return_value=result), self.assertRaises(RuntimeError):
                ubuntu.dependencies([], Path("config"))


if __name__ == "__main__":
    unittest.main()
