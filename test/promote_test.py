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
from zipfile import ZipFile

from promote import (REVIEW_STEPS, BROWSER_STEPS, ENGINES, GATE, GATE_STEPS, archive, candidate,
                     complete, verification)


repo, sha = 'owner/project', 'e' * 40
run = dict(id=1, head_repository=dict(full_name=repo), path='.github/workflows/ci.yml',
           event='push', head_branch='candidate/' + sha, head_sha=sha, run_attempt=1,
           status='completed', conclusion='success', html_url='run/1')
assert candidate(run, repo, sha)
for field, value in dict(head_repository=dict(full_name='fork/project'), head_sha='d'*40,
                         head_branch='probe/' + sha, event='pull_request', path='.github/workflows/other.yml',
                         status='queued', run_attempt=2, conclusion='failure').items():
    assert not candidate({**run, field: value}, repo, sha), field

# The condition on a job must override Actions' implicit success() on a
# skipped ancestor. Steps of the gate and each browser must be unconditional.
def guard(workflow):
    def job(key):
        match = re.search(r'^  ' + key + r':\n((?:    .*\n|\n)*)', workflow, re.M)
        assert match, key
        return match[1].rstrip().splitlines()

    def required(steps):
        assert not any(re.match(r'''^\s+(?:- )?["']?if["']?\s*:''', line) for line in steps)

    def unconditional(lines, names):
        steps = lines[lines.index('    steps:')+1:]
        required(steps)
        assert not any('continue-on-error' in line for line in lines)
        assert [line for line in steps if line.startswith('      - ')] == [
            '      - name: ' + name for name in names]

    # The shared ARM steps must all run. Only the native X64 job
    # produces the review. Keep its upload even after a failed verdict.
    component = job('component')
    assert '    runs-on: ubuntu-24.04-arm' in component
    assert '        component: [native, site]' in component
    required(component[component.index('    steps:')+1:])
    review = job('review')
    assert '    runs-on: ubuntu-24.04' in review
    assert '    if: *verify' in review
    steps = review[review.index('    steps:')+1:]
    assert [s for s in steps if s.startswith('      - name: ')] == ['      - name: ' + s for s in REVIEW_STEPS]
    assert '      COMPONENT: native' in review[:review.index('    steps:')]
    assert '        run: *verify-component' in steps
    upload = steps.index('      - name: ' + REVIEW_STEPS[-1])
    assert steps[upload+1] == "        if: ${{ !cancelled() }}"
    required(steps[:upload] + steps[upload+2:])
    assert '          name: catalogue-review' in steps[upload:]
    assert '          path: ${{ runner.temp }}/catalogue-review' in steps[upload:]
    assert '          if-no-files-found: error' in steps[upload:]
    # Cache availability never decides whether verification runs. Both
    # architectures use the same commands around the required step.
    assert '      COMPONENT: ${{ matrix.component }}' in component[:component.index('    steps:')]
    for lane, marker, verify in [(component, '&', 'Verify ${{ matrix.component }} checks'),
                                 (review, '*', REVIEW_STEPS[0])]:
        assert not any('continue-on-error' in line for line in lane)
        ordered = ['      - ' + marker + 'restore',
                   '      - name: ' + verify,
                   '      - ' + marker + 'stage',
                   '      - ' + marker + 'save']
        assert [line for line in lane if line in ordered] == ordered
    assert '      actions: read' in component and '    permissions: *read-artifacts' in review
    assert component.count('          GH_TOKEN: ${{ github.token }}') == 1
    assert not any('GH_TOKEN' in line for line in review)
    start = component.index('      - &restore')
    stop = component.index('      - name: Verify ${{ matrix.component }} checks')
    assert '          GH_TOKEN: ${{ github.token }}' in component[start:stop]
    assert '        name: Save native build outputs only' in component
    assert '        id: stage' in component
    assert any(line.startswith('          name: ${{ steps.stage.outputs.artifact ') for line in component)
    assert any(line.startswith('          path: ${{ runner.temp }}/') and "'nix-outputs'" in line for line in component)
    browser = job('browser')
    assert '    needs: web' in browser
    assert "    if: ${{ !cancelled() && needs.web.result == 'success' }}" in browser
    assert '    name: Browser (${{ matrix.engine }})' in browser
    web = job('web')
    assert '      engines: ${{ steps.matrix.outputs.engines }}' in web
    matrix = web.index('        id: matrix')
    assert web[matrix+1].strip() == 'run: python3 -B test/browsers.py --engines >> "$GITHUB_OUTPUT"'
    assert '        engine: ${{ fromJSON(needs.web.outputs.engines) }}' in browser
    assert browser.count('          ENGINE: ${{ matrix.engine }}') == 3
    unconditional(browser, BROWSER_STEPS)
    assert '          nix build --no-update-lock-file --out-link "$RUNNER_TEMP/browsers" ".#browser-$ENGINE"' in browser
    assert '            sudo apparmor_parser -a < "$profile"' in browser
    render = browser.index('      - name: ' + BROWSER_STEPS[-4])
    upload = browser.index('      - name: ' + BROWSER_STEPS[-3])
    script = browser[browser.index('        run: |', render)+1:upload]
    assert script[-1].strip() == 'exec "$RUNNER_TEMP/browsers/bin/browser" python3 -B test/browser_reuse.py "$ENGINE"'
    assert '          fetch-depth: 0' in browser[:render]
    assert '          GH_TOKEN: ${{ github.token }}' in browser[render:upload]
    assert '          name: ${{ steps.coverage.outputs.artifact }}' in browser[upload:]
    assert '          path: ${{ runner.temp }}/browser-result.json' in browser[upload:]
    assert '          if-no-files-found: error' in browser[upload:]
    groups = browser.index('      - name: ' + BROWSER_STEPS[-2])
    assert '        run: python3 -B test/browser_groups.py "$ENGINE"' in browser[groups:]
    assert '          name: ${{ steps.groups.outputs.artifact }}' in browser[groups:]
    assert '          path: ${{ runner.temp }}/coordinates/browser-result.json' in browser[groups:]
    assert '          if-no-files-found: error' in browser[groups:]
    gate = job('verification')
    assert '    name: ' + GATE in gate
    assert '    if: ${{ always() }}' in gate
    assert '    needs: [promotion, component, review, web, browser]' in gate
    assert '      actions: read' in gate
    unconditional(gate, GATE_STEPS)
    assert '          GH_TOKEN: ${{ github.token }}' in gate
    assert '          RESULTS: ${{ toJSON(needs) }}' in gate
    assert '        run: python3 -B test/promote.py --verify' in gate
    assert '    needs: verification' in job('deploy')
    return '\n'.join(script)


