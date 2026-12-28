"""Check release order using the first-parent pin history, also on a release tag."""
from functools import lru_cache
from hashlib import sha256
import json
from pathlib import Path
from subprocess import check_output


def git(*args):
    return check_output(['git', *args], text=True).strip()


def check(pin, current, prior):
    if pin['tag'] == current or pin['tag'] != prior or pin['sha256'] == current:
        raise ValueError(f"Expected the immediately preceding publication {prior}, got {pin}")


READING = 'src/laws/readings.json'


def introductions(data):
    for reading in data['readings']:
        for row in reading.get('functorium', []):
            for p, _ in row['entry']['attributions']:
                if p['kind'] == 'hierarchy' and p['contents']['kind'] == 'introduce':
                    yield p['contents']['contents'][0], row


@lru_cache(maxsize=None)
def introduced_at(commit):
    git('merge-base', '--is-ancestor', commit, 'HEAD')

    def names(at):
        return set(dict(introductions(json.loads(git('show', at + ':' + READING)))))

    return git('show', '-s', '--format=%as', commit), names(commit) - names(commit + '^')


def verify_basis(name, date, basis, aliases):
    source = basis['contents']
    if basis['kind'] == 'firstCommit':
        day, added = introduced_at(source)
        if day == date and any(aliases.get(n, n) == name for n in added):
            return
    elif basis['kind'] == 'designNotes':
        file, anchor = source.split('#')
        section = False
        for line in Path(file).read_text().splitlines():
            if line.startswith('#'):
                section = line.lstrip('# ').lower().replace(' ', '-') == anchor
            if section and date in line:
                return
    raise ValueError(f'Unverified introduction of {name} on {date} at {source}')


def check_bases():
    aliases = dict(json.loads(Path('web/renames.json').read_text()))
    for name, row in introductions(json.loads(Path(READING).read_text())):
        verify_basis(name, row['date'], row['basis'], aliases)
        try:
            verify_basis(name, '0000-01-01', row['basis'], aliases)
        except ValueError:
            continue
        raise AssertionError("Accepted an introduction date unsupported by its basis")


def verify_changes(stop):
    rev = stop['revision']
    git('merge-base', '--is-ancestor', rev, 'HEAD')
    paths = git('diff', '--no-renames', '--name-only', rev + '^', rev).splitlines()
    if paths != stop['changed']:
        raise ValueError(f"{stop['id']} changed paths differ at {rev}: {set(paths) ^ set(stop['changed'])}")


def check_changes():
    for m in json.loads(Path('src/Functorium/journey.json').read_text())['milestones']:
        if m['reached']:
            verify_changes(m)
            try:
                verify_changes(dict(m, changed=m['changed'][1:]))
            except ValueError:
                continue
            raise AssertionError('Accepted a missing change at ' + m['id'])


def history():
    path = 'published/export.json'
    current = json.loads(Path(path).read_text())['sha256']
    previous = json.loads(Path('published/previous.json').read_text())
    for commit in git('log', '--first-parent', '--format=%H', '--', path).splitlines():
        prior = json.loads(git('show', commit + ':' + path))['sha256']
        if prior != current:
            break
    else:
        raise ValueError("No earlier publication in checkout. Fetch full history and release tags.")
    check(previous, current, prior)
    for wrong in (current, '0'*64):
        try:
            check(dict(previous, tag=wrong), current, prior)
        except ValueError:
            continue
        raise AssertionError("Accepted a non-predecessor")
    ref = 'refs/tags/catalogue-' + prior
    revision = git('rev-parse', '--verify', ref)
    git('merge-base', '--is-ancestor', revision, 'HEAD')
    if (sha256(f'{revision}\t{ref}\n'.encode()).hexdigest() != previous['refHash'] or
            json.loads(git('show', revision + ':' + path))['sha256'] != prior):
        raise ValueError("Previous tag does not publish the preceding pin")
    print("Verified previous publication", revision)


if __name__ == '__main__':
    check_bases()
    check_changes()
    history()
