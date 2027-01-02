"""Promote only a complete first attempt of this workflow on this exact commit."""
from hashlib import sha256
from io import BytesIO
import json
import os
from pathlib import Path
import subprocess
import sys
import tarfile
import zipfile

# Keep the gate self-contained. The job matrix and the verifier read
# this same plan. Include its source when authenticating older outputs.
script = Path(__file__).resolve()
plan = script.with_name('engines.json')
ENGINES = tuple(json.loads(plan.read_text()))
VERIFIER_INPUTS = tuple(str(p.relative_to(script.parent.parent)) for p in (script, plan))


def successful_push(run, repo, sha, branch):
    return (run['head_repository']['full_name'] == repo and run['head_sha'] == sha
            and run['head_branch'] == branch and run['event'] == 'push'
            and run['path'] == '.github/workflows/ci.yml' and run['run_attempt'] == 1
            and run['status'] == 'completed' and run['conclusion'] == 'success')


def candidate(run, repo, sha):
    return successful_push(run, repo, sha, 'candidate/' + sha)


CHECKOUT = 'Check out the tested revision'
BROWSER_STEPS = (CHECKOUT, 'Install Nix for the browser', "Fetch this run's Pages archive and prepare the browser",
                 'Run live probes and verify deterministic groups', 'Record deterministic browser groups')
REVIEW_STEPS = ('Verify native checks', 'Publish catalogue review')
GATE = 'Require complete verification'
GATE_STEPS = (CHECKOUT, 'Require native, site and browser coverage or verified promotion')


def passed(row):
    return row.get('status') == 'completed' and row.get('conclusion') == 'success'


def require_steps(job, required):
    name = job['name']
    if not passed(job):
        raise ValueError(f"{name} did not pass")
    steps = job.get('steps') or []
    # Runner setup and post-actions must also succeed. Their names and
    # numbers can vary independently of the steps we own.
    for step in steps:
        if not passed(step):
            raise ValueError(f"{name}: {step.get('name')} was {step.get('conclusion')}")
    if tuple(s['name'] for s in steps if s['name'] in required) != required:
        raise ValueError(f"{name}: incomplete steps")


def require_checks(report):
    jobs = report['jobs']
    if len(jobs) != report['total_count']:
        raise ValueError('Incomplete Actions jobs response')
    browsers = [j for j in jobs if j['name'].startswith('Browser (')]
    expected = [f'Browser ({engine})' for engine in ENGINES]
    names = sorted(j['name'] for j in browsers)
    if names != sorted(expected):
        raise ValueError(f'Expected {expected}, received {names}')
    for job in browsers:
        require_steps(job, BROWSER_STEPS)
    sites = [j for j in jobs if j['name'].startswith('Check site (')]
    if len(sites) != 1:
        raise ValueError('Missing or duplicate site job')
    require_steps(sites[0], ('Verify site checks',))
    native = [j for j in jobs if j['name'].startswith('Check native (')]
    if len(native) != 2 or len({j['name'] for j in native}) != 2:
        raise ValueError('Missing or duplicate native job')
    reviews = [j for j in native if any(s['name'] == REVIEW_STEPS[-1] for s in j.get('steps', []))]
    if len(reviews) != 1:
        raise ValueError('Missing or duplicate catalogue review job')
    for job in native:
        require_steps(job, REVIEW_STEPS if job is reviews[0] else REVIEW_STEPS[:1])


def complete(report):
    # The live gate cannot inspect its own conclusion. Promotion can.
    jobs = report['jobs']
    try:
        require_checks(report)
        gate, = [j for j in jobs if j['name'] == GATE]
        require_steps(gate, GATE_STEPS)
    except ValueError:
        return False
    return (any(j['name'].startswith('Check ') for j in jobs)
            and all(j['conclusion'] == ('skipped' if j['name'] in
                    ('Promote candidate', 'Deploy GitHub Pages') else 'success') for j in jobs))


