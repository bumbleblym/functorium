"""Controls for comparisons between two hosted checkouts."""

import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest

from browser_inputs import harness_digest, site_digest


class Inputs(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(tmp.name)

    def test_site(self):
        root = Path("dist")
        nested = root / "nested"
        nested.mkdir(parents=True)
        marker = root / "revision.txt"
        old, new = "a" * 40, "b" * 40
        marker.write_text("unknown\n")
        self.assertRaises(ValueError, site_digest, root, "unknown")
        marker.write_text(old + "\n")
        asset = nested / marker.name
        asset.write_bytes(b"\x00\xff")
        baseline = site_digest(root, old)
        self.assertRaises(ValueError, site_digest, root, new)
        for value in (new, new + "\r\n", new + "\n\n"):
            marker.write_text(value)
            self.assertRaises(ValueError, site_digest, root, new)
        marker.write_text(new + "\n")
        self.assertEqual(baseline, site_digest(root, new))
        empty = root / "empty"
        empty.mkdir()
        self.assertNotEqual(baseline, site_digest(root, new))
        empty.rmdir()
        asset.write_bytes(b"\x00\xfe")
        self.assertNotEqual(baseline, site_digest(root, new))
        asset.write_bytes(b"\x00\xff")
        moved = asset.rename(root / ".hidden")
        self.assertNotEqual(baseline, site_digest(root, new))
        asset.symlink_to(moved.resolve())
        self.assertRaises(ValueError, site_digest, root, new)
        asset.unlink()
        asset.hardlink_to(marker)
        self.assertRaises(ValueError, site_digest, root, new)
        asset.unlink()
        marker.rename(asset)
        marker.symlink_to(asset.resolve())
        self.assertRaises(ValueError, site_digest, root, new)
        marker.unlink()
        self.assertRaises(ValueError, site_digest, root, new)

    def test_harness(self):
        # A caller may have exported a worktree or index location.
        env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        env.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1")

        def git(*args):
            return subprocess.check_output(["git", *args], env=env).decode().strip()

        def commit():
            git("add", ".")
            git("-c", "user.name=Fixture", "-c", "user.email=test@example.org",
                "commit", "-qm", "Fixture")
            return git("rev-parse", "HEAD")

        git("init", "-q")
        inputs = [Path(name) for name in (
            ".github/workflows/ci.yml", "test/requirements.txt", "test/browser.html",
            "test/prepare-browser.cjs", "test/counts.mjs", "test/mobile.py",
            "test/new/fixture.bin",
        )]
        for path in inputs:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("original")
        previous = commit()
        baseline = harness_digest()
        Path("test/Main.hs").write_text("other tests")
        commit()
        self.assertEqual(baseline, harness_digest())
        for path in inputs:
            with self.subTest(path=path):
                path.write_text("changed!")
                self.assertRaises(ValueError, harness_digest)
                commit()
                self.assertNotEqual(baseline, harness_digest())
                path.write_text("original")
                commit()
        inputs[1].chmod(0o755)
        self.assertRaises(ValueError, harness_digest)
        commit()
        self.assertNotEqual(baseline, harness_digest())
        inputs[1].chmod(0o644)
        Path("test/new/input").touch()
        self.assertRaises(ValueError, harness_digest)
        commit()
        self.assertNotEqual(baseline, harness_digest())
        self.assertEqual(baseline, harness_digest(previous))
        self.assertRaises(ValueError, harness_digest, "HEAD")


if __name__ == "__main__":
    unittest.main()
