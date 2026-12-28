"""Check release order using the first-parent pin history, also on a release tag."""
from functools import lru_cache
from hashlib import sha256
import json
import os
from unittest.mock import patch
import re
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


@lru_cache(maxsize=None)
def changed_entities(rev):
    """Index definitions touched in the historical postimage, even if gone today.

    A zero-context diff supplies the exact changed line spans. Walk to the
    enclosing declaration for body edits. Keep the path and first line as
    the address. In data files use the named record instead of a hunk label.
    """
    diff = git('diff', '--no-ext-diff', '--no-textconv', '--no-renames', '-U0', rev+'^', rev, '--', 'src', 'domain', 'web')
    result = {}
    for block in diff.split('diff --git ')[1:]:
        path = block.splitlines()[0].split(' b/')[-1]
        ext = Path(path).suffix
        if ext not in ('.hs', '.ts', '.js', '.json') or '+++ /dev/null' in block:
            continue
        changed = set()
        for at, size in re.findall(r'^@@ .*?\+(\d+)(?:,(\d+))? @@', block, re.M):
            changed.update(range(int(at), int(at)+int(size or 1)))
        if not changed:
            continue
        lines = git('show', rev + ':' + path).splitlines()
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


@lru_cache(maxsize=None)
def commit_date(rev):
    return git('show', '-s', '--format=%cs', rev)


@lru_cache(maxsize=None)
def changed_paths(rev):
    return git('diff', '--no-ext-diff', '--no-textconv', '--no-renames', '--name-only', rev + '^', rev).splitlines()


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
        lines = git('show', rev + ':' + path).splitlines()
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


def verify_history(stops):
    order = commit_order()
    previous = -1
    for stop in stops:
        if stop['reached']:
            rev = first_reached(**stop['first'])
            if rev != stop['revision'] or commit_date(rev) != stop.get('date'):
                raise ValueError('Wrong first appearance or date for ' + stop['id'])
            if order[rev] < previous:
                raise ValueError('Journey runs backwards at ' + stop['id'])
            previous = order[rev]
        elif 'date' in stop or 'revision' in stop:
            raise ValueError('Unreached milestone has a date or revision')


def verify_changes(stop, views):
    if stop.get('views', []) != views:
        raise ValueError('Wrong historical views at ' + stop['id'])
    rev = stop['revision']
    paths = changed_paths(rev)
    if not stop.get('entities') or stop['entities'] != changed_entities(rev):
        raise ValueError('Wrong declaration index at ' + rev)
    if paths != stop['changed']:
        raise ValueError(f"{stop['id']} changed paths differ at {rev}: {set(paths) ^ set(stop['changed'])}")


def check_changes():
    stops = json.loads(Path('src/Functorium/journey.json').read_text())['milestones']
    verify_history(stops)
    first, second = stops[:2]
    later = next(m for m in stops if m.get('date', '') > first['date'])
    same_day = next([b, a] for a, b in zip(stops, stops[1:])
                    if a['reached'] and a['date'] == b.get('date') and a['revision'] != b['revision'])
    for bad in (same_day, [later, first], [dict(first, date=later['date'])],
                [dict(first, revision=second['revision'], date=second['date'])],
                [dict(first, reached=False)]):
        try:
            verify_history(bad)
        except ValueError:
            continue
        raise AssertionError('Accepted a later revision, wrong date or backwards journey')
    for m, views in introductions_by_stop(stops):
        verify_changes(m, views)
        topics = m['introduced'] + m.get('views', [])
        if not topics or not all(t.strip() for t in topics):
            raise ValueError('Missing historical introduction at ' + m['id'])
        # The index and path check must ignore even a failing diff driver.
        if not m['requires']:
            with patch.dict(os.environ, GIT_EXTERNAL_DIFF='false'):
                changed_entities.cache_clear()
                changed_paths.cache_clear()
                verify_changes(m, views)
        for bad in (dict(m, views=views[1:] if views else ['invented']),
                    dict(m, changed=m['changed'][1:]),
                    dict(m, entities={**m['entities'], 'invented.hs': {'invented': 1}})):
            try:
                verify_changes(bad, views)
            except ValueError:
                continue
            raise AssertionError('Accepted an invented or missing change at ' + m['id'])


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

    known = {'group': {'old': 1}}
    retain(known, {'group': {'old': 1, 'new': 2}, 'other': {'new': 1}})
    for bad in ({}, {'group': {'old': 2}}, {'group': {'old': 1, 'new': 1}}):
        try:
            retain(known, bad)
        except ValueError:
            continue
        raise AssertionError(f'Accepted a changed module reservation {bad}')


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


def check_planets():
    verify_planets(planet_editions())

    known = dict(retired=0, active=1)
    keep_slots(known, dict(known, new=2))
    for bad in (dict(active=1), dict(active=1, new=0), dict(known, new=0),
                dict(retired=1, active=0), dict(known, active=2)):
        try:
            keep_slots(known, bad)
        except ValueError:
            continue
        raise AssertionError(f'Accepted a changed planet reservation {bad}')

    def edition(slots, **designs):
        return 'test', slots, 'export const publishedDesigns = ' + json.dumps(designs)

    first = edition(known, retired='0|circle', active='1|ellipse')
    more = dict(known, new=2)
    extended = edition(more, retired='0|circle', active='1|ellipse', new='2|polygon')
    verify_planets([first, extended])
    # Same slots, freshly regenerated review. Restoring a design in a
    # later commit must not conceal even a temporary replacement.
    for bad in (edition(known, retired='0|circle', active='1|polygon'),
                edition(known, retired='0|ellipse', active='1|ellipse'),
                edition(known, active='1|ellipse'),
                edition(more, retired='0|circle', active='1|ellipse', new='0|polygon'),
                ('test', known, '')):
        for editions in ([first, bad], [first, bad, extended]):
            try:
                verify_planets(editions)
            except ValueError:
                continue
            raise AssertionError(f'Accepted a rewritten planet review {bad}')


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
    import sys
    if sys.argv[1:] == ['--index']:
        path = Path('src/Functorium/journey.json')
        data = json.loads(path.read_text())
        for m in data['milestones']:
            if m['reached']:
                rev = first_reached(**m['first'])
                m.update(revision=rev, date=commit_date(rev), changed=changed_paths(rev),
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
    check_bases()
    check_planets()
    check_modules()
    check_changes()
    history()
