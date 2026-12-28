// An index, not a second book. A view can group a claim with its tests,
// but it must never assign their best outcome to the claim itself.
import { catalogue as c, entries, lawAddress, lawReadings, pinLink } from './data.js'
import { proposalClaims, candidates, supportLabels, proposed } from './hierarchy.js'
import { locate, prerequisites } from './model.js'

const {atlas,findings,lawBook}=c
const {members,bags,lengths,effects}=atlas.parallel
const contexts=new Map(lawBook.contexts)
const laws=new Map(c.lawSets.map(s=>[s.id,s.conditions]))
const byBasis={Derivation:'Proved',Experiment:'Checked',Question:'Open',Conjecture:'Conjectured',
  Proposal:'Proposed',Argument:'Argued',Sketch:'Sketch',Criterion:'Criterion',Withdrawn:'Withdrawn'}
// Pin definitions to their historical names, even after a rename or removal.
export const journey={corners:findings.journey.corners,milestones:findings.journey.milestones.map(m=>({
  ...m,entities:m.reached ? Object.entries(m.entities).flatMap(([path,names])=>
    Object.entries(names).map(([name,line])=>({name,path,line}))) : m.unlocks
}))}
const kinds=[
  ['Carrier','Signature','Slot'],
  ['Law','LawClaim','Observation','LawErratum'],
  ['Class','Proposal','ClassErratum'],
  ['Edge','Implication','Separator'],
  ['Parallel','Count','Axis','Corner','Explanation'],
]
export const floorOf=kind=>kinds.findIndex(types=>types.includes(kind))
export const pagesOf=row=>['mondrian',...(row.kind.endsWith('Erratum')?['errata']:[]),
  ...((['Open','Conjectured'].includes(row.basis)||row.id.startsWith('note/')&&['Sketch','Proposed'].includes(row.basis))?['bifrost']:[])]

export function orion(owner,proposal) {
  const subject=locate(owner)?owner:contexts.get(owner)
  const page=locate(subject)
  if(!page) throw Error('Unplaced finding '+owner)
  const query=new URLSearchParams({orion:page.id,selected:subject})
  if(candidates.has(subject)||proposal) query.set('layer','proposed')
  return '#'+query
}
const law=(owner,name)=>(c.concepts[owner]?.laws??laws.get(owner)).find(l=>l.name===name)
const title=ref=>lawAddress(ref).join(' · ')
const cube=atlas.slices.find(s=>s.id==='cube').cells
const proposals=new Map(Array.from(proposalClaims(),p=>[p.key,p]))

export const isErratum=entry=>entry.reasons?.some(r=>r.kind==='erratum')
const editorial=lawBook.statements.flatMap(({conclusions,rationale})=>conclusions.map(q=>({...q,rationale})))
export function* corrections(){
  for(const {entries} of lawReadings) for(const entry of entries) if(isErratum(entry)){
    const [owner,name]=lawAddress(entry.disposition.contents)
    const {pin,firstLine,passage}=entry
    const link=pinLink(pin,undefined,firstLine,passage)
    yield {id:['erratum',owner,name,...pin.contents,firstLine].join('/'),owner,name,entry,link}
  }
}

function* research() {
  for(const n of findings.notes) {
    const lines=n.evidence.flatMap(id=>{
      if(findings.derivations[id]) return findings.derivations[id]
      const {domain,cases,counterexample}=findings.experiments[id]
      return [domain+' · '+cases+' cases',counterexample && 'Counterexample · '+counterexample]
    })
    const correction=n.category==='Correction'
    yield {id:'note/'+n.slug,kind:correction?'ClassErratum':n.category,heading:n.headline,status:byBasis[n.basis],
      text:n.argument,lines,cites:n.cites,subject:n.subject,
      source:correction?[entries[n.subject].mod,entries[n.subject].url]:n.report?['Upstream report',n.report]:null,
      before:correction?c.lawSources[n.subject].notes.join(' '):null}
  }
  for(const {id,owner,name,entry,link} of corrections()){
    yield {id,kind:'LawErratum',heading:owner+' · '+name,status:'Argued',subject:owner,
      before:entry.equation,formula:entry.printed,source:link,
      text:entry.reasons.filter(r=>r.kind==='erratum').map(r=>r.contents).join(' ')}
  }
}

