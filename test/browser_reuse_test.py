"""Exercise both sides of the hosted gate, with an in-memory Actions service."""
from contextlib import redirect_stdout
from copy import deepcopy
from hashlib import sha256
from io import BytesIO, StringIO
import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase, main
from unittest.mock import call, patch
from zipfile import ZipFile

import browser_reuse as coverage
import browser_groups as groups
import browser
from promote import BROWSER_STEPS, ENGINES, GATE, GATE_STEPS, REVIEW_STEPS


OLD, NEW = "a" * 40, "b" * 40
REPO = "owner/project"


def passed(name, steps=()):
    return dict(name=name, status="completed", conclusion="success",
                steps=[passed(step) for step in steps])


def report(jobs):
    return dict(total_count=len(jobs), jobs=jobs)


class Reuse(TestCase):
    def setUp(self):
        root = self.enterContext(TemporaryDirectory())
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(root)
        Path("dist").mkdir()
        Path("dist/index.html").write_bytes(b"site")
        self.enterContext(redirect_stdout(StringIO()))
        self.enterContext(patch.dict(os.environ, dict(
            GITHUB_ACTIONS="true", GITHUB_REPOSITORY=REPO, GITHUB_EVENT_NAME="push",
            RUNNER_TEMP=root, GITHUB_RUN_ATTEMPT="1", GITHUB_OUTPUT="out",
            GITHUB_STEP_SUMMARY="summary"), clear=True))
        self.git = self.enterContext(patch.object(coverage, "subprocess"))
        self.harness = self.enterContext(patch.object(coverage, "harness_digest", return_value="c"*64))
        self.runtime = self.enterContext(patch.object(coverage, "runtime_fingerprint", return_value="d"*64))
        self.stage = self.enterContext(patch.object(coverage, "stage"))
        self.hosted = self.enterContext(patch.object(coverage, "hosted", return_value=0))
        self.api = self.enterContext(patch.object(coverage, "actions", return_value=b'{"total_count":0}'))

        self.checkout(OLD, 11)
        name = self.verify(fresh=True)
        self.assertTrue(name.startswith("browser-webkit-fresh-"))
        self.original = json.loads(Path(coverage.RESULT).read_bytes())
        self.assertIsNone(self.original["source"])
        self.assertEqual(self.original["revision"], OLD)
        self.checkout(NEW, 13)

        branch = "candidate/" + OLD
        run = dict(id=11, head_repository=dict(full_name=REPO), event="push", head_sha=OLD,
                   path=".github/workflows/ci.yml", head_branch=branch, run_attempt=1,
                   status="completed", conclusion="success")
        item = dict(name=name, expired=False, id=42, workflow_run=dict(
            head_sha=OLD, id=11, repository_id=7, head_repository_id=7, head_branch=branch))
        self.lookup = f"artifacts?name={name}&per_page=1"
        self.releases = "workflows/ci.yml/runs?event=push&branch=main&status=success&head_sha=" + OLD
        self.responses = {
            self.lookup: dict(total_count=1, artifacts=[item]),
            "runs/11": run,
            "runs/11/jobs?per_page=100": report([
                *(passed(f"Browser ({e})", BROWSER_STEPS) for e in ENGINES),
                passed("Check site (ubuntu-24.04-arm)", ("Verify site checks",)),
                passed("Check native (ubuntu-24.04-arm)", ("Verify native checks",)),
                passed("Check native (ubuntu-24.04)", REVIEW_STEPS), passed(GATE, GATE_STEPS)]),
            self.releases: dict(total_count=1, workflow_runs=[dict(run, id=12, head_branch="main")]),
            "runs/12/jobs?per_page=100": report([passed("Deploy GitHub Pages", (
                "Check that this commit is still main", "Publish the artifact from this run"))]),
        }
        self.upload(Path(coverage.RESULT).read_bytes())
        self.api.side_effect = self.fetch

    def upload(self, data):
        stream = BytesIO()
        with ZipFile(stream, "w") as archive:
            archive.writestr(coverage.RESULT, data)
        blob = stream.getvalue()
        self.responses["artifacts/42/zip"] = blob
        self.responses[self.lookup]["artifacts"][0].update(
            digest="sha256:" + sha256(blob).hexdigest(), size_in_bytes=len(blob))

    def fetch(self, repo, path, *, timeout):
        if repo != REPO or timeout <= 0:
            raise ValueError("Unexpected request")
        value = self.responses[path]
        return value if isinstance(value, bytes) else json.dumps(value).encode()

    def checkout(self, sha, run):
        Path("dist/revision.txt").write_text(sha + "\n")
        self.git.check_output.return_value = sha.encode()
        os.environ.update(GITHUB_SHA=sha, GITHUB_RUN_ID=str(run), GITHUB_REF="refs/heads/candidate/" + sha)

    def verify(self, *, fresh, engine="webkit", status=0):
        self.hosted.reset_mock()
        self.harness.reset_mock()
        os.environ["GH_TOKEN"] = "secret"
        Path("out").unlink(missing_ok=True)
        Path(coverage.RESULT).unlink(missing_ok=True)
        self.assertEqual(coverage.verify(engine), status)
        if fresh:
            self.hosted.assert_called_once_with(engine)
        else:
            self.hosted.assert_not_called()
        if status:
            self.assertFalse(Path("out").exists() or Path(coverage.RESULT).exists())
        else:
            return Path("out").read_text().strip().removeprefix("artifact=")

    def test_derivation_receipt(self):
        directory = Path("coordinates")
        def verify():
            os.environ["GH_TOKEN"] = "secret"
            groups.verify("webkit")
            result = (directory / coverage.RESULT).read_bytes()
            (directory / coverage.RESULT).unlink()
            directory.rmdir()
            return result

        with patch.object(groups, "derivation", return_value="original.drv") as drv, \
             patch.object(groups, "subprocess") as cmd:
            cmd.check_output.return_value = NEW
            inputs = dict(engine="webkit", group="coordinates", derivation="original.drv")
            name = coverage.artifact_name(inputs)
            source = self.responses.pop(self.lookup)
            self.lookup = f"artifacts?name={name}&per_page=1"
            self.responses[self.lookup] = source
            source["artifacts"][0]["name"] = name
            self.upload(coverage.receipt(inputs, REPO, OLD, 11, None))
            self.assertEqual(json.loads(verify())["source"], 11)
            cmd.run.assert_not_called()
            self.upload(coverage.receipt(inputs, REPO, OLD, 11, 8))
            self.assertIsNone(json.loads(verify())["source"])
            cmd.run.assert_called_once()
            drv.return_value = "changed.drv"
            cmd.run.side_effect = RuntimeError("group failed")
            with self.assertRaisesRegex(RuntimeError, "group failed"):
                verify()
            self.assertEqual(cmd.run.call_args.args[0][-1], "changed.drv^out")
            self.assertFalse(directory.exists())

    def test_revision_only(self):
        with patch.object(browser.subprocess, "run") as probe:
            name = self.verify(fresh=False)
        self.assertEqual([Path(row.args[0][2]).name for row in probe.call_args_list], ["mobile.py", "load.py"])
        self.assertNotIn("fresh", name)
        self.assertEqual(self.harness.call_args_list, [call("webkit"), call("webkit", OLD)])
        self.assertEqual(json.loads(Path(coverage.RESULT).read_bytes()),
                         dict(self.original, revision=NEW, run=13, source=11))
        Path("dist/revision.txt").write_text(OLD + "\n")
        with self.assertRaises(ValueError):
            coverage.verify("webkit")

    def test_live_timing_on_hit(self):
        calls = []
        def probe(command, **options):
            calls.append(Path(command[2]).name)
            if calls[-1] == "mobile.py":
                raise ValueError("cold launch failed")

        with patch.object(browser.subprocess, "run", side_effect=probe), self.assertRaises(ExceptionGroup):
            self.verify(fresh=False)
        self.assertEqual(calls, ["mobile.py", "load.py"])
        self.assertFalse(Path("out").exists() or Path(coverage.RESULT).exists())

    def test_isolation(self):
        checkout = Path.cwd()
        self.api.side_effect = TimeoutError()
        self.stage.side_effect = lambda engine, key, root: (root / engine).write_text(key)

        def launch(engine):
            self.assertNotEqual(Path.cwd(), checkout)
            self.assertEqual(Path(engine).read_text(), "c"*64)
            raise OSError("suite failed")

        self.hosted.side_effect = launch
        with self.assertRaisesRegex(OSError, "suite failed"):
            self.verify(fresh=True)
        self.hosted.assert_called_once_with("webkit")
        self.assertEqual(Path.cwd(), checkout)
        self.assertFalse(Path(coverage.RESULT).exists())

    def test_unavailable_inputs(self):
        self.api.side_effect = TimeoutError()
        self.stage.side_effect = OSError("incomplete tree")
        self.assertEqual(self.verify(fresh=True), "browser-webkit-attempt-1")
        self.assertIsNone(json.loads(Path(coverage.RESULT).read_bytes())["inputs"])

    def test_unknown_harness(self):
        # A lookup that cannot reproduce the historical key must not
        # issue another reusable receipt under that same key.
        for stage, answers in [
                ("checkout", [ValueError("unknown fixture")]),
                ("history", ["c"*64, OSError("unreadable import")]),
                ("mismatch", ["c"*64, "e"*64])]:
            with self.subTest(stage=stage):
                self.harness.side_effect = answers
                self.api.reset_mock()
                self.assertEqual(self.verify(fresh=True), "browser-webkit-attempt-1")
                self.assertIsNone(json.loads(Path(coverage.RESULT).read_bytes())["inputs"])
                if stage == "checkout":
                    self.api.assert_not_called()
                else:
                    self.assertEqual(self.harness.call_args_list, [call("webkit"), call("webkit", OLD)])

    def test_uncertain_or_changed(self):
        self.verify(fresh=True, engine="firefox")
        self.harness.assert_called_once_with("firefox")
        with patch.dict(os.environ, GITHUB_RUN_ATTEMPT="2"):
            self.verify(fresh=True)
        with patch.dict(os.environ, GITHUB_EVENT_NAME="pull_request"):
            self.verify(fresh=True)
        self.runtime.return_value = "e"*64
        self.verify(fresh=True)
        self.runtime.return_value = "d"*64
        Path("dist/index.html").write_bytes(b"site!")
        self.verify(fresh=True)
        Path("dist/index.html").write_bytes(b"site")
        self.git.run.side_effect = OSError("no history")
        self.verify(fresh=True)
        self.git.run.side_effect = None
        self.runtime.side_effect = ValueError("unknown browser")
        self.assertNotIn("fresh", self.verify(fresh=True))
        self.runtime.side_effect = None
        self.api.side_effect = TimeoutError()
        self.verify(fresh=True)
        self.hosted.return_value = 17
        self.verify(fresh=True, status=17)

    def test_untrusted_origin(self):
        # Change one server fact at a time, even when a search found the right key.
        for path, keys, replacement in [
                (self.lookup, ["artifacts", 0, "expired"], True),
                (self.lookup, ["artifacts", 0, "digest"], "sha256:" + "0"*64),
                (self.lookup, ["artifacts", 0, "workflow_run", "head_repository_id"], 8),
                ("runs/11", ["run_attempt"], 2),
                ("runs/11", ["conclusion"], "failure"),
                ("runs/11", ["event"], "pull_request"),
                ("runs/11/jobs?per_page=100", ["jobs", 0, "steps", -1, "conclusion"], "skipped"),
                ("runs/11/jobs?per_page=100", ["jobs", -2, "steps", -1, "conclusion"], "skipped"),
                (self.releases, ["workflow_runs", 0, "head_sha"], NEW),
                (self.releases, ["total_count"], 2),
                ("runs/12/jobs?per_page=100", ["jobs", 0, "steps", -1, "conclusion"], "skipped")]:
            with self.subTest(path=path, keys=keys), patch.dict(self.responses, deepcopy(self.responses)):
                obj = self.responses[path]
                for key in keys[:-1]:
                    obj = obj[key]
                obj[keys[-1]] = replacement
                self.verify(fresh=True)

    def test_valid_digest_is_insufficient(self):
        for field, value in dict(source=8, run=6, repository="fork/project", revision=NEW,
                                 inputs=dict(self.original["inputs"], runtime="f"*64)).items():
            with self.subTest(field=field):
                self.upload(coverage.encode({**self.original, field: value}))
                self.verify(fresh=True)


if __name__ == "__main__":
    main()
