import assert from 'node:assert/strict'
import { checked, parse, render } from './text.mjs'
import { stored } from './stored.mjs'
import { enforce, policy } from './policy.mjs'

const p = {address:'abc', quotationText:'A\nquotation\twith \"escapes\"', site:{firstLine:3}}
const doc = {document:{documentId:'paper',pin:{kind:'doi',contents:['id','digest']},
  citation:{title:'Title'}, entries:[['A',[p]],['B',null]]}}
const source = {readings:[doc,{functorium:[]}], archive:[], unread:[]}
const decision = {passage:'abc', recorded:{kind:'judged',contents:['Reader','2027-01-01T00:00:00Z']},
  statements:[{kind:'coverage',contents:'first'}]}
const ledger = [{reviewer:'Reader',date:'2027-01-01',reason:'Review',judgements:[decision]}]
const verdict = held => checked([[['law','laws/identity'],{held,scope:'all'}]])
const before = {...stored(source,ledger),interpretation:verdict(true)}
const refute = {...before,interpretation:verdict(false)}
const revise = structuredClone(ledger)
revise[0].judgements.push({...decision,supersedes:1,statements:[{kind:'coverage',contents:'second'}]})
const after = {...stored(source,revise),interpretation:refute.interpretation}
enforce(before,after,'content')
enforce(before,refute,policy('interpretation'))
enforce(before,before,policy('refactor'))
assert.throws(()=>enforce(before,refute,policy('')),/without new sources/)
assert.throws(()=>enforce(before,after,'refactor'),/Refactor changed/)
assert.throws(()=>enforce(before,refute,'refactor'),/Refactor changed/)
assert.throws(()=>enforce(after,before,'content'),/edited judgements/)
assert.throws(()=>policy('refactor\ninterpretation'),/Conflicting/)
const order = structuredClone(source)
order.readings.reverse()
order.readings[1].document.entries.reverse()
assert.deepEqual(stored(order,ledger),stored(source,ledger))
const edited = structuredClone(source)
edited.readings[0].document.entries[0][1][0].site.firstLine++
assert.throws(()=>enforce(before,{...before,...stored(edited,ledger)},'interpretation'),/edited record/)
const changed = structuredClone(ledger)
changed[0].judgements[0].statements[0].contents = 'rewritten'
assert.throws(()=>enforce(before,{...before,...stored(source,changed)},'content'),/edited judgements/)
const lost = structuredClone(source)
lost.readings[0].document.entries.shift()
assert.throws(()=>enforce(before,{...before,...stored(lost,ledger)},'content'),/edited record/)
const skipped = structuredClone(revise)
skipped[0].judgements[1].supersedes++
assert.throws(()=>enforce(before,{...before,...stored(source,skipped)},'content'),/Missing judgement predecessor/)

// A renderer can still produce valid JSON after silently losing a field.
const drop = rows => render(rows.map(([k,{scope,...partial}])=>[k,partial]))
assert.throws(()=>checked(parse(before.interpretation),drop),/did not preserve/)
assert.throws(()=>parse(before.record+before.record),/duplicate fact/)
assert.equal(checked([[['item'],{b:1,a:2}]]),checked([[['item'],{a:2,b:1}]]))

// Adding a symbol cannot renumber any existing law, including patterns.
import { laws } from './interpretation.mjs'
const sym = {name:'C',kind:'builtin'}
const book = (symbols,n) => ({symbols,blocks:[{owner:{set:'Example'},definitions:[
  {name:'same',premises:[{kind:'match',contents:[n,[]]}],terms:[{kind:'ref',contents:n}]}]}]})
const one = laws(book([[sym]],0))
assert.deepStrictEqual(laws(book([[{name:'A'}],[sym]],1)),one)
assert.notDeepStrictEqual(laws(book([[{...sym,name:'B'}]],0)),one)

// An older dictionary used display labels. Only the typed reference moves.
// Keep an identical spelling in the law name and the payload of the trial.
const label='Key.Zip', id='class/keys/Data.Key/Zip'
const labelEdition = cls => [{passage:'abc',statements:[{kind:'assertion',contents:[
  {kind:'lawAt',contents:[{lawOwner:{class:cls},lawName:label}]},
  {witness:'search/'+cls+'/Key.Zip/sample'}]}]}]
const prior = [{...ledger[0],judgements:labelEdition(label)}]
const migrated = [{...ledger[0],judgements:labelEdition(id)}]
const dictionary = {concepts:{[id]:{kind:'class',anchor:label}}}
assert.deepEqual(stored(source,prior,dictionary),stored(source,migrated,dictionary))
assert.throws(()=>stored(source,prior,{concepts:{}}),/Unknown stored class/)

