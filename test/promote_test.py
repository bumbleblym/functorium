"""A candidate must pass every job, and ship the exact verified tar."""
from hashlib import sha256
from io import BytesIO
import json
import os
import re
import subprocess
import sys
from pathlib import Path
import tarfile
import tempfile
from unittest.mock import patch
from zipfile import ZipFile

from promote import (BROWSER_STEPS, ENGINES, GATE, GATE_STEPS, archive, candidate,
                     complete, jobs_for, promote, verification)


repo, sha = 'owner/project', 'e' * 40
run = dict(id=1, head_repository=dict(full_name=repo), path='.github/workflows/ci.yml',
           event='push', head_branch='candidate/' + sha, head_sha=sha, run_attempt=1,
           status='completed', conclusion='success', html_url='run/1')
assert candidate(run, repo, sha)
for field, value in dict(head_repository=dict(full_name='fork/project'), head_sha='d'*40,
                         head_branch='main', event='pull_request', path='.github/workflows/other.yml',
                         status='queued', run_attempt=2, conclusion='failure').items():
    assert not candidate({**run, field: value}, repo, sha), field

# The condition on a job must override Actions' implicit success() on a
# skipped ancestor. Steps of the gate and each browser must be unconditional.
def guard(workflow):
    def job(key):
        match = re.search(r'^  ' + key + r':\n((?:    .*\n|\n)*)', workflow, re.M)
        assert match, key
        return match[1].rstrip().splitlines()

    def unconditional(lines, names):
        steps = lines[lines.index('    steps:')+1:]
        assert not any(re.match(r'''^\s+(?:- )?["']?if["']?\s*:''', line) for line in steps)
        assert not any('continue-on-error' in line for line in lines)
        assert [line for line in steps if line.startswith('      - ')] == [
            '      - name: ' + name for name in names]

    browser = job('browser')
    assert '    needs: web' in browser
    assert "    if: ${{ !cancelled() && needs.web.result == 'success' }}" in browser
    assert '    name: Browser (${{ matrix.engine }})' in browser
    web = job('web')
    assert '      engines: ${{ steps.matrix.outputs.engines }}' in web
    matrix = web.index('        id: matrix')
    assert web[matrix+1].strip() == 'run: python3 -B test/browsers.py --engines >> "$GITHUB_OUTPUT"'
    assert '        engine: ${{ fromJSON(needs.web.outputs.engines) }}' in browser
    assert browser.count('          ENGINE: ${{ matrix.engine }}') == 2
    unconditional(browser, BROWSER_STEPS)
    render = browser.index('      - name: ' + BROWSER_STEPS[-1])
    script = browser[browser.index('        run: |', render)+1:]
    assert [line.strip() for line in script] == [
        'python=python3', 'if [[ "$ENGINE" != chrome ]]; then',
        'python="$RUNNER_TEMP/browsers/bin/python"', 'fi',
        'exec "$python" -B test/browsers.py --hosted "$ENGINE"']
    gate = job('verification')
    assert '    name: ' + GATE in gate
    assert '    if: ${{ always() }}' in gate
    assert '    needs: [promotion, component, web, browser]' in gate
    assert '      actions: read' in gate
    unconditional(gate, GATE_STEPS)
    assert '          GH_TOKEN: ${{ github.token }}' in gate
    assert '          RESULTS: ${{ toJSON(needs) }}' in gate
    assert '        run: python3 -B test/promote.py --verify' in gate
    assert '    needs: verification' in job('deploy')
    return '\n'.join(script)


workflow = Path('.github/workflows/ci.yml').read_text()
browser_step = guard(workflow)


