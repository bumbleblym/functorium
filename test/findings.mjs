// Build the expected keys from the catalogue relations, without the
// page generators or their membership and status predicates.
import assert from 'node:assert/strict'
import {catalogue as c, lawAddress, lawReadings} from '../dist/data.js'
import {inventory,citation,journey} from '../dist/findings.js'
import {course,dock,bearing} from '../dist/stations.js'
import {reading,stop,text} from './review.mjs'
import {novel,upstream,road} from './reviewed.mjs'
import {card,itinerary,matches,levelHeader,milestone} from '../dist/elevator.js'
import {readRoute, writeRoute} from '../dist/model.js'
import {review} from './citations.mjs'
import {esc} from '../dist/markup.js'

const expected=new Set(),errata=new Set(),roadmap=new Set()
const {atlas,findings,lawBook,concepts}=c
const a=atlas.parallel
// Relevance is an editorial judgment. Audit the actual links against
// the reviewed premises separately from resolving their destinations.
function checkCitations({slug,cites}){
  const [reason,...premises]=review[slug]
  assert(reason.trim() && premises.length)
  assert.deepEqual(cites.slice().sort(),premises.sort(),slug+' · '+reason)
}
assert.deepEqual(Object.keys(review).sort(),findings.notes.map(n=>n.slug).sort())
for(const note of findings.notes){
  checkCitations(note)
  const unrelated=findings.notes.flatMap(n=>n.cites).find(k=>k.startsWith('law/')&&!note.cites.includes(k))
  assert.throws(()=>checkCitations({...note,cites:[unrelated,...note.cites.slice(1)]}))
  const key='note/'+note.slug
  expected.add(key)
  if(note.category==='Correction')errata.add(key)
  if(['Question','Conjecture','Sketch','Proposal'].includes(note.basis))roadmap.add(key)
}
for(const {entries} of lawReadings)for(const claim of entries) {
  if(claim.reasons?.find(r=>r.kind==='erratum')){
    const key=['erratum',...lawAddress(claim.disposition.contents),...claim.pin.contents,claim.firstLine].join('/')
    errata.add(key)
    expected.add(key)
  }
}
for(const s of lawBook.statements) for(const q of s.conclusions) {

  if(['summary','explains'].includes(q.kind))expected.add(q.kind+'/'+q.contents)
  if(q.kind==='proposes'&&q.contents.kind==='adjoints')expected.add('adjoints/'+q.contents.contents.join('/'))
}
for(const {ref,status} of c.reports)
  if(status==='Found but unreported')expected.add('law/'+lawAddress(ref).join('/'))
