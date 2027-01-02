"""Exercise the trust boundary with a local Git history and an offline Actions service."""
from contextlib import chdir, redirect_stdout
from io import BytesIO, StringIO
from pathlib import Path
from copy import deepcopy
from hashlib import sha256
import json
import os
import platform
import subprocess
from tempfile import TemporaryDirectory
from unittest import TestCase, main
from unittest.mock import patch
from urllib.error import HTTPError, URLError
from urllib.request import HTTPRedirectHandler

import nix_origin
import nix_outputs
import promote
from browser_receipts_test import passed, report
from promote import BROWSER_STEPS, ENGINES, GATE, GATE_STEPS, REVIEW_STEPS


def git(*args):
    return subprocess.check_output(["git", "-c", "user.name=Fixture", "-c", "user.email=test@example.org",
                                    *args], text=True).strip()


class Transport(TestCase):
    def test_token_stays_on_api_request(self):
        with patch.dict(os.environ, GH_TOKEN="test"), patch.object(nix_origin, "urlopen") as open_url:
            nix_origin.actions("owner/project", "artifacts/42/zip", timeout=60)
            request = open_url.call_args.args[0]
            self.assertEqual(request.get_header("Authorization"), "Bearer test")
            redirected = HTTPRedirectHandler().redirect_request(
                request, None, 302, "Found", {}, "https://storage.example/artifact.zip")
            self.assertFalse(redirected.has_header("Authorization"))


