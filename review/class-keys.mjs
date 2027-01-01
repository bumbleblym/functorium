import assert from 'node:assert/strict'

// Recover the predecessor's vocabulary exclusively from that publication.
// Both the pinned release check and the review must use the same identities.
export function classKeys(base) {
  const byAnchor = new Map(Object.values(base.concepts).map(c=>[c.anchor,c]))
  const oldClasses = Object.entries(base.concepts).filter(([,c])=>c.kind==='class')
  if (oldClasses.every(([key])=>key.startsWith('class/'))) return new Map(oldClasses.map(([key])=>[key,key]))
  assert(!oldClasses.some(([key])=>key.startsWith('class/')), 'Mixed concept vocabularies')
  const keys = new Map()
  for (const {module:m,package:pkg} of base.lawBook.facts.readings) {
    for (const {name} of m?.classes ?? []) {
      const {occurrence}=byAnchor.get(name)
      assert(!keys.has(name), "Ambiguous previous class "+name)
      keys.set(name,['class',pkg,m.name,occurrence].join('/'))
    }
  }
  assert.equal(keys.size,oldClasses.length)
  assert.equal(new Set(keys.values()).size,keys.size)
  return keys
}
