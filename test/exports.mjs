import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { published } from '../publication.mjs'
import { semanticHash } from './semantic-hash.mjs'

const pin = JSON.parse(readFileSync(published)).semantic
export function assertPinned(input) {
  assert.equal(semanticHash(input), pin, 'Catalogue content changed')
}
assertPinned('dist/catalogue.json')