workflow = Path('.github/workflows/ci.yml').read_text()
browser_step = guard(workflow)


def exercise_native():
    # Exercise the actual shell commands with a stand-in interpreter. The
    # site lane must never import or save native outputs. Even with a hit,
    # a failing verification has to reach the runner.
    arm = workflow.split('      - &restore\n', 1)[1].split('      - &save\n', 1)[0]
    restore, verify, save = re.findall(r'^        run: .*?\|\n((?:          .*\n)+)', arm, re.M)
    with tempfile.TemporaryDirectory() as tmp:
        python = Path(tmp) / 'python3'
        python.write_text('#!/bin/sh\necho "$@"\nexit "$STATUS"\n')
        python.chmod(0o755)

        def run(script, component, status=0):
            env = dict(COMPONENT=component, STATUS=str(status), PATH=tmp)
            return subprocess.run(['/bin/bash', '-ec', script], cwd=tmp, env=env, capture_output=True, text=True)

        for component in ('native', 'site'):
            for script, mode in [(restore, 'restore'), (save, 'save')]:
                step = run(script, component)
                assert step.returncode == 0, step
                expected = f'-B test/nix_outputs.py {mode}\n' if component == 'native' else ''
                assert step.stdout == expected, step
                # An authentication or staging failure must reach the job.
                failure = run(script, component, 17)
                assert failure.returncode == (17 if component == 'native' else 0), failure
            failed = run(verify, component, 17)
            assert failed.stdout == f'-B test/linux.py --component {component}\n', failed
            assert failed.returncode == 17, failed


exercise_native()


def exercise_hosted():
    # Run the workflow step with stand-in harnesses. The whole browser job
    # must fail even when an incomplete harness exits successfully.
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        python = root / 'browsers/bin/browser'
        python.parent.mkdir(parents=True)
        python.write_text('#!/bin/sh\nexec "$@"\n')
        python.chmod(0o755)
        test = root / 'test'
        test.mkdir()
        (test / 'browser_reuse.py').symlink_to(Path('test/browser_reuse.py').resolve())
        (root / 'dist').mkdir()
        stamp = root / 'dist/revision.txt'
        stamp.write_text(sha + '\n')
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
assert os.environ['GITHUB_ACTIONS'] == 'true' and 'GH_TOKEN' not in os.environ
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
            env = dict(os.environ, ENGINE=engine, RUNNER_TEMP=tmp, GITHUB_ACTIONS='true', FAULT=fault,
                       GH_TOKEN='private', GITHUB_SHA=sha, GITHUB_EVENT_NAME='pull_request', GITHUB_RUN_ID='99',
                       GITHUB_RUN_ATTEMPT='1', GITHUB_REPOSITORY=repo,
                       GITHUB_OUTPUT=str(root / 'out'), GITHUB_STEP_SUMMARY=str(root / 'summary'))
            return subprocess.run(['bash', '-ec', browser_step], cwd=root, env=env,
                                  capture_output=True, text=True)

        for engine in ENGINES:
            clean = exercise(engine, '')
            assert clean.returncode == 0 and f'Harness finished {engine}' in clean.stdout, clean
        for fault, status, cause in [('budget', 1, 'budget unfinished'), ('missing', 1, 'expected workers'),
                                     ('unfinished', 1, 'unfinished'), ('late', 17, 'after harness completion')]:
            failed = exercise('chrome', fault)
            assert failed.returncode == status and cause in failed.stderr, failed
        stamp.write_text(sha + '\n\n')  # command substitution trims both newlines
        wrong = exercise('chrome', '')
        assert wrong.returncode and 'Harness finished' not in wrong.stdout, wrong


