"""Check Nix's actual input boundary without needing a running browser."""
from pathlib import Path
import shutil
from tempfile import TemporaryDirectory
from unittest import TestCase

from browser_groups import derivation


class Inputs(TestCase):
    def test_derivation(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            # The native gate has no built website. Model an extracted archive,
            # with generated resources as well as the reader's own files.
            shutil.copytree("web", root / "dist")
            shutil.copytree("test", root / "test")
            for name in ("views.json", "guide.json", "orion.json", "frontier.json", "revision.txt"):
                (root / "dist" / name).write_text("first")

            def check():
                return derivation("webkit", "coordinates", "--arg", "root", str(root))

            original = check()
            for file in ("dist/revision.txt", "dist/elevator.js", "dist/frontier.json",
                         "test/render.py", "test/mobile.py"):
                (root / file).write_text("unrelated")
            self.assertEqual(check(), original)
            for file in ("dist/atlas.css", "dist/space.js", "dist/views.json", "test/coordinates.mjs",
                         "test/counts.mjs", "test/playwright.mjs"):
                with self.subTest(file=file):
                    path = root / file
                    before = path.read_bytes()
                    path.write_bytes(before + b"\n")
                    self.assertNotEqual(check(), original)
                    path.write_bytes(before)