class Origin(TestCase):
    def setUp(self):
        self.system = "x86_64-linux"
        self.enterContext(patch.object(platform, "system", return_value="Linux"))
        self.enterContext(patch.object(platform, "machine", return_value="x86_64"))
        self.enterContext(patch.dict(os.environ, dict(
            PATH=os.environ["PATH"], GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1",
            GITHUB_REPOSITORY="owner/project", GITHUB_REPOSITORY_ID="7", GH_TOKEN="test",
            GITHUB_EVENT_NAME="push", GITHUB_ACTIONS="true", GITHUB_RUN_ATTEMPT="1"), clear=True))
        self.enterContext(chdir(self.enterContext(TemporaryDirectory())))
        git("init", "-q")
        git("commit", "-qm", "Release", "--allow-empty")
        old = self.old = git("rev-parse", "HEAD")
        git("update-ref", "refs/remotes/origin/main", old)
        git("commit", "-qm", "Candidate", "--allow-empty")
        head = self.head = git("rev-parse", "HEAD")
        os.environ.update(GITHUB_SHA=head, GITHUB_REF="refs/heads/candidate/" + head)

        blob = self.blob = b"archive"
        name = "nix-outputs-x86_64-linux-" + old
        branch = "candidate/" + old
        repo = dict(full_name="owner/project", id=7)
        run = dict(id=11, repository=repo, head_repository=repo, event="push", head_sha=old,
                   path=".github/workflows/ci.yml", head_branch=branch, run_attempt=1,
                   status="completed", conclusion="success")
        item = dict(name=name, expired=False, id=42, size_in_bytes=len(blob),
                    digest="sha256:" + sha256(blob).hexdigest(), workflow_run=dict(
                        head_sha=old, id=11, repository_id=7, head_repository_id=7, head_branch=branch))
        self.lookup = "artifacts?name=" + name + "&per_page=2"
        self.jobs = "runs/11/jobs?per_page=100"
        self.deploy = "runs/12/jobs?per_page=100"
        self.responses = {
            self.lookup: dict(total_count=1, artifacts=[item]),
            "runs/11": run,
            self.jobs: report([
                *(passed(f"Browser ({e})", BROWSER_STEPS) for e in ENGINES),
                passed("Check site (ubuntu-24.04-arm)", ("Verify site checks",)),
                dict(passed("Check native (ubuntu-24.04-arm)", ("Verify native checks", "Save native build outputs only")),
                     head_sha=old, run_id=11, run_attempt=1),
                dict(passed("Check native (ubuntu-24.04)", (*REVIEW_STEPS, "Save native build outputs only")),
                     head_sha=old, run_id=11, run_attempt=1),
                passed(GATE, GATE_STEPS)]),
            "workflows/ci.yml/runs?event=push&branch=main&status=success&head_sha=" + old:
                dict(total_count=1, workflow_runs=[dict(run, id=12, head_branch="main")]),
            self.deploy: report([passed("Deploy GitHub Pages", (
                "Check that this commit is still main", "Publish the artifact from this run"))]),
            "artifacts/42/zip": blob,
        }
        self.api = self.enterContext(patch.object(nix_origin, "actions", side_effect=self.answer))

    def answer(self, repo, path, *, timeout):
        self.assertEqual(repo, "owner/project")
        self.assertGreater(timeout, 0)
        result = self.responses[path]
        return BytesIO(result if isinstance(result, bytes) else json.dumps(result).encode())

    def test_origin(self):
        self.assertEqual(nix_origin.candidate_revision(), self.head)
        self.assertEqual(nix_origin.fetch(self.system), (self.old, self.blob))
        self.responses[self.lookup] = dict(total_count=0, artifacts=[])
        self.assertIsNone(nix_origin.fetch(self.system))

    def test_previous_verification_contract(self):
        Path("test").mkdir()
        Path("test/promote.py").write_text("required = ['new browser step']")
        git("add", "test/promote.py")
        git("commit", "-qm", "Require new browser step")
        current = git("rev-parse", "HEAD")
        os.environ.update(GITHUB_SHA=current, GITHUB_REF="refs/heads/candidate/" + current)
        self.assertIsNone(nix_origin.fetch(self.system))
        self.api.assert_not_called()

    def test_changed_engine_requirements(self):
        Path("test").mkdir()
        Path("test/engines.json").write_text('{"new-engine": null}')
        git("add", "test/engines.json")
        git("commit", "-qm", "Change the matrix without touching promote.py")
        current = git("rev-parse", "HEAD")
        os.environ.update(GITHUB_SHA=current, GITHUB_REF="refs/heads/candidate/" + current)
        self.assertIsNone(nix_origin.fetch(self.system))
        self.api.assert_not_called()

    def test_new_verifier_inputs(self):
        # Both revisions use the same extended verifier. Only an imported
        # helper or the data it reads changes between release and candidate.
        verifier = Path("test/promote.py").resolve()
        verifier.parent.mkdir()
        verifier.write_text(Path(promote.__file__).read_text() + "\nimport policy\n")
        verifier.with_name("engines.json").write_text(json.dumps(dict.fromkeys(ENGINES)))
        helper = verifier.with_name("policy.py")
        helper.write_text("from pathlib import Path\nrequired = Path('steps.txt').read_text()\n")
        plan = Path("steps.txt")
        plan.write_text("Review")
        self.enterContext(patch.object(promote, "__file__", str(verifier)))

        git("add", ".")
        git("commit", "-qm", "Extended verifier")
        for changed, lookups in ((helper, 0), (plan, 0), (Path("unrelated.txt"), 1)):
            with self.subTest(changed=changed):
                git("update-ref", "refs/remotes/origin/main", git("rev-parse", "HEAD"))
                with changed.open("a") as output:
                    output.write("\n")
                git("add", ".")
                git("commit", "-qm", "Change one input")
                current = git("rev-parse", "HEAD")
                os.environ.update(GITHUB_SHA=current, GITHUB_REF="refs/heads/candidate/" + current)
                with patch.object(nix_origin, "request", return_value=b'{"total_count":0,"artifacts":[]}') as lookup:
                    self.assertIsNone(nix_origin.fetch(self.system))
                    self.assertEqual(lookup.call_count, lookups)

    def test_obsolete_archive_never_downloaded(self):
        self.responses[self.jobs]["jobs"][-2]["steps"][-1]["name"] = "Save native Nix outputs"
        self.assertIsNone(nix_origin.fetch(self.system))
        self.assertNotIn("artifacts/42/zip", [c.args[1] for c in self.api.call_args_list])

    def test_refusal_is_not_an_outage(self):
        for status in (401, 403, 404, 429, 503):
            with self.subTest(status=status), patch.object(nix_origin, "actions",
                    side_effect=HTTPError("url", status, "refused", {}, None)), \
                    self.assertRaises(HTTPError):
                nix_outputs.main("restore")

    def test_incomplete_answer_is_fatal(self):
        with patch.object(self.api.return_value, "read", side_effect=TimeoutError()), \
                patch.object(self.api, "side_effect", None), self.assertRaises(TimeoutError):
            nix_outputs.main("restore")

    def test_unreachable(self):
        for request in self.responses:
            for failure in (URLError("no route"), TimeoutError(), ConnectionError()):
                def offline(repo, path, *, timeout):
                    if path == request:
                        raise failure
                    return self.answer(repo, path, timeout=timeout)
                with self.subTest(request=request, failure=failure), \
                        patch.object(nix_origin, "actions", side_effect=offline), \
                        patch.object(nix_outputs, "targets") as targets, redirect_stdout(StringIO()) as log:
                    nix_outputs.main("restore")
                    targets.assert_not_called()
                    self.assertIn("::notice::", log.getvalue())

    def test_local_error_is_fatal(self):
        with patch.object(nix_origin, "revision", side_effect=subprocess.CalledProcessError(1, "git")), \
                self.assertRaises(subprocess.CalledProcessError):
            nix_outputs.main("restore")

    def test_arm(self):
        query = self.lookup.replace("x86_64", "aarch64")
        response = self.responses[query] = self.responses.pop(self.lookup)
        response["artifacts"][0]["name"] = "nix-outputs-aarch64-linux-" + self.old
        with patch.object(platform, "machine", return_value="aarch64"):
            self.assertEqual(nix_origin.fetch("aarch64-linux"), (self.old, self.blob))

    def test_ineligible(self):
        for key, value in dict(GITHUB_ACTIONS="false", GITHUB_EVENT_NAME="pull_request",
                               GITHUB_RUN_ATTEMPT="2", GITHUB_REF="refs/heads/main").items():
            with self.subTest(key=key), patch.dict(os.environ, {key: value}):
                self.assertRaises(ValueError, nix_origin.candidate_revision)
        self.assertRaises(ValueError, nix_origin.fetch, "aarch64-linux")
        git("update-ref", "refs/remotes/origin/main", self.head)
        self.assertRaises(ValueError, nix_origin.fetch, self.system)
        git("commit", "-qm", "Later", "--allow-empty")
        self.assertRaises(ValueError, nix_origin.candidate_revision)
        git("update-ref", "refs/remotes/origin/main", "HEAD")
        git("checkout", "-q", "--detach", self.head)
        self.assertRaises(ValueError, nix_origin.fetch, self.system)
        self.api.assert_not_called()

    def test_untrusted_archive(self):
        item = [self.lookup, "artifacts", 0]
        native = [self.jobs, "jobs", -2]
        for path, replacement in [
                ([self.lookup, "total_count"], 2),
                (item + ["expired"], True),
                (item + ["name"], "nix-outputs-aarch64-linux-" + self.old),
                (item + ["workflow_run", "head_sha"], self.head),
                (item + ["workflow_run", "head_repository_id"], 8),
                (item + ["size_in_bytes"], nix_origin.MAX_ARCHIVE + 1),
                (item + ["size_in_bytes"], 1),
                (["runs/11", "run_attempt"], 2),
                (["runs/11", "id"], 14),
                (["runs/11", "head_branch"], "main"),
                (native + ["name"], "Check native (other)"),
                (native + ["run_id"], 13),
                (native + ["head_sha"], self.head),
                (native + ["steps", -1, "name"], "Other upload"),
                ([self.jobs, "jobs", -1, "conclusion"], "failure"),
                ([self.deploy, "jobs", 0, "steps", -1, "conclusion"], "skipped"),
                (["artifacts/42/zip"], b"changed")]:
            with self.subTest(path=path), patch.dict(self.responses, deepcopy(self.responses)):
                obj = self.responses
                for key in path[:-1]:
                    obj = obj[key]
                obj[path[-1]] = replacement
                self.api.reset_mock()
                self.assertRaises(ValueError, nix_origin.fetch, self.system)
                if replacement == nix_origin.MAX_ARCHIVE + 1:
                    self.assertNotIn("artifacts/42/zip", [c.args[1] for c in self.api.call_args_list])


if __name__ == "__main__":
    main()
