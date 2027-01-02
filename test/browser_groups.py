"""Verify a deterministic browser group on the extracted Pages archive."""
import os
from pathlib import Path
import subprocess
import sys

from browser_inputs import check_revision
from browser_reuse import RESULT, artifact_name, previous, receipt
from browsers import PLAYWRIGHT


def derivation(engine, group, *args):
    return subprocess.check_output([
        "nix", "eval", "--raw", "-f", "nix/browser-check.nix",
        "--argstr", "engine", engine, "--argstr", "group", group,
        *args, "drvPath"], text=True)


def verify(engine):
    env = os.environ
    repo, sha, run = env["GITHUB_REPOSITORY"], env["GITHUB_SHA"], int(env["GITHUB_RUN_ID"])
    check_revision(Path("dist"), sha)
    if engine not in PLAYWRIGHT and engine != "chrome":
        raise ValueError("Unknown engine")
    group = "coordinates"
    name = f"browser-{engine}-{group}-attempt-{env['GITHUB_RUN_ATTEMPT']}"
    source = inputs = None
    if engine in PLAYWRIGHT:
        drv = derivation(engine, group)
        inputs = dict(engine=engine, group=group, derivation=drv)
        if (env.get("GITHUB_ACTIONS") == "true" and env.get("GITHUB_EVENT_NAME") == "push"
                and env["GITHUB_RUN_ATTEMPT"] == "1" and env.get("GH_TOKEN")
                and env.get("GITHUB_REF") == "refs/heads/candidate/" + sha
                and subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip() == sha):
            try:
                source = previous(inputs, repo, sha)
            except Exception as exc:
                print(f"Cannot verify {group} result: {exc}", flush=True)
            if source is None:
                name = artifact_name(inputs)
        env.pop("GH_TOKEN", None)
        if source is None:
            subprocess.run(["nix", "build", "--no-link", "-L", drv + "^out"], check=True)
            message = f"Verified {group} with `{drv}`."
        else:
            message = f"Reused [{group}](https://github.com/{repo}/actions/runs/{source}) for `{drv}`."
    else:
        message = "The native Chrome harness has no Playwright groups."
    print(message)
    directory = Path(env["RUNNER_TEMP"], group)
    directory.mkdir()
    (directory / RESULT).write_bytes(receipt(inputs, repo, sha, run, source))
    with open(env["GITHUB_OUTPUT"], "a") as output:
        print("artifact=" + name, file=output)
    with open(env["GITHUB_STEP_SUMMARY"], "a") as summary:
        print(message, file=summary)


if __name__ == "__main__":
    verify(sys.argv[1])
