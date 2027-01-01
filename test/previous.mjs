// Release embeds LawRefs, whose ClassIds acquired public keys on the wire.
// Translate those references before checking the entire pinned projection.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
const [resolver, archive, projection, published] = process.argv.slice(2)
const { classKeys } = await import(resolver)
const read = path => JSON.parse(readFileSync(path))
const keys = classKeys(JSON.parse(read(archive)['catalogue.json']))
const expected = read(projection)
for (const [, {lawOwner}] of expected.mappedFailures) {
  if (!Object.hasOwn(lawOwner,'class')) continue
  assert(keys.has(lawOwner.class), 'Unresolved previous owner '+lawOwner.class)
  lawOwner.class = keys.get(lawOwner.class)
}
const actual = read(published).hierarchy.evidence.previous
const verify = value => assert.deepStrictEqual(value,expected)
verify(actual)
const wrong = structuredClone(actual)
const owner = wrong.mappedFailures.find(([,r]) => Object.hasOwn(r.lawOwner,'class'))?.[1].lawOwner
if (owner) {
  owner.class = [...keys.values()].find(key => key !== owner.class)
  assert.throws(() => verify(wrong), assert.AssertionError)
}
