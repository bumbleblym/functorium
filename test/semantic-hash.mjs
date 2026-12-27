// Object field order and indentation may change across encoders. Array order matters.
import { createHash } from 'node:crypto'
import { readFileSync } from 'node:fs'

function canonical(_key, value) {
  if (value === null || typeof value !== 'object' || Array.isArray(value)) return value
  return Object.fromEntries(Object.keys(value).sort().map(key => [key, value[key]]))
}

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

export function semanticHash(path) {
  const catalogue = JSON.parse(Buffer.isBuffer(path) ? path : readFileSync(path, 'utf8'))
  if (!catalogue.lawBook) catalogue.packages = Object.keys(catalogue.packages).sort()
  for (const c of Object.values(catalogue.concepts)) {
    if (c.kind !== 'class') continue
    c.definition = c.definition.split('\n').filter(line => /^  (type |\w+ = )/.test(line))
    c.instances = c.instances.filter(i => i.description).map(i => [catalogue.schemaVersion >= 5 ? i.key : headKey(i.type), i.description])
  }
  // The version-specific prerequisite paths are checked by test/model.mjs.
  const { atlas } = catalogue
  atlas.superclasses = atlas.superclasses.flatMap(r => {
    if (['Unzip', 'Semialign', 'WitherableWithIndex'].includes(r.subclass)) return []
    return [[r.superclass, r.subclass]]
  })
  // Pin the public node names, keys and signatures in stable key order.
  // Check declared provisions and inferred rows independently against GHC.
  atlas.operations.sort((a,b) => a.id < b.id ? -1 : a.id > b.id ? 1 : 0)
  atlas.provisions = atlas.provisions.filter(e => e.basis === 'derived')
  for (const slice of atlas.slices)
    if (['fixed','distributive'].includes(slice.id)) delete slice.rows
  return createHash('sha256').update(JSON.stringify(catalogue, canonical)).digest('hex')
}

if (import.meta.main) console.log(semanticHash(process.argv[2]))