// A new field must reach the text or require a decision at its projection.
// Keep the fixtures small enough to mutate each partial projection alone.
import { interpretation } from './interpretation.mjs'
const fixture = {
  packages:{},concepts:{[id]:{kind:'class',anchor:label,occurrence:'Zip',inferredBinders:[],operations:[],instances:[{key:['M']}]}},
  lawBook:{blocks:[{owner:{class:id},definitions:[]}],symbols:[],contexts:[],pairingParameters:[],
    trials:[],shapeTrials:[],facts:{propositions:[]}},
  lawAssessment:[],relationships:[],
  atlas:{superclasses:[],provisions:[],pairs:[],operations:[{id:'x',term:'y'}],
    slices:[{id:'s',rows:[{operation:'x',direction:'lax',requires:[],strong:[]}]}],
    interactions:[{instance:['M'],members:['x'],laws:[],keys:{},unit:null,binary:null,kinds:[],implementations:[]}],
    parallel:{members:{x:{class:id,name:'x',operation:'x'},y:{class:id,name:'y',operation:'x'}},mixed:[{left:'x',right:'y',laws:[]}],slots:{}}},
  hierarchy:{projection:{added:[],suppressed:[],slotEdges:[],redundantCurrent:[],
    conjunctions:{},operationSlots:{},pairFamilies:{},slotParents:{},assessments:{}}},
  findings:{notes:[],experiments:{},derivations:{},headComparisons:{}}
}
const check = () => interpretation(fixture,{})
check()
for (const entity of [fixture,fixture.concepts[id],fixture.concepts[id].instances[0],fixture.lawBook,
  fixture.lawBook.blocks[0],fixture.lawBook.facts,fixture.atlas,fixture.atlas.parallel,
  fixture.atlas.operations[0],fixture.atlas.slices[0],fixture.atlas.slices[0].rows[0],
  fixture.atlas.interactions[0],fixture.atlas.parallel.mixed[0],fixture.hierarchy,
  fixture.hierarchy.projection,fixture.findings]) {
  entity.futureFact = 'a value the codec predates'
  assert.throws(check,/Unclassified .*futureFact/)
  delete entity.futureFact
}
fixture.lawBook.contexts.push(['id',id,'unprinted'])
assert.throws(check,/Unclassified context/)
fixture.lawBook.contexts.pop()

// A class can have the same public occurrence as another dictionary. The
// finding, its references, the model and its proposal use the same keys.
const band='class/functorium/Functorium.Hierarchy/Band'
function renamed(anchor) {
  const wire=structuredClone(fixture)
  wire.concepts[id].anchor=anchor
  wire.lawBook.facts.propositions.push({proposition:{kind:'hierarchy',
    contents:{kind:'introduce',contents:['Band','nickname']}},attributions:[],evidence:[]})
  const edge='edge/Band/'+anchor
  wire.hierarchy.projection.assessments[edge]=['Stated','Checked',[],[]]
  const finding = key => ({id:key,sourceRefs:[]})
  return interpretation(wire,{
    research:[{...finding('class/Band'),subject:'Band',claims:[edge,'law/'+anchor+'/Act']}],
    carriers:[finding([{lawName:'Act',lawOwner:{class:anchor}},['M']])],
    models:[finding([edge,['M']])]
  })
}
const findings = renamed(label)
assert.equal(findings,renamed('Other.Zip'))
assert(findings.includes('edge/'+band+'/'+id))
assert(findings.includes('law/'+id+'/Act'))
assert(!findings.includes('"class/Band"'))

// Migration accepts only changes of representation. A many-to-one
// substitution must fail the inverse check even when both labels exist.
import { storedJudgements, claimAddress } from './references.mjs'
const aliases = new Map([['Band',band],[label,id]])
const resolve = name => aliases.get(name) ?? name
assert.equal(claimAddress('edge/Band/'+id,resolve,aliases),'edge/'+band+'/'+id)
assert.equal(claimAddress('class/Band/M/N',resolve,aliases),band+'/M/N')
assert.throws(()=>storedJudgements([{...ledger[0],judgements:[
  ...labelEdition(label),...labelEdition(id)]}],dictionary),/Irreversible class/)

// The source window keeps its historical spelling when routes change.
const moduleSource = {readings:[{package:'keys',version:'1',module:{name:'Data.Key',
  classes:[{name:label,methods:[],doc:[{...p,quotationText:label}]}],
  header:null,functions:[],sections:[],instances:[],additional:[]}}],archive:[],unread:[]}
const renamedRoute = {concepts:{[id]:{kind:'class',anchor:'Another.Zip'}}}
const lines=stored(moduleSource,[],renamedRoute).record
assert(lines.includes('"classes","'+id+'"') && lines.includes('"quotationText":"Key.Zip"'))
assert.throws(()=>stored(moduleSource,[],{concepts:{}}),/Unknown class in source slot/)

import { materialised } from './stored.mjs'
const original = materialised(source,[{...ledger[0],inheritedFrom:'source'}])
assert.match(original, /"source"/)
assert.match(original, /"abc"/)
assert.equal(materialised({...source,readings:[]},ledger),'')
