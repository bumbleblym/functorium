"""Exercise the native archive with a real signed, multi-output Nix fixture."""
from contextlib import redirect_stdout
from io import BytesIO, StringIO
import json
import os
from pathlib import Path
import platform
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
from zipfile import ZipFile

import nix_outputs as cache


SYSTEM = platform.machine() + "-linux"
SHA = "a" * 40


def fixture():
    # Produce ordinary input-addressed paths and a real out -> doc reference.
    # The expression uses the checkout's locked package set, without a channel.
    rev = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    ref = "git+" + Path.cwd().as_uri() + "?rev=" + rev
    expression = """
      let pkgs = (builtins.getFlake %s).inputs.nixpkgs.legacyPackages.%s;
          package = pkgs.runCommand "nix-reuse-fixture" { outputs = [ "out" "doc" ]; } ''
            echo source > "$doc"
            echo "$doc" > "$out"
          '';
      in [ package package.doc ]
    """ % (json.dumps(ref), SYSTEM)
    item, = json.loads(cache.command("nix", "build", "--no-update-lock-file", "--json",
                                     "--no-link", "--expr", expression))
    return item["drvPath"], item["outputs"]


def archive(members):
    data = BytesIO()
    with ZipFile(data, "w") as z:
        for name, value in members.items():
            z.writestr(name, value)
    return data.getvalue()


class NativeOutputs(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.drv, cls.paths = fixture()
        cls.doc, cls.out = cls.paths["doc"], cls.paths["out"]
        with TemporaryDirectory() as folder:
            root = Path(folder)
            cls.inputs = {cls.drv: [cls.doc, cls.out]}
            upload = root / "upload"
            upload.mkdir()
            cache.save(upload, SYSTEM, SHA, cls.inputs)
            cls.files = {file.name: file.read_bytes() for file in upload.iterdir()}

    def setUp(self):
        # No daemon, substitute server or builder can supply a missing result.
        self.root = Path(self.enterContext(TemporaryDirectory()))
        self.enterContext(patch.dict(os.environ, dict(
            NIX_REMOTE="local?root=" + str(self.root),
            NIX_CONFIG="experimental-features = nix-command flakes\nbuild-users-group =\nsubstituters =\n")))
        self.enterContext(patch.object(cache.nix_origin, "eligible", return_value=True))
        self.manifest = json.loads(self.files["manifest.json"])

    def blob(self, **extras):
        return archive({**self.files, "manifest.json": json.dumps(self.manifest), **extras})

    def stored(self, path):
        return self.root / path.lstrip("/")

    def test_round_trip(self):
        cache.restore(SYSTEM, SHA, self.blob(), self.inputs)
        self.assertEqual(self.stored(self.doc).read_text(), "source\n")
        self.assertEqual(self.stored(self.out).read_text(), self.doc + "\n")
        info = json.loads(cache.command("nix", "path-info", "--json", "--json-format", "1", self.out))
        self.assertEqual(info[self.out]["deriver"], self.drv)

    def test_changed_inputs(self):
        # A manifest claiming the same output for another derivation cannot
        # supply even the unchanged sibling.
        self.manifest["outputs"][self.doc]["deriver"] = self.drv.replace("fixture", "other")
        cache.restore(SYSTEM, SHA, self.blob(), self.inputs)
        self.assertFalse(self.stored(self.doc).exists())
        self.assertFalse(self.stored(self.out).exists())

    def test_native_artifacts_only(self):
        self.assertEqual(set(self.files), {"manifest.json", cache.nar_name(self.doc), cache.nar_name(self.out)})
        self.assertEqual(set(self.manifest), {"system", "revision", "key", "outputs"})
        self.manifest["editions"] = {}
        with self.assertRaises(ValueError):
            cache.restore(SYSTEM, SHA, self.blob(), self.inputs)

    def test_missing_doc(self):
        files = self.files.copy()
        del files[cache.nar_name(self.doc)]
        self.assertRaises(ValueError, cache.restore, SYSTEM, SHA, archive(files), self.inputs)

    def test_reject_before_import(self):
        for system, revision, blob in [
                ("wrong", SHA, self.blob()), (SYSTEM, "b"*40, self.blob()),
                (SYSTEM, SHA, self.blob(editions=b"untrusted")),
                (SYSTEM, SHA, self.blob(**{cache.nar_name(self.out): b"damaged"})),
                (SYSTEM, SHA, self.blob(**{"../extra": b"extra"}))]:
            with self.subTest(system=system, revision=revision):
                self.assertRaises(ValueError, cache.restore, system, revision, blob, self.inputs)
                self.assertFalse(self.stored(self.out).exists())

    def test_changed_nar(self):
        name = cache.nar_name(self.doc)
        damaged = self.files[name].replace(b"source", b"broken")
        self.assertNotEqual(damaged, self.files[name])
        with self.assertRaises(subprocess.CalledProcessError):
            cache.restore(SYSTEM, SHA, self.blob(**{name: damaged}), self.inputs)
        self.assertFalse(self.stored(self.out).exists())
        self.assertFalse(self.stored(self.doc).exists())

    def test_wrong_signature(self):
        # A validly structured signature on another path must not import.
        rows = self.manifest["outputs"]
        rows[self.out]["signature"] = rows[self.doc]["signature"]
        with patch.object(cache.nix_origin, "fetch", return_value=(SHA, self.blob())), \
                patch.object(cache, "targets", return_value=self.inputs), \
                self.assertRaises(subprocess.CalledProcessError):
            cache.main("restore")
        self.assertFalse(self.stored(self.out).exists())
        self.assertFalse(self.stored(self.doc).exists())

    def test_job_rejects_bad_digest(self):
        with patch.object(cache.nix_origin, "fetch", side_effect=ValueError("digest mismatch")), \
                self.assertRaisesRegex(ValueError, "digest mismatch"):
            cache.main("restore")

    def test_unclassified_timeout_is_fatal(self):
        with patch.object(cache.nix_origin, "fetch", side_effect=TimeoutError()), self.assertRaises(TimeoutError):
            cache.main("restore")

    def test_miss(self):
        with patch.object(cache.nix_origin, "fetch", return_value=None), \
                patch.object(cache, "restore") as restore, redirect_stdout(StringIO()) as log:
            cache.main("restore")
        restore.assert_not_called()
        self.assertIn("::notice::No native archive", log.getvalue())


if __name__ == "__main__":
    unittest.main()
