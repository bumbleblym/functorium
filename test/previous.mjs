import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
const [archive, projection, published] = process.argv.slice(2)
const read = path => JSON.parse(readFileSync(path))
const {concepts} = JSON.parse(read(archive)['catalogue.json'])
const expected = read(projection)
for (const [, {lawOwner}] of expected.mappedFailures) {
  if (!Object.hasOwn(lawOwner,'class')) continue
  const key=lawOwner.class.$class
  assert(concepts[key]?.kind === "class", 'Unresolved previous owner '+key)
}
const actual = read(published).hierarchy.evidence.previous
const verify = value => assert.deepStrictEqual(value,expected)
verify(actual)
const wrong = structuredClone(actual)
const owner = wrong.mappedFailures.find(([,r]) => Object.hasOwn(r.lawOwner,'class'))?.[1].lawOwner
if (owner) {
  owner.class.$class = Object.keys(concepts).find(key => concepts[key].kind==='class' && key !== owner.class.$class)
  assert.throws(() => verify(wrong), assert.AssertionError)
}
