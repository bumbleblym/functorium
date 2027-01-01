import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'

function log({lawBook:{facts:{readings,propositions}}}) {
  const entries = readings.find(r=>r.functorium).functorium.map(row=>({...row,claims:[]}))
  const rows = new Map(entries.map(row=>[row.entry.sourceRef[0],row]))
  assert.equal(rows.size,entries.length,'Duplicate source reference')
  for (const {proposition,attributions} of propositions) {
    for (const [id,credit] of attributions) rows.get(id)?.claims.push([proposition,credit])
  }
  return entries
}

function verify(previous,next) {
  assert(next.length>=previous.length,'Truncated observation log')
  for (const [i,before] of previous.entries()) {
    assert.deepEqual(next[i],before,'Published entry '+(i+1)+' changed. Append a dated correction.')
  }
}

const [archive,current]=process.argv.slice(2)
const previous=log(JSON.parse(JSON.parse(readFileSync(archive))['catalogue.json']))
const catalogue=JSON.parse(readFileSync(current))
const next=log(catalogue)

// The locator indexes source lines by full content address. Check the
// public abbreviation independently of the exporter's shortening code.
const positions=JSON.parse(readFileSync(process.env.FUNCTORIUM_LOCATE ?? 'nix/positions.json'))
function* quotations(value) {
  if (!value || typeof value!=='object') return
  if (value.sourceRef && value.position) yield value
  else for (const item of Object.values(value)) yield* quotations(item)
}
const cited=[...quotations(catalogue.lawBook.facts.readings)]
function checkKeys(rows) {
  const published=new Map(rows.map(({sourceRef:[key],position:{firstLine}})=>[key,firstLine]))
  assert.equal(published.size,rows.length,'Duplicate quotation key')
  for (const [full,line] of Object.entries(positions))
    assert.equal(published.get(full.slice(0,16)),line,'Wrong public quotation key or line for '+full)
  assert.equal(published.size,Object.keys(positions).length,'Unlocated quotation')
}
checkKeys(cited)
const [first,...others]=cited
assert.throws(()=>checkKeys([{...first,sourceRef:['wrong']},...others]),/Wrong public quotation key/)
verify(previous,next)
function reject(change) {
  const copy=structuredClone(next)
  change(copy)
  assert.throws(()=>verify(previous,copy),/Published entry|Truncated/)
}
reject(xs=>xs.shift())
reject(xs=>xs[0].entry.sourceRef[0]='changed')
reject(xs=>xs.find(x=>x.entry.coverageNotes.some(n=>n.kind==='judges')).entry.coverageNotes.pop())
reject(xs=>xs.find(x=>x.basis?.kind==='designNotes').basis={kind:'firstCommit',contents:'0'.repeat(40)})
reject(xs=>xs.find(x=>x.basis?.kind==='designNotes').date='1900-01-01')
reject(xs=>xs[0].entry.quotationTextAt+=' changed')
reject(xs=>xs[0].date='1900-01-01')
const parent=xs=>xs.slice(0,previous.length).flatMap(e=>e.claims)
  .find(([p])=>p.kind==='hierarchy' && p.contents.kind==='parentsOf' && p.contents.contents[1].length)
reject(xs=>parent(xs)[0].contents.contents[1].pop())
reject(xs=>parent(xs)[1].attitude='changed')
console.log('Verified '+previous.length+' immutable observations')
