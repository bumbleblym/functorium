"""Authenticate a native output archive from the published tip of main."""
from hashlib import sha256
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import sys
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

import promote
from promote import published, candidate, complete, require_steps


MAX_ARCHIVE = 256 * 1024 * 1024
NATIVE = {"aarch64-linux": "Check native (ubuntu-24.04-arm)", "x86_64-linux": "Check native (ubuntu-24.04)"}


def name(system, sha):
    if system not in NATIVE or not re.fullmatch("[0-9a-f]{40}", sha):
        raise ValueError("Invalid native artifact identity")
    return f"nix-outputs-{system}-{sha}"


def revision(ref):
    return subprocess.check_output(["git", "rev-parse", "--verify", ref], text=True).strip()


def eligible():
    env = os.environ
    return (env.get("GITHUB_ACTIONS") == "true" and env.get("GITHUB_EVENT_NAME") == "push"
            and env.get("GITHUB_RUN_ATTEMPT") == "1"
            and env.get("GITHUB_REF", "").startswith("refs/heads/candidate/"))


def candidate_revision():
    env = os.environ
    sha = env.get("GITHUB_SHA", "")
    if (not eligible() or not re.fullmatch("[0-9a-f]{40}", sha)
            or env.get("GITHUB_REF") != "refs/heads/candidate/" + sha or revision("HEAD") != sha):
        raise ValueError("Expected a first-attempt candidate checkout")
    return sha


class Unreachable(Exception):
    """GitHub could not supply a response to an archive request."""


def actions(repo, path, *, timeout):
    req = Request(f"https://api.github.com/repos/{repo}/actions/{path}")
    # The ZIP redirects to a signed URL. Never send the API token there.
    req.add_unredirected_header("Authorization", "Bearer " + os.environ["GH_TOKEN"])
    return urlopen(req, timeout=timeout)


def request(repo, path, *, timeout):
    try:
        response = actions(repo, path, timeout=timeout)
    except HTTPError:
        # HTTPError is a URLError too. A status is a response.
        raise
    except (URLError, TimeoutError, ConnectionError) as exc:
        raise Unreachable(type(exc).__name__) from exc
    # A body that is malformed or interrupted also fails verification.
    with response:
        return response.read()


def verifier_inputs():
    script = Path(promote.__file__).resolve()
    probe = Path(__file__).with_name("verifier_inputs.py")
    paths = json.loads(subprocess.check_output(
        [sys.executable, "-I", "-B", "-S", probe, script], cwd=script.parent.parent))
    if str(script.relative_to(script.parent.parent)) not in paths:
        raise ValueError("Missing promotion verifier source")
    return paths


def fetch(system):
    """Return the verified ZIP, or None when the previous release provided no archive."""
    head = candidate_revision()
    if system != platform.machine() + "-" + platform.system().lower() or not os.environ.get("GH_TOKEN"):
        raise ValueError("Unknown runner or credentials")
    repo = os.environ["GITHUB_REPOSITORY"]
    repo_id = int(os.environ["GITHUB_REPOSITORY_ID"])
    sha = revision("refs/remotes/origin/main")
    expected = name(system, sha)
    if sha == head or subprocess.run(["git", "merge-base", "--is-ancestor", sha, head]).returncode:
        raise ValueError("Expected main to precede the candidate")

    # A release verified under an older gate need not have the steps the
    # new verifier requires. Rebuild locally before considering its archive.
    diff = ["git", "--literal-pathspecs", "diff", "--name-only", sha, head, "--"]
    if subprocess.check_output([*diff, *verifier_inputs()]):
        return None

    def get(path):
        return json.loads(request(repo, path, timeout=10))

    report = get(f"artifacts?name={expected}&per_page=2")
    if report["total_count"] == 0 and report["artifacts"] == []:
        return None
    item, = report["artifacts"]
    origin = item["workflow_run"]
    run_id, size = origin["id"], item["size_in_bytes"]
    if (report["total_count"] != 1 or item["name"] != expected or item["expired"] is not False
            or origin["head_sha"] != sha or origin["head_branch"] != "candidate/" + sha
            or origin["repository_id"] != repo_id or origin["head_repository_id"] != repo_id
            or any(type(n) is not int or n <= 0 for n in (run_id, item["id"], size)) or size > MAX_ARCHIVE):
        raise ValueError("Invalid native artifact metadata")

    run = get(f"runs/{run_id}")
    if (run["id"] != run_id or run["repository"]["id"] != repo_id
            or run["repository"]["full_name"] != repo or run["head_repository"]["id"] != repo_id
            or not candidate(run, repo, sha)):
        raise ValueError("Invalid native candidate")
    jobs = get(f"runs/{run_id}/jobs?per_page=100")
    job, = [j for j in jobs["jobs"] if j["name"] == NATIVE[system]]
    if (job["run_id"] != run_id or job["head_sha"] != sha or job["run_attempt"] != 1
            or not complete(jobs)):
        raise ValueError("Incomplete native verification")
    # Archives from the previous uploader contain editions. Never download them.
    if any(step["name"] == "Save native Nix outputs" for step in job["steps"]):
        return None
    require_steps(job, ("Verify native checks", "Save native build outputs only"))
    published(get, repo, sha)

    archive = request(repo, f"artifacts/{item['id']}/zip", timeout=60)
    if len(archive) != size or item["digest"] != "sha256:" + sha256(archive).hexdigest():
        raise ValueError("Native artifact digest mismatch")
    return sha, archive
