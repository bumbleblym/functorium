"""Fault controls for source proof checksums. Never fetch an edition here."""
from copy import deepcopy
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase
from unittest.mock import patch
import json
import os
import ssl
import sys

sys.path.insert(0, str(Path("nix").resolve()))
from source_proofs import audit, partition, checksum, digest, encoded
from prove import changed, expression, external, proofs, run
from transport import tls


class ProofInputs(TestCase):
    def setUp(self):
        self.subjects = [dict(pin=dict(kind="moduleSource", contents=["base", "1", name]),
                              quotes=[[name, {"quotationText": name}, name]]) for name in ("A", "B")]
        self.inputs = dict(packages={"base": "digest"}, prover="prover", external={})
        self.windows = {"A": "left", "B": "right"}
        self.lines = {"A": 10, "B": 12}
        self.parts = partition(self.subjects, self.inputs, self.windows)
        self.committed = {k: checksum(p, self.lines) for k, p in self.parts.items()}
        audit(self.parts, self.windows, self.lines, self.committed)

    def test_imported_module(self):
        # Edit an actual transitive dependency in an isolated checkout.
        # A change to compilation alone is insufficient. All proof checksums
        # in the planner must become stale even for unchanged quotations.
        with TemporaryDirectory() as tmp:
            run("git", "checkout-index", "--all", "--prefix=" + tmp + "/")

            def fingerprint():
                values = json.loads(run("nix", "eval", "--no-update-lock-file", "--json", ".#packages",
                                        "--apply", "builtins.mapAttrs (_: p: p.sources.prover)", cwd=tmp))
                self.assertEqual(len(set(values.values())), 1, values)
                return next(iter(values.values()))

            def edit(name, change):
                source = Path(tmp, name)
                original = source.read_bytes()
                edited = change(original)
                self.assertNotEqual(edited, original, name)
                source.write_bytes(edited)
                result = fingerprint()
                source.write_bytes(original)
                return result

            before = fingerprint()
            description = edit("flake.nix", lambda s: s.replace(b'description = "', b'description = "New '))
            self.assertEqual(description, before, "unrelated flake edit")
            for name in ("nix/prove.py", "nix/transport.py"):
                self.assertEqual(edit(name, lambda s: s + b"\n# orchestration\n"), before, name)
            # This changes only the Darwin compiler flags, even on a Linux runner.
            darwin = edit("flake.nix", lambda s: s.replace(b"--ghc-option=-fexternal-interpreter",
                                                          b"--ghc-option=-fno-external-interpreter"))
            self.assertNotEqual(darwin, before, "changed prover derivation")
            for name in ("src/laws/Functorium/Law/Record.hs", "src/evidence/Functorium/Identifiers.hs",
                         "nix/Source.hs"):
                after = edit(name, lambda s: s + b"\n-- changed proof input\n")
                self.assertNotEqual(after, before, name)
                parts = partition(self.subjects, dict(self.inputs, prover=before), self.windows)
                recorded = {k: checksum(p, self.lines) for k, p in parts.items()}
                edited = partition(self.subjects, dict(self.inputs, prover=after), self.windows)
                with self.assertRaises(ValueError) as error:
                    audit(edited, self.windows, self.lines, recorded)
                self.assertEqual(str(error.exception).count("prove.py"), len(parts))

    def test_stale(self):
        for path in [(0, 0, "pin", "contents", 1), (0, 0, "quotes", 0, 1, "quotationText"),
                     (1, "prover"), (1, "packages", "base"), (2, "A"), (3, "A")]:
            with self.subTest(path=path):
                data = deepcopy([self.subjects, self.inputs, self.windows, self.lines])
                place = data
                for key in path[:-1]:
                    place = place[key]
                place[path[-1]] = 11 if path[0] == 3 else "edited"
                parts = partition(*data[:3])
                with self.assertRaisesRegex(ValueError, "moduleSource base .* A.*prove.py"):
                    audit(parts, data[2], data[3], self.committed)

    def test_missing(self):
        with self.assertRaisesRegex(ValueError, "Missing or stale source proof checksum"):
            audit(self.parts, self.windows, self.lines, {})
        del self.windows["A"]
        with self.assertRaisesRegex(ValueError, "unreviewed quotation"):
            audit(partition(self.subjects, self.inputs, self.windows), self.windows,
                  self.lines, self.committed)

    def test_scoped(self):
        # Ask Nix for the actual derivation identities, without building.
        def derive(parts):
            with TemporaryDirectory() as tmp:
                file = Path(tmp, "subjects.json")
                file.write_bytes(encoded([dict(p, key=k) for k, p in parts.items()]))
                expr = "map (d: d.drvPath) (" + expression(file, False) + ")"
                return json.loads(run("nix", "eval", "--impure", "--no-update-lock-file", "--json", "--expr", expr))
        before = derive(self.parts)
        self.subjects[0]["quotes"].append(["A", {"quotationText": "new"}, "extra"])
        self.windows["extra"] = "context"
        self.lines["extra"] = 20
        after = partition(self.subjects, self.inputs, self.windows)
        key = digest(self.subjects[0]["pin"])
        self.assertEqual([k for k, p in after.items() if changed(p, k, self.lines, self.committed)], [key])
        self.assertEqual([k for k, p in after.items() if checksum(p, self.lines) != self.committed[k]], [key])
        new = derive(after)
        self.assertNotEqual(new[0], before[0])
        self.assertEqual(new[1], before[1])

    def test_proof_result(self):
        # The derivation emits a raw digest and a JSON table, in separate files.
        key = "a" * 64
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            (out / "key").write_text(key + "\n")
            (out / "positions.json").write_bytes(encoded(self.lines))
            built = dict(outputs=dict(out=tmp))
            with patch("prove.run", side_effect=[json.dumps([built]), ""]) as call, \
                    patch("prove.Path.mkdir"):
                self.assertEqual(proofs([], False, False), {key: self.lines})
                self.assertEqual(call.call_args.args[-2:], ("--add-root", Path("result-proofs", key).absolute()))
            with patch("prove.run", side_effect=[json.dumps([built, built]), ""]), \
                    patch("prove.Path.mkdir"), self.assertRaisesRegex(ValueError, "Duplicate proof"):
                proofs([], False, False)

    def test_wrong_edition(self):
        with patch("prove.collect", return_value=[["URL", "changed"]]), \
                self.assertRaisesRegex(ValueError, "Edition digest changed"):
            external(None, self.subjects[0]["pin"], {"sha256": "1"*64}, True)

    def test_ca(self):
        # Two distinct trust anchors, then an unmounted system bundle.
        roots = ssl.create_default_context().get_ca_certs(binary_form=True)
        with TemporaryDirectory() as folder:
            a, b = [Path(folder, name) for name in ("a", "b")]
            for path, der in zip([a,b],roots):
                path.write_text(ssl.DER_cert_to_PEM_cert(der))
            with patch.dict(os.environ, {"FUNCTORIUM_CA": str(a), "NIX_SSL_CERT_FILE": str(b),
                                         "SSL_CERT_FILE": str(b)}):
                self.assertEqual(set(tls().get_ca_certs(True)), set(roots[:2]))
                b.unlink()
                self.assertEqual(tls().get_ca_certs(True), [roots[0]])
                self.assertTrue(tls().check_hostname)
                self.assertEqual(tls().verify_mode, ssl.CERT_REQUIRED)
