"""Controls for comparisons between two hosted checkouts."""

import os
import shutil
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest

from browser_inputs import _harness, harness_digest, site_digest, stage
from browsers import ENGINES


ROOT = Path(__file__).resolve().parents[1]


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
        # Compare actual browser files at two Git revisions. Include a lazy,
        # cyclic import and a nested requirements file outside the existing set.
        shutil.copytree(ROOT / "test", "test", ignore=shutil.ignore_patterns("__pycache__"))
        Path(".github/workflows").mkdir(parents=True)
        ci = Path(".github/workflows/ci.yml")
        shutil.copyfile(ROOT / ci, ci)
        helper = Path("test/helper.py")
        helper.write_text("import timing\nraise AssertionError('never run historical code')\n")
        with Path("test/timing.py").open("a") as out:
            out.write("\ndef later():\n    import helper\n")
        lock = Path("test/new/extra.txt")
        lock.parent.mkdir()
        lock.write_text("wheel==1\n")
        with Path("test/requirements.txt").open("a") as out:
            out.write("\n-r new/extra.txt\n")

        previous = commit()
        baseline = harness_digest("webkit")
        # Changes like the last release's native build, publication and
        # reservation checks must not invalidate a hosted browser result.
        for name in ("test/linux.py", "test/reservations.py", "test/previous.mjs",
                     "test/functorium-tests.cabal", "test/Main.hs", ".github/workflows/publish.yml"):
            Path(name).write_text("unrelated")
        ci.write_text(ci.read_text().replace("  component:\n", "  component:\n    env: {NATIVE: only}\n"))
        commit()
        self.assertEqual(baseline, harness_digest("webkit"))
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            Path("dist").mkdir()
            self.assertRaises(ValueError, stage, "webkit", "wrong key", root)
            stage("webkit", baseline, root)
            self.assertTrue((root / "dist").samefile("dist"))
            self.assertEqual((root / helper).read_bytes(), helper.read_bytes())
            self.assertTrue((root / lock).is_file())
            self.assertFalse((root / "test/linux.py").exists())
            self.assertFalse((root / "test/firefox.py").exists())
        for path in (helper, lock, Path("test/counts.mjs")):
            with self.subTest(path=path):
                before = path.read_bytes()
                path.write_bytes(before + b"\n")
                self.assertRaises(ValueError, harness_digest, "webkit")
                commit()
                self.assertNotEqual(baseline, harness_digest("webkit"))
                path.write_bytes(before)
                commit()
        helper.chmod(0o755)
        self.assertRaises(ValueError, harness_digest, "webkit")
        commit()
        self.assertNotEqual(baseline, harness_digest("webkit"))
        self.assertEqual(baseline, harness_digest("webkit", previous))
        self.assertRaises(ValueError, harness_digest, "webkit", "HEAD")
        helper.unlink()
        self.assertRaises(ValueError, harness_digest, "webkit")
        helper.symlink_to("timing.py")
        self.assertRaises(ValueError, harness_digest, "webkit")

    def test_engine_inputs(self):
        # Exercise the production entry points, including subprocesses and
        # imports inside checks. These expectations come from their uses.
        tree = {str(path.relative_to(ROOT)): ("file", path.read_bytes())
                for path in (ROOT / "test").rglob("*") if path.is_file()}
        ci = ".github/workflows/ci.yml"
        workflow = (ROOT / ci).read_bytes()
        tree[ci] = ("file", workflow)

        def files(engine):
            return {name: data for name, _, data in _harness(engine, tree)}

        sources = {engine: files(engine) for engine in ENGINES}
        for path, engines in [
            ("browser.html", {"chrome"}),
            ("firefox.py", {"firefox"}),
            ("mobile.py", {"webkit", "firefox"}),
            ("performance.py", set(ENGINES) - {"chrome"}),
            ("wheel_ink.py", set(ENGINES) - {"chrome"}),
            ("promote.py", set(ENGINES)),
            ("load.py", set(ENGINES)),
        ]:
            self.assertEqual({e for e, selected in sources.items() if "test/"+path in selected}, engines, path)
        for path in ("ubuntu.py", "requirements-linux.txt", "requirements.txt", "prepare-browser.cjs",
                     "counts.mjs", "accessibility.mjs", "count-pages.mjs"):
            self.assertEqual({e for e, selected in sources.items() if "test/"+path in selected},
                             set(ENGINES) - {"chrome"}, path)
        for edit in (workflow.replace(b"tar -xf", b"tar -xvf"),
                     b"env:\n  LANG: C\n" + workflow):
            tree[ci] = ("file", edit)
            self.assertNotEqual(files("chrome")[ci], sources["chrome"][ci])

        def reject(path, data):
            with self.subTest(path=path, data=data[:50]), self.assertRaises(ValueError):
                list(_harness("webkit", {**tree, path: ("file", data)}))

        reject(ci, workflow + b"  browser:\n    steps: []\n")
        reject(ci, workflow.replace(b"  browser:\n", b"  browser:\n    env: *elsewhere\n"))
        reject(ci, workflow.replace(b"tar -xf", b"python3 test/new.py && tar -xf"))
        reject("test/time.py", b"shadow")
        reject("test/press.abi3.so", b"shadow")
        reject("test/press/__init__.py", b"ambiguous")
        reject("test/press.py", b"from missing import value")
        reject("test/press.py", b"__import__(target)")
        reject("test/requirements.txt", b"-r does-not-exist.txt")
        reject("test/requirements.txt", b"-r ../outside")
        reject("test/requirements.txt", b"--editable local")


if __name__ == "__main__":
    unittest.main()
