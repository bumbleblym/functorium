import assert from 'node:assert/strict'
import { charts, pairs, pairFor, interactions, roundTripCases } from '../dist/space.js'
import guide from '../dist/guide.json' with { type: 'json' }
import { wireAt } from '../dist/edges.js'
// Intersecting segments with opposite slopes in depth. DOM order
// must not decide which one gets the pointer.
const segment = (a, b, pair) => ({
  u: { px: a[0], py: a[1], depth: a[2], divisor: a[3] ?? 1 },
  v: { px: b[0], py: b[1], depth: b[2], divisor: b[3] ?? 1 },
  pair,
  visible: true,
})
const vertical = segment([2, 0, 1], [2, 10, -1], 'vertical')
const horizontal = segment([0, 4, -1], [10, 4, 1], 'horizontal')
for (const candidates of [
  [vertical, horizontal],
  [horizontal, vertical],
]) {
  assert.equal(wireAt(2, 4, candidates), 'vertical')
  assert.equal(wireAt(2.5, 4, candidates), 'horizontal')
  assert.equal(wireAt(2, 4, [...candidates, { ...horizontal, visible: false }]), 'vertical')
}
assert.equal(wireAt(2, 4, [{ ...vertical, visible: false }, horizontal]), 'horizontal')
// At the crossing, affine interpolation gives depth 0, while
// perspective puts the sloped segment at +0.1, ahead of the flat one.
const sloped = segment([0, 0, -1, 1.1], [10, 10, 1, 0.9], 'slope')
const flat = segment([0, 10, 0.05], [10, 0, 0.05], 'flat')
assert.equal(wireAt(5, 5, [sloped, flat]), 'slope')
assert.equal(wireAt(5, 5, [flat, { ...sloped, u: sloped.v, v: sloped.u }]), 'slope')
assert.equal(pairs.size, 120)
const union = new Set()
for (const [id, pair] of pairs) {
  assert.equal(pairFor(pair.b, pair.a), pair)
  assert.equal(id, [pair.a.id, pair.b.id].sort().join('~'))
  for (const [name, chart] of Object.entries(charts)) {
    const changed = chart.axes.flatMap((d, i) => (d.value(pair.a) !== d.value(pair.b) ? [i] : []))
    assert.deepEqual(pair[name], changed)
    assert.equal(
      chart.edges.some((e) => e.pair === pair),
      changed.length === 1,
    )
    if (changed.length === 1) union.add(id)
  }
  const reversed = (str) => str.split(' -> ').reverse().join(' -> ')
  assert.equal(
    pair.reversed,
    reversed(pair.a.signature) === pair.b.signature &&
      reversed(pair.a.unitSignature) === pair.b.unitSignature,
  )
}
assert.equal(union.size, 40)
assert.equal(roundTripCases.length, 4)
for (const i of interactions) {
  assert(i.members.length >= 2 && i.assumptions)
  for (const id of i.refs) assert(guide.references[id])
  for (const code of i.implementations) assert(guide.snippets[code])
}
const evidence = interactions
  .filter((i) => i.binary)
  .map((i) => [i.title, ...[i.binary, i.unit].flatMap((p) => [p.section.status, p.retraction.status])])
const scoped = !!interactions[0].instance
const yes = scoped ? 'Checked' : 'Extensional', unit = scoped ? 'Vacuous' : yes,
  no = 'Counterexample'
assert.deepEqual(evidence, [
  ['Reader r', yes, yes, unit, unit],
  ['Maybe', no, yes, unit, no],
  ['Finite lists', no, no, unit, no],
])
console.log('120 pairs, 40 edges, references and independent binary/unit identities checked')

import { readRoute, writeRoute } from '../dist/model.js'
import { difference, describe } from '../dist/edges.js'
const parse = (hash) => readRoute(hash, () => 'Monad')
assert.equal(parse('#operations&edge=invalid').edge, null)
for (const pair of pairs.values()) {
  const route = parse('#edge=' + pair.b.id + '~' + pair.a.id)
  assert.equal(route.edge, pair)
  assert.equal(route.mode, 'operations')
  for (const system of Object.keys(charts)) {
    const next = parse(writeRoute({ ...route, system }))
    assert.equal(next.edge, pair)
    assert.equal(next.system, system)
    const html = describe(pair, system)
    assert(html.includes(pair.a.className) && html.includes(pair.b.className) && !html.includes('undefined'))
    const unit = pair.a.direction !== pair.b.direction ? 'Unit and counit'
      : pair.a.direction === 'Lax' ? 'Unit' : 'Counit'
    assert(html.includes('<h4>' + unit + '</h4>'))
    assert.equal(html.includes('Reversed signatures'), pair.reversed)
    const sources = html.split('<summary>References</summary>')[1].split('</details>')[0]
    assert(!sources.includes('Haddock') && !sources.includes('Applicative.pdf'))
    assert.equal(sources.includes('nLab · monoidal functor'), [pair.a, pair.b].some((op) => op.direction === 'Lax'))
    assert.equal(sources.includes('nLab · oplax monoidal functor'), [pair.a, pair.b].some((op) => op.direction === 'Oplax'))
  }
}
assert.deepEqual(difference('f a', 'f a'), ['f a', 'f a'])
assert(difference('f a', 'f b').every((s) => s.includes('<mark>')))
const higherOrder = ['(a -> b) -> f a -> f b', '(a -> b) -> f b -> f a']
const compared = difference(...higherOrder)
assert.deepEqual(compared.map(s => s.replaceAll(/<\/?mark>/g, '').replaceAll('&gt;', '>')), higherOrder)
assert(compared.every(s => s.includes('f <mark>') && s.startsWith('(a -&gt; b) -> ')))
