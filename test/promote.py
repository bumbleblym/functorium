"""Promote only a complete first attempt of this workflow on this exact commit."""
from hashlib import sha256
from io import BytesIO
import json
import os
from pathlib import Path
import subprocess
import tarfile
import zipfile


def candidate(run, repo, sha):
    return (run['head_repository']['full_name'] == repo and run['head_sha'] == sha
            and run['head_branch'] == 'candidate/' + sha and run['event'] == 'push'
            and run['path'] == '.github/workflows/ci.yml' and run['run_attempt'] == 1
            and run['status'] == 'completed' and run['conclusion'] == 'success')


def complete(report):
    # Require the complete jobs response. A green run alone can hide skipped
    # matrix jobs. Only these two main-only jobs may have been skipped.
    jobs = report['jobs']
    return (len(jobs) == report['total_count']
            and any(j['name'].startswith('Browser (') for j in jobs)
            and any(j['name'].startswith('Check ') for j in jobs)
            and all(j['conclusion'] == ('skipped' if j['name'] in
                    ('Promote candidate', 'Deploy GitHub Pages') else 'success') for j in jobs))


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


def promote(repo, sha):
    def get(path):
        return subprocess.check_output(['gh', 'api', f'repos/{repo}/actions/{path}'],
                                       stderr=subprocess.DEVNULL)

    runs = json.loads(get('workflows/ci.yml/runs?event=push&status=success&head_sha=' + sha))
    for run in runs['workflow_runs']:
        if not candidate(run, repo, sha):
            continue
        path = f"runs/{run['id']}/"
        if not complete(json.loads(get(path + 'jobs?per_page=100'))):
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
        with open(os.environ['GITHUB_OUTPUT'], 'a') as out:
            print('reused=true', file=out)
        return
    print('No complete candidate for this revision. Running all checks.')


if __name__ == '__main__':
    try:
        promote(os.environ['GITHUB_REPOSITORY'], os.environ['GITHUB_SHA'])
    except (KeyError, ValueError, OSError, subprocess.CalledProcessError, tarfile.TarError, zipfile.BadZipFile) as exc:
        print(f'::warning::Cannot verify the candidate ({type(exc).__name__}). Running all checks.')
