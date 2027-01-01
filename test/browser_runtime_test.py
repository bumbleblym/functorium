"""A version string alone cannot establish that browser inputs match."""
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase, main
from unittest.mock import patch
import os

import browser_runtime as runtime


class BrowserRuntime(TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        self.browser = root / "webkit-99"
        self.browser.mkdir()
        self.launcher = self.browser / "pw_run.sh"
        self.launcher.write_text("exit 1")
        self.launcher.chmod(0o755)
        self.library = self.browser / "engine.so"
        self.library.write_bytes(b"original")
        self.site = root / "site-packages"
        self.site.mkdir()
        self.driver = self.site / "driver"
        self.driver.write_bytes(b"original")
        self.rows = [["webkit", "26.5", str(self.browser), str(self.launcher)]]
        self.env = dict(GITHUB_ACTIONS="true", RUNNER_OS="Linux", RUNNER_ARCH="X64",
                        ImageOS="ubuntu24", ImageVersion="20261201.1.0")
        self.packages = "libc6:amd64\t2.39\tinstalled\nfonts-noto\t1\tinstalled\n"
        self.enterContext(patch.dict(os.environ, self.env, clear=True))
        self.enterContext(patch.object(runtime.platform, "system", return_value="Linux"))
        self.enterContext(patch.object(runtime.platform, "machine", return_value="x86_64"))
        self.enterContext(patch.object(runtime, "CHROME", self.launcher))
        self.enterContext(patch.object(runtime, "python_packages", return_value=self.site))
        self.enterContext(patch.object(runtime, "registry", return_value=self.rows))
        self.query = self.enterContext(patch.object(runtime.subprocess, "check_output",
                                                    return_value=self.packages))

    def test_identical_inputs_only(self):
        def fingerprint():
            return runtime.runtime_fingerprint("webkit")

        key = fingerprint()
        self.assertRegex(key, r"^[a-f0-9]{64}$")
        os.environ.update(GITHUB_SHA="new", GITHUB_RUN_ID="new", RUNNER_TEMP="/tmp/other")
        self.library.touch()
        self.assertEqual(key, fingerprint())
        for path in (self.launcher, self.library, self.driver):
            with self.subTest(path=path):
                before = path.read_bytes()
                path.write_bytes(b"changed!")
                self.assertNotEqual(key, fingerprint())
                path.write_bytes(before)
        for name, value in (("ImageVersion", "20261201.1.1"), ("LANG", "de_DE.UTF-8")):
            with patch.dict(os.environ, {name: value}):
                self.assertNotEqual(key, fingerprint())
        self.rows[0][1] = "26.6"
        self.assertNotEqual(key, fingerprint())
        self.rows[0][1] = "26.5"
        self.query.return_value = self.packages.replace("noto\t1", "noto\t2")
        self.assertNotEqual(key, fingerprint())

    def test_uncertainty(self):
        for key, value in (("ImageVersion", ""), ("RUNNER_ARCH", "ARM64"),
                           ("WEBKIT", "/custom"), ("PLAYWRIGHT_NODEJS_PATH", "/custom")):
            with patch.dict(os.environ, {key: value}), self.assertRaises(ValueError):
                runtime.runtime_fingerprint("webkit")
        for engine in ("unknown", "firefox"):
            with self.assertRaises(ValueError):
                runtime.runtime_fingerprint(engine)
        self.query.return_value = ""
        with self.assertRaises(ValueError):
            runtime.runtime_fingerprint("webkit")
        self.query.return_value = self.packages
        self.rows[0][1] = None
        with self.assertRaises(ValueError):
            runtime.runtime_fingerprint("webkit")
        self.rows[0][1] = "26.5"
        self.launcher.unlink()
        with self.assertRaises((OSError, ValueError)):
            runtime.runtime_fingerprint("webkit")

    def test_chrome_payload_beside_the_launcher(self):
        with patch.object(runtime.shutil, "which", return_value=str(self.launcher)):
            self.query.return_value += "google-chrome-stable\t150.1\tinstalled\n"
            before = runtime.runtime_fingerprint("chrome")
            self.library.write_bytes(b"upgrade")
            self.assertNotEqual(before, runtime.runtime_fingerprint("chrome"))
            (self.browser / "escaping").symlink_to(self.driver)
            with self.assertRaises(ValueError):
                runtime.runtime_fingerprint("chrome")


if __name__ == "__main__":
    main()
