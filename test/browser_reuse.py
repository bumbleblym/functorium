"""Verify this Pages revision, then obtain full hosted coverage for one engine."""
from contextlib import ExitStack, chdir
from hashlib import sha256
from io import BytesIO
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from browser import performance
from browser_inputs import check_revision, harness_digest, site_digest, stage
from browser_runtime import runtime_fingerprint
from browsers import ENGINES, hosted
from promote import actions, candidate, complete, require_steps, successful_push


RESULT = "browser-result.json"


def encode(value):
    return (json.dumps(value, sort_keys=True) + "\n").encode()


def artifact_name(inputs):
    return "browser-" + inputs["engine"] + "-fresh-" + sha256(encode(inputs)).hexdigest()


def receipt(inputs, repo, revision, run, source):
    return encode(dict(inputs=inputs, repository=repo, revision=revision,
                       run=run, source=source))


def published(get, repo, sha):
    """A green main workflow may have skipped publishing a superseded commit."""
    report = get("workflows/ci.yml/runs?event=push&branch=main&status=success&head_sha=" + sha)
    run, = report["workflow_runs"]
    if report["total_count"] != 1 or not successful_push(run, repo, sha, "main"):
        raise ValueError("Expected one release")
    report = get(f"runs/{run['id']}/jobs?per_page=100")
    if len(report["jobs"]) != report["total_count"]:
        raise ValueError("Incomplete release jobs")
    deploy, = [job for job in report["jobs"] if job["name"] == "Deploy GitHub Pages"]
    require_steps(deploy, ("Check that this commit is still main", "Publish the artifact from this run"))


class UnverifiedHarness(ValueError):
    """A matching receipt refers to inputs we cannot reproduce."""


def previous(inputs, repo, revision):
    """Only a fresh, first-attempt candidate already published from main can supply a result."""
    def fetch(path):
        return actions(repo, path, timeout=10)

    def get(path):
        return json.loads(fetch(path))

    # Only consider the newest match. Never search past a failed or suspect run.
    name = artifact_name(inputs)
    result = get("artifacts?name=" + name + "&per_page=1")
    if result["total_count"] == 0:
        return None
    item, = result["artifacts"]
    if item["name"] != name or item["expired"] is not False or not 0 < item["size_in_bytes"] < 8192:
        raise ValueError("Invalid browser artifact")
    origin = item["workflow_run"]
    sha, run_id = origin["head_sha"], origin["id"]
    if (not isinstance(run_id, int) or run_id <= 0
            or sha == revision or not re.fullmatch("[0-9a-f]{40}", sha)
            or origin["repository_id"] != origin["head_repository_id"]
            or origin["head_branch"] != "candidate/" + sha):
        raise ValueError("Untrusted origin")
    for ref in (revision, "origin/main"):
        subprocess.run(["git", "merge-base", "--is-ancestor", sha, ref], check=True)
    # A Nix result names the immutable derivation built by the original
    # job. Python workers still require a historical harness comparison.
    if "derivation" not in inputs:
        try:
            historical = harness_digest(inputs["engine"], sha)
        except Exception as exc:
            raise UnverifiedHarness(f"Cannot identify the harness at {sha}: {exc}") from exc
        if historical != inputs["harness"]:
            raise UnverifiedHarness("Different historical test inputs")

    run = get(f"runs/{run_id}")
    if (run["id"] != run_id or not candidate(run, repo, sha)
            or not complete(get(f"runs/{run_id}/jobs?per_page=100"))):
        raise ValueError("Incomplete browser verification")
    published(get, repo, sha)

    data = fetch(f"artifacts/{item['id']}/zip")
    if (len(data) != item["size_in_bytes"]
            or item["digest"] != "sha256:" + sha256(data).hexdigest()):
        raise ValueError("Browser artifact digest mismatch")
    expected = receipt(inputs, repo, sha, run_id, None)
    with ZipFile(BytesIO(data)) as archive:
        info, = archive.infolist()
        if (info.filename != RESULT or info.file_size != len(expected)
                or archive.read(info) != expected):
            raise ValueError("Expected an original result for these exact inputs")
    return run_id


def verify(engine):
    env = os.environ
    repo, sha = env["GITHUB_REPOSITORY"], env["GITHUB_SHA"]
    run = int(env["GITHUB_RUN_ID"])
    if engine not in ENGINES:
        raise ValueError("Unknown browser")
    check_revision(Path("dist"), sha)

    inputs = source = None
    if (env.get("GITHUB_ACTIONS") == "true" and env.get("GITHUB_RUN_ATTEMPT") == "1"
            and env.get("GITHUB_EVENT_NAME") == "push" and env.get("GH_TOKEN")
            and env.get("GITHUB_REF") == "refs/heads/candidate/" + sha):
        # Only the lookup is optional. Never catch a stamp, suite or upload failure.
        try:
            if subprocess.check_output(["git", "rev-parse", "HEAD"]).strip().decode() != sha:
                raise ValueError("Unexpected checkout")
            inputs = dict(engine=engine, site=site_digest(Path("dist"), sha),
                          harness=harness_digest(engine), runtime=runtime_fingerprint(engine))
            print("Browser inputs:", encode(inputs).decode().strip(), flush=True)
            source = previous(inputs, repo, sha)
        except Exception as exc:
            if isinstance(exc, UnverifiedHarness):
                # Do not mint another receipt for a disputed fingerprint.
                inputs = None
            print(f"Cannot establish identical browser inputs ({type(exc).__name__}: {exc})",
                  flush=True)

    env.pop("GH_TOKEN", None)
    name = f"browser-{engine}-attempt-{env.get('GITHUB_RUN_ATTEMPT', 'unknown')}"
    if source is None:
        message = f"Running the full hosted {engine} suite."
        print(message, flush=True)
        with ExitStack() as stack:
            if inputs:
                try:
                    root = Path(stack.enter_context(TemporaryDirectory()))
                    stage(engine, inputs["harness"], root)
                    stack.enter_context(chdir(root))
                except Exception as exc:
                    print(f"Cannot isolate browser inputs ({exc})", flush=True)
                    inputs = None
            status = hosted(engine)
        if status:
            return status
        if inputs:
            name = artifact_name(inputs)
    else:
        # A fresh harness already takes every sample before starting workers.
        # The receipt can replace workers only. Propagate a failed probe
        # without writing a result or falling back to another sample.
        performance(engine, Path(__file__).parent, ["google-chrome"] if engine == "chrome" else ())
        link = f"https://github.com/{repo}/actions/runs/{source}"
        message = f"Reused [hosted {engine} workers]({link}) for identical inputs. Timings ran live."
        print(message, flush=True)

    (Path(env["RUNNER_TEMP"]) / RESULT).write_bytes(receipt(inputs, repo, sha, run, source))
    with open(env["GITHUB_OUTPUT"], "a") as output:
        print("artifact=" + name, file=output)
    with open(env["GITHUB_STEP_SUMMARY"], "a") as summary:
        print(f"Verified `revision.txt` at `{sha}`. {message}", file=summary)
    return 0


if __name__ == "__main__":
    sys.exit(verify(sys.argv[1]))
