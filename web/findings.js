// An index, not a second book. A view can group a claim with its tests,
// but it must never assign their best outcome to the claim itself.
import { catalogue as c, entries, lawAddress, lawReadings, pinLink } from './data.js'
import { proposalClaims, candidates, supportLabels } from './hierarchy.js'
import { locate } from './model.js'

const {atlas,findings,lawBook}=c
const {members,bags,lengths,effects}=atlas.parallel
const contexts=new Map(lawBook.contexts)
const laws=new Map(c.lawSets.map(s=>[s.id,s.conditions]))
const byBasis={Derivation:'Proved',Experiment:'Checked',Question:'Open',Conjecture:'Conjectured',
  Proposal:'Proposed',Argument:'Argued',Sketch:'Sketch',Criterion:'Criterion',Withdrawn:'Withdrawn'}
const kinds=[
  ['Carrier','Signature','Slot'],
  ['Law','Observation','Correction','Explanation'],
  ['Class','Corner'],
  ['Edge','Implication','Separator'],
  ['Parallel','Count','Axis'],
]
export const floorOf=kind=>kinds.findIndex(types=>types.includes(kind))
export const pagesOf=row=>['elevator',...(row.kind==='Correction'?['errata']:[]),
  ...(['Open','Conjectured'].includes(row.status)?['roadmap']:[])]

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
const readingStatus={Proposed:'Proposed',Derived:'Argued',Corrected:'Argued'}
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
    yield {id:'note/'+n.slug,kind:n.category,heading:n.headline,status:byBasis[n.basis],
      text:n.argument,lines,cites:n.cites,subject:n.subject,
      source:correction?[entries[n.subject].mod,entries[n.subject].url]:null,
      before:correction?c.lawSources[n.subject].notes.join(' '):null}
  }
  for(const {id,owner,name,entry,link} of corrections()){
    yield {id,kind:'Correction',heading:owner+' · '+name,status:'Argued',subject:owner,
      before:entry.equation,formula:entry.printed,source:link,
      text:entry.reasons.filter(r=>r.kind==='erratum').map(r=>r.contents).join(' ')}
  }
}

function* book() {
  for(const {kind,contents,rationale} of editorial){
    if(kind==='original'){
      const [ref,basis]=contents
      const [subject,name]=lawAddress(ref)
      yield {id:'law/'+subject+'/'+name,kind:'Law',heading:title(ref),text:rationale,
        subject,formula:law(subject,name).equation,status:readingStatus[basis]}
    } else if(kind==='explains'||kind==='summary'){
      yield {id:kind+'/'+contents,kind:'Explanation',subject:contents,heading:contents,
        text:rationale,status:'Argued'}
    } else if(kind==='proposes' && contents.kind==='adjoints'){
      const [a,b]=contents.contents
      yield {id:'adjoints/'+a+'/'+b,kind:'Parallel',subject:a,heading:a+' ⊣ '+b,text:rationale,status:'Argued'}
    }
  }
  for(const r of c.lawCases) {
    const [subject,name]=lawAddress(r.law)
    yield {id:'observation/'+r.supportId,subject,kind:'Observation',status:r.result==='Counterexample'?'Checked':r.result,
      heading:r.instance+' · '+name,formula:law(subject,name).equation,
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

function* hierarchy() {
  for(const {key,ids,title,assessment,sources} of proposals.values()) {
    const ours=sources.filter(s=>!s.publication)
    const subject=ids.at(-1)
    const base=key.startsWith('class/')
    const family=base&&atlas.parallel.families[subject]
    const kind=family?'Slot':base?'Class':'Edge'
    const conditions=base?laws.get(subject)??[]:[]
    // A documented edge can have an independent type correspondence.
    // Its quotation is upstream, the computed match belongs here.
    if(ours.length || assessment[2].length) yield {id:key,kind,heading:title,status:supportLabels[assessment[0]],
      lines:[...conditions.map(l=>l.equation),...(family?family.fillers:assessment[2])],text:[...new Set(ours.map(s=>s.text))].join(' '),subject,proposal:true}
    for(const [head,level,result,role] of assessment[3]??[]) {
      const rows=c.proposalCases.filter(t=>t.key===key&&JSON.stringify(t.head)===JSON.stringify(head))
      const status={Passed:supportLabels[level],Falsified:'Refuted',SampleOnly:'Sampled',Vacuous:'Vacuous'}[result]
      yield {id:'assessment/'+key+'/'+JSON.stringify(head),kind,heading:title+' · '+rows[0].model,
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
  const heads=new Map(Object.entries(c.concepts).map(([id,x])=>[id,new Set(x.instances.map(i=>JSON.stringify(i.key)))]))
  for(const {superclass:a,subclass:b,classParent} of atlas.superclasses){
    if(!classParent||!heads.get(a).size||!Array.from(heads.get(a)).every(h=>heads.get(b).has(h)))continue
    yield {id:'heads/'+a+'/'+b,kind:'Separator',subject:b,heading:a+' → '+b,status:'Checked',
      text:'No separating public head among '+heads.get(a).size+' declarations. Matching heads can still have different constraints.'}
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
      heading,subject:members[left].class,status:'By type',formula:b.signature,
      text:p.laws.length?'Shared laws':'No shared law in the book',lines}
  }
  for(const {left,right,laws} of atlas.parallel.mixed){
    yield {id:'mixed/'+left+'/'+right,kind:'Parallel',heading:left+' · '+right,
      subject:members[left].class,status:'By type',lines:laws.map(title)}
  }
}

function* operations() {
  for(const cell of cube){
    const open=!cell.methods.length
    yield {id:'cell/'+cell.id,kind:open?'Corner':'Axis',href:'#atlas='+cell.id,
      heading:cell.className,formula:cell.signature,status:open?'Open':'By type',
      text:[cell.variance,cell.direction,cell.unitFree?'Free unit':cell.unitName].join(' · '),
      lines:[cell.unitSignature,...cell.methods]}
  }
  const signatures=new Map()
  for(const bag of bags)for(const id of bag.members)if(!bag.adapters[id])signatures.set(id,bag.signature)
  for(const [id,m] of Object.entries(members)){
    const base={subject:m.class,heading:id,formula:signatures.get(id)}
    yield {...base,id:'method/'+id,kind:'Signature',status:'By type',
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
    const variance=['Functor','Contravariant','Invariant'].filter(v=>instances.has(v)).map(v=>v==='Functor'?'Covariant':v)
    const subject=instances.keys().next().value
    yield {id:'carrier/'+key,kind:'Carrier',subject,status:'By type',
      heading:instances.get(subject)[0],text:variance.join(' · '),lines:[...instances.values()].flat()}
  }
}

let index
export function inventory(){
  return index??=Array.from([research,book,hierarchy,operations,links]).flatMap(project=>Array.from(project(),r=>{
    const row={...r,floor:floorOf(r.kind),href:r.href??orion(r.subject,r.proposal)}
    return {...row,pages:pagesOf(row)}
  }))
}