def verification(needs, event, ref, current_jobs):
    """Admit exactly one of fresh checks or a verified main promotion."""
    promotion = needs['promotion']
    on_main = event == 'push' and ref == 'refs/heads/main'
    if promotion['result'] != ('success' if on_main else 'skipped'):
        raise ValueError('Unexpected promotion result')
    reused = (promotion.get('outputs') or {}).get('reused') == 'true'
    if reused and not on_main:
        raise ValueError('Only a push to main can promote a candidate')
    required = 'skipped' if reused else 'success'
    for job in ('component', 'review', 'web', 'browser'):
        if needs[job]['result'] != required:
            raise ValueError(f"{job} was {needs[job]['result']}, expected {required}")
    if not reused:
        require_checks(current_jobs())
    return reused


def archive(artifact, data, sha):
    if artifact['digest'] != 'sha256:' + sha256(data).hexdigest():
        raise ValueError('Pages artifact digest mismatch')
    with zipfile.ZipFile(BytesIO(data)) as upload:
        if upload.namelist() != ['artifact.tar']:
            raise ValueError('Unexpected Pages archive members')
        payload = upload.read('artifact.tar')
    with tarfile.open(fileobj=BytesIO(payload), mode='r:') as site:
        stamp, = [m for m in site if m.name in ('./revision.txt', 'revision.txt')]
        if not stamp.isfile() or site.extractfile(stamp).read() != (sha + '\n').encode():
            raise ValueError('Pages revision mismatch')
    return payload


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


def actions(repo, path, *, timeout=None):
    return subprocess.check_output(['gh', 'api', f'repos/{repo}/actions/{path}'],
                                   stderr=subprocess.DEVNULL, timeout=timeout)


def jobs_for(repo, run_id):
    return json.loads(actions(repo, f'runs/{run_id}/jobs?per_page=100'))


def promote(repo, sha):
    def get(path):
        return actions(repo, path)

    runs = json.loads(get('workflows/ci.yml/runs?event=push&status=success&head_sha=' + sha))
    for run in runs['workflow_runs']:
        if not candidate(run, repo, sha):
            continue
        path = f"runs/{run['id']}/"
        if not complete(jobs_for(repo, run['id'])):
            print(f"Incomplete verification in {run['html_url']}")
            continue
        report = json.loads(get(path + 'artifacts'))
        if report['total_count'] != len(report['artifacts']):
            continue
        pages = [a for a in report['artifacts'] if a['name'] == 'github-pages']
        if len(pages) != 1 or pages[0]['expired']:
            continue
        item, = pages
        data = get(f"artifacts/{item['id']}/zip")
        payload = archive(item, data, sha)
        (Path(os.environ['RUNNER_TEMP']) / 'artifact.tar').write_bytes(payload)
        print(f"Verified {run['html_url']} at {sha}, tar sha256 {sha256(payload).hexdigest()}")
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as summary:
            print(f"Promoting [candidate {sha[:7]}]({run['html_url']}). "
                  "The candidate run includes the **catalogue-review** diff. Both Linux architectures and the browser matrix passed. "
                  "Main verifies the Pages archive and checks the predecessor again. "
                  "Actions does not attest a local Linux run.", file=summary)
        with open(os.environ['GITHUB_OUTPUT'], 'a') as out:
            print('reused=true', file=out)
        return
    print('No complete candidate for this revision. Running all checks.')


if __name__ == '__main__' and sys.argv[1:] == ['--engines']:
    print('engines=' + json.dumps(ENGINES))
elif __name__ == '__main__' and sys.argv[1:] == ['--verify']:
    reused = verification(json.loads(os.environ['RESULTS']), os.environ['GITHUB_EVENT_NAME'],
                          os.environ['GITHUB_REF'],
                          lambda: jobs_for(os.environ['GITHUB_REPOSITORY'], os.environ['GITHUB_RUN_ID']))
    print('Verified candidate promoted' if reused else 'All verification jobs passed')
elif __name__ == '__main__':
    try:
        promote(os.environ['GITHUB_REPOSITORY'], os.environ['GITHUB_SHA'])
    except (KeyError, ValueError, OSError, subprocess.CalledProcessError, tarfile.TarError, zipfile.BadZipFile) as exc:
        print(f'::warning::Cannot verify the candidate ({type(exc).__name__}). Running all checks.')
