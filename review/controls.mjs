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
// Keep an identical spelling in the law name and signed trial identifier.
const label='Key.Zip', id='class/keys/Data.Key/Zip'
const labelEdition = cls => [{passage:'abc',statements:[{kind:'assertion',contents:[
  {kind:'lawAt',contents:[{lawOwner:{class:cls},lawName:label}]},
  {witness:'search/Key.Zip/Key.Zip/sample'}]}]}]
const prior = [{...ledger[0],judgements:labelEdition(label)}]
const migrated = [{...ledger[0],judgements:labelEdition(id)}]
const dictionary = {concepts:{[id]:{kind:'class',anchor:label}}}
assert.deepEqual(stored(source,prior,dictionary),stored(source,migrated,dictionary))
assert.throws(()=>stored(source,prior,{concepts:{}}),/Unknown stored class/)
