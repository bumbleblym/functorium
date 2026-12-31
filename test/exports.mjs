import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { published } from '../publication.mjs'
import { semanticHash } from './semantic-hash.mjs'

const pin = JSON.parse(readFileSync(published)).semantic
export function assertPinned(input) {
  assert.equal(semanticHash(input), pin, 'Catalogue content changed')
}
assertPinned('dist/catalogue.json')

// The hash replaces hand-maintained copies of public operation names.
// A serializer can reorder keys or nodes, but renaming an operator or
// swapping its signature must require a new publication.
const digest = operations => semanticHash(Buffer.from(JSON.stringify({
  concepts:{},atlas:{operations,superclasses:[],provisions:[],slices:[]}
})))
const left={id:'a',name:'first',signature:'f a -> a'}
const right={id:'b',name:'second',signature:'a -> f a'}
const expected=digest([left,right])
assert.equal(expected,digest([right,{signature:left.signature,name:left.name,id:left.id}]))
for(const field of Object.keys(left))
  assert.notEqual(expected,digest([{...left,[field]:'changed'},right]),field)
