import assert from 'node:assert/strict'
import { atlas, entries, operations, operationsOf, providersOf, slices, structuralLinks } from '../dist/data.js'
import { byId, charts, initialPoint, vertices } from '../dist/space.js'
import { readRoute, writeRoute } from '../dist/model.js'
import { renderStudy } from '../dist/study.js'
import { tableView, provisionGraph } from '../dist/atlas.js'
import downloads from '../dist/operations.json' with { type: 'json' }
import comparisons from '../dist/comparisons.json' with { type: 'json' }

assert.equal(operations.size, atlas.operations.length)
assert.equal(operations.size, 150)
assert.equal(atlas.provisions.filter(e => e.basis === 'declared').length, 204)
for (const e of atlas.provisions) {
  assert.equal(entries[e.class].kind, 'class')
  assert(['declared','derived'].includes(e.basis) && e.signature && e.witness)
  assert(operations.has(e.operation))
}
const byOperation = Map.groupBy(atlas.provisions, edge => edge.operation)
const byClass = Map.groupBy(atlas.provisions, edge => edge.class)
for (const [id, op] of operations) {
  assert(op.name && op.signature && (op.slices.length || op.edges.length))
  const edges = byOperation.get(id) ?? []
  assert.deepEqual(op.edges, edges, id)
  const providers = providersOf(id)
  assert.equal(new Set(providers).size, providers.length, id)
  assert.deepEqual(new Set(providers), new Set(edges.map(e => e.class)), id)
}
for (const [id, entry] of Object.entries(entries)) {
  if (entry.kind !== 'class') continue
  const expected = (byClass.get(id) ?? []).map(e => e.operation)
  assert.deepEqual(operationsOf(id), new Set(expected), id)
}

const { pairs, interactions, roundTripCases } = atlas
assert.deepEqual(comparisons, { pairs, interactions, roundTripCases })
assert.equal(vertices.length, downloads.length)
const studies = new Map()
for (const [i, cell] of vertices.entries()) {
  for (const [key, value] of Object.entries(downloads[i])) assert.deepEqual(cell[key], value)
  assert.equal(byId.get(cell.mirror), charts.operational.flip(cell,1))
  assert.equal(byId.get(cell.converse), charts.operational.flip(cell,2))
  const html = renderStudy(cell)
  studies.set(cell.id, html)
  assert.equal(html.includes('class="unitStatus">open question'), !cell.unitProviders.length)
}
for (const link of structuralLinks) {
  if (link.basis === 'extension' && entries[link.from].kind === 'class') {
    assert(link.reason && link.evidence.length > 0)
    for (const id of link.evidence) assert([link.from,link.to].every(cls => providersOf(id).includes(cls)))
  } else assert.equal(link.evidence, undefined)
}
const pairing = initialPoint.operation
const choice = byId.get('id-sum.id-product').operation
assert(operationsOf('Apply').has(pairing))
assert(!operationsOf('Apply').has(choice))
assert.equal(slices.get('closed').rows[0].operation, pairing)
const html = studies.get(initialPoint.id)
for (const text of ['Zip.zip','MonadZip.mzip','Disagreement','[(1,3),(2,4)]','Reader r'])
  assert(html.includes(text), text)
assert(!studies.get('id-sum.id-product').includes('MonadZip.mzip'))
const [fix] = operationsOf('MonadFix')
assert.equal(operations.get(fix).name, 'mfix')
assert.deepEqual(operations.get(fix).slices, [])
assert(provisionGraph('MonadFix',fix).includes('mfix'))

// Independent shape inventory. Require each expected direction and reject
// every extra row, including mapped and indexed forms with other arguments.
const expected = {
  closed: ['f (a -> b) -> f a -> f b'],
  strengths: ['(c, f a) -> f (c, a)','Either c (f a) -> f (Either c a)','(c -> f a) -> f (c -> a)'],
  distributive: [
    ...['Align','Apply','Applicative','Monad'].map(c => c+' b => a (b c) -> b (a c)'),
    ...['Functor','Monad'].map(c => '-'+c+' b => b (a c) -> a (b c)'),
  ],
  fixed: [
    '-b c -> ComonadEnv.e','-b c -> ComonadStore.s','(Rep a -> b) -> a b',
    '-a b -> Rep a -> b','-a b -> Key a -> b','(RepeatWithIndex.i -> c) -> b c',
    'String -> a b','-a b -> μ $list. Either () (b, $list)','-a b -> Bool','-a b -> Int',
  ],
  composition: ['f (f a) -> f a','a -> f a','-f a -> f (f a)','-f a -> a'],
  base: ['(a -> b) -> f a -> f b','-(a -> b) -> f b -> f a',
         '=(a -> b) -> (b -> a) -> f a -> f b','=f a -> f b'],
}
assert.deepEqual([...slices.keys()], ['cube',...Object.keys(expected)])
for (const [id, signatures] of Object.entries(expected)) {
  const slice = slices.get(id)
  const { rows } = slice
  assert.equal(new Set(rows.map(r => r.operation)).size, rows.length)
  const prefix = {lax:'',oplax:'-',strong:'='}
  assert.deepEqual(rows.map(r => prefix[r.direction]+r.signature).sort(), signatures.sort(), id)
  for (const row of rows) {
    const hash = '#slice='+id+'&op='+encodeURIComponent(row.operation)
    const route = readRoute(hash)
    assert.equal(route.operation,row.operation)
    assert.deepEqual(readRoute(writeRoute(route)),route)
    assert(operations.get(row.operation).slices.includes(id))
    assert.deepEqual(row.strong, row.signature.includes('Rep a') ? ['Representable'] : [])
  }
  assert.match(tableView(slice,'Apply',null), /<th>Lax<\/th><th>Oplax<\/th><th>Strong<\/th>/)
}
assert.equal(slices.get('composition').rows.find(r => r.name==='pure').operation, initialPoint.unit)
assert.equal(slices.get('strengths').rows[0].operation, slices.get('base').rows[0].operation)
console.log(operations.size,'atlas operations, provision edges, coordinate aliases and slice boundaries checked')
