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