function* book() {
  for(const {kind,contents,rationale} of editorial){
    if(kind==='explains'||kind==='summary'){
      yield {id:kind+'/'+contents,kind:'Explanation',subject:contents,heading:contents,
        text:rationale,status:'Argued'}
    } else if(kind==='proposes' && contents.kind==='adjoints'){
      const [a,b]=contents.contents
      yield {id:'adjoints/'+a+'/'+b,kind:'Parallel',subject:a,heading:a+' ⊣ '+b,text:rationale,status:'Argued'}
    }
  }
  // Citations are links, never a reason to promote a book law to a finding.
  const unreported=c.reports.filter(r=>r.status==='Found but unreported')
  for(const [address,rs] of Map.groupBy(unreported,r=>lawAddress(r.ref).join('/'))){
    const [subject,name]=lawAddress(rs[0].ref)
    const status=c.lawSources[subject]?.status[name]??c.lawCredits[subject][name]
    yield {id:'law/'+address,kind:'Law',subject,heading:title(rs[0].ref),
      formula:law(subject,name).equation,status:'Checked',stance:'Contradicting',
      text:'Counterexample found without an upstream report',
      lines:status.reports.filter(r=>r.status==='Found but unreported').map(r=>r.instance)}
  }
  for(const r of c.lawCases) {
    const [subject,name]=lawAddress(r.law)
    yield {id:'observation/'+r.supportId,subject,kind:'Observation',status:r.result==='Counterexample'?'Checked':r.result,
      heading:r.instance+' · '+name,novel:r.support.kind!=='byQuotation',
      stance:r.result==='Counterexample'?'Contradicting':undefined,formula:law(subject,name).equation,
      text:r.support.kind==='byReason'?r.support.contents:null,
      lines:[r.result+' · '+r.input,r.left+(r.outcome==='Differs'?' ≠ ':' = ')+r.right]}
  }
  for(const [ref,heads] of lawBook.trials){
    const [subject,name]=lawAddress(ref)
    const {samples}=c.lawSources[subject]?.status[name]??c.lawCredits[subject][name]
    yield {id:'samples/'+subject+'/'+name,kind:'Observation',heading:title(ref),subject,
      formula:law(subject,name).equation,status:'Sampled',
      lines:samples.map(s=>s.instance+' · '+s.count+' trials'),
      text:heads.length+' sampled heads · '+heads.filter(([, ,failure])=>failure!==null).length+' with differences'}
  }
}

// Each unit is tested in the binary operation's domain. Invert the
// assignment once to compare which combinations pass both projections.
function unitPartners() {
  const pairs=new Map()
  for(const slot of Object.values(atlas.parallel.slots))for(const t of slot.trials){
    if(t.methods.length!==2||!['Left unit','Right unit'].includes(t.law.lawName))continue
    const [op,unit]=t.methods
    const head=t.domain.split(' · ')[0]
    const k=JSON.stringify([head,op,unit])
    if(!pairs.has(k))pairs.set(k,{head,op,unit,passed:new Set()})
    if(!t.failure)pairs.get(k).passed.add(t.law.lawName)
  }
  return Map.groupBy(pairs.values(),t=>t.unit)
}
let units
function slotCard(subject,family) {
  units??=unitPartners()
  const {fillers,prototype,trials}=family
  const links=fillers.flatMap(m=>units.get(m)??[])
  const lines=[]
  if(links.length){
    // Compare ordinary and positional lists. Keep the full measurements in Orion.
    for(const [head,label] of [['[]','Lists'],['ZipList','ZipList']]){
      const tests=links.filter(t=>t.head===head&&t.passed.size===2)
      const byUnit=Map.groupBy(tests,t=>t.unit)
      const groups=Map.groupBy([...byUnit.keys()],u=>byUnit.get(u).map(t=>t.op).join(', '))
      for(const [ops,us] of groups)
        lines.push(label+' · '+us.join(', ')+' — both unit tests pass with '+ops)
    }
  }else{
    for(const [count,ms] of Map.groupBy(fillers,m=>members[m].count??'unmeasured'))
      lines.push('List positions · '+count+' · '+ms.join(', '))
  }
  const differences=[...new Set(trials.filter(t=>t.failure).map(t=>t.domain.split(' · ')[0]))]
  if(differences.length)lines.push('Differences on '+differences.length+' carriers, including '+differences.slice(0,3).join(', '))
  const summary={formula:signatures.get(prototype),lines}
  if(!links.length)return summary
  const notes=findings.notes.filter(n=>n.subject===subject)
  return {...summary,text:fillers.join(' · '),cites:notes.map(n=>'note/'+n.slug),
    context:notes.filter(n=>n.cites.some(k=>k.endsWith('/Left unit'))).map(n=>n.argument)}
}

