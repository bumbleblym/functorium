"""Check release order using the first-parent pin history, also on a release tag."""
from datetime import datetime, timedelta, timezone
from functools import lru_cache
from hashlib import sha256
import json
import os
from unittest import TestCase
from unittest.mock import patch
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
                    yield p['contents']['contents'][0], row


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


@lru_cache(maxsize=None)
def source_lines(rev, path):
    # Preserve leading blank lines so the numbers match the GitHub blob.
    return check_output(['git', 'cat-file', 'blob', rev + ':' + path], text=True).splitlines()


@lru_cache(maxsize=None)
def changed_entities(rev):
    """Index definitions touched in the historical postimage, even if gone today.

    A zero-context diff supplies the exact changed line spans. Walk to the
    enclosing declaration for body edits. Keep the path and first line as
    the address. In data files use the named record instead of a hunk label.
    """
    diff = git('diff', '--no-ext-diff', '--no-textconv', '--no-renames', '-U0', rev+'^', rev,
               '--', 'src', 'domain', 'web', ':(top,glob)*.mjs')
    result = {}
    for block in diff.split('diff --git ')[1:]:
        path = block.splitlines()[0].split(' b/')[-1]
        ext = Path(path).suffix
        if ext not in ('.hs', '.ts', '.js', '.mjs', '.json') or '+++ /dev/null' in block:
            continue
        changed = set()
        for at, size in re.findall(r'^@@ .*?\+(\d+)(?:,(\d+))? @@', block, re.M):
            changed.update(range(int(at), int(at)+int(size or 1)))
        if not changed:
            continue
        lines = source_lines(rev, path)
        items = {}
        current = None
        for i, line in enumerate(lines,1):
            if ext == '.json':
                # A declaration of authorship or of a named reading, not
                # every occurrence of an identifier in a reference.
                match = re.search(r'"kind": "introduce", "contents": \["([^"]+)"', line)
                match = match or re.match(r'\s*"(?:name|slug)": "([^"]+)"',line)
                if match and i in changed:
                    items.setdefault(match[1], i)
                continue
            if ext == '.hs':
                match = re.match(r'^(?:(?:data|type|newtype|class) +([A-Z]\w*)|([a-z][\w\']*)\s+(?:::|[^:]*=))',line)
            else:
                match = re.match(r'^(?:export )?(?:async )?(?:function\*?|const|let|class|type|interface) (\w+)',line)
                if ext == '.ts' and re.match(r'^  \w+: \{$',line):
                    match = re.match(r'^  (\w+)',line)
            if match:
                current = (next(s for s in match.groups() if s),i)
            elif line and not line[0].isspace() and not line.startswith(('}',')',']')):
                current = None
            if i in changed and current and line.strip() and not line.strip().startswith(('--','//')):
                items.setdefault(*current)
        if items:
            result[path] = items
    return result


@lru_cache(maxsize=None)
def first_reached(path, marker):
    """The oldest first-parent change in occurrence count introduces the marker."""
    revisions = git('log', '--first-parent', '--reverse', '--no-ext-diff', '--no-textconv',
                    '--no-renames', '--format=%H', '-S', marker, '--', path).splitlines()
    if not marker or not revisions:
        raise ValueError(f'Missing milestone marker {marker!r} in {path}')
    return revisions[0]


PROJECT_ZONE = timezone(timedelta(hours=8))


@lru_cache(maxsize=None)
def commit_date(rev):
    # The instant survives a change of the committer's or reader's zone.
    seconds = int(git('show', '-s', '--format=%ct', rev))
    return datetime.fromtimestamp(seconds, PROJECT_ZONE).date().isoformat()


@lru_cache(maxsize=None)
def changed_paths(rev):
    # Only a changed file present after the commit has a target there.
    # Exclude deletions, including the old side of each rename.
    return git('diff', '--no-ext-diff', '--no-textconv', '--no-renames', '--diff-filter=d',
               '--name-only', rev + '^', rev).splitlines()


@lru_cache(maxsize=None)
def commit_order():
    return {rev: i for i, rev in enumerate(git('rev-list', '--first-parent', '--reverse', 'HEAD').splitlines())}


