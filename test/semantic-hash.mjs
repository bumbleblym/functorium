// Object field order and indentation may change across encoders. Array order matters.
import { createHash } from 'node:crypto'
import { readFileSync } from 'node:fs'

function canonical(_key, value) {
  if (value === null || typeof value !== 'object' || Array.isArray(value)) return value
  return Object.fromEntries(Object.keys(value).sort().map(key => [key, value[key]]))
}

const catalogue = JSON.parse(readFileSync(process.argv[2], 'utf8'))
// Dependency versions determine method signatures and visible instances.
// Pin the authored material, including which heads carry each note. A
// compiler can rename instance variables without changing their identity.
function headKey(type) {
  const names = new Map()
  return type.split(' => ').at(-1).replace(/\b[a-z]\w*\b/g, (name) => {
    if (!names.has(name)) names.set(name, names.size)
    return '$' + names.get(name)
  })
}
catalogue.packages = Object.keys(catalogue.packages).sort()
for (const c of Object.values(catalogue.concepts)) {
  if (c.kind !== 'class') continue
  c.definition = c.definition.split('\n').filter(line => /^  (type |\w+ = )/.test(line))
  c.instances = c.instances.filter(i => i.description).map(i => [headKey(i.type), i.description])
}
// The version-specific prerequisite paths are checked by test/model.mjs.
catalogue.relationships = catalogue.relationships.flatMap(r => {
  if (r.kind !== 'superclass') return [r]
  if (['Unzip', 'Semialign', 'WitherableWithIndex'].includes(r.subclass)) return []
  return [[r.superclass, r.subclass]]
})
// The signature index and GHC determine the component universe, declared
// edges, superclass projection and discovered rows. Check those by identity
// and shape in Signatures.hs and atlas.mjs. Keep authored witnesses,
// coordinates, charts, comparisons and disagreement evidence in the pin.
const { atlas } = catalogue
delete atlas.operations
delete atlas.superclasses
atlas.provisions = atlas.provisions.filter(e => e.basis === 'derived')
for (const slice of atlas.slices)
  if (['fixed','distributive'].includes(slice.id)) delete slice.rows
console.log(createHash('sha256').update(JSON.stringify(catalogue, canonical)).digest('hex'))