def exercise_hosted():
    # Run the workflow step with stand-in harnesses. The whole browser job
    # must fail even when an incomplete harness exits successfully.
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        python = root / 'browsers/bin/python'
        python.parent.mkdir(parents=True)
        python.symlink_to(sys.executable)
        test = root / 'test'
        test.mkdir()
        (test / 'browsers.py').symlink_to(Path('test/browsers.py').resolve())
        for script in ('render.py', 'browser.py'):
            (test / script).write_text("""
import os, sys
engine = os.environ['ENGINE']
# Pool size may change. No viewport, shard, group or probe filter is allowed.
args = sys.argv.copy()
workers = int(args.pop(args.index('--workers') + 1))
args.remove('--workers')
expected = ['test/browser.py', 'google-chrome'] if engine == 'chrome' else ['test/render.py', engine]
assert args == expected and workers > 0, sys.argv
assert os.environ['GITHUB_ACTIONS'] == 'true'
fault = os.environ['FAULT']
print('Budget started', engine)
if fault != 'budget':
    print('Budget finished', engine)
for i in range(1, workers + 1):
    key = f'{engine}/{i} pid=42'
    if i == 1 and fault == 'missing':
        continue
    print('Worker started', key)
    if i != 1 or fault != 'unfinished':
        print('Worker finished', key)
print('Harness finished', engine)
sys.exit(17 if fault == 'late' else 0)
""")

        def exercise(engine, fault):
            env = dict(os.environ, ENGINE=engine, RUNNER_TEMP=tmp, GITHUB_ACTIONS='true', FAULT=fault)
            return subprocess.run(['bash', '-ec', browser_step], cwd=root, env=env,
                                  capture_output=True, text=True)

        for engine in ENGINES:
            clean = exercise(engine, '')
            assert clean.returncode == 0 and f'Harness finished {engine}' in clean.stdout, clean
        for fault, status, cause in [('budget', 1, 'budget unfinished'), ('missing', 1, 'expected workers'),
                                     ('unfinished', 1, 'unfinished'), ('late', 17, 'after harness completion')]:
            failed = exercise('chrome', fault)
            assert failed.returncode == status and cause in failed.stderr, failed


exercise_hosted()


def reject_change(old, new):
    assert old in workflow, old
    try:
        guard(workflow.replace(old, new))
    except AssertionError:
        return
    raise AssertionError(f'Accepted change from {old} to {new}')


for condition in ('!cancelled() && needs.web.result', 'always()'):
    line, = [line for line in workflow.splitlines(True) if condition in line]
    reject_change(line, '')
key, names = subprocess.check_output(['python3','-B','test/browsers.py','--engines'], text=True).split('=', 1)
assert key == "engines" and sorted(json.loads(names)) == sorted(ENGINES)
reject_change('engine: ${{ fromJSON(needs.web.outputs.engines) }}', 'engine: [chrome]')
reject_change('test/browsers.py --engines', 'test/browsers.py --matrix')
reject_change('--hosted "$ENGINE"', '--hosted "$ENGINE" --group counts')
reject_change('          python=python3', '          exit 0\n          python=python3')
reject_change('test/browsers.py --hosted', 'test/render.py')
for key in ('browser', 'verification'):
    reject_change('  ' + key + ':\n', '  ' + key + ':\n    continue-on-error: true\n')
for name in set(BROWSER_STEPS + GATE_STEPS):
    step = '      - name: ' + name
    for clause in ('if: false', 'continue-on-error: true'):
        reject_change(step, step + '\n        ' + clause)


def success(name, steps):
    return dict(name=name, status='completed', conclusion='success', steps=[
        dict(name=s, status='completed', conclusion='success') for s in ('Set up job', *steps, 'Complete job')])


browsers = [success(f'Browser ({e})', BROWSER_STEPS) for e in ENGINES]
gate = success(GATE, GATE_STEPS)
checks = [success('Check native', ()), *browsers, gate]
jobs = [*checks, dict(name='Deploy GitHub Pages', conclusion='skipped'),
        dict(name='Promote candidate', conclusion='skipped')]
report = dict(total_count=len(jobs), jobs=jobs)
assert complete(report)
assert not complete(dict(total_count=2, jobs=checks[:2]))
assert not complete(dict(report, jobs=jobs[:-1]))
for job in checks:
    for outcome in ['skipped', 'failure', 'cancelled', None]:
        changed = [dict(j, conclusion=outcome) if j == job else j for j in jobs]
        assert not complete(dict(report, jobs=changed))


def current():
    # The live gate is still running and cannot attest to itself.
    return dict(report, jobs=[dict(j, status='in_progress', conclusion=None) if j is gate else j for j in jobs])


