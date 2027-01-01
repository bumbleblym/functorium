// The comparison is a projection of an immutable publication. Only this
// build-time reader needs to understand the previous edition.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { createHash } from 'node:crypto'

const [hashModule,pinPath,archive,refPath] = process.argv.slice(2)
const {semanticHash} = await import(hashModule)
const pin = JSON.parse(readFileSync(pinPath))
const sha = bytes => createHash('sha256').update(bytes).digest('hex')
const reference = readFileSync(refPath)
assert.equal(sha(reference),pin.refHash)
function commit(ref) {
  // A lightweight release tag has exactly one result. An annotated
  // tag also yields a peeled ^{} line, which is not a publication pin.
  const match = /^([0-9a-f]{40})\trefs\/tags\/catalogue-([0-9a-f]{64})\n$/.exec(ref)
  assert(match && match[2]===pin.tag,'Invalid release tag or revision')
  return match[1]
}
const target = reference.toString()
const revision = commit(target)
assert.throws(()=>commit(target.replace(pin.tag,'0'.repeat(64))))
assert.throws(()=>commit(target.replace(revision,'invalid')))
assert.throws(()=>commit(target+target.trim()+'^{}\n'))
const bytes = readFileSync(archive)
assert.equal(sha(bytes),pin.sha256)
const body = JSON.parse(bytes)['catalogue.json']
const catalogueHash = semanticHash(Buffer.from(body))
const {lawBook,lawAssessment,hierarchy:{projection,evidence}} = JSON.parse(body)
const levels = {}, passedModels = [], mappedFailures = []
for (const [k,[level,,,models]] of Object.entries(projection.assessments)) {
  levels[k] = level
  for (const [head,support,result,role] of models)
    if (role==='Witness' && result==='Passed' && ['Checked','Proved'].includes(support))
      passedModels.push([k,head])
}
for (const {proposition:p} of lawBook.facts.propositions) {
  if (p.kind!=='hierarchy' || p.contents.kind!=='mapsLaw') continue
  const [k,...terms] = p.contents.contents
  for (const ref of terms) {
    const [,,failed] = lawAssessment.find(([r])=>JSON.stringify(r)===JSON.stringify(ref))
    for (const head of failed) mappedFailures.push([k,ref,head])
  }
}
const introduced = {}
// Local entries are numbered in order. Only the total number of
// passages in preceding external readings matters for their indices.
function count(value) {
  if (!value || typeof value!=='object') return 0
  if (Object.hasOwn(value,'quotationTextAt')) return 1
  return Object.values(value).reduce((sum,x)=>sum+count(x),0)
}
const readings = lawBook.facts.readings
const position = readings.findIndex(r=>r.functorium)
const own = readings[position].functorium
// The previous edition can predate address-based attribution.
const localStart = count(readings.slice(0,position))
const stamped = new Map(own.map(({entry,date},i)=>[entry.sourceRef?.[0] ?? localStart+i,date]))
for (const {proposition:p,attributions} of lawBook.facts.propositions) {
  if (p.kind==='hierarchy' && p.contents.kind==='introduce') {
    assert.equal(attributions.length,1)
    const [[id]]=attributions
    assert(stamped.has(id))
    introduced[p.contents.contents[0]]=stamped.get(id)
  }
}
const prior = {introducedOn:introduced,revision,catalogueHash,levels,passedModels,mappedFailures,aliases:evidence.renames}
console.log(JSON.stringify(prior))
