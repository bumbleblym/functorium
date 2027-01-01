"""Run the release checks against actual first-parent histories."""
from hashlib import sha256
import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase

from release_range import PREVIOUS, WEB, check_range, declarations, git


def controls():
    # A tag must advance exactly one publication at its own commit.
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

    def commit(parent, web, previous, message="fixture"):
        for path, data in [(WEB, web), (PREVIOUS, previous)]:
            Path(path).write_text(json.dumps(data))
        git('add', '-A')
        parents = ['-p', parent] if parent else []
        return git('commit-tree', git('write-tree'), *parents, '-m', message)

    def publish(rev, web):
        digest = web['sha256']
        tag = 'refs/tags/catalogue-' + digest
        git('update-ref', tag, rev)
        line = git('show-ref', tag).replace(' ', '\t') + '\n'
        return dict(tag=digest, sha256=digest, refHash=sha256(line.encode()).hexdigest())

    a, b, c = (dict(sha256=k*64, semantic=k*64) for k in 'abc')
    root = commit(None, a, {})
    old = publish(root, a)
    published = commit(root, b, old)
    prior = publish(published, b)
    base = commit(published, b, old, 'Old\n\nCatalogue-Change: refactor')
    intent = commit(base, b, old, 'Declare\n\nCatalogue-Change: interpretation')
    repeated = commit(intent, b, old, 'Again\n\nCatalogue-Change: interpretation')
    conflicting = commit(repeated, b, old, 'And\n\nCatalogue-Change: content')
    # No declaration from a previous release. Keep every actual trailer,
    # including conflicts and a declaration before the last commit.
    assert declarations(base, commit(intent, b, old)) == ['interpretation']
    assert declarations(base, conflicting) == ['interpretation', 'interpretation', 'content']
    assert declarations(base, commit(base, b, old, 'Catalogue-Change: content')) == []
    assert declarations(base, commit(base, b, old, 'Invalid\n\nCatalogue-Change: ')) == ['']
    Path('flake.nix').write_text('intermediate commit cannot be built')
    work = commit(base, b, {})
    Path('flake.nix').unlink()
    preview = commit(work, b, prior)
    release = commit(preview, c, prior)
    later = commit(release, c, prior)
    assert check_range(base, preview, preview=True) == published
    assert check_range(base, release, publish=True) == published
    assert check_range(base, later) == published
    assert check_range(base, commit(work, b, old)) == published
    rejects = TestCase().assertRaisesRegex
    with rejects(ValueError, 'Tag the commit'):
        check_range(base, later, publish=True)
    with rejects(ValueError, 'Tag the commit'):
        check_range(base, base, publish=True)
    with rejects(ValueError, 'without a catalogue'):
        check_range(base, preview)
    with rejects(ValueError, 'must advance'):
        check_range(base, commit(work, dict(b, semantic='0'*64), prior))
    for bad in (old, dict(prior, refHash='1'*64), dict(prior, tag=c['sha256']), dict(prior, sha256=c['sha256'])):
        with rejects(ValueError, 'immediately preceding'):
            check_range(base, commit(work, c, bad))
    with rejects(ValueError, 'Only one'):
        check_range(base, commit(release, b, old))
    with rejects(ValueError, 'first-parent'):
        check_range(work, commit(base, c, prior))
    # A new checkout after promotion must resolve exactly the same predecessor.
    publish(release, c)
    assert check_range(later, later) == release
    # Moving a tag to a later commit with identical catalogue bytes must fail.
    publish(base, b)
    with rejects(ValueError, 'Publication tag'):
        check_range(base, release)
    with rejects(ValueError, 'Publication tag'):
        check_range(later, later)