function* hierarchy() {
  for(const [subject,x] of Object.entries(c.concepts))if(x.kind==='class'&&!proposals.has('class/'+subject)){
    const heads=new Set(x.instances.map(i=>JSON.stringify(i.key)))
    yield {id:'class/'+subject,kind:'Class',heading:subject,subject,novel:false,status:'By type',
      text:heads.size+' public heads · '+x.laws.length+' book laws',
      lines:x.laws.map(l=>l.equation)}
  }
  for(const {key,ids,title,assessment,sources} of proposals.values()) {
    const ours=sources.filter(s=>!s.publication)
    const subject=ids.at(-1)
    const base=key.startsWith('class/') || key.startsWith('slot/')
    const family=base&&atlas.parallel.slots[subject]
    const kind=family?'Slot':base?'Class':'Edge'
    const conditions=base?[...laws.get(subject)??[]]:[]
    // A documented edge can have an independent type correspondence.
    // Its quotation is upstream, the computed match belongs here.
    yield {id:key,novel:!!ours.length || !!assessment[2].length,kind,heading:title,status:supportLabels[assessment[0]],stance:key.startsWith('restate/')?'Restating':undefined,
      lines:[...conditions.map(l=>l.equation),...(family?[]:assessment[2])],text:[...new Set(ours.map(s=>s.text))].join(' '),subject,proposal:true,
      ...(family?{heading:subject+' · '+family.role,...slotCard(subject,family)}:{})}
    if(family){
      for(const method of family.fillers){
        const rows=family.trials.filter(t=>t.methods[0]===method)
        for(const [k,ts] of Map.groupBy(rows,t=>JSON.stringify([t.methods,t.law]))){
          const {law:ref,methods}=ts[0]
          yield {id:'trial/'+subject+'/'+k,kind:'Observation',heading:methods.join(' · ')+' · '+ref.lawName,
            subject,proposal:true,status:'Checked',formula:law(...lawAddress(ref)).equation,
            lines:ts.map(t=>t.domain+' · '+(t.failure?t.difference+' · '+t.failure:t.scope+' · '+t.cases+' cases'))}
        }
      }
      for(const t of family.agreements)yield {id:'agreement/'+subject+'/'+t.carrier,subject,kind:'Observation',
        proposal:true,status:'Checked',heading:t.carrier+' · '+t.law.lawName,formula:law(...lawAddress(t.law)).equation,
        text:t.counts.join('/')+' agree · '+t.domain}
    }
    for(const [head,level,result,role] of assessment[3]??[]) {
      const rows=c.proposalCases.filter(t=>t.key===key&&JSON.stringify(t.head)===JSON.stringify(head))
      const status={Passed:supportLabels[level],Falsified:'Refuted',SampleOnly:'Sampled',Vacuous:'Vacuous'}[result]
      yield {id:'assessment/'+key+'/'+JSON.stringify(head),kind:'Observation',heading:title+' · '+rows[0].model,
        subject,proposal:true,status,text:[role,result].filter(Boolean).join(' · '),
        lines:rows.map(t=>[t.scope,t.domain,t.result].filter(Boolean).join(' · '))}
    }
  }
  for(const gap of atlas.contextGaps) if(gap.evidence?.length) {
    const {from,to,head,missing}=gap
    yield {id:'separator/'+gap.evidence.join('/'),kind:'Separator',subject:to,heading:from+' → '+to,
      status:'Checked',formula:head.join(' ')+' · '+missing.join(', '),
      lines:gap.evidence.map(k=>c.proposalCases.find(t=>t.supportId===k).model)}
  }
  // The question is about declarations in this release, never about
  // instance resolution, contexts or what the class laws imply.
  for(const [id,count] of Object.entries(findings.headComparisons)){
    const [,a,b]=id.split('/')
    yield {id,kind:'Separator',subject:b,heading:a+' → '+b,status:'Checked',cites:['edge/'+a+'/'+b],
      text:'No separating public head among '+count+' distinct heads. Matching heads can still have different constraints.'}
  }
}

function* links() {
  // A pair can be parallel at one signature and linked through a
  // different adapter at another. Retain its bag in its identity.
  for(const b of bags) for(const p of b.pairs){
    const {left,right}=p
    const heading=left+' · '+right
    const lines=[...p.laws.map(title), ...p.runs,
      ...p.instances.map(i=>i.from+' → '+i.to+' · '+title(i.law)+' · '+i.printed)]
    yield {id:['parallel',b.arity,b.signature,left,right].join('/'),kind:'Parallel',
      heading,subject:members[left].class,status:'By type',formula:b.display[left],
      text:p.laws.length?'Shared laws':'No shared law in the book',lines}
  }
  for(const {left,right,laws} of atlas.parallel.mixed){
    yield {id:'mixed/'+left+'/'+right,kind:'Parallel',heading:left+' · '+right,
      subject:members[left].class,status:'By type',lines:laws.map(title)}
  }
}

const signatures=new Map()
for(const bag of bags)for(const id of bag.members)if(!bag.adapters[id])signatures.set(id,bag.display[id])

