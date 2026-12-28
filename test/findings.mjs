// Build the expected keys from the catalogue relations, without the
// page generators or their membership and status predicates.
import assert from 'node:assert/strict'
import {catalogue as c, lawAddress, lawReadings} from '../dist/data.js'
import {inventory} from '../dist/findings.js'
import {card} from '../dist/elevator.js'
import {readRoute, writeRoute} from '../dist/model.js'
import {esc} from '../dist/markup.js'

const expected=new Set(),errata=new Set(),roadmap=new Set()
const {atlas,findings,lawBook,concepts}=c
const a=atlas.parallel
for(const note of findings.notes){
  const key='note/'+note.slug
  expected.add(key)
  if(note.category==='Correction')errata.add(key)
  if(['Question','Conjecture'].includes(note.basis))roadmap.add(key)
}
for(const {entries} of lawReadings)for(const claim of entries) {
  if(claim.reasons?.find(r=>r.kind==='erratum')){
    const key=['erratum',...lawAddress(claim.disposition.contents),...claim.pin.contents,claim.firstLine].join('/')
    errata.add(key)
    expected.add(key)
  }
}
for(const s of lawBook.statements) for(const q of s.conclusions) {
  if(q.kind==='original')expected.add('law/'+lawAddress(q.contents[0]).join('/'))
  if(['summary','explains'].includes(q.kind))expected.add(q.kind+'/'+q.contents)
  if(q.kind==='proposes'&&q.contents.kind==='adjoints')expected.add('adjoints/'+q.contents.contents.join('/'))
}
for(const r of c.lawCases)expected.add('observation/'+r.supportId)
for(const [ref,heads] of lawBook.trials){
  expected.add('samples/'+lawAddress(ref).join('/'))
  for(const [, ,failure] of heads) if(failure)assert(expected.has('observation/'+failure))
}
for(const k of Object.keys(c.hierarchy.projection.assessments)) expected.add(k)
for(const m of c.proposalCases)expected.add('assessment/'+m.key+'/'+JSON.stringify(m.head))
for(const {evidence} of atlas.contextGaps)if(evidence?.length)expected.add('separator/'+evidence.join('/'))
for(const e of atlas.superclasses.filter(e=>e.classParent)){
  const heads=k=>concepts[k].instances.map(i=>JSON.stringify(i.key))
  const parent=heads(e.superclass),child=heads(e.subclass)
  if(parent.length&&!parent.some(k=>!child.includes(k)))expected.add('heads/'+e.superclass+'/'+e.subclass)
}
for(const cell of atlas.slices.find(s=>s.id==='cube').cells) {
  expected.add('cell/'+cell.id)
  if(!cell.methods.length)roadmap.add('cell/'+cell.id)
}
for(const [method,m] of Object.entries(a.members)){
  expected.add('method/'+method)
  if(m.observed)expected.add('count/'+method)
}
for(const e of a.effects)expected.add(['effect',e.method,e.effect,e.family].join('/'))
for(const x of Object.values(concepts)) if(x.kind==='class')
  for(const r of x.instances) expected.add('carrier/'+JSON.stringify(r.key))
for(const b of a.bags)for(const p of b.pairs)
  expected.add(['parallel',b.arity,b.signature,p.left,p.right].join('/'))
for(const p of a.mixed)expected.add('mixed/'+p.left+'/'+p.right)

const rows=inventory()
function audit(records){
  const actual=new Map(records.map(r=>[r.id,r]))
  assert.equal(records.length,actual.size,'Duplicate finding')
  for(const id of expected)assert(actual.has(id),'Missing finding '+id)
  for(const r of records) {
    assert(expected.has(r.id),'Invented finding '+r.id)
    assert(r.status && r.heading && r.floor>=0 && r.floor<=4)
    assert(r.pages.includes('elevator'))
    assert.equal(r.pages.includes('roadmap'),roadmap.has(r.id),r.id)
    assert.equal(r.pages.includes('errata'),errata.has(r.id),r.id)
    if(errata.has(r.id))assert(r.before && r.source[1].startsWith('https://') && (r.formula||r.text))
    if(r.id.startsWith('method/'))assert(r.formula)
    if(r.id.startsWith('samples/'))assert.equal(r.status,'Sampled')
    if(r.id.startsWith('note/')){
      const n=findings.notes.find(n=>'note/'+n.slug===r.id)
      assert.deepEqual(r.cites,n.cites)
      assert.equal(r.status==='Proved',n.basis==='Derivation')
      assert.equal(r.status==='Checked',n.basis==='Experiment')
      for(const ref of r.cites)assert(actual.has(ref)||ref.startsWith('class/')&&concepts[ref.slice(6)],ref)
    }
    const state=readRoute(r.href,()=>null)
    if(r.href.startsWith('#atlas='))assert.equal('cell/'+state.point.id,r.id)
    else {
      assert.equal(state.mode,'orion')
      assert([r.subject,new Map(lawBook.contexts).get(r.subject)].includes(state.selected),r.id)
    }
    for(const mode of r.pages){
      const html=card(r,mode,actual)
      assert(html.includes('data-finding="'+esc(r.id)+'"') && html.includes('href="'+esc(r.href)+'"'))
      assert(!html.includes('undefined')&&!html.includes('[object Object]'),r.id)
      const route=readRoute(writeRoute({mode,finding:r.id}),()=>null)
      assert.equal(route.finding,r.id)
      assert.equal(route.mode,mode)
    }
  }
}
audit(rows)
for(const [base,slot] of Object.entries(a.families)){
  const row=rows.find(r=>r.id==='class/'+base)
  assert.equal(row.kind,'Slot')
  assert(slot.fillers.every(k=>row.lines.includes(k)))
}
const proof=rows.find(r=>r.status==='Proved')
const rest=rows.filter(r=>r!==proof)
assert.throws(()=>audit(rest),/Missing finding/)
assert.throws(()=>audit([{...proof,id:'invented'},...rows]),/Invented finding/)
assert.throws(()=>audit([{...proof,status:'Checked'},...rest]))
assert.throws(()=>audit([{...proof,pages:['elevator','roadmap']},...rest]))
assert.throws(()=>audit([{...proof,cites:['note/absent']},...rest]))
console.log(rows.length+' findings resolve both ways, including '+errata.size+' corrections and '+roadmap.size+' roadmap entries')
