import assert from 'node:assert/strict'
import { claimAddress, classDictionary, proposalDictionary, qualifyJudgements, witnessAddress } from './references.mjs'

// The site projects declarations to anchors before deriving findings.
// Resolve those anchors in the *same* edition. Proposed classes have
// introductions instead of package declarations. Keep the two namespaces
// distinct even if the catalogue later adds a declaration with that name.
export function addresses(data) {
  const classes = classDictionary(data)
  for (const [name,id] of proposalDictionary(data)) {
    assert(!classes.has(name),'Ambiguous hierarchy name '+name)
    classes.set(name,id)
  }
  const keys = new Set(classes.values())
  const owner = name => {
    if (keys.has(name)) return name
    assert(classes.has(name),'Unknown hierarchy class '+name)
    return classes.get(name)
  }
  // A qualified method is identified by its typed member, never by
  // cutting a dotted label. Both modules and operators can contain dots.
  const methods = new Map(Object.entries(data.atlas.parallel.members).map(([label,m])=>
    [label,owner(m.class)+'.'+m.name]))
  function method(label) {
    assert(methods.has(label),'Unknown method '+label)
    return methods.get(label)
  }

  function address(id) {
    if (typeof id !== 'string' || keys.has(id)) return id
    const [kind,...parts] = id.split('/')
    if (kind==='method') return 'method/'+method(parts.join('/'))
    if (kind==='model') return 'model/'+address(parts.join('/'))
    return claimAddress(id,owner,classes)
  }
  const labels = new Map([...classes].map(([label,key])=>[key,label]))
  function witness(id,law) {
    const key = law?.lawOwner.class
    return witnessAddress(address(id),labels.get(key),key)
  }
  function proposition(p) {
    if (p.kind==='modelAt') return {...p,contents:p.contents.with(0,address(p.contents[0]))}
    if (p.kind!=='hierarchy') return p
    return qualifyJudgements(p,classes)
  }
  function finding(id) {
    if (typeof id==='string') return address(id)
    const [subject] = id
    if (typeof subject==='string') return id.with(0,address(subject))
    const {lawOwner} = subject
    if (!lawOwner.class) return id
    return id.with(0,{...subject,lawOwner:{...lawOwner,class:owner(lawOwner.class)}})
  }
  const note = body => ({...body,
    ...(body.subject && {subject:owner(body.subject)}),
    ...(body.claims && {claims:body.claims.map(address).sort()}),
    ...(body.cites && {cites:body.cites.map(address)})})
  return {address,owner,proposition,finding,note,method,witness}
}
