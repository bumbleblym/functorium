import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { anchoredCatalogue } from '../dist/identities.js'
import { unpackViews } from '../dist/columns.js'

// Compare the actual assets to the independent full download. This also
// checks optional fields, dictionary references and every row's position.
const asset = name => JSON.parse(readFileSync('dist/' + name + '.json', 'utf8'))
const views = asset('views'), findings = asset('frontier'), catalogue = asset('catalogue')
assert(!Object.hasOwn(views, 'findings'))
// Only the startup projection uses compact navigation names as aliases.
// It must still carry every public identity and every relationship.
const unpacked = unpackViews(views)
const owners = Object.entries(catalogue.concepts).filter(([,c])=>c.kind==='class')
const identities = new Map(owners.map(([key,c])=>[c.anchor,key]))
assert.equal(identities.size,owners.length)
assert.deepEqual(unpacked.atlas.superclasses, anchoredCatalogue(catalogue).atlas.superclasses)
// Independently put the public keys back at every tagged position in
// the download. Resolve what actually travelled in the packed asset.
// Leave any extra fields intact so the full comparison will catch them.
function restore(x, type) {
  if (!type || typeof type !== 'object') return x
  if (Object.hasOwn(type,'$class')) return {$class:identities.get(x) ?? x}
  if (Array.isArray(x)) return x.map((v,i)=>restore(v,type[i]))
  const values = Object.entries(x).map(([k,v])=>{
    const ref = '$'+identities.get(k)
    const key = Object.hasOwn(type,ref) ? ref : k
    return [key,restore(v,type[key])]
  })
  const out=Object.fromEntries(values)
  assert.equal(values.length,Object.keys(out).length)
  return out
}
assert.deepStrictEqual(restore({ ...unpacked, findings },catalogue), catalogue)
const mistaken = {newField:owners[0][1].anchor}
assert.notDeepStrictEqual(restore(mistaken,{newField:{$class:owners[1][0]}}),
  {newField:{$class:owners[1][0]}})
// A signature can occur on more than one operation, slice or provision.
// Store its complete type once, even if the printed labels happen to agree.
const signatures = new Set(views.signatures.map(t => JSON.stringify(t)))
assert.equal(signatures.size, views.signatures.length)
const { operations, provisions, parallel, slices } = anchoredCatalogue(catalogue).atlas
const rows = [...operations, ...provisions, ...parallel.bags, ...slices.flatMap(s => s.cells ?? s.rows)]
const expected = rows.flatMap(r => [r.term, r.unitTerm]).filter(Boolean).map(t => JSON.stringify(t))
assert.deepEqual(signatures, new Set(expected))
assert(expected.length > signatures.size)
const broken = structuredClone(views)
broken.atlas.provisions[0].term = signatures.size
assert.throws(() => unpackViews(broken), /Unknown signature/)
const lawBook = { ...views.lawBook, shapeTrials: structuredClone(views.lawBook.shapeTrials) }
const corrupt = { ...views, lawBook }
const { indices, values } = corrupt.lawBook.shapeTrials.columns.law
indices[0] = values.length
assert.throws(() => unpackViews(corrupt), /Unknown value in column law/)
indices.pop()
assert.throws(() => unpackViews(corrupt), /Incomplete column law/)

// The common model carries one table across owners. The counts per
// owner must account for every row, including empty classes.
const counts = Object.values(views.concepts).map(c => c.instances)
const first = Object.keys(views.concepts)[0]
for (const n of [-1, 0.5, counts[0] + 1]) {
  const concepts = { ...views.concepts, [first]: { ...views.concepts[first], instances: n } }
  assert.throws(() => unpackViews({ ...views, concepts }), /instance count/)
}
const misplaced = structuredClone(views.instances)
misplaced.columns.owner.values[0] = 'missing owner'
assert.throws(() => unpackViews({ ...views, instances: misplaced }), /Unknown instance owner/)

// Transport each credit beside the passage it cites. A corrupt row must
// never attach the credit to a different proposition or lose it silently.
const claims = structuredClone(views)
const facts = claims.lawBook.facts
const total = catalogue.lawBook.facts.propositions.reduce((n,r) => n + r.attributions.length, 0)
assert(total > 0 && facts.propositions.every(row => !('attributions' in row)))
const issued = facts.readings.flatMap(r => (r.functorium ?? []).flatMap(e => e.entry.credits ?? []))
assert(issued.length > 0 && issued.length < total)
issued[0][0] = facts.propositions.length
assert.throws(() => unpackViews(claims), /Unknown proposition/)
const wrongLaw = structuredClone(views)
wrongLaw.atlas.parallel.mixed[0].laws[0] = views.lawRefs.length
assert.throws(() => unpackViews(wrongLaw), /Unknown law reference/)

// Independent of the opaque owner keys, classes share argument text.
// The full round trip above checks every occurrence, including zero or
// repeated mentions of the class in the same instance type.
const labels = Object.values(catalogue.concepts).flatMap(c=>c.instances.map(i=>i.type))
assert(views.instances.columns.type.values.length < new Set(labels).size)
