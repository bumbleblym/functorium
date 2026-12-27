// Reconstruct the compact build input from the published v4 catalogue.
// v4 identifies models by description and public instances by printed head.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { gunzipSync } from 'node:zlib'
const [hashModule,dir,path] = process.argv.slice(2)
const {semanticHash} = await import(hashModule)
const revision = '2ffc60bd910bd579d6c2996eb4d631d2a5b7036c'
const catalogueHash = '416863f4c5cd1ad16a1ec71214ac7ab764620a711f58b7c11795e5d272177669'
const bytes = gunzipSync(readFileSync(dir+'/'+revision+'.json.gz'))
assert.equal(semanticHash(bytes),catalogueHash)
const {lawBook,lawAssessment,hierarchy:{projection,evidence}} = JSON.parse(bytes)
const current = JSON.parse(readFileSync(path))
const levels = Object.fromEntries(Object.entries(projection.assessments).map(([k,[l]])=>[k,l]))
const passedModels = evidence.observations.filter(([,,pass,distinct])=>pass && distinct).map(([k,m])=>[k,m])
const mappedFailures = []
for (const {disposition} of lawBook.claims) {
  if (disposition.kind !== 'proposes' || disposition.contents.kind !== 'mapsLaw') continue
  const [k,...terms] = disposition.contents.contents
  for (const ref of terms) {
    const [,,failed] = lawAssessment.find(([r])=>JSON.stringify(r)===JSON.stringify(ref))
    const owner = ref.lawOwner.class
    for (const head of failed) {
      const matches = current.concepts[owner].instances.filter(i=>i.type.split(' => ').at(-1)===[owner,...head].join(' '))
      assert.equal(matches.length,1,'Ambiguous historical head '+owner+' '+head)
      mappedFailures.push([k,ref,matches[0].key])
    }
  }
}
const previous = {revision,catalogueHash,levels,passedModels,mappedFailures}
if (process.argv[5]==='--generate') console.log(JSON.stringify(previous,null,2))
else assert.deepEqual(current.hierarchy.evidence.previous,previous)
