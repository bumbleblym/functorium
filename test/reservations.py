"""Check the web's append-only visual reservations against Git."""
from pathlib import Path
import json
import re
from release_range import git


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


if __name__ == '__main__':
    verify_planets(planet_editions())
    check_modules()
