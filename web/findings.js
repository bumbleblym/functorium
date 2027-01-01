// An index, not a second book. A view can group a claim with its tests,
// but it must never assign their best outcome to the claim itself.
import { catalogue as c, entries, lawAddress, lawReadings, pinLink } from './data.js'
import { modelLabel, proposalClaims, candidates, proposed } from './hierarchy.js'
import { prose, numerals, sentence, list, evidenceText } from './markup.js'
import { locate, prerequisites } from './model.js'
import findings from './frontier.json' with { type: 'json' }

const {atlas,lawBook}=c
const {members,bags,slots}=atlas.parallel
const contexts=new Map(lawBook.contexts)
const laws=new Map(c.lawSets.map(s=>[s.id,s.conditions]))
// Pin definitions to their historical names, even after a rename or removal.
export const journey={corners:findings.journey.corners,milestones:findings.journey.milestones.map(m=>({
  ...m,entities:m.reached ? Object.entries(m.entities).flatMap(([path,names])=>
    Object.entries(names).map(([name,line])=>({name,path,line}))) : m.unlocks
}))}
// The same grouping orders the climb and the key, including the
// corrections filed under the relevant level in Errata.
export const levelKinds={
  Carriers:['Observation'],
  Laws:['Law','LawClaim','LawErratum'],
  Classes:['Class','ClassErratum'],
  Edges:['Implication','Separator'],
  Parallels:['Parallel']
}
const kinds=Object.values(levelKinds)
export const floorOf=kind=>kinds.findIndex(types=>types.includes(kind))
export function orion(owner,proposal) {
  const subject=locate(owner)?owner:contexts.get(owner)
  const page=locate(subject)
  if(!page) throw Error('Unplaced finding '+owner)
  const query=new URLSearchParams({orion:page.id,selected:subject})
  if(candidates.has(subject)||proposal) query.set('layer','proposed')
  return '#'+query
}
const law=(owner,name)=>(c.concepts[owner]?.laws??laws.get(owner)).find(l=>l.name===name)
const cube=atlas.slices.find(s=>s.id==='cube').cells
const proposals=new Map(Array.from(proposalClaims(),p=>[p.key,p]))

