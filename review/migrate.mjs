import assert from 'node:assert/strict'
import { mapClassIds } from '../web/identities.js'

// Before qualified keys, declarations still named the package, module
// and occurrence. Recover those from the old edition itself. Only a
// predicate outside its class catalogue lacks a recorded home. Require
// an unambiguous resolution in the first typed signature vocabulary.
export function migrate(base, current) {
  const byAnchor = new Map(Object.values(base.concepts).map(c=>[c.anchor,c]))
  const oldClasses = Object.entries(base.concepts).filter(([,c])=>c.kind==='class')
  if (oldClasses.every(([key])=>key.startsWith('class/'))) return base
  assert(!oldClasses.some(([key])=>key.startsWith('class/')), 'Mixed concept vocabularies')
  const keys = new Map()
  for (const {module:m,package:pkg} of base.lawBook.facts.readings) {
    for (const {name} of m?.classes ?? []) {
      const {occurrence}=byAnchor.get(name)
      keys.set(name,['class',pkg,m.name,occurrence].join('/'))
    }
  }
  assert.equal(keys.size,oldClasses.length)
  const external = new Map()
  function visit(x, f) {
    if (!x || typeof x!=='object') return
    if (x.tag==='Requires') f(x.contents)
    for (const item of Object.values(x)) visit(item,f)
  }
  visit(current.atlas, ([id]) => {
    if (Object.hasOwn(current.concepts,id)) return
    const name=id.slice(id.lastIndexOf('/')+1)
    if (!external.has(name)) external.set(name,new Set())
    external.get(name).add(id)
  })
  const migrated=mapClassIds(structuredClone(base),key=>keys.get(key) ?? key)
  visit(migrated.atlas,args=>{
    const [name] = args
    if (name.startsWith('class/')) return
    const matches=external.get(name)
    assert(matches?.size===1,'Cannot migrate external predicate '+name)
    args[0]=[...matches][0]
  })
  migrated.concepts=Object.fromEntries(Object.entries(base.concepts).map(([k,c])=>
    [c.kind==='class'?keys.get(c.anchor):k,c]))
  assert.equal(Object.keys(migrated.concepts).length,Object.keys(base.concepts).length)
  // The interaction projection also needs a printable argument list.
  // The old head keys are already unambiguous. Labels never enter the facts.
  migrated.atlas.counterexampleHeads = base.lawBook.facts.propositions.flatMap(({proposition:p})=>
    p.kind==='lawAt' && p.contents[1].kind==='heads' ? p.contents[1].contents.map(h=>[h,h]) : [])
  return migrated
}
