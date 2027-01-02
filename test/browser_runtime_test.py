"""Equal engine versions cannot hide different store contents or host dependencies."""
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase, main
from unittest.mock import patch
import json
import os

import browser_runtime as runtime


class BrowserRuntime(TestCase):
    def setUp(self):
        root = Path(self.enterContext(TemporaryDirectory()))
        self.paths = [root / name for name in ("wrapper", "browser", "lib", "driver", "fonts")]
        for path in self.paths:
            path.mkdir()
        self.store = {str(p): {"narHash": "sha256-" + "a"*43 + "="} for p in self.paths}
        self.env = dict(GITHUB_ACTIONS="true", RUNNER_OS="Linux", RUNNER_ARCH="X64",
                        ImageOS="ubuntu24", ImageVersion="20261201.1.0",
                        FUNCTORIUM_BROWSER_ENGINE="webkit", FUNCTORIUM_BROWSER_RUNTIME=str(self.paths[0]))
        self.packages = "libc6:amd64\t2.39\tinstalled\nfonts-noto\t1\tinstalled\n"
        self.enterContext(patch.dict(os.environ, self.env, clear=True))
        self.enterContext(patch.object(runtime.platform, "system", return_value="Linux"))
        self.enterContext(patch.object(runtime.platform, "machine", return_value="x86_64"))
        self.enterContext(patch.object(runtime, "runtime_paths", return_value=self.paths))
        self.enterContext(patch.object(runtime.subprocess, "check_output",
                                      side_effect=lambda args, **kw: json.dumps(self.store)
                                      if args[0] == "nix" else self.packages))

    def test_identical_inputs_only(self):
        def fingerprint():
            return runtime.runtime_fingerprint("webkit")

        key = fingerprint()
        self.assertRegex(key, r"^[a-f0-9]{64}$")
        os.environ.update(GITHUB_SHA="new", GITHUB_RUN_ID="new", RUNNER_TEMP="/tmp/other")
        self.assertEqual(key, fingerprint())
        for name, row in self.store.items():
            with self.subTest(path=name), patch.dict(row, narHash="sha256-" + "b"*43 + "="):
                self.assertNotEqual(key, fingerprint())
        for name, value in (("ImageVersion", "20261201.1.1"), ("LANG", "de_DE.UTF-8")):
            with patch.dict(os.environ, {name: value}):
                self.assertNotEqual(key, fingerprint())
        self.packages = self.packages.replace("noto\t1", "noto\t2")
        self.assertNotEqual(key, fingerprint())

    def test_uncertainty(self):
        for key, value in (("ImageVersion", ""), ("RUNNER_ARCH", "ARM64"),
                           ("WEBKIT", "/custom"), ("PLAYWRIGHT_NODEJS_PATH", "/custom")):
            with patch.dict(os.environ, {key: value}), self.assertRaises(ValueError):
                runtime.runtime_fingerprint("webkit")
        for engine in ("unknown", "firefox"):
            with self.assertRaises(ValueError):
                runtime.runtime_fingerprint(engine)
        with patch.object(self, "packages", ""), self.assertRaises(ValueError):
            runtime.runtime_fingerprint("webkit")
        with patch.dict(self.store[str(self.paths[1])], narHash=""), self.assertRaises(ValueError):
            runtime.runtime_fingerprint("webkit")
        self.paths[1].rmdir()
        with self.assertRaises(OSError):
            runtime.runtime_fingerprint("webkit")

    def test_chrome_payload_beside_the_launcher(self):
        os.environ.update(FUNCTORIUM_BROWSER_ENGINE="chrome")
        helper = self.paths[1] / "chrome-sandbox"
        self.enterContext(patch.object(runtime, "Path", side_effect=lambda p:
                          helper if str(p) == "/opt/google/chrome/chrome-sandbox" else Path(p)))
        helper.write_bytes(b"helper")
        key = runtime.runtime_fingerprint("chrome")
        helper.write_bytes(b"replacement")
        self.assertNotEqual(key, runtime.runtime_fingerprint("chrome"))
        helper.write_bytes(b"helper")
        helper.chmod(0o755)
        self.assertNotEqual(key, runtime.runtime_fingerprint("chrome"))
        key = runtime.runtime_fingerprint("chrome")
        self.store[str(self.paths[2])]["narHash"] = "sha256-" + "c"*43 + "="
        self.assertNotEqual(key, runtime.runtime_fingerprint("chrome"))
        escaping = self.paths[1] / "escaping"
        escaping.symlink_to(self.paths[0].parent)
        self.paths.append(escaping)
        with self.assertRaisesRegex(ValueError, "outside"):
            runtime.runtime_fingerprint("chrome")


if __name__ == "__main__":
    main()