export const isErratum=entry=>entry.reasons?.some(r=>r.kind==='erratum')
export function* corrections(){
  for(const {entries} of lawReadings) for(const entry of entries) if(isErratum(entry)){
    const [owner,name]=lawAddress(entry.disposition.contents)
    const {pin,firstLine,passage}=entry
    const link=pinLink(pin,undefined,firstLine,passage)
    yield {id:['erratum',owner,name,...pin.contents,firstLine].join('/'),owner,name,entry,link}
  }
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

// Only reviewed claims and observed refutations enter the index. Context
// remains addressable even if no card is ever made for the cited entity.
const {references,relations}=findings.review
const notes=new Map(findings.notes.map(n=>[n.slug,n]))
const placed=(kind,parent)=>findings.notes.filter(n=>n.place.kind===kind&&n.place.parent===parent)
const methodLabels=new Map(bags.flatMap(b=>b.members.filter(k=>!b.adapters[k]).map(k=>[k,b.display[k]])))
export function citation(id){
  const [kind,a,...tail]=id.split('/'), name=tail.join('/')
  const proposal=proposals.get(id)
  if(proposal)return {heading:proposal.title,href:orion(proposal.ids.at(-1),true)}
  switch(kind){
    case 'law': {
      const l=law(a,name)
      if(l)return {heading:a+' · '+name,href:orion(a),formula:l.equation}
      break
    }
    case 'note': {
      const n=notes.get(a)
      if(n)return {heading:n.headline,href:orion(n.subject),text:n.argument}
      break
    }
    case 'method':
      if(members[a])return {heading:a,href:orion(members[a].class),formula:methodLabels.get(a)}
      break
    case 'class':
    case 'explains':
      if(c.concepts[a])return {heading:a,href:orion(a)}
      break
    case 'edge':
      if(atlas.superclasses.some(e=>e.classParent&&e.superclass===a&&e.subclass===name))
        return {heading:a+' → '+name,href:orion(name)}
      break
    case 'cell': {
      const cell=cube.find(t=>t.id===a)
      if(cell)return {heading:cell.className,href:'#atlas='+a,text:journey.corners[a]?.fill}
    }
  }
  throw Error('Missing context '+id)
}

function reference(key) {
  const [title,location,anchor,mod]=references[key]
  if(location.startsWith('https://'))return [title,location]
  const {url,version}=entries[location]
  const target=new URL(url)
  if(mod)target.pathname=target.pathname.replace(/[^/]+$/,mod+'.html')
  if(anchor)target.hash=(/^[A-Z]/.test(anchor)?'t:':'v:')+anchor
  return [title+' · '+version,target.href]
}

export function credit({reproduces=[],related=[]}){
  return {novel:!reproduces.length,prior:reproduces.map(reference),related:related.map(reference)}
}

const byLaw=ref=>JSON.stringify(lawAddress(ref))
const observed=Map.groupBy(c.lawCases,t=>byLaw(t.law))
const samples=new Map(lawBook.trials.map(([ref,heads])=>[byLaw(ref),heads]))
const trials=Object.values(slots).flatMap(s=>s.trials)
const trialIndex=new Map(trials.map(t=>[JSON.stringify([t.domain.carrier,t.law.lawName,...t.methods]),t]))
const outcomes=([subject,name])=>c.lawSources[subject]?.status[name]??c.lawCredits[subject][name]
// A short name is safe only if it identifies a unique instance in the
// comparison. Keep the full heads alongside the observations.
function carriers(names){
  const heads=names.map(n=>n.split('=> ').at(-1).replace(/^\S+ /,''))
  const short=heads.map(n=>n.replace(/(?:\b[A-Z]\w*\.)+/g,'').replace(/^\((.*)\)$/,'$1'))
  return short.map((s,i)=>short.indexOf(s)===short.lastIndexOf(s)?s:names[i])
}

const linkedReadings=Map.groupBy(lawReadings.flatMap(s=>s.entries)
  .filter(e=>e.disposition.contents?.lawName),e=>byLaw(e.disposition.contents))
const byLawShape=Map.groupBy(lawBook.shapeTrials,t=>byLaw(t.law))
export function result(address) {
  const k=JSON.stringify(address)
  const failed=new Set(),holds=new Set()
  const rows=observed.get(k)??[]
  for(const {head,result} of rows)(result==='Counterexample'?failed:holds).add(JSON.stringify(head))
  for(const [head,,failure] of samples.get(k)??[])(failure?failed:holds).add(JSON.stringify(head))
  for(const key of failed)holds.delete(key)
  for(const trial of byLawShape.get(k)??[]){
    const h=JSON.stringify(trial.head)
    if(!failed.has(h)&&!trial.prefixes)holds.add(h)
  }
  const {reports}=outcomes(address)
  const names=[...new Set(reports.map(r=>r.instance))]
  const byReason=Map.groupBy(rows.filter(t=>t.judgement),t=>t.judgement.label+"\n"+t.judgement.reason)
  const dispositions=Array.from(byReason.values(),ts=>{
    const {label,reason}=ts[0].judgement
    return 'The generic test gives the verdict “'+label+'”. '+sentence(reason)+' This applies to '+list([...new Set(ts.map(t=>t.instance))])+'.'
  })
  const summary=evidenceText(holds.size,carriers(names))
  return {names,passes:holds.size,rows,dispositions,summary,
    line:'For the '+address[1]+' law of '+address[0]+', '+summary[0].toLowerCase()+summary.slice(1)}
}

function modelTest(t) {
  const observation=t.result==='Counterexample'?'differs':t.result==='Vacuous'?'cannot distinguish the sides':'agrees'
  return {text:'The '+(t.role==='Contrast'?'contrast':'witness')+' '+modelLabel(t.model)+' '+observation+' on the tested domain.',domain:t.domain,code:t.code}
}

function evidence(n,r) {
  const proofs=findings.derivations[n.slug]??[]
  const experiments=n.evidence.flatMap(k=>{
    const trial=findings.experiments[k]
    if(!trial)return []
    const description=trial.counterexample?'The check found a counterexample':'The check found no difference'
    return [{text:description+' in '+prose.count(trial.cases,'case')+'.',domain:trial.domain,code:trial.counterexample}]
  })
  const laws=(r.laws??[]).flatMap(address=>{
    const summary=result(address)
    if(!summary.names.length||!summary.rows.length)throw Error('Missing failure for '+address)
    return [summary.line,...summary.dispositions].map(text=>({text}))
  })
  const runs=(r.trials??[]).map(key=>{
    const t=trialIndex.get(JSON.stringify(key))
    if(!t)throw Error('Missing trial '+key)
    const [carrier,name,...methods]=key
    const test='Testing '+name+' with '+list(methods)+' on '+carrier
    return {text:t.failure?test+' revealed a difference in '+t.difference+'.':
      test+' gave matching results in '+prose.count(t.cases,'case')+'.',code:t.failure}
  })
  const shapes=(r.positions??[]).flatMap(a=>(byLawShape.get(JSON.stringify(a))??[])
    .map(t=>({text:'On '+t.domain.carrier+', testing '+prose.count(t.cases,'shape')+
      (t.failure?' revealed a difference in '+t.difference:' gave matching results')+'.'})))
  const models=r.modelsFor?c.proposalCases.filter(t=>t.key===r.modelsFor).map(modelTest):[]
  const checks=[...experiments,...laws,...runs,...shapes,...models]
  const status=proofs.length?'Proved':checks.length||r.axes?'Checked':n.basis==='Argument'?'Argued':'Conjectured'
  return {statements:n.statements?.map(({left,right})=>left+' = '+right),status,checks,proofs}
}

// Group the actual parallels along the chart axes. A pair counts at most
// once per axis, even when a method occurs at several coordinates.
function axes(){
  const pairs=bags.flatMap(b=>b.pairs)
  return {headers:['Mapping','Direction','Classes','Parallel pairs'],
    rows:Array.from(Map.groupBy(cube,t=>JSON.stringify([t.variance,t.direction])),([key,cells])=>{
      const methods=new Set(cells.flatMap(cell=>cell.methods))
      const n=pairs.filter(p=>methods.has(p.left)&&methods.has(p.right)).length
      return [...JSON.parse(key),cells.map(cell=>cell.className).join(', '),String(n)]
    })}
}

function reviewFields(r) {
  const {known,contribution,definitions=[],equations=[],sketch,table}=r
  return {known,contribution,definitions,equations,sketch,table:r.axes?axes():table,...credit(r)}
}

function note(slug) {
  const n=notes.get(slug),r=relations[slug]??{}
  const correction=n.place.kind==='erratum'
  const context=placed('context',slug)
  const source=entries[n.subject]
  return {id:'note/'+slug,kind:correction?'ClassErratum':n.category,heading:n.headline,
    text:n.argument,example:n.example,subject:n.subject,...evidence(n,r),...reviewFields(r),
    contextIds:context.map(x=>x.slug),context:[...context.map(x=>x.argument),...(r.proposal?[r.proposal]:[])],
    cites:[...new Set([...n.cites,...(r.laws??[]).map(a=>'law/'+a.join('/'))])],
    source:correction?[source.mod+' · '+source.version,source.url]:null,
    before:correction?c.lawSources[n.subject].notes.join(' '):null}
}

function* findingsOnly(){
  const covered=new Set()
  for(const {slug:headline} of placed('headline')){
    const children=placed('child',headline).map(n=>n.slug)
    const row=note(headline)
    for(const id of [headline,...children])for(const address of relations[id]?.laws??[])covered.add(JSON.stringify(address))
    yield {...row,children:children.map(note)}
  }
  for(const [subject,relation] of Object.entries(relations))if(relation.model) {
    const id='class/'+subject
    const p=proposals.get(id)
    const cases=c.proposalCases.filter(t=>t.key===id)
    if(!cases.length)throw Error('Missing model for '+subject)
    yield {id,kind:'Class',subject,heading:relation.heading,
      text:relation.lead,context:p.sources.map(s=>s.text),
      ...reviewFields(relation),status:'Checked',checks:cases.map(modelTest)}
  }
  for(const {ref} of c.reports){
    const k=byLaw(ref)
    if(covered.has(k))continue
    covered.add(k)
    const address=lawAddress(ref),[subject,name]=address
    const state=outcomes(address)
    if(!state.reports.some(r=>r.status!=='Reported but not reproduced'))continue
    const {rows,summary,dispositions}=result(address)
    const examples=rows.filter(t=>t.result==='Counterexample')
    if(!examples.length)continue
    const readings=(linkedReadings.get(k)??[]).map(e=>pinLink(e.pin,undefined,e.firstLine,e.passage))
    const prior=state.reports.some(r=>r.status==='Reported and reproduced')?readings:[]
    const review=findings.review.counterexamples[address.join('/')]
    if(!review)throw Error('Missing finding introduction for '+address)
    yield {id:'law/'+address.join('/'),kind:'Law',subject,...review,
      formula:law(...address).equation,status:'Checked',novel:!prior.length,prior,related:prior.length?[]:readings.length||!entries[subject]?readings:
        [[entries[subject].mod+' '+entries[subject].version,entries[subject].url]],
      text:review.lead,contribution:summary,stance:'Contradicting',lawName:name,
      checks:dispositions.map(text=>({text:text.replace('calls fail _ = mzero a popular definition','describes returning mzero from fail as a popular definition')})),examples}
  }
  for(const n of notes.values())if(n.place.kind==='erratum')yield note(n.slug)
  for(const {id,owner,name,entry,link} of corrections()){
    const heading=findings.review.repairs[owner+'/'+name]
    if(!heading)throw Error('Missing correction for '+owner+'/'+name)
    yield {id,kind:'LawErratum',heading,status:'Argued',subject:owner,novel:true,lawName:name,
      before:entry.equation,formula:entry.printed,source:link,sourceRef:entry.sourceRef,
      known:'The '+owner+' documentation states the original law.',
      contribution:'Functorium proposes a correction to the '+owner+' documentation.',
      text:entry.reasons.filter(r=>r.kind==='erratum').map(r=>numerals(r.contents)).join(' ')}
  }
}

// The same law can be stated, qualified and challenged at different
// passages. Keep those judgements separate even when their words agree.
const lawId = ref => 'law/'+lawAddress(ref).join('/')
const origins = new Map()
const passageIndex = new Map()
function cite(key,sourceRef) {
  if(!origins.has(key))origins.set(key,[])
  origins.get(key).push(sourceRef)
}
for(const {entries} of lawReadings)for(const entry of entries){
  const {sourceRef,disposition:{kind,contents}}=entry
  passageIndex.set(sourceRef[0],entry)
  if(kind==='written')cite(lawId(contents),sourceRef)
  if(kind==='explains')cite('explains/'+contents,sourceRef)
}
for(const row of lawBook.statements){
  const {conclusions,sourceRef}=row
  passageIndex.set(sourceRef[0],row)
  for(const {kind,contents} of conclusions){
    if(kind==='original'||kind==='judges')cite(lawId(contents[0]),sourceRef)
    if(kind==='supports')cite(lawId(contents[1]),sourceRef)
    if(kind==='explains')cite('explains/'+contents,sourceRef)
    if(kind==='models')cite(contents[0],sourceRef)
    if(kind==='proposes'&&contents.kind==='usesWitness')cite(contents.contents[0],sourceRef)
  }
}
for(const [key,p] of proposals)for(const {sourceRef} of p.sources)cite(key,sourceRef)

export function findingPassage([address,revision]){
  const source=passageIndex.get(address)
  if(!source||source.sourceRef[1]!==revision)throw Error('Unknown finding judgement '+address)
  return source
}

function trace(r){
  const byAddress=new Map()
  function add(ref){
    findingPassage(ref)
    byAddress.set(ref[0],ref)
  }
  if(r.sourceRef)add(r.sourceRef)
  const note=r.id.startsWith('note/')&&notes.get(r.id.slice('note/'.length))
  const relation=note&&relations[note.slug]
  const related=[...(r.cites??[]),...(r.contextIds??[]).flatMap(s=>notes.get(s).cites)]
  if(relation?.modelsFor)related.push(relation.modelsFor)
  for(const address of relation?.positions??[])related.push('law/'+address.join('/'))
  for(const key of relation?.trials??[])related.push(lawId(trialIndex.get(JSON.stringify(key)).law))
  for(const key of [r.id,...related])for(const ref of origins.get(key)??[])add(ref)
  if(!byAddress.size)throw Error('No judgement for '+r.id)
  return [...byAddress.values()]
}

function locateRow(r){
  const erratum=r.kind.endsWith('Erratum')
  const pages=erratum?['errata']:['mondrian','bifrost']
  const lines=[...r.proofs??[],...(r.checks??[]).map(t=>[t.text,t.domain,t.code].filter(Boolean).join(' '))]
  return {...r,sourceRefs:trace(r),lines,pages,children:(r.children??[]).map(locateRow),universe:universe(r.subject),floor:floorOf(r.kind),
    stance:r.stance??(erratum?'Contradicting':r.novel?'Novel':'Restating'),href:orion(r.subject)}
}
export const renderInventory=()=>Array.from(findingsOnly(),locateRow)
let index
export function inventory(){
  return index??=renderInventory()
}