main = 'refs/heads/main'
for event, ref, reuse in [('push', main, False), ('push', main, True), ('push', 'refs/heads/candidate/'+sha, False),
                          ('pull_request', 'refs/pull/1/merge', False), ('workflow_dispatch', main, False)]:
    needs = {key: dict(result='skipped' if reuse else 'success') for key in ('component', 'web', 'browser')}
    needs['promotion'] = (dict(result='success', outputs={'reused': 'true' if reuse else ''})
                          if event == 'push' and ref == main else dict(result='skipped'))
    assert verification(needs, event, ref, None if reuse else current) == reuse
    if not reuse:
        forged = dict(needs, promotion=dict(needs['promotion'], outputs={'reused': 'true'}))
        try:
            verification(forged, event, ref, current)
        except ValueError:
            pass
        else:
            raise AssertionError('Unverified reuse')

    for job, row in needs.items():
        for change in ('success', 'failure', 'cancelled', 'skipped'):
            if change == row['result']:
                continue
            try:
                verification({**needs, job: dict(row, result=change)}, event, ref, current)
            except ValueError:
                continue
            raise AssertionError((event, ref, job, change))

fresh = dict(component=dict(result='success'), web=dict(result='success'),
             browser=dict(result='success'), promotion=dict(result='skipped'))


# A successful matrix result can conceal an incomplete run. Mutate the
# actual step reports while keeping both the job and the matrix green.
def reject_run(rows, total=None):
    bad = dict(total_count=len(rows) if total is None else total, jobs=rows)
    assert not complete(bad)
    try:
        verification(fresh, 'workflow_dispatch', main, lambda: bad)
    except ValueError:
        return
    raise AssertionError('Live gate admitted incomplete browser coverage')


reject_run(jobs[:-1], len(jobs))
reject_run([j for j in jobs if j not in browsers[1:]])
reject_run([j for j in jobs if j not in browsers] + [
    dict(name='Browser (${{ matrix.engine }})', conclusion='skipped')])
for browser in browsers:
    reject_run([j for j in jobs if j != browser])
    reject_run([*jobs, browser])
    for change in [dict(status='queued'), dict(steps=[]), dict(name='Browser (unknown)')]:
        reject_run([dict(j, **change) if j == browser else j for j in jobs])
for job in [*browsers, gate]:
    for i, step in enumerate(job['steps']):
        variants = [[dict(step, conclusion=result)] for result in ('skipped', 'failure', 'cancelled', None)]
        variants.append([dict(step, status='in_progress')])
        if step['name'] in (*BROWSER_STEPS, *GATE_STEPS):
            variants += [[], [step, step]]
        for variant in variants:
            steps = job['steps'][:i] + variant + job['steps'][i+1:]
            changed = [dict(j, steps=steps) if j is job else j for j in jobs]
            if job is gate:
                assert not complete(dict(report, jobs=changed))
            else:
                reject_run(changed)

with patch('subprocess.check_output', return_value=json.dumps(current())) as api:
    assert not verification(fresh, 'workflow_dispatch', main, lambda: jobs_for(repo, '42'))
    assert api.call_args.args[0][-1] == f'repos/{repo}/actions/runs/42/jobs?per_page=100'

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

# A green timing probe at the exact revision cannot even reach job
# lookup. Check branch and workflow independently of the partial matrix.
for change in [dict(head_branch='probe/' + sha), dict(path='.github/workflows/probe.yml')]:
    runs = json.dumps(dict(workflow_runs=[dict(run, **change)]))
    with patch('subprocess.check_output', side_effect=[runs]) as api:
        promote(repo, sha)
        assert api.call_count == 1

# A single green engine must never reach artifact selection.
one_engine = [j for j in jobs if j not in browsers[1:]]
with patch('subprocess.check_output', side_effect=[json.dumps(dict(workflow_runs=[run])),
        json.dumps(dict(total_count=len(one_engine), jobs=one_engine))]) as api:
    promote(repo, sha)
    assert api.call_count == 2

for artifacts in [[], [dict(item, expired=True)], [item, item], [item]]:
    responses = [json.dumps(dict(workflow_runs=[run])), json.dumps(report),
                 json.dumps(dict(total_count=len(artifacts), artifacts=artifacts)), data]
    with tempfile.TemporaryDirectory() as tmp, patch('subprocess.check_output', side_effect=responses):
        result = Path(tmp) / 'result'
        summary = Path(tmp) / 'summary'
        with patch.dict(os.environ, RUNNER_TEMP=tmp, GITHUB_OUTPUT=str(result), GITHUB_STEP_SUMMARY=str(summary)):
            promote(repo, sha)
        payload = Path(tmp) / 'artifact.tar'
        assert result.exists() == payload.exists() == (artifacts == [item])
        if result.exists():
            assert run['html_url'] in summary.read_text() and 'does not attest' in summary.read_text()
            assert result.read_text() == 'reused=true\n' and payload.read_bytes() == tar.getvalue()
print('Candidate promotion controls passed')
