import assert from 'node:assert/strict'
import { entries, pairings } from '../dist/data.js'
import {
  pages,
  pageById,
  locate,
  slotOf,
  readRoute,
  writeRoute,
  prerequisites,
  ecosystem,
  libraries,
  project,
} from '../dist/model.js'

const nearest = (id) => (id === 'Monad' ? 'Bind' : 'Monad')
const read = (hash) => readRoute(hash, nearest)
assert.deepEqual(
  pages.map((p) => p.title),
  ['Algebra', 'Functor', 'Functor composition', 'Profunctor'],
)
assert.equal(read('').page.id, 'functor')
assert.equal(read('#graph').focused, false)
assert.equal(read('#selected=constructor&view=-1').selected, 'Applicative')
assert.equal(read('#selected=Monad&compare=1&a=Monad&b=Monad').b, 'Bind')
for (const [i, start] of [
  'Applicative',
  'Monoidal',
  'Traversable',
  'Monad',
  'Arrow',
  'Contravariant',
].entries()) {
  assert.equal(read('#view=' + i).selected, start)
}
for (const [page, ids] of Object.entries({
  algebra: ['Semigroup', 'Monoid'],
  functor: [
    'Contravariant',
    'Decide',
    'Apply',
    'Alt',
    'Alternative',
    'Foldable1',
    'Traversable1',
    'Sum pairing',
  ],
  composition: ['Bind', 'Monad', 'Extend', 'Comonad', 'Join', 'Unit & join', 'MonadPlus'],
  profunctor: ['Profunctor', 'Bifunctor', 'Bitraversable', 'Category', 'Arrow', 'Semigroupoid'],
})) {
  for (const id of ids) assert.equal(locate(id).id, page, id)
}
assert.equal(locate('Functor', pageById('composition')).id, 'composition')
assert(!pageById('functor').slots.includes('Bind'))
assert(!pageById('functor').slots.includes('Monad'))
for (const id of Object.keys(entries)) {
  assert(locate(id), id)
  for (let i = 0; i < 6; i++)
    for (const mode of ['standard', 'fine']) {
      const state = read(
        '#' + new URLSearchParams({ selected: id, view: i, mode, compare: 1, a: 'Unit & join', b: 'Monad' }),
      )
      assert.equal(state.selected, id)
      assert.equal(state.mode, 'compare')
      assert.equal(state.a, 'Unit & join')
      assert.equal(state.b, 'Monad')
      assert(state.page.slots.includes(slotOf(id)))
      assert.equal(state.hidden.size, 0)
      assert.deepEqual(read(writeRoute(state)), state)
    }
}
assert.deepEqual([...read('#hide=base&hide=unknown&hide=comonad').hidden], ['base', 'comonad'])
assert.equal(ecosystem.length, 34)
for (const e of ecosystem) assert.equal(e.kind, 'superclass')
for (const [id, form] of Object.entries(pairings)) {
  assert.equal(slotOf(form), id)
  assert(!ecosystem.some((e) => e.from === form || e.to === form))
}

for (const [root, ancestors] of [
  ['MonadPlus', ['Monad', 'Alternative', 'Applicative', 'Functor']],
  ['Traversable1', ['Foldable1', 'Traversable', 'Foldable', 'Functor']],
  ['Comonad', ['Functor']],
  ['Decidable', ['Divisible', 'Contravariant']],
  ['Arrow', ['Category']],
  ['Profunctor', []],
]) {
  const path = prerequisites(root)
  assert.deepEqual(path.slots, new Set([root, ...ancestors]))
  const expected = ecosystem.filter((e) => path.slots.has(e.to))
  assert.deepEqual(path.edges, new Set(expected))
  const { nodes, edges } = project(locate(root), { focus: root, hidden: new Set(libraries) })
  assert.deepEqual(new Set(nodes.filter((n) => !n.dim).map((n) => n.slot)), path.slots)
  assert.equal(edges.filter((e) => e.lit).length, expected.length)
  assert(edges.every((e) => !e.lit || e.kind === 'superclass'))
}
assert.equal(prerequisites('MonadPlus').edges.size, 5)
assert.equal(prerequisites('Traversable1').edges.size, 5)
for (const page of pages) {
  assert(page.slots.includes(page.start))
  assert.equal(new Set(page.slots).size, page.slots.length)
  for (const slot of page.slots) {
    assert(entries[slot])
    for (const parent of entries[slot].parents)
      assert(page.slots.includes(parent), slot + ' missing ' + parent)
  }
}