@lru_cache(maxsize=None)
def registered_views(rev):
    """Read the literal registry at the changed declaration, without executing old code."""
    keys = []
    for path, names in changed_entities(rev).items():
        if 'findingViews' not in names:
            continue
        lines = source_lines(rev, path)
        declaration = '\n'.join(lines[names['findingViews'] - 1:])
        registry = re.match(r'export\s+const\s+findingViews\s*=\s*\{([^}]*)\}', declaration)
        if not registry:
            raise ValueError('Unsupported view declaration in ' + rev)
        for field in registry[1].strip().rstrip(',').split(','):
            item = re.fullmatch(r"""\s*(\w+)\s*:\s*(['"])[^'"]+\2\s*""", field)
            if not item or item[1] in keys:
                raise ValueError('Invalid or duplicate view in ' + rev)
            keys.append(item[1])
    return keys


def introductions_by_stop(stops):
    # A view belongs to the first pinned registry that includes it.
    seen = set()
    for stop in stops:
        if stop['reached']:
            keys = registered_views(stop['revision'])
            yield stop, [key for key in keys if key not in seen]
            seen.update(keys)


def events(stop):
    yield stop
    yield from stop.get('extensions', [])


def verify_history(stops):
    order = commit_order()
    previous = -1
    seen = set()
    for stop in stops:
        if not stop['reached']:
            if stop.keys() & {'date', 'revision', 'first', 'changed', 'entities', 'extensions'}:
                raise ValueError('Unreached milestone has a historical address')
            continue
        # Later work can postdate the next milestone. Order each branch
        # from its own first appearance, independently of the main route.
        last = previous
        for event in events(stop):
            if not event['summary'].strip():
                raise ValueError('Missing milestone summary at ' + stop['id'])
            rev = first_reached(**event['first'])
            if rev != event['revision'] or commit_date(rev) != event.get('date'):
                raise ValueError('Wrong first appearance or date for ' + stop['id'])
            if rev in seen:
                raise ValueError('Duplicate milestone revision ' + rev)
            seen.add(rev)
            if order[rev] <= last:
                raise ValueError('Journey runs backwards at ' + stop['id'])
            last = order[rev]
        previous = order[stop['revision']]


@lru_cache(maxsize=None)
def files_at(rev):
    return frozenset(git('ls-tree', '-r', '--name-only', rev).splitlines())


def verify_targets(stop):
    """Resolve the recorded addresses independently of the change index."""
    rev = stop['revision']
    paths = set(stop['changed'])
    absent = paths - files_at(rev)
    if absent:
        raise ValueError(f"Missing milestone files at {rev}: {sorted(absent)}")
    first = stop['first']
    path, marker = first['path'], first['marker']
    if path not in paths or not any(marker in line for line in source_lines(rev, path)):
        raise ValueError(f"Missing first marker in {path} at {rev}")
    # A live reading also points to the renderer still in the checkout.
    if stop.get('reading'):
        source = Path(path)
        if path not in stop['entities'] or not source.is_file() or marker not in source.read_text():
            raise ValueError(f"Missing live reading declaration in {path}")
    for path, names in stop['entities'].items():
        if path not in paths:
            raise ValueError(f"Unlisted milestone target {path} at {rev}")
        lines = source_lines(rev, path)
        for name, number in names.items():
            if not (type(number) is int and 1 <= number <= len(lines) and
                    re.search(r"(?<![\w'])" + re.escape(name) + r"(?![\w'])", lines[number - 1])):
                raise ValueError(f"Missing milestone entity {name} at {rev}:{path}:{number}")


def target_controls(stop):
    # Corrupt the recorded address without relying on re-indexing to catch it.
    controls = TestCase()

    def reject(reason, **changes):
        with controls.assertRaisesRegex(ValueError, reason):
            verify_targets({**stop, **changes})

    if stop.get('reading'):
        with patch.object(Path, 'is_file', return_value=False):
            reject('Missing live reading')
        with patch.object(Path, 'read_text', return_value=''):
            reject('Missing live reading')
    if not stop['requires']:
        with controls.assertRaisesRegex(ValueError, 'Unreached milestone'):
            verify_history([{'reached': False, 'entities': stop['entities']}])
        reject('Missing milestone files', changed=[*stop['changed'], 'absent.file'])
        reject('Missing first marker', first={**stop['first'], 'marker': 'absent marker'})
        path, names = next(iter(stop['entities'].items()))
        name, line = next(iter(names.items()))
        reject('Missing milestone entity', entities={path: {name: 0}})
        reject('Missing milestone entity', entities={path: {name + '_absent': line}})


