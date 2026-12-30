import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { unpackViews } from '../dist/columns.js'

// Compare the actual assets to the independent full download. This also
// checks optional fields, dictionary references and every row's position.
const asset = name => JSON.parse(readFileSync('dist/' + name + '.json', 'utf8'))
const views = asset('views'), findings = asset('frontier'), catalogue = asset('catalogue')
assert(!Object.hasOwn(views, 'findings'))
assert.deepStrictEqual({ ...unpackViews(views), findings }, catalogue)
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
assert(counts.every(Number.isSafeInteger))
assert.equal(counts.reduce((a,b) => a+b, 0), views.instances.size)
const first = Object.keys(views.concepts)[0]
for (const n of [-1, 0.5, counts[0] + 1]) {
  const concepts = { ...views.concepts, [first]: { ...views.concepts[first], instances: n } }
  assert.throws(() => unpackViews({ ...views, concepts }), /instance count/)
}
const misplaced = structuredClone(views.instances)
misplaced.columns.owner.values[0] = 'missing owner'
assert.throws(() => unpackViews({ ...views, instances: misplaced }), /Unknown instance owner/)
