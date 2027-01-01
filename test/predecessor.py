"""Check release order using the first-parent pin history, also on a release tag."""
from datetime import datetime, timezone
from functools import lru_cache
from hashlib import sha256
import json
from unittest import TestCase
import re
from pathlib import Path
from subprocess import check_output


def git(*args):
    return check_output(['git', *args], text=True).strip()


def check(pin, current, prior):
    if pin['tag'] == current or pin['tag'] != prior or pin['sha256'] == current:
        raise ValueError(f"Expected the immediately preceding publication {prior}, got {pin}")


from record_history import check_layers, edition


def introductions(data):
    for reading in data['readings']:
        for row in reading.get('functorium', []):
            for p, _ in row['entry']['attributions']:
                if p['kind'] == 'hierarchy' and p['contents']['kind'] == 'introduce':
                    yield p['contents']['contents'][0].removeprefix('class/functorium/Functorium.Hierarchy/'), row


@lru_cache(maxsize=None)
def introduced_at(commit):
    git('merge-base', '--is-ancestor', commit, 'HEAD')

    def names(at):
        return set(dict(introductions(edition(lambda path: json.loads(git('show', at + ':' + path))))))

    return git('show', '-s', '--format=%as', commit), names(commit) - names(commit + '^')


def verify_basis(name, date, basis, aliases):
    # Personal notes supply an upper bound, with no repository event.
    if basis == {'kind': 'designNotes'}:
        return
    if basis['kind'] == 'firstCommit':
        day, added = introduced_at(basis['contents'])
        if day == date and any(aliases.get(n, n) == name for n in added):
            return
    raise ValueError(f'Unverified introduction of {name} on {date} at {basis}')


def check_bases():
    aliases = dict(json.loads(Path('web/renames.json').read_text()))
    for name, row in introductions(edition(lambda path: json.loads(Path(path).read_text()))):
        verify_basis(name, row['date'], row['basis'], aliases)


def verify_history(stops, commits):
    for stop in stops:
        if 'revision' not in stop:
            if 'date' in stop or 'extensions' in stop:
                raise ValueError('Unreached milestone has history')
            continue
        for event in (stop, *stop.get('extensions', [])):
            revision = event.get('revision')
            if revision not in commits:
                raise ValueError(f"Missing milestone commit {revision} at {stop['id']}")
        instant = commits[stop['revision']]
        day = datetime.fromtimestamp(instant, timezone.utc).date().isoformat()
        if day != stop.get('date'):
            raise ValueError(f"Expected {day} UTC at {stop['id']}")


def check_changes():
    # The committer instant and full hash come from the same Git object.
    # One pass also rules out dangling commits absent from a fresh checkout.
    commits = {rev: int(seconds) for seconds, rev in
               (line.split() for line in git('rev-list', '--timestamp', 'HEAD').splitlines())}
    stops = json.loads(Path('src/Functorium/journey.json').read_text())['milestones']
    verify_history(stops, commits)

    check = TestCase()
    midnight = int(datetime(2027, 1, 1, tzinfo=timezone.utc).timestamp())
    timeline = {'before': midnight - 1, 'after': midnight}
    event = dict(id='example', revision='before', date='2026-12-31', extensions=[dict(revision='after')])
    verify_history([event, dict(id='next', revision='after', date='2027-01-01')], timeline)
    with check.assertRaisesRegex(ValueError, 'Expected 2026-12-31 UTC'):
        verify_history([dict(event, date='2027-01-01')], timeline)
    for missing in timeline:
        with check.assertRaisesRegex(ValueError, 'Missing milestone commit ' + missing):
            verify_history([event], {k: v for k, v in timeline.items() if k != missing})
    with check.assertRaisesRegex(ValueError, 'Unreached milestone'):
        verify_history([dict(extensions=event['extensions'])], timeline)


def keep_slots(previous, current, label="Planet"):
    slots = list(current.values())
    if (any(type(n) is not int or n < 0 for n in slots) or len(set(slots)) != len(slots)):
        raise ValueError(f'Invalid or reused {label} slot')
    for name, slot in previous.items():
        if current.get(name) != slot:
            raise ValueError(f'{label} {name} must retain slot {slot}, even in retirement')


def check_modules():
    def retain(previous, current):
        for group in previous.keys() | current.keys():
            keep_slots(previous.get(group, {}), current.get(group, {}), f'Module {group}')

    registry = 'web/modules.json'
    previous = {}
    for rev in git('log', '--first-parent', '--reverse', '--format=%H', '--', registry).splitlines():
        current = json.loads(git('show', rev+':'+registry))
        retain(previous, current)
        previous = current
    retain(previous, json.loads(Path(registry).read_text()))


def planet_editions():
    registry = 'web/planets.json'
    review = 'test/reviewed.mjs'
    # Either file can change independently. A new drawing with a regenerated
    # review usually leaves the slot registry untouched.
    history = ('log', '--first-parent', '--reverse', '--format=%H')
    first = git(*history, '--', registry).splitlines()[0]
    revisions = git(*history, '--', registry, review).splitlines()
    for rev in revisions[revisions.index(first):]:
        yield rev, json.loads(git('show', rev+':'+registry)), git('show', rev+':'+review)
    yield 'working tree', json.loads(Path(registry).read_text()), Path(review).read_text()


def verify_planets(editions):
    previous, published = {}, None
    for rev, slots, review in editions:
        keep_slots(previous, slots)
        previous = slots
        # Read the generated JSON literal without running historical JavaScript.
        match = re.search(r'^export const publishedDesigns = (.*?)(?=^export const |\Z)', review, re.M | re.S)
        if not match:
            if published is None:
                continue  # The slot registry predates the first design review.
            raise ValueError(f'{rev}: missing planet design review')
        designs = json.loads(match[1])
        if designs.keys() != slots.keys():
            raise ValueError(f'{rev}: planet designs and reservations differ')
        for name, design in designs.items():
            if not design.startswith(f'{slots[name]}|'):
                raise ValueError(f'{rev}: wrong design slot for {name}')
            if published and name in published and published[name] != design:
                raise ValueError(f'{rev}: changed published planet {name} from {published[name]} to {design}')
        published = designs
    if published is None:
        raise ValueError('Missing planet design history')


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
    ref = 'refs/tags/catalogue-' + prior
    revision = git('rev-parse', '--verify', ref)
    git('merge-base', '--is-ancestor', revision, 'HEAD')
    if (sha256(f'{revision}\t{ref}\n'.encode()).hexdigest() != previous['refHash'] or
            json.loads(git('show', revision + ':' + path))['sha256'] != prior):
        raise ValueError("Previous tag does not publish the preceding pin")
    print("Verified previous publication", revision)


if __name__ == '__main__':
    import documents
    documents.verify()
    check_layers(git)
    check_bases()
    verify_planets(planet_editions())
    check_modules()
    check_changes()
    history()
