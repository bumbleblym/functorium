"""Verify the release boundary, its catalogue tag and its immediate predecessor."""
from argparse import ArgumentParser
from hashlib import sha256
import json
import os
from pathlib import Path
from subprocess import check_output


WEB = 'published/export.json'
PREVIOUS = 'published/previous.json'


def git(*args):
    return check_output(['git', *args], text=True).strip()


def starting_point():
    # On a push to main, origin/main already points at the new commit.
    event = os.environ.get('GITHUB_EVENT_NAME')
    if event == 'pull_request':
        return json.loads(Path(os.environ['GITHUB_EVENT_PATH']).read_text())['pull_request']['base']['sha']
    if event == 'push' and os.environ.get('GITHUB_REF') == 'refs/heads/main':
        return json.loads(Path(os.environ['GITHUB_EVENT_PATH']).read_text())['before']
    return git('merge-base', 'origin/main', 'HEAD')


def pin(revision, path):
    return json.loads(git('show', revision + ':' + path))


def declarations(start, head):
    # The edition can predate a series of already released changes.
    # Only trailers on commits entering main now govern this comparison.
    fields = git('log', '--first-parent', '--reverse', '--format=%(trailers:key=Catalogue-Change,unfold)',
                 start+'..'+head)
    return [line.partition(':')[2].strip() for line in fields.splitlines() if line.strip()]


def published_at(base):
    revision = git('log', '-1', '--first-parent', '--format=%H', base, '--', WEB)
    if not revision:
        raise ValueError('Fetch the full history and publication tags')
    digest = pin(revision, WEB)['sha256']
    ref = 'refs/tags/catalogue-' + digest
    if git('rev-parse', '--verify', ref) != revision:
        raise ValueError(f'Publication tag {ref} must name {revision}')
    return revision, dict(tag=digest, sha256=digest,
                          refHash=sha256(f'{revision}\t{ref}\n'.encode()).hexdigest())


def check_range(base, head, *, preview=False, publish=False):
    base, head = (git('rev-parse', '--verify', '--end-of-options', rev+'^{commit}')
                  for rev in (base, head))
    if base not in git('rev-list', '--first-parent', head).splitlines():
        raise ValueError('Release must descend from main on the first-parent line')
    released, reference = published_at(base)
    current, previous = pin(head, WEB), pin(head, PREVIOUS)
    # One taggable change to the publication pin. No intermediate builds,
    # declarations or source records enter the comparison.
    advances = git('rev-list', '--first-parent', base+'..'+head, '--', WEB).splitlines()
    if len(advances) > 1:
        raise ValueError('Only one catalogue publication per iteration')
    if publish and advances != [head]:
        raise ValueError('Tag the commit that advances the publication')
    if advances:
        if current['sha256'] == reference['sha256']:
            raise ValueError('Publication must advance the catalogue')
        expected = reference
    elif preview and previous == reference:
        # The candidate may be built before its new hash is known.
        expected = reference
    else:
        if previous != pin(base, PREVIOUS):
            raise ValueError('Predecessor changed without a catalogue')
        _, expected = published_at(released+'^')
        if expected['sha256'] == current['sha256']:
            raise ValueError('Catalogue cannot be its own predecessor')
    if previous != expected:
        raise ValueError(f'Expected the immediately preceding publication {expected}, got {previous}')
    return released


if __name__ == '__main__':
    parser = ArgumentParser(description=__doc__)
    output = parser.add_mutually_exclusive_group()
    output.add_argument('--base', action='store_true')
    output.add_argument('--range', action='store_true')
    options = parser.add_mutually_exclusive_group()
    options.add_argument('--publish', action='store_true')
    options.add_argument('--preview', action='store_true')
    args = parser.parse_args()
    if not (args.base or args.range):
        import release_range_test
        release_range_test.controls()
    start = 'origin/main' if args.publish else starting_point()
    base = check_range(start, 'HEAD', preview=args.preview, publish=args.publish)
    if args.range:
        print(json.dumps(dict(base=base, declarations=declarations(start, 'HEAD'))))
    else:
        print(base if args.base else 'Verified release comparison from ' + base)
