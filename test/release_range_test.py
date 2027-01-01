"""Run the release checks against actual first-parent histories."""
from hashlib import sha256
import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase

from release_range import DRAFT, PREVIOUS, WEB, check_range, git, promoted_base


def controls():
    # A draft or a second pin in the range used to pass the tagged workflow.
    workflow = Path('.github/workflows/publish.yml').read_text().splitlines()
    assert '        run: python3 -B test/release_range.py --publish' in workflow
    cwd = Path.cwd()
    with TemporaryDirectory() as temp:
        try:
            os.chdir(temp)
            histories()
        finally:
            os.chdir(cwd)


def histories():
    git('init', '-q')
    git('config', 'user.name', 'Fixture')
    git('config', 'user.email', 'fixture@example.org')
    Path('published').mkdir()
    Path('review').mkdir()

    def commit(parent, web, previous, draft=None):
        for path, pin in [(WEB, web), (PREVIOUS, previous), (DRAFT, draft)]:
            if pin is None:
                Path(path).unlink(missing_ok=True)
            else:
                Path(path).write_text(json.dumps(pin))
        git('add', '-A')
        parents = ['-p', parent] if parent else []
        return git('commit-tree', git('write-tree'), *parents, '-m', 'fixture')

    a, b, c = (dict(sha256=k*64, semantic=k*64) for k in 'abc')
    old = dict(tag='0'*64, sha256='0'*64)
    root = commit(None, a, old)
    tag = 'refs/tags/catalogue-' + a['sha256']
    git('update-ref', tag, root)
    prior = dict(tag=a['sha256'], sha256=a['sha256'],
                 refHash=sha256((git('show-ref', tag).replace(' ', '\t')+'\n').encode()).hexdigest())
    base = commit(root, a, old)
    first = commit(base, a, prior, b)
    second = commit(first, a, prior, c)
    release = commit(second, c, prior)
    check_range(base, second, draft=True)
    check_range(base, release, publish=True)
    check_range(base, commit(release, c, prior))  # Post-publication changes outside pins.
    check_range(base, commit(first, a, old))      # A reverted draft needs no publication.

    # Closing a draft restores both pins. A later draft still belongs to
    # this iteration, and must resume the original comparison.
    revert = commit(first, a, old)
    fresh = commit(revert, a, prior, c)
    settled = commit(fresh, c, prior)
    check_range(base, settled, publish=True)
    assert promoted_base(settled) == base
    assert promoted_base(revert) == base
    rejects = TestCase().assertRaisesRegex
    with rejects(ValueError, 'Tag the commit'):
        check_range(release, release, publish=True)
    with rejects(ValueError, 'without a catalogue'):
        check_range(base, commit(base, a, prior))
    with rejects(ValueError, 'changed the predecessor'):
        check_range(base, commit(revert, a, dict(prior, refHash='1'*64), c), draft=True)
    with rejects(ValueError, 'Unpublished draft'):
        check_range(base, second, publish=True)
    with rejects(ValueError, 'advanced with a draft'):
        check_range(base, commit(first, c, prior, b))
    with rejects(ValueError, 'changed the predecessor'):
        wrong = commit(first, a, dict(prior, refHash='0'*64), c)
        check_range(base, commit(wrong, c, prior))
    with rejects(ValueError, 'expected a new catalogue'):
        check_range(base, commit(base, c, old), publish=True)
    with rejects(ValueError, 'release pins changed again'):
        check_range(base, commit(release, b, prior), publish=True)
    with rejects(ValueError, 'release pins changed again'):
        check_range(base, commit(release, a, old))
    with rejects(ValueError, 'Previous tag'):
        check_range(base, commit(base, b, dict(prior, refHash='0'*64)), publish=True)
    with rejects(ValueError, 'Tag the commit'):
        check_range(base, commit(release, c, prior), publish=True)
    with rejects(ValueError, 'Tag the commit'):
        check_range(base, commit(base, a, old), publish=True)
    with rejects(ValueError, 'first-parent'):
        check_range(first, commit(base, b, prior), publish=True)
