"""A candidate must pass every job, and ship the exact verified tar."""
from hashlib import sha256
from io import BytesIO
import json
import os
from pathlib import Path
import tarfile
import tempfile
from unittest.mock import patch
from zipfile import ZipFile

from promote import archive, candidate, complete, promote


repo, sha = 'owner/project', 'e' * 40
run = dict(id=1, head_repository=dict(full_name=repo), path='.github/workflows/ci.yml',
           event='push', head_branch='candidate/' + sha, head_sha=sha, run_attempt=1,
           status='completed', conclusion='success', html_url='run/1')
assert candidate(run, repo, sha)
for field, value in dict(head_repository=dict(full_name='fork/project'), head_sha='d'*40,
                         head_branch='main', event='pull_request', path='.github/workflows/other.yml',
                         status='queued', run_attempt=2, conclusion='failure').items():
    assert not candidate({**run, field: value}, repo, sha), field

checks = [dict(name=name, conclusion='success') for name in ('Check native', 'Browser (engine)')]
jobs = [*checks, dict(name='Deploy GitHub Pages', conclusion='skipped'),
        dict(name='Promote candidate', conclusion='skipped')]
report = dict(total_count=len(jobs), jobs=jobs)
assert complete(report)
# A matrix skipped before expansion is a single placeholder job, even
# though GitHub can still call the whole run successful.
missing = dict(name='Browser (${{ matrix.engine }})', conclusion='skipped')
assert not complete(dict(report, jobs=[checks[0], missing, *jobs[2:]]))
assert not complete(dict(report, jobs=jobs[:-1]))
for job in checks:
    for outcome in ['skipped', 'failure', 'cancelled', None]:
        changed = [dict(j, conclusion=outcome) if j == job else j for j in jobs]
        assert not complete(dict(report, jobs=changed))

tar, upload = BytesIO(), BytesIO()
with tarfile.open(fileobj=tar, mode='w') as site:
    stamp = tarfile.TarInfo('./revision.txt')
    stamp.size = len(sha) + 1
    site.addfile(stamp, BytesIO((sha + '\n').encode()))
with ZipFile(upload, 'w') as output:
    output.writestr('artifact.tar', tar.getvalue())
data = upload.getvalue()
item = dict(id=2, name='github-pages', digest='sha256:' + sha256(data).hexdigest(), expired=False)
assert archive(item, data, sha) == tar.getvalue()
for contents, revision in [(data + b'changed', sha), (data, 'f'*40)]:
    try:
        archive(item, contents, revision)
    except ValueError:
        continue
    raise AssertionError('Reused a different archive or revision')

for artifacts in [[], [dict(item, expired=True)], [item, item], [item]]:
    responses = [json.dumps(dict(workflow_runs=[run])), json.dumps(report),
                 json.dumps(dict(total_count=len(artifacts), artifacts=artifacts)), data]
    with tempfile.TemporaryDirectory() as tmp, patch('subprocess.check_output', side_effect=responses):
        result = Path(tmp) / 'result'
        with patch.dict(os.environ, RUNNER_TEMP=tmp, GITHUB_OUTPUT=str(result)):
            promote(repo, sha)
        payload = Path(tmp) / 'artifact.tar'
        assert result.exists() == payload.exists() == (artifacts == [item])
        if result.exists():
            assert result.read_text() == 'reused=true\n' and payload.read_bytes() == tar.getvalue()
print('Candidate promotion controls passed')
