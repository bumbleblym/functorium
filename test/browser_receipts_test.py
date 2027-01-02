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
from unittest.mock import patch
from zipfile import ZipFile

import browser_groups as coverage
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

        self.paths = {"coordinates": "/nix/store/example.drv"}
        self.enterContext(patch.object(coverage, "derivations", return_value=self.paths))
        self.api = self.enterContext(patch.object(coverage, "actions"))
        self.git.check_output.side_effect = lambda cmd, **kw: NEW if cmd[-1] == "HEAD" else OLD
        os.environ.update(GITHUB_SHA=NEW, GITHUB_RUN_ID="13", GITHUB_REPOSITORY_ID="7",
                          GITHUB_REF="refs/heads/candidate/" + NEW, GH_TOKEN="secret")
        Path("dist/revision.txt").write_text(NEW + "\n")
        self.original = dict(repository=REPO, revision=OLD, engine="webkit", run=11,
                             groups={"coordinates": dict(derivation=self.paths["coordinates"], source=OLD)})
        name = coverage.artifact_name("webkit", OLD)
        branch = "candidate/" + OLD
        run = dict(id=11, head_repository=dict(full_name=REPO), event="push", head_sha=OLD,
                   path=".github/workflows/ci.yml", head_branch=branch, run_attempt=1,
                   status="completed", conclusion="success")
        item = dict(name=name, expired=False, id=42, workflow_run=dict(
            head_sha=OLD, id=11, repository_id=7, head_repository_id=7, head_branch=branch))
        self.lookup = f"artifacts?name={name}&per_page=2"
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
        self.upload(json.dumps(self.original).encode())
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


    def verify(self, *, fresh):
        self.git.run.reset_mock()
        coverage.verify("webkit")
        calls = self.git.run.call_args_list
        self.assertEqual(calls[0].args[0], ["node", "test/live.mjs", "webkit"])
        self.assertNotIn("GH_TOKEN", calls[0].kwargs["env"])
        builds = [c for c in calls if c.args[0][:2] == ["nix", "build"]]
        self.assertEqual(len(builds), int(fresh))
        if builds:
            self.assertTrue(builds[0].kwargs["check"])
            self.assertEqual([x for x in builds[0].args[0] if x.endswith("^out")],
                             [drv+"^out" for drv in self.paths.values()])
        record = json.loads(Path(coverage.RESULT).read_bytes())
        self.assertEqual(record["groups"]["coordinates"]["source"], NEW if fresh else OLD)

    def test_only_changed_groups_build(self):
        self.verify(fresh=False)
        self.paths["layout"] = "/nix/store/layout.drv"
        coverage.verify("webkit")
        args = self.git.run.call_args.args[0]
        self.assertIn("/nix/store/layout.drv^out", args)
        self.assertNotIn("/nix/store/example.drv^out", args)
        self.paths["coordinates"] = "/nix/store/changed.drv"
        self.verify(fresh=True)

    def test_no_relay_or_wrong_job(self):
        for field, value in dict(engine="chrome", run=6, repository="fork/project", revision=NEW,
                                 groups={"coordinates": dict(derivation=self.paths["coordinates"],
                                                             source="c"*40)}).items():
            with self.subTest(field=field):
                self.upload(json.dumps({**self.original, field: value}).encode())
                self.verify(fresh=True)
        self.api.side_effect = TimeoutError()
        self.verify(fresh=True)

    def test_revision_is_independent(self):
        path = Path("dist/revision.txt")
        for wrong in (OLD+"\n", NEW, NEW+"\nextra"):
            path.write_text(wrong)
            with self.assertRaises(ValueError):
                coverage.verify("webkit")
        path.rename("marker")
        path.symlink_to("../marker")
        with self.assertRaises(ValueError):
            coverage.verify("webkit")
        self.git.run.assert_not_called()

    def test_no_receipt_on_failure(self):
        self.git.run.return_value.check_returncode.side_effect = RuntimeError("motion failed")
        with self.assertRaisesRegex(RuntimeError, "motion failed"):
            coverage.verify("webkit")
        self.assertFalse(Path(coverage.RESULT).exists())
        self.paths["layout"] = "/nix/store/layout.drv"
        self.git.run.return_value.check_returncode.side_effect = None
        def fail_build(cmd, **kwargs):
            if cmd[0] == "nix" and kwargs.get("check"):
                raise RuntimeError("group failed")
        self.git.run.side_effect = fail_build
        with self.assertRaisesRegex(RuntimeError, "group failed"):
            coverage.verify("webkit")
        self.assertFalse(Path(coverage.RESULT).exists())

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


if __name__ == "__main__":
    main()
