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
  assert.equal(ref.ref,'refs/tags/catalogue-'+pin.tag)
  assert.equal(ref.object.type,'commit')
  assert.match(ref.object.sha,/^[0-9a-f]{40}$/)
  return ref.object.sha
}
const target = JSON.parse(reference)
const revision = commit(target)
assert.throws(()=>commit({...target,ref:'refs/tags/unrelated'}))
assert.throws(()=>commit({...target,object:{...target.object,type:'tree'}}))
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
const localStart = count(readings.slice(0,position))
for (const {proposition:p,attributions} of lawBook.facts.propositions) {
  if (p.kind==='hierarchy' && p.contents.kind==='introduce') {
    assert.equal(attributions.length,1)
    const [[id]]=attributions
    assert(own[id-localStart]?.date)
    introduced[p.contents.contents[0]]=own[id-localStart].date
  }
}
const prior = {introducedOn:introduced,revision,catalogueHash,levels,passedModels,mappedFailures,aliases:evidence.renames}
console.log(JSON.stringify(prior))