exercise_hosted()


def reject_change(old, new):
    assert old in workflow, old
    try:
        guard(workflow.replace(old, new))
    except AssertionError:
        return
    raise AssertionError(f'Accepted change from {old} to {new}')


verify = '      - name: Verify ${{ matrix.component }} checks'
reject_change(verify, "      - name: Fetch editions\n        if: matrix.component == 'native'\n" + verify)
reject_change('if: ${{ !cancelled() }}', 'if: ${{ success() }}')
reject_change('COMPONENT: native', 'COMPONENT: site')
reject_change('component: [native, site]', 'component: [native]')
reject_change('      - *restore', '')
reject_change('      - *stage', '      - *save')
reject_change('      - *save', '')
reject_change('COMPONENT: ${{ matrix.component }}', 'COMPONENT: site')
reject_change('steps.stage.outputs.artifact', 'github.ref')
reject_change('name: Save native build outputs only', 'name: Save unverified files')
reject_change('        run: *verify-component', '        if: false\n        run: *verify-component')
for condition in ('!cancelled() && needs.web.result', 'always()'):
    line, = [line for line in workflow.splitlines(True) if condition in line]
    reject_change(line, '')
key, names = subprocess.check_output(['python3','-B','test/browsers.py','--engines'], text=True).split('=', 1)
assert key == "engines" and sorted(json.loads(names)) == sorted(ENGINES)
reject_change('engine: ${{ fromJSON(needs.web.outputs.engines) }}', 'engine: [chrome]')
reject_change('test/browsers.py --engines', 'test/browsers.py --matrix')
reject_change('.#browser-$ENGINE', '.#browser-webkit')
reject_change('sudo apparmor_parser -a', 'echo')
reject_change('test/browser_reuse.py "$ENGINE"', 'test/browser_reuse.py chrome')
reject_change('test/browser_groups.py "$ENGINE"', 'test/browser_groups.py chrome')
reject_change('steps.groups.outputs.artifact', 'matrix.engine')
reject_change('steps.coverage.outputs.artifact', 'matrix.engine')
reject_change('if-no-files-found: error', 'if-no-files-found: warn')
for key in ('component', 'review', 'browser', 'verification'):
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
site = success('Check site (ubuntu-24.04-arm)', ('Verify site checks',))
arm = success('Check native (ubuntu-24.04-arm)', ('Verify native checks',))
review = success('Check native (ubuntu-24.04)', REVIEW_STEPS)
checks = [arm, site, review, *browsers, gate]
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
    needs = {key: dict(result='skipped' if reuse else 'success') for key in ('component', 'review', 'web', 'browser')}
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

fresh = dict(component=dict(result='success'), review=dict(result='success'), web=dict(result='success'),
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
    raise AssertionError('Live gate admitted incomplete coverage')


reject_run(jobs[:-1], len(jobs))
reject_run([j for j in jobs if j not in browsers[1:]])
reject_run([j for j in jobs if j not in browsers] + [
    dict(name='Browser (${{ matrix.engine }})', conclusion='skipped')])
for browser in browsers:
    reject_run([j for j in jobs if j != browser])
    reject_run([*jobs, browser])
    for change in [dict(status='queued'), dict(steps=[]), dict(name='Browser (unknown)')]:
        reject_run([dict(j, **change) if j == browser else j for j in jobs])
for lane in (site, arm, review):
    reject_run([j for j in jobs if j is not lane])
    reject_run([*jobs, lane])
# A review attached to the former site lane cannot cover the native build.
reject_run([success(site['name'], ('Verify site checks', REVIEW_STEPS[-1])) if j is site else
            success(review['name'], ('Verify native checks',)) if j is review else j for j in jobs])
for job in checks:
    for i, step in enumerate(job['steps']):
        variants = [[dict(step, conclusion=result)] for result in ('skipped', 'failure', 'cancelled', None)]
        variants.append([dict(step, status='in_progress')])
        if step['name'] in (*BROWSER_STEPS, *GATE_STEPS, *REVIEW_STEPS, 'Verify site checks'):
            variants += [[], [step, step]]
        for variant in variants:
            steps = job['steps'][:i] + variant + job['steps'][i+1:]
            changed = [dict(j, steps=steps) if j is job else j for j in jobs]
            if job is gate:
                assert not complete(dict(report, jobs=changed))
            else:
                reject_run(changed)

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

print('Candidate promotion controls passed')