function* operations() {
  for(const cell of cube){
    const open=!cell.methods.length
    yield {id:'cell/'+cell.id,kind:open?'Corner':'Axis',href:'#atlas='+cell.id,
      heading:cell.className,universe:cell.variance,formula:cell.signature,status:open?'Open':'By type',
      text:[cell.variance,cell.direction,cell.unitFree?'Free unit':cell.unitName].join(' · '),
      lines:[cell.unitSignature,...cell.methods],corner:journey.corners[cell.id]}
  }
  for(const [id,m] of Object.entries(members)){
    const base={subject:m.class,heading:id,formula:signatures.get(id)}
    yield {...base,id:'method/'+id,kind:'Signature',novel:m.basis!=='declared',status:'By type',
      text:m.source?'via '+m.source:null}
    if(m.count) yield {...base,id:'count/'+id,kind:'Count',heading:id+' · '+m.count,
      status:'Checked',text:'List lengths '+lengths.join(', ')+(m.source?' · via '+m.source:''),
      lines:lengths.map((x,i)=>x+' → '+m.observed.slice(i*lengths.length,(i+1)*lengths.length).join('  '))}
  }
  for(const {method,effect,family,missingIdentities} of effects){
    yield {id:'effect/'+method+'/'+effect+'/'+family,kind:'Parallel',heading:method+' · '+effect,
      subject:members[method].class,status:'By type',text:family,
      lines:missingIdentities.map(x=>'Missing '+effect+' '+x)}
  }
  // A carrier can occur under several classes. Retain the complete
  // incidence and infer variance only from a declared variance class.
  const carriers=new Map()
  for(const [subject,entry] of Object.entries(c.concepts)) if(entry.kind==='class')
    for(const row of entry.instances){
      const id=JSON.stringify(row.key)
      if(!carriers.has(id)) carriers.set(id,new Map())
      const group=carriers.get(id)
      if(!group.has(subject)) group.set(subject,[])
      group.get(subject).push(row.type)
    }
  for(const [key,instances] of carriers) {
    const variance=varianceOf(instances)
    const subject=instances.keys().next().value
    yield {id:'carrier/'+key,kind:'Carrier',novel:false,universe:variance.join(' · ')||'Other',subject,status:'By type',
      heading:instances.get(subject)[0],lines:[...instances.values()].flat().slice(1)}
  }
}

// Resolve citations separately. A referenced equation need not itself
// be a discovery, and a declaration need not be a proposed edge.
export function citation(id){
  const [kind,a,...tail]=id.split('/'), name=tail.join('/')
  if(kind==='law' && (c.concepts[a]||laws.has(a))){
    const l=law(a,name)
    if(l)return {heading:a+' · '+name,href:orion(a),formula:l.equation}
  }
  if(kind==='class' && c.concepts[a]?.kind==='class')return {heading:a,href:orion(a)}
  if(kind==='edge' && atlas.superclasses.some(e=>e.classParent&&e.superclass===a&&e.subclass===name))
    return {heading:a+' → '+name,href:orion(name)}
}

function varianceOf(ids){
  const names=['Functor','Contravariant','Profunctor','Bifunctor'].filter(x=>ids.has(x))
  return names.length?names.map(x=>x==='Functor'?'Covariant':x):ids.has('Invariant')?['Invariant']:['Other']
}
const dimensions=new Map()
function universe(subject){
  if(!dimensions.has(subject)){
    const k=locate(subject)?subject:contexts.get(subject)
    const ancestors=prerequisites(k,proposed).slots
    dimensions.set(subject,varianceOf(ancestors).join(' · '))
  }
  return dimensions.get(subject)
}
const statusOf=basis=>({
  'By type':'Checked','By laws':'Checked',Refuted:'Checked',Sampled:'Checked',Vacuous:'Checked',
  Stated:'Conjectured',Sketch:'Conjectured',Criterion:'Conjectured',Argued:'Conjectured',Proposed:'Conjectured',
})[basis]??basis
let index
export function inventory(){
  return index??=Array.from([research,book,hierarchy,operations,links]).flatMap(project=>Array.from(project(),r=>{
    const novel=r.novel??true, status=statusOf(r.status)
    const stance=r.stance??(r.kind.endsWith('Erratum')?'Contradicting':novel?'Novel':'Restating')
    // Keep raw measurements and the exhaustive type index searchable.
    // They are drill-down material, even when first collected here.
    const detail=/^(trial|mixed|method|samples|parallel)\//.test(r.id)
    const row={...r,detail,status,basis:r.status,novel,stance,universe:r.universe??universe(r.subject),
      floor:floorOf(r.kind),href:r.href??orion(r.subject,r.proposal)}
    return {...row,pages:pagesOf(row)}
  }))
}
