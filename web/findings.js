// An index, not a second book. A view can group a claim with its tests,
// but it must never assign their best outcome to the claim itself.
import { catalogue as c, entries, lawAddress, lawReadings, pinLink } from './data.js'
import { proposalClaims, candidates, proposed } from './hierarchy.js'
import { prose } from './markup.js'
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
export function result(address) {
  const k=JSON.stringify(address)
  const failed=new Set(),holds=new Set()
  const rows=observed.get(k)??[]
  for(const {head,result} of rows)(result==='Counterexample'?failed:holds).add(JSON.stringify(head))
  for(const [head,,failure] of samples.get(k)??[])(failure?failed:holds).add(JSON.stringify(head))
  for(const key of failed)holds.delete(key)
  for(const trial of lawBook.shapeTrials)if(byLaw(trial.law)===k){
    const h=JSON.stringify(trial.head)
    if(!failed.has(h)&&!trial.prefixes)holds.add(h)
  }
  const {reports}=outcomes(address)
  const names=[...new Set(reports.map(r=>r.instance))]
  const byReason=Map.groupBy(rows.filter(t=>t.judgement),t=>t.judgement.label+"\n"+t.judgement.reason)
  const dispositions=Array.from(byReason.values(),ts=>
    ts[0].judgement.label+' · '+[...new Set(ts.map(t=>t.instance))].join(', ')+' — '+ts[0].judgement.reason)
  return {names,passes:holds.size,rows,dispositions,line:address.join(' · ')+' — '+prose.count(holds.size,'passing carrier')+
    (names.length?' · fails at '+names.join(', '):'')}
}

function evidence(n,r) {
  const proofs=findings.derivations[n.slug]??[]
  const experiments=n.evidence.flatMap(k=>{
    const trial=findings.experiments[k]
    if(!trial)return []
    return [trial.domain+' · '+prose.count(trial.cases,'case')+(trial.counterexample?' · counterexample '+trial.counterexample:'')]
  })
  const laws=(r.laws??[]).flatMap(address=>{
    const summary=result(address)
    if(!summary.names.length||!summary.rows.length)throw Error('Missing failure for '+address)
    return [summary.line,...summary.dispositions]
  })
  const runs=(r.trials??[]).map(key=>{
    const t=trialIndex.get(JSON.stringify(key))
    if(!t)throw Error('Missing trial '+key)
    return key.join(' · ')+' — '+(t.failure?t.difference+' · '+t.failure:prose.count(t.cases,'case','agree'))
  })
  const shapes=(r.positions??[]).flatMap(a=>lawBook.shapeTrials.filter(t=>byLaw(t.law)===JSON.stringify(a))
    .map(t=>t.domain.carrier+' · '+prose.count(t.cases,'shape',t.failure?'':'agree')+(t.failure?' · '+t.difference+' differs':'')))
  const models=r.modelsFor?c.proposalCases.filter(t=>t.key===r.modelsFor).map(t=>t.model+' · '+t.result):[]
  const checked=[...experiments,...laws,...runs,...shapes,...models]
  return {statements:n.statements?.map(({left,right})=>left+' = '+right),status:proofs.length?'Proved':checked.length||r.axes?'Checked':n.basis==='Argument'?'Argued':'Conjectured',lines:[...proofs,...checked]}
}

// Group the actual parallels along the chart axes. A method can occur
// at several coordinates, but a pair contributes at most once per axis.
function axes(){
  const pairs=bags.flatMap(b=>b.pairs)
  return Array.from(Map.groupBy(cube,t=>t.variance+' · '+t.direction),([name,cells])=>{
    const methods=new Set(cells.flatMap(cell=>cell.methods))
    const n=pairs.filter(p=>methods.has(p.left)&&methods.has(p.right)).length
    return name+' · '+cells.map(cell=>cell.className).join(', ')+' · '+prose.count(n,'parallel pair')
  })
}

function note(slug) {
  const n=notes.get(slug),r=relations[slug]??{}
  const correction=n.place.kind==='erratum'
  const context=placed('context',slug)
  const support=evidence(n,r)
  if(r.axes)support.lines.push(...axes())
  return {id:'note/'+slug,kind:correction?'ClassErratum':n.category,heading:n.headline,
    text:n.argument,example:n.example,subject:n.subject,...support,...credit(r),
    contextIds:context.map(x=>x.slug),context:[...context.map(x=>x.argument),...(r.proposal?[r.proposal]:[])],
    cites:[...new Set([...n.cites,...(r.laws??[]).map(a=>'law/'+a.join('/'))])],
    source:correction?[entries[n.subject].mod,entries[n.subject].url]:null,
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
    yield {id,kind:'Class',subject,heading:p.title,text:p.sources.map(s=>s.text).join(' '),
      ...credit(relations[subject]),status:'Checked',lines:cases.map(t=>t.model+' · '+t.result+' · '+t.domain)}
  }
  for(const {ref} of c.reports){
    const k=byLaw(ref)
    if(covered.has(k))continue
    covered.add(k)
    const address=lawAddress(ref),[subject,name]=address
    const state=outcomes(address)
    if(!state.reports.some(r=>r.status!=='Reported but not reproduced'))continue
    const {line,rows,dispositions}=result(address)
    if(!rows.some(t=>t.result==='Counterexample'))continue
    const prior=state.reports.some(r=>r.status==='Reported and reproduced')?
      lawReadings.flatMap(s=>s.entries).filter(e=>e.disposition.contents?.lawName&&byLaw(e.disposition.contents)===k)
        .map(e=>pinLink(e.pin,undefined,e.firstLine,e.passage)):[]
    yield {id:'law/'+address.join('/'),kind:'Law',subject,heading:address.join(' · '),
      formula:law(...address).equation,status:'Checked',novel:!prior.length,prior,
      text:line.slice(line.indexOf(' — ')+3),lines:dispositions,stance:'Contradicting'}
  }
  for(const n of notes.values())if(n.place.kind==='erratum')yield note(n.slug)
  for(const {id,owner,name,entry,link} of corrections()){
    yield {id,kind:'LawErratum',heading:owner+' · '+name,status:'Argued',subject:owner,novel:true,
      before:entry.equation,formula:entry.printed,source:link,
      text:entry.reasons.filter(r=>r.kind==='erratum').map(r=>r.contents).join(' ')}
  }
}

function locateRow(r){
  const erratum=r.kind.endsWith('Erratum')
  const pages=erratum?['errata']:['mondrian','bifrost']
  return {...r,pages,children:(r.children??[]).map(locateRow),universe:universe(r.subject),floor:floorOf(r.kind),
    stance:r.stance??(erratum?'Contradicting':r.novel?'Novel':'Restating'),href:orion(r.subject)}
}
export const renderInventory=()=>Array.from(findingsOnly(),locateRow)
let index
export function inventory(){
  return index??=renderInventory()
}
