"""Preserve the visual reservations issued on main, including retired ones."""
from pathlib import Path
import json
import re
from unittest import TestCase
from release_range import git, starting_point


def keep_slots(previous, current, label="Planet"):
    slots = list(current.values())
    if (any(type(n) is not int or n < 0 for n in slots) or len(set(slots)) != len(slots)):
        raise ValueError(f'Invalid or reused {label} slot')
    for name, slot in previous.items():
        if current.get(name) != slot:
            raise ValueError(f'{label} {name} must retain slot {slot}, even in retirement')


def designs(review, slots, label):
    # Read the generated literal without running JavaScript from either tree.
    match = re.search(r'^export const publishedDesigns = (.*?)(?=^export const |\Z)', review, re.M | re.S)
    if not match:
        raise ValueError(f'{label}: missing planet design review')
    drawings = json.loads(match[1])
    if drawings.keys() != slots.keys():
        raise ValueError(f'{label}: planet designs and reservations differ')
    for name, design in drawings.items():
        if not design.startswith(f'{slots[name]}|'):
            raise ValueError(f'{label}: wrong design slot for {name}')
    return drawings


def verify(released, candidate):
    planets, modules, published = {}, {}, {}
    for label, read in [('main', released), ('working tree', candidate)]:
        slots = json.loads(read('web/planets.json'))
        keep_slots(planets, slots)
        groups = json.loads(read('web/modules.json'))
        for group in modules.keys() | groups.keys():
            keep_slots(modules.get(group, {}), groups.get(group, {}), f'Module {group}')

        drawings = designs(read('test/reviewed.mjs'), slots, label)
        for name, design in published.items():
            if drawings[name] != design:
                raise ValueError(f'{label}: changed published planet {name} from {design} to {drawings[name]}')
        planets, modules, published = slots, groups, drawings


def controls():
    def edition(planets, modules, drawings):
        return {
            'web/planets.json': json.dumps(planets),
            'web/modules.json': json.dumps(modules),
            'test/reviewed.mjs': 'export const publishedDesigns = ' + json.dumps(drawings)
        }.__getitem__

    planets = {'old': 1}
    modules = {'kind/status': {'retired': 2}}
    drawings = {'old': '1|circle'}
    released = edition(planets, modules, drawings)
    verify(released, edition(dict(planets, new=2), {**modules, 'other': {'new': 2}},
                             dict(drawings, new='2|ellipse')))

    rejects = TestCase().assertRaisesRegex
    with rejects(ValueError, 'Planet old must retain slot 1'):
        verify(released, edition({}, modules, {}))
    with rejects(ValueError, 'Planet old must retain slot 1'):
        verify(released, edition({'old': 2}, modules, {'old': '2|circle'}))
    with rejects(ValueError, 'Module kind/status retired must retain slot 2'):
        verify(released, edition(planets, {}, drawings))
    with rejects(ValueError, 'Module kind/status retired must retain slot 2'):
        verify(released, edition(planets, {'kind/status': {'retired': 3}}, drawings))
    with rejects(ValueError, 'reused Planet slot'):
        verify(released, edition(dict(planets, new=1), modules, dict(drawings, new='1|ellipse')))
    with rejects(ValueError, 'changed published planet old'):
        verify(released, edition(planets, modules, {'old': '1|ellipse'}))
    with rejects(ValueError, 'designs and reservations differ'):
        verify(released, edition(planets, modules, {}))
    with rejects(ValueError, 'wrong design slot'):
        verify(released, edition(planets, modules, {'old': '2|circle'}))
    with rejects(ValueError, 'missing planet design review'):
        verify(released, lambda path: '' if path == 'test/reviewed.mjs' else released(path))


if __name__ == '__main__':
    controls()
    base = starting_point()
    verify(lambda path: git('show', base + ':' + path), lambda path: Path(path).read_text())
