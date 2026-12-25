import assert from 'node:assert/strict'
import catalogue from '../dist/catalogue.json' with { type: 'json' }
import { atlas, declarations, entries, operations, operationsOf, providersOf, slices, structuralLinks } from '../dist/data.js'
import { byId, charts, initialPoint, vertices } from '../dist/space.js'
import { readRoute, writeRoute } from '../dist/model.js'
import { binaryProvider, renderStudy } from '../dist/study.js'
import { tableView, provisionGraph } from '../dist/atlas.js'
import downloads from '../dist/operations.json' with { type: 'json' }
import comparisons from '../dist/comparisons.json' with { type: 'json' }

assert.equal(operations.size, atlas.operations.length)
assert(!catalogue.relationships.some(r => r.kind === 'superclass'))
assert.deepEqual(declarations, atlas.superclasses)
for (const { subclass, superclass } of declarations) {
  assert.equal(entries[superclass].kind, 'class')
  assert(entries[subclass].parents.includes(superclass))
}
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
  const declared = new Set(edges.filter(e => e.basis === 'declared').map(e => e.class))
  for (const e of edges) if (e.basis === 'derived') assert(!declared.has(e.class), e.witness)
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
// Several cells share a component. Pin its public name independently
// of the local spelling and the method which owns its route.
const cubeNames = {
  'id-product.id-product': ['zip','pure'],
  'id-sum.id-product': ['choice','zero'],
  'dual-product.id-product': ['divise','one'],
  'dual-sum.id-product': ['decide','zero'],
  'id-product.id-sum': ['sumApply','sumOne'],
  'id-sum.id-sum': ['unzip','sumOne'],
  'dual-product.id-sum': ['sumDivise','sumOne'],
  'dual-sum.id-sum': ['sumDecide','sumOne'],
  'id-product.dual-product': ['undivise','sumOne'],
  'id-sum.dual-product': ['sumDivise','sumOne'],
  'dual-product.dual-product': ['unzip','sumOne'],
  'dual-sum.dual-product': ['unalt','sumOne'],
  'id-product.dual-sum': ['sumUndivise','sumUnone'],
  'id-sum.dual-sum': ['sumUndecide','sumUnzero'],
  'dual-product.dual-sum': ['sumUnapply','sumUnone'],
  'dual-sum.dual-sum': ['sumUnalt','sumUnzero'],
}
assert.deepEqual(Object.fromEntries(vertices.map(c => [
  c.id, [operations.get(c.operation).name,operations.get(c.unit).name],
])), cubeNames)
const studies = new Map()
for (const [i, cell] of vertices.entries()) {
  for (const [key, value] of Object.entries(downloads[i])) assert.deepEqual(cell[key], value)
  assert.equal(byId.get(cell.mirror), charts.operational.flip(cell,1))
  assert.equal(byId.get(cell.converse), charts.operational.flip(cell,2))
  assert.equal(binaryProvider(cell) === 'open question', !cell.providers.length, cell.id)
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
function method(cls, witness) {
  const matches = byClass.get(cls).filter(e => e.basis === 'declared' && e.witness === witness)
  assert.equal(matches.length, 1, cls + '.' + witness)
  return matches[0].operation
}
const pairing = initialPoint.operation
const choice = byId.get('id-sum.id-product').operation
assert(operationsOf('Apply').has(pairing))
assert(!operationsOf('Apply').has(choice))
assert.equal(method('Zip','zip'), pairing)
assert.equal(method('MonadZip','mzip'), pairing)
assert(operations.get(pairing).slices.includes('closed'))
for (const [id, left, right, evidence] of atlas.disagreements) {
  assert(providersOf(id).includes(left) && providersOf(id).includes(right))
  assert(provisionGraph(left,id).includes(evidence.claim))
}
assert(atlas.disagreements.some(([id,a,b]) => id === pairing && a === 'MonadZip' && b === 'Apply'))
assert.match(tableView(slices.get('closed'),null,pairing), /disagree on lists/)
const html = studies.get(initialPoint.id)
for (const text of ['Zip.zip','MonadZip.mzip','Disagreement','[(1,3),(2,4)]','Reader r'])
  assert(html.includes(text), text)
assert(!studies.get('id-sum.id-product').includes('MonadZip.mzip'))
const fix = method('MonadFix','mfix')
assert.equal(operations.get(fix).name, 'mfix')
assert.deepEqual(operations.get(fix).slices, [])
assert(provisionGraph('MonadFix',fix).includes('mfix'))

// Lower bounds on discovered components. Methods with the same local
// name can have unrelated types. Changing binder names or order is fine.
function includesMethod(slice, cls, witness, direction) {
  const id = method(cls,witness)
  const row = slices.get(slice).rows.find(r => r.operation === id)
  assert.equal(row?.direction, direction, slice+' / '+cls+'.'+witness)
}
for (const [cls, names] of [
  ['ComonadEnv',['ask']], ['ComonadStore',['pos','peek','peeks']], ['ComonadTraced',['trace']],
  ['Representable',['index']], ['Indexable',['index']], ['Foldable',['toList','foldr','null','length']],
]) for (const name of names) includesMethod('fixed',cls,name,'oplax')
for (const [cls, name] of [['Representable','tabulate'],['RepeatWithIndex','irepeat'],['MonadFail','fail']])
  includesMethod('fixed',cls,name,'lax')
assert.equal(method('Foldable','foldr'), method('Foldable','toList'))
// Lists carry a bare element. The reader returns it, excluding continuations.
for (const [cls, name] of [
  ['FoldableWithKey','toKeyedList'], ['Foldable1','toNonEmpty'],
  ['Contra.Representable','index'], ['Contra.Representable','tabulate'],
  ['Comonad','extract'], ['Lookup','lookup'],
]) includesMethod('fixed',cls,name,undefined)

for (const [cls, name] of [
  ['Crosswalk','sequenceL'], ['Traversable1','sequence1'], ['Traversable','sequenceA'], ['Traversable','sequence'],
]) includesMethod('distributive',cls,name,'lax')
for (const name of ['distribute','distributeM']) includesMethod('distributive','Distributive',name,'oplax')
// The exchange has no additional mapping argument.
for (const [cls, name] of [
  ['Traversable','traverse'], ['Traversable','mapM'], ['TraversableWithIndex','itraverse'],
  ['Crosswalk','crosswalk'], ['Distributive','collect'],
]) includesMethod('distributive',cls,name,undefined)

const inverse = new Set(['index','tabulate'].map(name => method('Representable',name)))
// The remaining tables have explicit closed coordinates.
const expected = {
  closed: ['f (a -> b) -> f a -> f b'],
  strengths: ['(c, f a) -> f (c, a)','Either c (f a) -> f (Either c a)','(c -> f a) -> f (c -> a)'],
  composition: ['f (f a) -> f a','a -> f a','-f a -> f (f a)','-f a -> a'],
  base: ['(a -> b) -> f a -> f b','-(a -> b) -> f b -> f a',
         '=(a -> b) -> (b -> a) -> f a -> f b','=f a -> f b'],
}
assert.deepEqual([...slices.keys()], ['cube','closed','strengths','distributive','fixed','composition','base'])
for (const [id, slice] of slices) {
  if (id === 'cube') continue
  const signatures = expected[id]
  const { rows } = slice
  assert.equal(new Set(rows.map(r => r.operation)).size, rows.length)
  const prefix = {lax:'',oplax:'-',strong:'='}
  if (signatures) assert.deepEqual(rows.map(r => prefix[r.direction]+r.signature).sort(), signatures.sort(), id)
  for (const row of rows) {
    const hash = '#slice='+id+'&op='+encodeURIComponent(row.operation)
    const route = readRoute(hash)
    assert.equal(route.operation,row.operation)
    assert.deepEqual(readRoute(writeRoute(route)),route)
    assert(operations.get(row.operation).slices.includes(id))
    assert(row.direction in prefix && row.signature)
    assert.deepEqual(row.requires, row.name === 'phantom' ? ['Functor','Contravariant'] : [])
    assert.deepEqual(row.strong, inverse.has(row.operation) ? ['Representable'] : [])
  }
  assert.match(tableView(slice,'Apply',null), /<th>Lax<\/th><th>Oplax<\/th><th>Strong<\/th>/)
}
assert.equal(slices.get('composition').rows.find(r => r.name==='pure').operation, initialPoint.unit)
const strength = slices.get('strengths').rows.find(r => r.name === 'product strength').operation
assert.equal(strength, method('Functor','fmap'))
assert(operations.get(strength).slices.includes('base'))
assert.deepEqual(byOperation.get(strength).filter(e => e.class === 'Functor').map(e => e.witness), ['fmap'])
console.log(operations.size,'atlas operations, provision edges, coordinate aliases and slice boundaries checked')
