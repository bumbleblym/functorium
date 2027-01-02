"""Exercise Nix's actual import graph on an extracted site, without opening a browser."""
from pathlib import Path
import shutil
from tempfile import TemporaryDirectory
from unittest import TestCase

from browser_groups import derivations


class Inputs(TestCase):
    def test_derivation(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            shutil.copytree("web", root / "dist")
            shutil.copytree("test", root / "test")
            for name in ("views.json", "guide.json", "orion.json", "frontier.json", "catalogue.json",
                         "planets.json", "modules.json", "operations.json", "licences.html",
                         "THIRD_PARTY_NOTICES.txt", "LICENSE", "revision.txt", "polaris.html"):
                (root / "dist" / name).write_text("{}")

            def check():
                return derivations("webkit", "--arg", "root", str(root))

            original = check()
            for file in ("dist/revision.txt", "test/load.mjs", "test/mobile.mjs", "test/motion-controls.mjs"):
                (root / file).write_text("unrelated")
            self.assertEqual(check(), original)
            for file, hits, misses in [
                ("dist/atlas.css", ["coordinates"], []),
                ("dist/space.js", ["coordinates"], []),
                ("dist/views.json", ["coordinates"], []),
                ("test/groups/coordinates.mjs", ["coordinates"], ["camera"]),
                ("test/counts.mjs", ["coordinates", "layout"], []),
                ("test/playwright.mjs", ["coordinates", "typography"], []),
                ("dist/catalogue.json", ["catalogue", "branches"], ["coordinates"]),
                ("dist/frontier.json", ["frontier_controls"], ["coordinates"]),
            ]:
                with self.subTest(file=file):
                    path = root / file
                    before = path.read_bytes()
                    path.write_bytes(before + b"\n")
                    changed = check()
                    path.write_bytes(before)
                    for group in hits:
                        self.assertNotEqual(changed[group], original[group])
                    for group in misses:
                        self.assertEqual(changed[group], original[group])

            # Add an import no roots manifest has ever seen. Changing
            # only its dependency must now invalidate exactly its users.
            extra = root / "dist" / "new.mjs"
            extra.write_text("export const x = 1")
            with (root / "test/groups/camera.mjs").open("a") as test:
                test.write("\nimport '../../dist/new.mjs'\n")
            linked = check()
            extra.write_text("export const x = 2")
            changed = check()
            self.assertNotEqual(linked["camera"], changed["camera"])
            self.assertEqual(linked["coordinates"], changed["coordinates"])