for(const [slot,s] of Object.entries(a.slots)){
  for(const t of s.trials)expected.add('trial/'+slot+'/'+JSON.stringify([t.methods,t.law]))
  for(const t of s.agreements)expected.add('agreement/'+slot+'/'+t.carrier)
}
for(const r of c.lawCases)expected.add('observation/'+r.supportId)
for(const [ref,heads] of lawBook.trials){
  expected.add('samples/'+lawAddress(ref).join('/'))
  for(const [, ,failure] of heads) if(failure)assert(expected.has('observation/'+failure))
}
for(const [k,v] of Object.entries(concepts))if(v.kind==='class')expected.add('class/'+k)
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
    assert(r.pages.includes('mondrian'))
    assert(['Checked','Proved','Conjectured','Open','Withdrawn'].includes(r.status))
    assert(['Contradicting','Novel','Restating'].includes(r.stance))
    assert(r.universe&&typeof r.novel==='boolean')
    assert.equal(!!matches(r,{novel:true}),r.novel&&!/^(trial|mixed|method|samples|parallel)\//.test(r.id))
    if(r.kind==='Law'){
      assert(c.reports.some(t=>'law/'+lawAddress(t.ref).join('/')===r.id && t.status==='Found but unreported'))
      assert.equal(r.floor,1)
    }
    if(r.kind==='Carrier')assert(!r.novel && r.floor===0)
    if(r.kind==='Class'&&concepts[r.subject]){
      const x=concepts[r.subject]
      assert.equal(r.floor,2)
      assert.equal(r.novel,false)
      assert.equal(r.text,new Set(x.instances.map(i=>JSON.stringify(i.key))).size+' public heads · '+x.laws.length+' book laws')
    }
    if(r.kind==='Slot')assert.equal(r.floor,0)
    if(r.kind==='Corner')assert.equal(r.floor,4)
    if(r.kind==='ClassErratum')assert.equal(r.floor,2)
    if(r.kind==='LawErratum')assert.equal(r.floor,1)
    if(r.id.startsWith('heads/')){
      const [,p,b]=r.id.split('/')
      const count=new Set(concepts[p].instances.map(i=>JSON.stringify(i.key))).size
      assert.equal(findings.headComparisons[r.id],count)
      assert.equal(r.heading,p+' → '+b)
      assert(r.text.includes(' '+count+' distinct heads'))
    }
    if(r.id.startsWith('parallel/')){
      const p=a.bags.find(b=>b.pairs.some(p=>['parallel',b.arity,b.signature,p.left,p.right].join('/')===r.id))
      assert.equal(r.text==='Shared laws',!!p.pairs.find(q=>q.left+' · '+q.right===r.heading).laws.length)
    }
    assert.equal(r.pages.includes('bifrost'),roadmap.has(r.id),r.id)
    assert.equal(r.pages.includes('errata'),errata.has(r.id),r.id)
    if(errata.has(r.id))assert(r.before && r.source[1].startsWith('https://') && (r.formula||r.text))
    if(r.id.startsWith('method/'))assert(r.formula)
    if(r.id.startsWith('samples/'))assert.equal(r.basis,'Sampled')
    if(r.id.startsWith('note/')){
      const n=findings.notes.find(n=>'note/'+n.slug===r.id)
      assert.deepEqual(r.cites,n.cites)
      assert(r.cites.some(k=>/^(law|edge)\//.test(k)),r.id)
      assert.equal(r.status==='Proved',n.basis==='Derivation')
      assert.equal(r.status==='Checked',n.basis==='Experiment')
      for(const ref of r.cites)assert(actual.has(ref)||citation(ref),ref)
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
      if(r.source)assert(html.includes('href="'+esc(r.source[1])+'"')&&html.includes(esc(r.source[0])))
      assert(!html.includes('undefined')&&!html.includes('[object Object]'),r.id)
      const route=readRoute(writeRoute({mode,finding:r.id}),()=>null)
      assert.equal(route.finding,r.id)
      assert.equal(route.mode,mode)
    }
  }
}
audit(rows)
for(const [base,slot] of Object.entries(a.slots)){
  const row=rows.find(r=>r.id==='slot/'+base)
  assert.equal(row.kind,'Slot')
  assert(slot.fillers.every(m=>[row.text,...row.lines].join(' ').includes(m)))
  assert(matches(row,{novel:true}))
  if(base==='One'){
    assert.match(row.context.join(' '),/On ZipList, pure and repeat coincide/)
    assert(row.lines.some(s=>/^Lists · .*Applicative.pure.*Apply\.<\.>/.test(s)))
    assert(row.lines.some(s=>/^Lists · Repeat.repeat .*Zip\.zip/.test(s)))
    for(const u of ['Repeat.repeat','Applicative.pure'])
      assert(row.lines.some(s=>s.startsWith('ZipList · ')&&s.includes(u)&&s.includes('Zip.zip')))
  }
}
function auditRoad(plan){
  const seen=new Set(),placed=new Set()
  const byId=new Map(rows.map(r=>[r.id,r]))
  assert.deepEqual(plan.milestones.map(m=>m.id),Object.keys(road))
  const points=course(plan.milestones)
  for(const [i,[x,y]] of points.entries()){
    if(i)assert(y<points[i-1][1])
    assert(Math.abs(x)<100)
  }
  assert.deepEqual(points,course(plan.milestones.map(m=>({...m,id:m.id+'-changed',title:'Renamed'}))))
  assert.notDeepEqual(points,course(plan.milestones.map(m=>({...m,reached:!m.reached}))))
  assert.notDeepEqual(points,course(plan.milestones.map(m=>({...m,requires:[]}))))
  for(const [i,m] of plan.milestones.entries())if(i)assert(m.reached?points[i][0]<0:points[i][0]>0)
  assert.equal(bearing([-900,-420,420],800),1)
  assert.equal(bearing([-5000,-2100,400],800),1)
  assert.equal(bearing([-400,0,500],800),.5)
  let ahead=false
  for(const m of plan.milestones){
    assert(m.id && !seen.has(m.id) && m.title && m.summary && (m.entities.length||!m.reached))
    assert.equal(typeof m.reached,'boolean')
    if(!m.reached)ahead=true
    if(ahead)assert(!m.reached)
    assert(m.requires.every(k=>seen.has(k)))
    if(m.reached){
      const source=findings.journey.milestones.find(s=>s.id===m.id)
      for(const {path,name,line} of m.entities){
        assert(m.changed.includes(path) && line>0 && source.entities[path][name]===line)
      }
      assert.equal(m.entities.length,Object.values(source.entities).flatMap(Object.keys).length)
    }else assert.deepEqual(m.entities,m.unlocks)
    for(const id of m.unlocks){
      assert(roadmap.has(id)&&!placed.has(id),id)
      placed.add(id)
    }
    for(const k of road[m.id].requires)assert(m.requires.includes(k),'Missing dependency '+m.id+' → '+k)
    assert.deepEqual(stop(m,seen.size,byId),road[m.id],m.id)
    seen.add(m.id)
  }
  const open=atlas.slices.find(s=>s.id==='cube').cells.filter(t=>!t.methods.length).map(t=>t.id)
  assert.deepEqual(new Set(Object.keys(plan.corners)),new Set(open))
  for(const id of open)for(const field of ['fill','known','why'])assert(plan.corners[id][field]?.trim())
  assert.deepEqual(itinerary(rows.filter(r=>roadmap.has(r.id))).flatMap(m=>m.stars.map(s=>s.id)).sort(),[...roadmap].sort())
}
auditRoad(journey)
function checkSurroundings(headers,tail){
  assert.deepEqual(headers,[
    'Level 0 Carriers Variance, signatures and slot fillers',
    'Level 1 Laws Equations and their outcomes on carriers',
    'Level 2 Classes Declared and proposed classes',
    'Level 3 Edges Separators and implications',
    'Level 4 Parallels Axes, cube corners and count algebras'
  ])
  assert.equal(tail,'✦ Beyond the road No milestone yet unlocks these questions.')
}
const headers=[0,1,2,3,4].map(i=>text(levelHeader(i)))
const lastStop=itinerary(rows.filter(r=>roadmap.has(r.id))).at(-1)
assert(!lastStop.id&&lastStop.stars.length)
const tail=text(milestone(lastStop))
checkSurroundings(headers,tail)
assert.throws(()=>checkSurroundings(headers.with(2,'Level 2 Classes'),tail))
assert.throws(()=>checkSurroundings(headers,tail.replace('No milestone','A milestone')))
for(const change of [j=>j.milestones[1].requires.pop(),j=>j.milestones[0].entities.pop(),j=>j.milestones[0].requires.push(j.milestones[1].id),j=>j.milestones[0].entities.push('law/X/Y'),
     j=>j.milestones[0].unlocks.push('note/left-regular'),j=>delete Object.values(j.corners)[0].why]){
  const j=structuredClone(journey)
  change(j)
  assert.throws(()=>auditRoad(j))
}
function reviewed(records){
  const byId=new Map(records.map(r=>[r.id,r]))
  for(const [key,group] of [['novel',novel],['upstream',upstream]]){
    for(const id of Object.keys(group)){
      assert(byId.has(id),'Missing '+key+' finding '+id)
      assert.equal(byId.get(id).novel,key==='novel','Changed novelty '+id)
    }
  }
  for(const r of records)
    assert.equal(reading(r,byId),(r.novel?novel:upstream)[r.id],'Changed finding text '+r.id)
}
reviewed(rows)
const first=rows.find(r=>r.novel)
assert.throws(()=>reviewed(rows.filter(r=>r!==first)),/Missing novel finding/)
assert.throws(()=>reviewed(rows.map(r=>r===first?{...r,novel:false}:r)),/Changed novelty/)
assert.throws(()=>reviewed(rows.map(r=>r===first?{...r,text:'Invented narrative'}:r)),/Changed finding text/)
for(const floor of [0,1,2,3,4]){
  const rs=rows.filter(r=>r.floor===floor)
  const art=[['bird'],['cloud'],['plane'],['satellite','station'],['star']][floor]
  for(const row of rs){
    assert(art.some(name=>dock(row).includes('data-dock="'+name+'"')),row.id)
    assert.equal(dock(row).includes('scale(-1'),row.universe.includes('Contravariant'))
  }
  for(const status of new Set(rs.map(r=>r.status))){
    const selected=rs.filter(r=>matches(r,{status}))
    assert(selected.length && selected.every(r=>r.status===status))
  }
}
const extraLaw=lawBook.blocks.flatMap(b=>b.definitions.map(d=>'law/'+(b.owner.class??b.owner.set??b.owner.presentation)+'/'+d.name)).find(id=>!expected.has(id))
assert.throws(()=>audit([...rows,{id:extraLaw,kind:'Law'}]),/Invented finding/)
const head=rows.find(r=>r.id.startsWith('heads/'))
assert.throws(()=>audit(rows.map(r=>r===head?{...r,text:'No separating public head among 0 declarations'}:r)))
const proof=rows.find(r=>r.status==='Proved')
const rest=rows.filter(r=>r!==proof)
assert.throws(()=>audit(rest),/Missing finding/)
assert.throws(()=>audit([{...proof,id:'invented'},...rows]),/Invented finding/)
assert.throws(()=>audit([{...proof,status:'Checked'},...rest]))
assert.throws(()=>audit([{...proof,pages:['mondrian','bifrost']},...rest]))
assert.throws(()=>audit([{...proof,cites:['note/absent']},...rest]))
console.log(rows.length+' findings resolve both ways, including '+errata.size+' corrections and '+roadmap.size+' roadmap entries')
