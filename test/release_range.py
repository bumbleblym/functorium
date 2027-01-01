"""First-parent release and draft transitions for one iteration."""
from argparse import ArgumentParser
from hashlib import sha256
import json
from subprocess import check_output


WEB = 'published/export.json'
PREVIOUS = 'published/previous.json'
DRAFT = 'review/draft.json'


def git(*args):
    return check_output(['git', *args], text=True).strip()


def predecessor(pin, current, prior, base):
    if pin['tag'] == current or pin['tag'] != prior or pin['sha256'] == current:
        raise ValueError(f"Expected the immediately preceding publication {prior}, got {pin}")
    ref = 'refs/tags/catalogue-' + prior
    revision = git('rev-parse', '--verify', ref)
    git('merge-base', '--is-ancestor', revision, base)
    if (sha256(f'{revision}\t{ref}\n'.encode()).hexdigest() != pin['refHash'] or
            json.loads(git('show', revision + ':' + WEB))['sha256'] != prior):
        raise ValueError("Previous tag does not publish the preceding pin")
    return revision


def pins(rev):
    names = git('ls-tree', '--name-only', rev, '--', WEB, PREVIOUS, DRAFT).splitlines()
    files = {name: json.loads(git('show', rev + ':' + name)) for name in names}
    if not all(isinstance(pin, dict) for pin in files.values()):
        raise ValueError(f"{rev}: malformed release pin")
    return files[WEB], files[PREVIOUS], files.get(DRAFT)


def promoted_base(head):
    # A merge base cannot identify the previous push after fast-forward.
    # Prefer the recorded boundary. Older releases have only the pin
    # transitions, including draft deletions followed by another draft.
    marked = git('show', '-s', '--format=%(trailers:key=Catalogue-Base,valueonly)', head)
    if marked:
        if len(marked) != 40 or git('rev-parse', '--verify', '--end-of-options', marked+'^{commit}') != marked:
            raise ValueError('Expected a full iteration base')
        return marked
    base = git('rev-parse', head+'^')
    boundary = git('log', '-1', '--first-parent', '--format=%H', base, '--', WEB)
    changes = git('rev-list', '--first-parent', '--reverse', boundary+'..'+head, '--', DRAFT)
    return git('rev-parse', changes.splitlines()[0]+'^') if changes else base


def check_range(base, head, *, draft=False, publish=False):
    base, head = (git('rev-parse', '--verify', '--end-of-options', rev+'^{commit}')
                  for rev in (base, head))
    if base not in git('rev-list', '--first-parent', head).splitlines():
        raise ValueError("Release must descend from main on the first-parent line")
    original, old, pending = pins(base)
    if pending is not None:
        raise ValueError("A release cannot start from a draft")
    sealed = None
    frozen = None
    # Include transient changes, even if the endpoint files are identical.
    changes = git('rev-list', '--first-parent', '--reverse', base+'..'+head,
                  '--', WEB, PREVIOUS, DRAFT).splitlines()
    for rev in changes:
        web, previous, pending = pins(rev)
        if sealed:
            raise ValueError(f"{rev}: release pins changed again after {sealed}")
        if web == original and pending is None:
            # Reverting every draft also restores the old comparison.
            if previous != old:
                raise ValueError(f"{rev}: predecessor changed without a catalogue")
            continue
        if web != original:
            if pending is not None:
                raise ValueError(f"{rev}: published pin advanced with a draft")
            sealed = rev
        # Every draft and the release compare to the same real publication.
        prior = original['sha256']
        current = (web if sealed else pending)['sha256']
        if previous['sha256'] != prior or current == prior:
            raise ValueError(f"{rev}: expected a new catalogue following {prior}")
        if frozen is None:
            predecessor(previous, current, prior, base)
            frozen = previous
        elif previous != frozen:
            raise ValueError(f"{rev}: changed the predecessor during review")
    if pending is not None and not draft:
        raise ValueError("Unpublished draft at the end of the iteration")
    if publish and sealed != head:
        raise ValueError("Tag the commit that advances the published pin once")


if __name__ == '__main__':
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('--promoted', action='store_true')
    parser.add_argument('base', nargs='?')
    parser.add_argument('head')
    parser.add_argument('--draft', action='store_true')
    args = parser.parse_args()
    if args.promoted:
        print(promoted_base(args.head))
    else:
        check_range(args.base, args.head, draft=args.draft)