def verify_changes(stop, views):
    if stop.get('views', []) != views:
        raise ValueError('Wrong historical views at ' + stop['id'])
    for event in events(stop):
        verify_targets(event)
        rev = event['revision']
        paths = changed_paths(rev)
        if not event.get('entities') or event['entities'] != changed_entities(rev):
            raise ValueError('Wrong declaration index at ' + rev)
        if paths != event['changed']:
            raise ValueError(f"{stop['id']} changed paths differ at {rev}: {set(paths) ^ set(event['changed'])}")


def history_controls(stops):
    controls = TestCase()
    # Midnight at UTC+8 falls at 16:00 UTC on the previous day.
    midnight = int(datetime(2026, 12, 31, 16, tzinfo=timezone.utc).timestamp())
    with patch(__name__ + '.git', side_effect=[str(midnight-1), str(midnight)]):
        controls.assertEqual(commit_date('just-before'), '2026-12-31')
        controls.assertEqual(commit_date('midnight'), '2027-01-01')
    # Use three real addresses to exercise a later change that postdates
    # the next stop. Neither the route nor the tests need to list commits.
    base, following, later = [m for m in stops if m['reached']][:3]
    first = {k: later[k] for k in ('first', 'summary', 'revision', 'date', 'entities', 'changed')}
    stop = {**base, 'extensions': [first]}
    verify_history([stop, {**following, 'extensions': []}])

    def altered(**changes):
        return {**stop, 'extensions': [{**first, **changes}]}

    for change in (dict(date='1900-01-01'), dict(revision=stop['revision'])):
        with controls.assertRaisesRegex(ValueError, 'Wrong first appearance or date'):
            verify_history([altered(**change)])
    with controls.assertRaisesRegex(ValueError, 'Duplicate milestone revision'):
        verify_history([{**stop, 'extensions': [first, first]}])
    with controls.assertRaisesRegex(ValueError, 'Unreached milestone'):
        verify_history([{'reached': False, 'extensions': [first]}])
    with controls.assertRaisesRegex(ValueError, 'Journey runs backwards'):
        verify_history([{**stop, 'extensions': [first, following]}])
    views = stop.get('views', [])
    with controls.assertRaisesRegex(ValueError, 'Missing first marker'):
        verify_changes(altered(changed=[p for p in first['changed'] if p != first['first']['path']]), views)
    path, names = next(iter(first['entities'].items()))
    missing = dict(names)
    missing.pop(next(iter(names)))
    with controls.assertRaisesRegex(ValueError, 'Wrong declaration index'):
        verify_changes(altered(entities={**first['entities'], path: missing}), views)


def check_changes():
    stops = json.loads(Path('src/Functorium/journey.json').read_text())['milestones']
    verify_history(stops)
    history_controls(stops)
    for m, views in introductions_by_stop(stops):
        verify_changes(m, views)
        topics = m['introduced'] + m.get('views', [])
        if not topics or not all(t.strip() for t in topics):
            raise ValueError('Missing historical introduction at ' + m['id'])
        target_controls(m)
        # The index and path check must ignore even a failing diff driver.
        if not m['requires']:
            with patch.dict(os.environ, GIT_EXTERNAL_DIFF='false'):
                changed_entities.cache_clear()
                changed_paths.cache_clear()
                verify_changes(m, views)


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
    import sys
    if sys.argv[1:] == ['--index']:
        path = Path('src/Functorium/journey.json')
        data = json.loads(path.read_text())
        for m in data['milestones']:
            if m['reached']:
                for event in events(m):
                    rev = first_reached(**event['first'])
                    event.update(revision=rev, date=commit_date(rev), changed=changed_paths(rev),
                                 entities=changed_entities(rev))
        order = commit_order()
        data['milestones'].sort(key=lambda m: order[m['revision']] if m['reached'] else len(order))
        for m, views in introductions_by_stop(data['milestones']):
            m.pop('views', None)
            if views:
                m['views'] = views
        path.write_text(json.dumps(data, indent=2, ensure_ascii=False)+'\n')
        check_changes()
        sys.exit()
    import documents
    documents.verify()
    check_layers(git)
    check_bases()
    verify_planets(planet_editions())
    check_modules()
    check_changes()
    history()
