"""Build only missing Nix checks. Live probes always run outside the store."""
from functools import cache
from hashlib import sha256
from io import BytesIO
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
from zipfile import ZipFile

from promote import ENGINES, actions, candidate, complete, published

RESULT = "browser-result.json"


def check_revision(root: Path, revision: str) -> Path:
    marker = root / "revision.txt"
    try:
        info = marker.lstat()
    except FileNotFoundError as exc:
        raise ValueError("Missing Pages revision") from exc
    if (not re.fullmatch("[0-9a-f]{40}", revision)
            or not stat.S_ISREG(info.st_mode) or info.st_nlink != 1
            or marker.read_bytes() != (revision + "\n").encode()):
        raise ValueError(f"Expected {revision} in {marker}")
    return marker


def artifact_name(engine, sha):
    return f"browser-{engine}-{sha}"


def sources(repo, engine, revision, main, paths):
    """The last release can point directly at a fresh check. Verify the
    original publication too. An indirect receipt never extends retention."""
    def fetch(path):
        return actions(repo, path, timeout=10)

    def get(path):
        return json.loads(fetch(path))

    @cache
    def release(sha):
        if not re.fullmatch("[a-f0-9]{40}", sha) or sha == revision:
            raise ValueError("Invalid source revision")
        for ref in (revision, main):
            subprocess.run(["git", "merge-base", "--is-ancestor", sha, ref], check=True)
        name = artifact_name(engine, sha)
        result = get("artifacts?name=" + name + "&per_page=2")
        item, = result["artifacts"]
        origin = item["workflow_run"]
        run_id = origin["id"]
        if (result["total_count"] != 1 or item["name"] != name or item["expired"] is not False
                or not 0 < item["size_in_bytes"] < 32768 or type(run_id) is not int or run_id <= 0
                or origin["repository_id"] != int(os.environ["GITHUB_REPOSITORY_ID"])
                or origin["head_repository_id"] != origin["repository_id"]
                or origin["head_sha"] != sha or origin["head_branch"] != "candidate/" + sha):
            raise ValueError("Invalid browser artifact")
        run = get(f"runs/{run_id}")
        if (run["id"] != run_id or not candidate(run, repo, sha)
                or not complete(get(f"runs/{run_id}/jobs?per_page=100"))):
            raise ValueError("Incomplete browser verification")
        published(get, repo, sha)
        data = fetch(f"artifacts/{item['id']}/zip")
        if len(data) != item["size_in_bytes"] or item["digest"] != "sha256:" + sha256(data).hexdigest():
            raise ValueError("Invalid browser digest")
        with ZipFile(BytesIO(data)) as archive:
            info, = archive.infolist()
            if info.filename != RESULT or info.file_size > 65536:
                raise ValueError("Invalid browser receipt")
            record = json.loads(archive.read(info))
        groups = record.pop("groups")
        if record != dict(repository=repo, revision=sha, run=run_id, engine=engine):
            raise ValueError("Different browser run")
        return groups

    last = release(main)
    matches = {}
    for group, drv in paths.items():
        row = last.get(group)
        if row and row["derivation"] == drv:
            original = row["source"]
            if release(original).get(group) == row == dict(derivation=drv, source=original):
                matches[group] = original
    return matches


def derivations(engine, *args):
    result = subprocess.check_output([
        "nix", "eval", "--json", "-f", "nix/browser-check.nix",
        "--argstr", "engine", engine, *args, "paths"])
    paths = json.loads(result)
    if not paths or len(set(paths.values())) != len(paths):
        raise ValueError("Missing or repeated group derivation")
    return paths


def verify(engine):
    env = os.environ
    if engine not in ENGINES:
        raise ValueError("Unknown engine")
    repo, sha, run = env["GITHUB_REPOSITORY"], env["GITHUB_SHA"], int(env["GITHUB_RUN_ID"])
    check_revision(Path("dist"), sha)
    child = env.copy()
    child.pop("GH_TOKEN", None)
    # Failure here must not suppress any deterministic tests, or vice versa.
    live = subprocess.run(["node", "test/live.mjs", engine], env=child)
    paths = derivations(engine)
    name = f"browser-{engine}-attempt-{env['GITHUB_RUN_ATTEMPT']}"
    matches = {}
    if (env.get("GITHUB_ACTIONS") == "true" and env.get("GITHUB_EVENT_NAME") == "push"
            and env["GITHUB_RUN_ATTEMPT"] == "1" and env.get("GH_TOKEN")
            and env.get("GITHUB_REF") == "refs/heads/candidate/" + sha
            and subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip() == sha):
        name = artifact_name(engine, sha)
        try:
            main = subprocess.check_output(["git", "rev-parse", "origin/main"], text=True).strip()
            matches = sources(repo, engine, sha, main, paths)
        except Exception as exc:
            print(f"Cannot establish previous browser coverage: {exc}. Building fresh.", flush=True)

    missing = [drv + "^out" for group, drv in paths.items() if group not in matches]
    print(engine, "verified previous results", sorted(matches), "building", sorted(paths.keys() - matches.keys()),
          flush=True)
    if missing:
        subprocess.run(["nix", "build", "--no-link", "-L", "--keep-going", "--max-jobs", "4",
                        *missing], env=child, check=True)
    live.check_returncode()
    groups = {k: dict(derivation=drv, source=matches.get(k, sha)) for k, drv in paths.items()}
    result = dict(repository=repo, revision=sha, run=run, engine=engine, groups=groups)
    Path(env["RUNNER_TEMP"], RESULT).write_text(json.dumps(result, sort_keys=True) + "\n")
    with open(env["GITHUB_OUTPUT"], "a") as output:
        print("artifact=" + name, file=output)
    with open(env["GITHUB_STEP_SUMMARY"], "a") as summary:
        print(f"Verified `revision.txt` at `{sha}`. Live probes passed.", file=summary)
        for group, row in groups.items():
            print(f"- {group}  `{row['source']}`  `{row['derivation']}`", file=summary)


if __name__ == "__main__":
    verify(sys.argv[1])
