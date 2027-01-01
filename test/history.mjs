// Compare publications including the transition from ordinal references.
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
const {anchoredCatalogue} = await import(process.env.FUNCTORIUM_IDENTITIES ?? "../web/identities.js")

function log(catalogue) {
  const {lawBook:{facts:{readings,propositions}}} = anchoredCatalogue(catalogue)
  const count = x=> x && typeof x==='object' ? Object.hasOwn(x,'quotationTextAt') ? 1 :
    Object.values(x).reduce((n,y)=>n+count(y),0) : 0
  const at = readings.findIndex(r=>r.functorium)
  assert(at>=0)
  const offset=count(readings.slice(0,at))
  const entries=readings[at].functorium.map(({versions,...e})=>({...e,claims:[]}))
  const ordinals = new Map(entries.map(({entry},i)=>[entry.sourceRef?.[0] ?? offset+i,i]))
  for (const row of entries) {
    if (typeof row.supersedes==='string') row.supersedes=ordinals.get(row.supersedes)+1
    delete row.entry.sourceRef
  }
  for (const {proposition,attributions} of propositions) {
    for (const [i,credit] of attributions) entries[ordinals.get(i)]?.claims.push([proposition,credit])
  }
  // An older verdict was represented as a signed credit in a proposition
  // row. Compare the same verdict, law and head including multiplicity.
  for (const row of entries) {
    const verdicts=[]
    row.claims=row.claims.filter(([p,c])=>{
      if (!c.disposition) return true
      const [law,heads,precision]=p.contents
      assert.deepEqual(c,{attitude:'States',polarity:'Fails',disposition:c.disposition})
      assert.equal(p.kind,'lawAt')
      assert.equal(precision,'Strictly')
      assert.equal(heads.kind,'heads')
      assert.equal(heads.contents.length,1)
      verdicts.push([law,heads.contents[0],c.disposition])
      return false
    })
    row.entry.coverageNotes=row.entry.coverageNotes.filter(n=>{
      if (n.kind!=='judges') return true
      verdicts.push(n.contents)
      return false
    })
    row.verdicts=verdicts.toSorted((a,b)=>JSON.stringify(a).localeCompare(JSON.stringify(b)))
  }
  return entries
}
function verify(previous,next) {
  assert(next.length>=previous.length,'Truncated observation log')
  for (const [i,before] of previous.entries()) {
    const after={...next[i]}
    // Introductions predating the basis field acquire it exactly once.
    if (!before.basis && before.claims.some(([p])=>p.kind==='hierarchy' && p.contents.kind==='introduce')) {
      assert(after.basis)
      delete after.basis
    }
    assert.deepEqual(after,before,'Published entry '+(i+1)+' changed. Append a dated correction.')
  }
}

const [archive,current]=process.argv.slice(2)
const previous=log(JSON.parse(JSON.parse(readFileSync(archive))['catalogue.json']))
// A personal observation has a date and a basis. Older exports also
// stored the address of a redundant summary table in every such entry.
for (const {basis} of previous) if (basis?.kind==='designNotes') delete basis.contents
const next=log(JSON.parse(readFileSync(current)))
verify(previous,next)
function reject(change) {
  const copy=structuredClone(next)
  change(copy)
  assert.throws(()=>verify(previous,copy),/Published entry|Truncated/)
}
reject(xs=>xs.shift())
reject(xs=>xs.find(x=>x.verdicts.length).verdicts.pop())
reject(xs=>xs.find(x=>x.basis?.kind==='designNotes').basis={kind:'firstCommit',contents:'0'.repeat(40)})
reject(xs=>xs.find(x=>x.basis?.kind==='designNotes').date='1900-01-01')
reject(xs=>xs[0].entry.quotationTextAt+=' changed')
reject(xs=>xs[0].date='1900-01-01')
const parent=xs=>xs.slice(0,previous.length).flatMap(e=>e.claims)
  .find(([p])=>p.kind==='hierarchy' && p.contents.kind==='parentsOf' && p.contents.contents[1].length)
reject(xs=>parent(xs)[0].contents.contents[1].pop())
reject(xs=>parent(xs)[1].attitude='changed')
console.log('Verified '+previous.length+' immutable observations')
