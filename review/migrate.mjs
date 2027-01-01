import { classKeys } from './class-keys.mjs'
import assert from 'node:assert/strict'
import { mapClassIds } from '../web/identities.js'

export function predicateName(id) {
  const [kind,...parts] = id.split('/')
  assert(parts.every(Boolean), 'Empty class key component')
  if (kind==='local' && parts.length===1) return parts[0]
  assert(kind==='class' && parts.length===3, 'Invalid class predicate '+id)
  const [,,occurrence] = parts
  return occurrence
}

// The type-tag migration changes no facts. Replay the encoder's actual
// reference positions in the preceding wire, retaining each old value.
// In particular, never scan quotations for labels or public addresses.
export function markReferences(old, typed, resolve) {
  if (!typed || typeof typed !== 'object') return old
  if (Object.hasOwn(typed,'$class')) {
    assert.equal(typeof old,'string','Missing historical dictionary reference')
    return {$class:resolve(old)}
  }
  if (!old || typeof old !== 'object') return old
  if (Array.isArray(old)) return old.map((x,i)=>markReferences(x,typed[i],resolve))
  const out = {}
  for (const [k,v] of Object.entries(old)) {
    const key = Object.hasOwn(typed,'$'+resolve(k)) ? '$'+resolve(k) : k
    assert(!Object.hasOwn(out,key),'Duplicate migrated reference')
    out[key] = markReferences(v,typed[key],resolve)
  }
  return out
}

// Before qualified keys, declarations still named the package, module
// and occurrence. Recover those from the old edition itself. Only a
// predicate outside its class catalogue lacks a recorded home.
export function migrate(base, current) {
  const keys = classKeys(base)
  const typed = base.atlas.superclasses.every(edge=>typeof edge.superclass?.$class==='string')
  if (typed) return base
  const legacy = [...keys].some(([id,k])=>id!==k)
  const external = new Map()
  function visit(x, f) {
    if (!x || typeof x!=='object') return
    if (x.tag==='Requires') f(x.contents)
    for (const item of Object.values(x)) visit(item,f)
  }
  const resolve = key => keys.get(key) ?? key
  let old=base
  if (legacy) {
    visit(mapClassIds(current.atlas,k=>k), ([id]) => {
      if (Object.hasOwn(current.concepts,id)) return
      const name=predicateName(id)
      if (!external.has(name)) external.set(name,new Set())
      external.get(name).add(id)
    })
    old=structuredClone(base)
    visit(old.atlas,args=>{
      const [name] = args
      if (keys.has(name)) return
      const matches=external.get(name)
      assert(matches?.size===1,'Cannot migrate external predicate '+name)
      args[0]=[...matches][0]
    })
    old.concepts=Object.fromEntries(Object.entries(base.concepts).map(([k,c])=>
      [c.kind==='class'?keys.get(c.anchor):k,c]))
    assert.equal(Object.keys(old.concepts).length,Object.keys(base.concepts).length)
    old.atlas.counterexampleHeads = base.lawBook.facts.propositions.flatMap(({proposition:p})=>
      p.kind==='lawAt' && p.contents[1].kind==='heads' ? p.contents[1].contents.map(h=>[h,h]) : [])
  }
  const migrated = markReferences(old,current,resolve)
  if (!legacy) assert.deepStrictEqual(mapClassIds(migrated,k=>k),base,'Class migration changed facts')
  return migrated
}
