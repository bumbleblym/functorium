import assert from 'node:assert/strict'
import { charts, pairs, pairFor, interactions, roundTripCases } from '../dist/space.js'
import guide from '../dist/guide.json' with { type: 'json' }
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
const yes = 'Extensional',
  no = 'Counterexample'
assert.deepEqual(evidence, [
  ['Reader r', yes, yes, yes, yes],
  ['Maybe', no, yes, yes, no],
  ['Finite lists', no, no, yes, no],
])
console.log('120 pairs, 40 edges, references and independent binary/unit identities checked')
