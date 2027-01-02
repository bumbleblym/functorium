import publishedWire from '../dist/catalogue.json' with { type: 'json' }
import { anchoredCatalogue } from '../dist/identities.js'
const wire = anchoredCatalogue(publishedWire)
import findings from '../dist/frontier.json' with { type: 'json' }
import {glide,nearestStop} from '../dist/transit.js'
// Build the expected keys from the catalogue relations, without the
// page generators or their membership and status predicates.
import assert from 'node:assert/strict'
import {catalogue as c, lawAddress, lawReadings} from '../dist/data.js'
import {findingFacts} from '../dist/facts.js'
import {inventory,renderInventory,findingPassage,citation,journey,credit,result,levelKinds} from '../dist/findings.js'
import {course,dock,bearing,allocateModules,allocate,world,road as starMap,duration,ease,sky,planet,navigate,starField,trailPath} from '../dist/stations.js'
import { journeyAssets } from '../build.mjs'
import reservedModules from '../web/modules.json' with { type: 'json' }
import reservedPlanets from '../web/planets.json' with { type: 'json' }
import modules from '../dist/modules.json' with { type: 'json' }
import issued from '../dist/planets.json' with { type: 'json' }
import {novel,upstream,road,publishedDesigns} from './reviewed.mjs'
import {readRoute, writeRoute} from '../dist/model.js'
import {review} from './citations.mjs'
import {guideArticle} from '../dist/articles.js'
import {proposalDetails} from '../dist/hierarchy.js'
import {esc,shapeRow,trialDomain} from '../dist/markup.js'

// Construct the real date formatter west of UTC, including on a UTC runner.
// The local rendering of an ISO midnight must be a different calendar day.
const zone=process.env.TZ
process.env.TZ='America/Los_Angeles'
const {atPad,sourcePassages,launchSummary,readingLinks,card,itinerary,matches,levelHeader,milestone,landing,moduleGuide,floors,statuses,kindLabel}=await import('../dist/elevator.js')
// Firefox may report either side of the rounded scroll range at launch.
// A partly ascended reader must still travel from its current position.
assert(atPad(59402.1171875,59402))
assert(atPad(51544.6484375,51545))
assert(!atPad(59400,59402))
const {reading,stop,text,features,designs}=await import('./review.mjs')
assert(new Date(journey.milestones[0].date).getTimezoneOffset()>0)

const domains=c.lawBook.shapeTrials.map(t=>text(shapeRow(t)))
const slots=Object.values(c.atlas.parallel.slots).flatMap(s=>s.trials.map(t=>trialDomain(t.domain)))
for(const labels of [domains,slots]){
  assert(labels.some(row=>/the test covers 1 shape\b/.test(row)))
  assert(labels.some(row=>/the test covers all 2 shapes\b/.test(row)))
}

// Inspect the actual Orion paragraphs as well as the domain formatter.
// Keeping elements separate avoids joining a date or a code sample to a
// noun at the start of the next block.
for(const [id,slot] of Object.entries(c.atlas.parallel.slots)){
  const html=proposalDetails(id,()=>'')
  const paragraphs=new Set(Array.from(html.matchAll(/<(p|small)>(.*?)<\/\1>/gs),m=>text(m[2])))
  for(const t of slot.trials)assert(paragraphs.has(trialDomain(t.domain)))
  for(const t of slot.agreements)assert(paragraphs.has(t.domain),t.domain)
}

const expected=new Set(),errata=new Set(),roadmap=new Set()
const kinds=Object.values(levelKinds).flat()
assert.equal(new Set(kinds).size,kinds.length,'Finding kind on two levels')
assert.deepEqual(floors,Object.keys(levelKinds))
const {atlas,lawBook,concepts}=c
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
  const key='note/'+note.slug
  for(const k of note.cites)assert(citation(k).href)
  if(note.category==='Correction'){errata.add(key);expected.add(key)}
  if(['Question','Conjecture','Sketch','Proposal'].includes(note.basis))roadmap.add(key)
}
for(const {entries} of lawReadings)for(const claim of entries) {
  if(claim.reasons?.find(r=>r.kind==='erratum')){
    const key=['erratum',...lawAddress(claim.disposition.contents),...claim.pin.contents,claim.firstLine].join('/')
    errata.add(key)
    expected.add(key)
  }
}
const {relations,references}=findings.review
const byNote=new Map(findings.notes.map(n=>[n.slug,n]))
const children=new Map()
function account(notes,records){
  const actual=records.flatMap(r=>[r,...r.children].flatMap(n=>{
    if(!n.id.startsWith('note/'))return []
    const place=n!==r?'child':errata.has(n.id)?'erratum':'headline'
    return [[n.id.slice(5),place,n===r?null:r.id.slice(5)],
      ...n.contextIds.map(k=>{
        assert(n.context.includes(byNote.get(k).argument))
        return [k,'context',n.id.slice(5)]
      })]
  }))
  const wanted=[]
  for(const n of notes){
    const {kind,parent,reason}=n.place
    if(kind==='excluded')assert(reason.trim()&&!parent)
    else{
      assert(['headline','child','context','erratum'].includes(kind))
      if(['child','context'].includes(kind))assert.equal(byNote.get(parent)?.place.kind,'headline')
      else assert(!parent)
      assert.equal(kind==='erratum',n.category==='Correction')
      wanted.push([n.slug,kind,parent??null])
    }
  }
  assert.deepEqual(actual.sort(),wanted.sort())
}
for(const n of byNote.values()){
  const {kind,parent}=n.place
  if(kind==='headline')expected.add('note/'+n.slug)
  if(kind==='child'){
    const root='note/'+parent
    if(!children.has(root))children.set(root,[])
    children.get(root).push('note/'+n.slug)
  }
  if(['child','headline'].includes(kind))assert(!['Proposal','Question','Withdrawn','Criterion'].includes(n.basis))
}
for(const [id,r] of Object.entries(relations)){
  if(r.model)expected.add('class/'+id)
  else {
    assert(byNote.has(id),id)
    if (r.laws||r.modelsFor||r.trials||r.axes||r.positions)assert(['child','headline'].includes(byNote.get(id).place.kind))
    assert(r.known && r.contribution,id)
  }
  for(const ref of [...r.related??[],...r.reproduces??[]])assert(references[ref])
}
assert.deepEqual(new Set(Object.values(relations).flatMap(r=>[...r.related??[],...r.reproduces??[]])),new Set(Object.keys(references)))
const cited=Object.values(relations).flatMap(r=>r.laws??[]).map(a=>a.join('/'))
for(const {ref,status} of c.reports) {
  const key=lawAddress(ref).join('/')
  if(status!=='Reported but not reproduced'&&!cited.includes(key))expected.add('law/'+key)
}
const rows=inventory()
// Walk the publication, independently of the projection through law
// cards. A valid address for another law is still a broken citation.
{
  const {readings,propositions}=wire.lawBook.facts
  const sources=new Map()
  function index(x){
    if(!x||typeof x!=='object')return
    if(x.sourceRef)sources.set(x.sourceRef[0],x)
    else Object.values(x).forEach(index)
  }
  index(readings)
  const log=readings.find(r=>r.functorium).functorium
  const superseded=new Set(log.map(s=>s.supersedes))
  const claims=new Map()
  for(const {proposition:{kind,contents},attributions} of propositions){
    const id=kind==='lawAt'?'law/'+lawAddress(contents[0]).join('/'):
      kind==='modelAt'?contents[0]:contents.kind==='introduce'?'class/'+contents.contents[0]:undefined
    if(!id)continue
    if(!claims.has(id))claims.set(id,new Set())
    for(const [a] of attributions)if(!superseded.has(a))claims.get(id).add(a)
  }
  function trace(r){
    const refs=new Map(r.sourceRefs)
    assert(refs.size && refs.size===r.sourceRefs.length,r.id)
    for(const [a,n] of refs){
      const source=sources.get(a)
      assert.equal(source.sourceRef[1],n)
      const p=findingPassage([a,n])
      assert.equal(p.passage??p.rationale,source.quotationTextAt)
    }
    for(const key of [r.id,...r.cites??[]])
      for(const a of claims.get(key)??[])assert(refs.has(a),'Missing judgement for '+key+' at '+r.id)
    if(r.kind==='LawErratum')assert(refs.size===1&&propositions.some(({proposition:p,attributions})=>
      p.kind==='lawAt'&&lawAddress(p.contents[0]).join('/')===r.subject+'/'+r.lawName&&
      attributions.some(([a,{review}])=>refs.has(a)&&review?.raw===r.before&&review.reasons.some(x=>x.kind==='erratum'))),r.id)
  }
  for(const r of rows){
    const html=sourcePassages(r)
    for(const child of [r,...r.children]){
      trace(child)
      for(const [a] of child.sourceRefs)assert(html.includes(esc(sources.get(a).quotationTextAt)))
    }
  }
  const sample=rows.find(r=>r.id.startsWith('law/'))
  const [a,n]=sample.sourceRefs[0]
  assert.throws(()=>findingPassage([a,n+1]),/Unknown finding judgement/)
  const foreign=rows.flatMap(r=>r.sourceRefs).find(([id])=>!new Map(sample.sourceRefs).has(id))
  assert.throws(()=>trace({...sample,sourceRefs:[foreign]}),/Missing judgement/)
  // The notes are the source of the research inventory. A placement
  // routes readers to a note, but cannot decide whether it has evidence.
  const {research,carriers,models}=findingFacts({...c,findings})
  const byId=new Map(research.map(f=>[f.id,f]))
  for(const note of findings.notes){
    const fact=byId.get('note/'+note.slug)
    assert(fact,note.slug+' dropped with placement '+note.place.kind)
    trace({...fact,cites:note.cites})
  }
  assert.deepEqual(new Set(byId.keys()),new Set([
    ...findings.notes.map(n=>'note/'+n.slug),...rows.flatMap(r=>[r,...r.children].map(t=>t.id))]))
  for(const r of rows.flatMap(r=>[r,...r.children])){
    const fact=byId.get(r.id)
    assert.equal(fact.status,r.status)
    assert.deepEqual(fact.sourceRefs,r.sourceRefs)
  }
  const unplaced=findings.notes.find(n=>n.place.kind==='excluded')
  const lost=structuredClone(findings)
  lost.notes.find(n=>n.slug===unplaced.slug).cites=[]
  assert.throws(()=>findingFacts({...c,findings:lost}),/No judgement for/)

  // Every scoped verdict needs the judgements for that head. Another
  // head of the very same law or proposal is not an interchangeable link.
  function scoped(facts,expected) {
    assert.deepEqual(facts.map(t=>t.id).sort(),expected.sort())
    for(const t of facts) {
      const refs=new Map(t.sourceRefs)
      assert(refs.size)
      for(const [a,n] of refs)assert.equal(sources.get(a).sourceRef[1],n)
    }
  }
  scoped(carriers,c.lawAssessment.flatMap(([law,,,,hs])=>hs.map(([head])=>[law,head])))
  scoped(models,Object.entries(c.hierarchy.projection.assessments).flatMap(([id,row])=>row[3].map(([head])=>[id,head])))
  const id=JSON.stringify
  function checkHeads(facts){
    const at=new Map(facts.map(t=>[id(t.id),new Map(t.sourceRefs)]))
    for(const {proposition:{contents:[law,extent]},attributions} of propositions.filter(p=>p.proposition.kind==='lawAt')){
      if(extent.kind!=='heads')continue
      for(const head of extent.contents) for(const [a] of attributions) {
        const row=at.get(id([law,head]))
        if(row&&!superseded.has(a))assert(row.has(a),'Missing carrier judgement '+a)
      }
    }
  }
  checkHeads(carriers)
  assert.throws(()=>checkHeads(carriers.map(t=>({...t,sourceRefs:[]}))),/Missing carrier judgement/)
  function checkModels(rows){
    for(const t of c.proposalCases){
      const row=rows.find(r=>id(r.id)===id([t.key,t.head]))
      const wanted=t.supportId
      const found=propositions.some(({proposition:p,attributions})=>p.kind==='modelAt'&&p.contents[0]===t.key&&
        attributions.some(([a,{witness}])=>witness===wanted&&new Map(row.sourceRefs).has(a)))
      assert(found,'Missing model judgement '+id(row.id))
    }
  }
  checkModels(models)
  assert.throws(()=>checkModels(models.map(t=>({...t,sourceRefs:[]}))),/Missing model judgement/)

}

account(findings.notes,rows)
const find=id=>rows.find(r=>r.id===id)
assert(credit({related:['brown']}).novel)
assert(!credit({related:['brown'],reproduces:['howie']}).novel)
assert.throws(()=>credit({reproduces:['unpublished']}))
assert.equal(find('note/coherence').lines.filter(l=>/Duplication.*NonEmpty.*Tree/.test(l)).length,1)
assert(find('note/coherence').lines.some(l=>l.includes('StoreT')))
assert(find('note/ownership').lines.some(l=>/exception.*ErrorCall/.test(l)))
assert(find('note/cofree-point').lines.some(l=>/Nothing/.test(l)))
const point=find('note/crosswalk-independent').children.find(n=>n.id==='note/crosswalk-just')
assert(point.example.includes('Compose [Nothing, Just ()]') && point.example.includes('Compose [Nothing, Just True]'))
assert(point.text.includes('limits the proposed identity'))
function checkWalk(key,cases,differs){
  const t=findings.experiments[key]
  assert.equal(t.cases,cases,key)
  assert.equal(Boolean(t.counterexample),differs,key)
  assert(point.lines.some(x=>x.includes(t.domain)),key)
}
// Each of three keys can be absent, False or True before nesting.
const assignments=3**3
checkWalk('keyed-identity',assignments,false)
for(const [effect,outputs] of [['maybe',3],['list',1+2+4],['map',3**2]]){
  checkWalk('keyed-empty-'+effect,assignments,false)
  checkWalk('keyed-mapping-'+effect,assignments*outputs**2,false)
}
for(const [carrier,rows,populated] of [['',40,15],['-lists',400,259],['-seq',40,15],['-keyed',4**3,3**3]]){
  checkWalk('compose-stock'+carrier,rows,true)
  checkWalk('compose-padded'+carrier,rows,false)
  for(const [effect,actions] of [['',9],['-list',49],['-map',81]]){
    checkWalk('compose-laws'+carrier+effect,rows*actions,false)
    checkWalk('compose-agree'+carrier+effect,populated*actions,false)
  }
}
for(const effect of ['list','map']){
  checkWalk('compose-columns-'+effect,1,false)
  checkWalk('compose-difference-'+effect,1,true)
  checkWalk('compose-columns-keyed-'+effect,1,false)
  checkWalk('compose-difference-keyed-'+effect,1,true)
  const pair=findings.experiments['compose-difference-keyed-'+effect].counterexample
  for(const rows of ["fromList [('c',Just True)]","fromList [('a',Nothing),('c',Just True)]"]){
    assert(pair.includes(rows),effect)
    assert(point.example.includes(rows))
  }
}
assert(point.lines.some(x=>x.includes('Compose NonEmpty NonEmpty')))
assert(point.equations.includes('crosswalk1 Just ≡ Just')&&point.lines.some(x=>x.includes('difference in shape')))
assert(!find('note/shape-only')&&find('note/old-zip').children.some(c=>c.id==='note/shape-only'))
assert.match(find('note/square-zero').example,/data Jet[\s\S]*liftA2 \(,\)/)
assert([...Object.values(findings.derivations)].every(ps=>ps.some(s=>s.includes('∀'))))
assert(rows.flatMap(r=>[r,...r.children]).find(r=>r.id==='note/opposite').lines.some(s=>s==='∀ x. aa = a, ae = a, (ab = ac ⇒ b = c) ⇒ x = e'))
assert(!find('note/io-units')&&!find('note/rediscovery'))
assert(!find('note/monad-zip-edge')&&!find('note/unzip-edge'))
assert(!find('note/left-regular'))
assert(find('note/position-band').children.some(c=>c.id==='note/left-regular'))
const axes=find('note/cube').table
const cells=atlas.slices.find(s=>s.id==='cube').cells
assert.deepEqual(axes.rows.flatMap(([, ,classes])=>classes.split(', ')).sort(),cells.map(t=>t.className).sort())
for(const [mapping,direction,classes,total] of axes.rows){
  const group=cells.filter(t=>classes.split(', ').includes(t.className))
  assert(group.every(t=>t.variance===mapping&&t.direction===direction))
  const methods=group.flatMap(t=>t.methods)
  assert.equal(+total,a.bags.flatMap(b=>b.pairs).filter(p=>[p.left,p.right].every(k=>methods.includes(k))).length)
}

// Inspect the published articles, including folded consequences. A count of
// rows alone would miss a reversed comparison or a missing explanation.
const all=rows.flatMap(row=>[row,...row.children])
const indexById=new Map(rows.map(row=>[row.id,row]))
// A predicate is a minimum structural check. The editorial review still
// compares the meaning with the previous title, including open questions
// outside the current set of independent cards.
function checkTitle(title){
  assert(!/[.!?]\s/.test(title),'multiple sentences in title: '+title)
  const predicate=/\b(?:can|cannot|must|is|are|has|have|needs?|does|forces?|depends|fails?|reconstruct|preserves?|requires?|counts?|locate|reduce|gives?|fixes|comes|implies|makes|recovers|exchanges|restores|admit|holds|reverses|belongs|share|loses|orders?|realises|reuses|forms|imply|turns|defines|enumerates|returns|samples|satisfies|absorbs|take|separate|throws|distributes|keeps|adds|exposes|state|contributes|changes|uses|acts|transposes|distinguishes|delegates|determines|suggests|obey)\b/
  assert(/^(?:Can|Do|Does|Is|Are|How|What|When|Where|Why|Should|Which) .+\?$/.test(title) ||
    predicate.test(title) && !title.endsWith('?'),'topic title: '+title)
}
assert.throws(()=>checkTitle('Alignment keeps both values. Does choice keep both?'),/title/)
assert.throws(()=>checkTitle('Align keeps both. Choice keeps one.'),/title/)
for(const n of findings.notes)checkTitle(n.headline)
assert.match(byNote.get('const-day').headline,/^Do the Day semigroups obtained by keeping the first input reduce to projection choices\?$/)
assert.match(byNote.get('leech').headline,/Leech.*biased union.*commut.*changing the labels\?$/)
assert.match(byNote.get('monadzip-assoc').headline,/^Should MonadZip require associativity of mzip\?$/)
assert.match(byNote.get('crosswalk-composition').headline,/naturality and composition.*Crosswalk/)
for(const phrase of ['force idempotence','imply regularity','Commutativity','oplax closure'])
  assert(findings.notes.some(n=>n.headline.includes(phrase)),phrase)
function checkDomain(s){
  assert.match(s,/^(?:The|[A-Z].*, the|For .+ the) test [a-z].*[.!?]$/,'incomplete evidence label')
  assert.doesNotMatch(s,/overlay|the point\b| · /i)
}
function checkEvidence(catalogue){
  for(const {domain} of Object.values(findings.experiments))checkDomain(domain)
  for(const {domain} of catalogue.proposalCases)checkDomain(domain)
  for(const slot of catalogue.slots.values())
    for(const {domain} of slot.results.values())checkDomain(domain)
  for(const {agreements,trials} of Object.values(catalogue.atlas.parallel.slots)){
    for(const {domain} of agreements)checkDomain(domain)
    for(const {domain} of trials)checkDomain(trialDomain(domain))
  }
  for(const {domain} of catalogue.lawBook.shapeTrials)checkDomain(trialDomain(domain))
  for(const {scope,input,domain} of catalogue.lawCases){
    if(scope.kind==='exhaustive')checkDomain(input)
    if(scope.kind==='genericProbe')assert.match(domain,/^For .+, each pair gives .+[.]$/)
  }
}
checkEvidence(c)
assert.throws(()=>checkEvidence({...c,proposalCases:[{...c.proposalCases[0],domain:'All Boolean lists up to length 2'}]}),/incomplete evidence/)
assert.throws(()=>checkDomain('All triples of Boolean lists of length 0–3, right overlay'),/incomplete evidence/)
// Render the authored sentence without adding another prefix. A reused law
// sample must keep its original bindings in a separate code block.
for(const [id,models] of Map.groupBy(c.proposalCases,t=>t.key.split('/').at(-1))){
  const html=proposalDetails(id,()=>'')
  for(const t of models){
    const label='<small>'+esc(t.domain)+'</small>'
    assert(html.includes(label),t.key+' '+t.domain)
  }
}
for(const {contents} of lawBook.statements.flatMap(s=>s.conclusions)){
  if(contents.kind!=='usesWitness')continue
  const [key,id]=contents.contents
  const sample=c.lawCases.find(t=>t.supportId===id)
  if(sample.scope.kind!=='sampled')continue
  const html=proposalDetails(key.split('/').at(-1),()=>'')
  assert(html.includes('<pre>'+esc(sample.input)+'</pre>'),id)
}
function checkCard(row,html){
  const body=html.split('<details class="consequence"')[0]
  const at=s=>body.indexOf(s)
  assert(row.heading&&row.text&&row.contribution&&row.known,row.id)
  assert(at('<h2>')>=0 && at('<h2>')<at('<p>') && at('<p>')<at('class="contribution"'),row.id+' lead')
  assert(at('class="prior"')>at('class="meaning"')&&at('class="meaning"')>at('class="contribution"'),row.id+' credit')
  checkTitle(text(body.match(/<h2>(.*?)<\/h2>/s)[1]))
  assert.match(body,/<p class="contribution"><b>New<\/b> /,row.id+' new')
  const known=body.match(/<div class="prior"><b>Known<\/b> (.*?)<\/div>/s)?.[1]??''
  assert.match(known,/<span class="sources"><a [^>]*href="[^"]+"/,row.id+' sources')
  for(const [,url] of [...row.prior??[],...row.related??[],...row.source?[row.source]:[]])
    assert(known.includes('href="'+esc(url)+'"'),row.id+' unlinked source')
  if(row.status==='Argued')assert.match(body,/neither been checked nor proved/)
  if(row.table){
    assert(at('<table>')>at('class="contribution"')&&at('</table>')<at('class="prior"'),'missing table')
    assert.equal((body.match(/scope="row"/g)??[]).length,row.table.rows.length)
    if(row.definitions.length)assert(at('<dl>')>at('</table>'))
  }
  for(const t of row.checks??[])if(t.domain)assert(text(body.replaceAll(/<\/?(?:strong|code)\b[^>]*>/g,'')).includes(t.domain),row.id+' evidence')
  if(row.proofs?.length||row.sketch)assert(body.includes('<details class="proof">'),'unfolded proof')
  if(row.example)assert(body.includes('<pre class="example">'+esc(row.example)+'</pre>'),'lost example')
  for(const d of row.definitions??[])assert(d.meaning&&d.example&&body.includes(esc(d.example)),row.id+' definition')
  if(row.formula)assert(body.includes('<pre class="statement">'+esc(row.formula)+'</pre>'))
}
function standalone(r){return card({...r,children:[]},r.pages.at(-1),indexById)}
for(const r of all)checkCard(r,standalone(r))
const orders=all.find(r=>r.id==='note/divisibility')
assert.deepEqual(orders.table.rows,[
  ['Extension (≤)','zip, minimum 4','union, maximum 6'],
  ['Divisibility (∣)','sample, gcd 2','cycle, lcm 12']
])
assert.match(orders.text,/appending.*incomparable/)
assert.match(orders.known,/textbook/)
assert.match(orders.contribution,/list operations/)
for(const term of ['cycle','sample'])assert(orders.definitions.find(d=>d.term===term).example.startsWith(term+' '))
for(const [pattern,wrong,why] of [[/<h2>.*?<\/h2>/s,'<h2>List pairing</h2>',/topic title/],
    ['<b>New</b>','<b>Here</b>',/new/],['<span class="sources">','</div><span class="sources">',/sources/]])
  assert.throws(()=>checkCard(orders,standalone(orders).replace(pattern,wrong)),why)
for(const [marker,why] of [['<table>','missing table'],['class="contribution"','lead'],['class="example"','lost example'],['class="sources"','sources']])
  assert.throws(()=>checkCard(orders,standalone(orders).replaceAll(marker,'')),new RegExp(why))
const proof=all.find(r=>r.proofs?.length)
assert.throws(()=>checkCard(proof,standalone(proof).replace('class="proof"','class="proof" open')),/unfolded proof/)
for(const {ref} of c.reports){
  const address=lawAddress(ref),summary=result(address)
  const key=JSON.stringify(address)
  const attempts=c.lawCases.filter(t=>JSON.stringify(lawAddress(t.law))===key)
  for(const t of attempts.filter(t=>t.scope.kind==='genericProbe')){
    const {label,reason}=t.judgement
    assert(summary.dispositions.some(s=>s.includes(label)&&s.includes(t.instance)&&s.includes(reason)))
  }
  const heads=lawBook.trials.find(([r])=>JSON.stringify(lawAddress(r))===key)?.[1]??[]
  const failed=new Set(attempts.filter(t=>t.outcome==='Differs').map(t=>JSON.stringify(t.head)))
  const generic=lawBook.shapeTrials.filter(t=>JSON.stringify(lawAddress(t.law))===key&&!t.prefixes)
  const tried=new Set([...generic.map(t=>JSON.stringify(t.head)),...heads.map(([k])=>JSON.stringify(k)),...attempts.map(t=>JSON.stringify(t.head))])
  assert.equal(summary.passes,tried.size-failed.size)
  for(const t of attempts.filter(t=>t.outcome==='Differs'))assert(summary.names.includes(t.instance))
}
// Context is still complete and independently inspectable, even though
// these facts no longer get cards.
for(const [id,count] of Object.entries(findings.headComparisons)){
  const [,p,b]=id.split('/')
  const heads=k=>concepts[k].instances.map(i=>JSON.stringify(i.key))
  assert.equal(count,new Set(heads(p)).size)
  assert(heads(p).every(k=>heads(b).includes(k)))
}
for(const b of a.bags)for(const k of b.members)if(!b.adapters[k])assert.equal(citation('method/'+k).formula,b.display[k])
for(const cell of atlas.slices.find(s=>s.id==='cube').cells)if(!cell.methods.length)roadmap.add('cell/'+cell.id)
roadmap.add('note/ownership')
function checkMeta(row,html){
  const summary=html.match(/<div class="findingMeta">(.*?)<\/div>/s)
  assert(summary,'Missing finding metadata')
  assert.equal(text(summary[1]),'L'+row.floor+' '+kindLabel(row.kind)+' '+row.status,'Mislabelled finding')
}
function audit(records){
  const actual=new Map(records.map(r=>[r.id,r]))
  assert.equal(records.length,actual.size,'Duplicate finding')
  for(const id of expected)assert(actual.has(id),'Missing finding '+id)
  for(const r of records) {
    assert(expected.has(r.id),'Invented finding '+r.id)
    assert(r.heading)
    assert.deepEqual(r.pages,errata.has(r.id)?['errata']:['mondrian','bifrost'])
    assert.equal(r.novel,!r.prior?.length)
    assert(r.universe&&typeof r.novel==='boolean')
    assert.deepEqual(r.children.map(n=>n.id),children.get(r.id)??[])
    if(errata.has(r.id))assert(r.before && r.source[1].startsWith('https://') && (r.formula||r.text))
    for(const n of [r,...r.children]){
      if(n===r)assert(levelKinds[floors[n.floor]]?.includes(n.kind),'Wrong floor '+n.id)
      assert(statuses.includes(n.status),'No status filter for '+n.id)
      for(const [title,url] of [...n.prior??[],...n.related??[]]){
        assert(title&&new URL(url).protocol==='https:')
        assert(card(r,r.pages[0],actual).includes(esc(url)))
      }
      const source=byNote.get(n.id.slice(5))
      if(source){
        const facts=relations[source.slug]??{}
        assert.equal(n.novel,!facts.reproduces?.length)
        assert.equal(n.kind,source.category==='Correction'?'ClassErratum':source.category)
        const proved=source.statements?.length && findings.derivations[source.slug]?.length
        const checked=source.evidence.some(k=>findings.experiments[k]) || facts.axes ||
          facts.laws?.length || facts.trials?.length || facts.positions?.length || facts.modelsFor
        assert.equal(n.status,proved?'Proved':checked?'Checked':source.basis==='Argument'?'Argued':'Conjectured',
                     'Unsupported status '+n.id)
        for(const {left,right} of source.statements??[]){
          assert.notEqual(left,right)
          for(const mode of r.pages)assert(card(r,mode,actual).includes('<pre class="statement">'+esc(left+' = '+right)+'</pre>'))
        }
        for(const ref of source.cites)assert(n.cites.includes(ref))
        for(const ref of n.cites)assert(citation(ref))
      }else{
        const [type]=n.id.split('/')
        assert.deepEqual([n.kind,n.status],{
          law:['Law','Checked'],class:['Class','Checked'],erratum:['LawErratum','Argued']
        }[type],n.id)
      }
    }
    const state=readRoute(r.href,()=>null)
    if(r.href.startsWith('#atlas='))assert.equal('cell/'+state.point.id,r.id)
    else {
      assert.equal(state.mode,'orion')
      assert([r.subject,new Map(lawBook.contexts).get(r.subject)].includes(state.selected),r.id)
    }
    for(const mode of r.pages){
      const html=card(r,mode,actual)
      checkMeta(r,html)
      assert(html.includes('data-finding="'+esc(r.id)+'"') && html.includes('href="'+esc(r.href)+'"'))
      if(r.source)assert(html.includes('href="'+esc(r.source[1])+'"')&&html.includes(esc(r.source[0])))
      assert(!html.includes('undefined')&&!html.includes('[object Object]'),r.id)
      const url='#frontier='+mode+'&'+new URLSearchParams({finding:r.id})
      assert.equal(writeRoute({mode,finding:r.id}),url)
      assert(html.includes('href="'+esc(url)+'"'))
      const route=readRoute(url,()=>null)
      assert.equal(route.finding,r.id)
      assert.equal(route.mode,mode)
    }
  }
}
audit(rows)
{
  const row=rows[0],other=rows.find(r=>r.status!==row.status)
  const html=card(other,other.pages[0],new Map(rows.map(r=>[r.id,r])))
  assert.throws(()=>checkMeta(row,html),/Mislabelled finding/)
}
// The rail and its regression fixtures depend on milestone identities.
// Editing a dependency or a date does not change any of these inputs.
function checkFlight(plan){
  const points=course(plan.milestones)
  // A rotated flight rail is still a narrow band. Both sides of the
  // diagonal must fill with stars, without crossing the final extension.
  for(const [w,h] of [[280,300],[910,408],[590,115]]){
    const sky=starField(points,w,h,0)
    assert.deepEqual(starField(points.slice(),w,h,0),sky)
    const next=starField(points,w,h,1)
    assert(sky.every(([x,y],i)=>x!==next[i][0] || y!==next[i][1]))
    assert.equal(sky.length,points.length)
    const across=sky.map(([x,y])=>x/w+y/h-1)
    assert(Math.min(...across)<-.42 && Math.max(...across)>.42)
    const route=[...sky,[w,0]]
    const side=([x,y],[a,b],[p,q])=>(a-x)*(q-y)-(b-y)*(p-x)
    for(const [i,a] of sky.entries()){
      const b=route[i+1]
      for(const c of route.slice(i+1))assert(Math.hypot(c[0]-a[0],c[1]-a[1])>14)
      for(let j=i+2;j<sky.length;j++){
        const c=route[j],d=route[j+1]
        assert(!(side(a,b,c)*side(a,b,d)<0 && side(c,d,a)*side(c,d,b)<0),'crossed course')
      }
    }
    assert(Math.abs(side(...route.slice(-3)))<1e-6,'dotted bridge follows the last chord')
  }
  for(const [i,[x,y]] of points.entries()){
    if(i){
      assert(y<points[i-1][1])
      assert(Math.abs(x-points[i-1][0])>35)
    }
    assert(Math.abs(x)<80)
  }
  assert.deepEqual(points,course(plan.milestones.map(m=>({id:m.id}))))
  assert.deepEqual(points,course(plan.milestones.map(m=>({...m,revision:m.revision?undefined:'a'.repeat(40),requires:[],unlocks:[]}))))
  assert.deepEqual(issued,reservedPlanets,'Review and reserve new planets before release')
  assert.deepEqual(allocate(plan.milestones),issued,'Every milestone has a planet')
  const slots=Object.values(issued)
  assert(slots.every(n=>Number.isSafeInteger(n)&&n>=0))
  assert.equal(new Set(slots).size,slots.length)
  const planets=plan.milestones.map(({id})=>world(id))
  // Include retired slots. A bijection alone cannot catch a swap.
  const keep=slots=>assert.deepEqual(designs(slots),publishedDesigns)
  keep(issued)
  const [a,b]=Object.keys(issued)
  assert.throws(()=>keep({...issued,[a]:issued[b],[b]:issued[a]}))
  const {[a]:slot,...retained}=issued
  assert.throws(()=>keep(retained))
  assert.throws(()=>keep({...retained,replacement:slot}))
  function distinct(xs){
    const codes=xs.map(features)
    for(const [i,a] of codes.entries())for(let j=0;j<i;j++)
      assert(a.filter((v,k)=>v!==codes[j][k]).length>=2,`similar planets ${i} and ${j}`)
  }
  const render=stops=>starMap(stops,course(stops)).match(/<g class="world".*?class="moons".*?<\/g>\s*<\/g>/gs)
  assert.deepEqual(render(plan.milestones),planets)
  // Insert across multiple blocks, including before and inside the road.
  // A change to another stop or its presentation cannot reassign a planet.
  const fresh=Array.from({length:150},(_,i)=>({id:'test-'+i}))
  const longer=[...fresh.slice(0,3),...plan.milestones.slice(0,2),...fresh.slice(3),...plan.milestones.slice(2)]
  const extended=render(longer)
  distinct(extended)
  assert.deepEqual(extended.filter((_,i)=>Object.hasOwn(issued,longer[i].id)),planets)
  assert.deepEqual(render(longer.toReversed().map(({id})=>({id}))),extended.toReversed())
  const saved=allocate(longer)
  assert.deepEqual(allocate([{id:'earlier'},...longer],saved),{...saved,earlier:Math.max(...Object.values(saved))+1})
  assert.deepEqual(allocate([],saved),saved)
  // Give two stops the same identity and ask the real renderer to draw them.
  assert.throws(()=>distinct(render([plan.milestones[0],plan.milestones[0]])),/similar planets/)
  for(const svg of planets)for(const [,paint] of svg.matchAll(/(?:stroke|fill)="([^"]+)"/g))
    assert(['none','currentColor','var(--bg)'].includes(paint))
  assert.deepEqual(render(plan.milestones.toReversed()),planets.toReversed())
  assert(!/sky-(bird|cloud|plane)/.test(sky(plan.milestones[0].id)))
  for(const {id} of plan.milestones)assert(planet(id).includes(`data-planet="${issued[id]}"`))
  function checkTrips(time){
    let earlier=0
    for(const screens of [.1,1,2,4,6,8,32,50,100,250]){
      const length=screens*640
      const elapsed=time(length,640)
      assert.equal(elapsed,time(-length,640),'asymmetric travel')
      assert.equal(elapsed,time(length/2,320),'travel depends on screen density')
      assert(elapsed>=earlier && elapsed>0 && elapsed<=3000,'travel budget')
      earlier=elapsed
    }
    assert(time(640,640)<time(4*640,640),'same duration over longer travel')
  }
  checkTrips(duration)
  assert.throws(()=>checkTrips((_,height)=>duration(height,height)),/same duration/)
  function flight(t){
    const props={}
    const element=k=>({querySelector:element,style:{setProperty:(a,v)=>{props[k+a]=v}},
      getAttribute:a=>props[k+a],setAttribute:(a,v)=>{props[k+a]=v}})
    navigate(element('svg'),points,t)
    const [lift,...segments]=trailPath(points,t).slice(1).split(' C')
    const xy=p=>p.split(',').map(Number)
    const [start,turn]=lift.split(' L').map(xy)
    const curves=segments.map(c=>c.split(' ').map(xy))
    const stops=[turn??start,...curves.map(c=>c[2])]
    const [x,y]=stops.at(-1),shift=t<1?0:-y
    assert(props['.wanderertransform'].startsWith(`translate(${x}px,${y+shift}px)`))
    assert.equal(props['.chartStarstransform'],`translate(0 ${shift})`)
    const cut=props['#travelled rect--trailCut'], road=props['.trailWindow--trailShift']
    assert.equal(cut,(y+shift)+'px')
    assert.equal(road,shift+'px')
    const angle=+props['.banktransform'].match(/^rotate\(([^)]+)rad\)$/)[1]*180/Math.PI
    if(!curves.length)assert.equal(angle,0)
    else{
      const [u,v]=curves.at(-1)[1]
      assert(Math.abs(angle-Math.atan2(x-u,v-y)*180/Math.PI)<1e-8)
    }
    assert.equal(curves.length,t<1&&!x?0:Math.ceil(t))
    assert.deepEqual(stops.slice(1,1+Math.floor(t)),points.slice(0,Math.floor(t)))
    return {start,curves,stops}
  }
  const artwork=starMap(plan.milestones,points)
  assert(artwork.includes('class="trail" d="'+trailPath(points)+'"'))
  assert(artwork.includes('class="trailWindow" clip-path="url(#travelled)"'))
  const route=flight(points.length)
  assert.equal(flight(0).stops[0][0],0)
  const pad=route.start[1], turn=route.stops[0][1]
  assert(pad>turn && turn>0)
  const lifted=1-turn/pad
  // Evaluate the completed SVG Beziers independently. A partly drawn leg
  // must coincide with this same curve, both along the arc and at the tip.
  function sample(points,t){
    const u=1-t,weights=[u**3,3*u*u*t,3*u*t*t,t**3]
    return [0,1].map(k=>points.reduce((sum,p,i)=>sum+weights[i]*p[k],0))
  }
  const centres=[...starMap(plan.milestones,points).matchAll(
    /data-star="\d+"[^>]+transform="translate\(([-.\d]+) ([-.\d]+)\) scale\(([.\d]+)\)"/g
  )].map(match=>match.slice(1).map(Number))
  assert.equal(centres.length,points.length)
  for(const [i,[x,,scale]] of centres.entries()){
    assert(Math.abs(x)>75 && Math.abs(x)+35*scale<=110,'spread planets and fit the outer ring')
    if(i)assert(x*centres[i-1][0]<0)
  }
  const slope=([x,y],[u,v])=>(u-x)/(y-v)
  for(let i=0;i<=64;i++){
    const t=i/64,{stops,curves}=flight(t)
    const [x,y]=stops.at(-1)
    assert(Math.abs(y-pad*(1-t))<1e-8,'linear altitude from pad through bank')
    assert.equal(curves.length,Number(t>lifted))
    assert(t>lifted?x*points[0][0]>0:x===0,'no bank away from first waypoint')
    for(const [u,v,scale] of centres)
      assert(Math.hypot(u-x,v-y)>25*(3-2*t)+38*scale,'clear planets on lift-off')
  }
  // The bridge leaves this course's actual last tangent, including if
  // the itinerary changes length or the terminal bank switches sides.
  for(const n of [points.length,points.length-1]){
    const map=starMap(plan.milestones.slice(0,n),points.slice(0,n))
    const [,path]=map.match(/class="bridge" d="M([^"]+)"/)
    const [start,control,tip]=path.replace('Q','').split(' ').map(p=>p.split(',').map(Number))
    const [,last,end]=route.curves[n-1]
    assert.deepEqual(start,end)
    assert(Math.abs(slope(start,control)-slope(last,end))<1e-8)
    assert(tip[1]<control[1] && control[1]<start[1])
    assert.equal(map.match(/class="starlit"/g).length,n)
  }
  for(const [i,curve] of route.curves.entries()){
    const start=route.stops[i],end=curve[2],leg=[start,...curve]
    if(!i)assert.deepEqual([start[0],curve[0][0],curve[1][0]],[0,0,0],
      'vertical tangent and zero curvature at the start of the bank')
    else{
      const entry=slope(start,curve[0]),exit=slope(route.curves[i-1][1],start)
      assert(Math.abs(entry-exit)<1e-8,'no snap in the bank at a milestone')
      const length=Math.hypot(end[0]-start[0],end[1]-start[1])
      const bow=sample(leg,.5)[0]-(start[0]+end[0])/2
      assert(Math.abs(bow/length-(i%2?-.25:.25))<1e-8,'alternate a quarter chord out')
    }
    // Enclose the exhaust and fins in a radius of 25, the rings and
    // moons in 38. Include both the launch zoom and the planet scale.
    for(let step=0;step<=32;step++){
      const t=step/32,[x,y]=sample(leg,t)
      const hull=25*(i?1:3-2*(lifted+(1-lifted)*t))
      for(const [u,v,scale] of centres)
        assert(Math.hypot(u-x,v-y)>hull+38*scale,'clear each planet')
    }
    for(const t of [.1,.5,.75,1]){
      const prefix=flight(i?i+t:lifted+(1-lifted)*t)
      assert.deepEqual(prefix.curves.slice(0,i),route.curves.slice(0,i))
      assert(Math.abs(prefix.stops.at(-1)[1]-start[1]-t*(end[1]-start[1]))<1e-8,
        'altitude follows the scroll fraction regardless of arc length')
      for(const u of [.25,.7,1]){
        const [x,y]=sample([start,...prefix.curves.at(-1)],u)
        const [a,b]=sample([start,...curve],t*u)
        assert(Math.hypot(x-a,y-b)<1e-8)
      }
    }
  }
  assert.equal(bearing([-900,-420,420]),1.5)
  assert(Math.abs(bearing([-5000,-2100,400])-1.84)<1e-8)
  assert.equal(bearing([-400,0,500]),1)
  assert.equal(bearing([0,400,800]),0)
  assert.equal(bearing([-800,-400,0]),2)
}
checkFlight(journey)
// The reading is a document link at both entrances. Removing the
// milestone or silently turning the link into plain text loses access.
function checkReading(stops) {
  const header=readingLinks(stops)
  const href='href="polaris.html"'
  assert(header.includes(href) && header.includes('Polaris</a>'),'Missing Bifrost link in Frontier')
  const readings=stops.filter(m=>m.reading)
  assert(readings.some(m=>m.revision && m.title==='Polaris' &&
    milestone(m,stops.indexOf(m),new Map(rows.map(r=>[r.id,r]))).includes('<a '+href+'>Philosophy</a>')),
    'Missing Bifrost link to Polaris')
}
checkReading(journey.milestones)
const uncited={subject:'Uncatalogued',id:'unplaced',cites:[]}
const fallback=itinerary([uncited]).find(m=>m.stars.includes(uncited))
assert(fallback.revision && !fallback.reading,'An unrelated finding was assigned to a standalone reading')
assert.throws(()=>checkReading(journey.milestones.map(m=>m.reading?{...m,reading:'missing.html'}:m)),/Bifrost link/)
for (const {basis,date,conclusions} of lawBook.statements) {
  if (!basis) continue
  const id=conclusions.find(d=>d.kind==='proposes' && d.contents.kind==='introduce').contents.contents[0]
  const html=proposalDetails(id,()=>'')
  if (basis.kind==='designNotes') {
    assert(html.includes('Proposed by '+date) && html.includes('/REFERENCES.md#personal-notes"'),id)
  } else {
    assert(html.includes('First recorded '+date) && html.includes('/commit/'+basis.contents),id)
  }
}

// A new milestone without research of its own must not move the existing
// findings. This would have reassigned them to a new archival milestone.
{
  const stops=journey.milestones
  const probe={id:'unplaced',subject:'No introduction'}
  const at=stops.findLastIndex(m=>m.revision)
  const active={id:'with research',revision:'a'.repeat(40),unlocks:['a question']}
  stops.splice(at+1,0,active,{id:'archive',revision:'b'.repeat(40),unlocks:[]})
  try {
    const home=itinerary([probe]).find(m=>m.stars.includes(probe))
    assert.equal(home.id,active.id)
  } finally { stops.splice(at+1,2) }
}

assert.match(guideArticle(),/Bifrost[^<]+UTC\./)
const commit='https://github.com/bumbleblym/functorium/commit/'
function verifyExtensions(m,html){
  const later=m.extensions??[]
  const section=html.match(/<details class="laterWork"><summary>Later work<\/summary>(.*?)<\/details>/s)
  assert.equal(!!section,!!later.length,'Missing later work')
  const rendered=[...(section?.[1]??'').matchAll(/<div>(.*?)<\/div>/gs)]
  assert.equal(rendered.length,later.length,'Omitted revision')
  for(const [i,entry] of later.entries()){
    const {summary,revision}=entry
    assert.deepEqual(Object.keys(entry).sort(),['revision','summary'])
    assert(summary.trim() && !/[\r\n]/.test(summary))
    assert(rendered[i][1].includes('<p>'+esc(summary)+'</p>'),'Wrong summary')
    assert(rendered[i][1].includes('href="'+commit+revision+'"'),'Wrong revision')
    assert(!rendered[i][1].includes('<details'),'Unexpected source panel')
  }
}

// Each gain has its own link, even when two summaries mention the same file.
{
  const extensions=['a','b'].map(k=>({revision:k.repeat(40),summary:'Work '+k+' on a#b?.js'}))
  const fixture={...journey.milestones[0],extensions}
  const html=milestone(fixture,0,new Map())
  verifyExtensions(fixture,html)
  const [a,b]=extensions
  assert.throws(()=>verifyExtensions(fixture,html.replace(b.revision,a.revision)),/Wrong revision/)
  assert.throws(()=>verifyExtensions(fixture,html.replace(b.summary,a.summary)),/Wrong summary/)
  assert.throws(()=>verifyExtensions(fixture,html.replace(/<div>.*?<\/div>/s,'')),/Omitted revision/)
}
assert.equal(launchSummary(true,rows),
  `${journey.milestones.length} milestones, ${rows.length} findings, ${rows.filter(r=>r.novel).length} novel findings`)

function auditRoad(plan){
  const seen=new Set(),placed=new Set()
  const byId=new Map(rows.map(r=>[r.id,r]))
  assert.deepEqual(plan.milestones.map(m=>m.id),Object.keys(road))
  let ahead=false
  for(const m of plan.milestones){
    assert(m.id && !seen.has(m.id) && m.title && m.summary)
    for(const key of ['changed','entities','first','views','reached'])
      assert(!Object.hasOwn(m,key),'Unexpected '+key+' at '+m.id)
    if(!m.revision)ahead=true
    if(ahead)assert(!m.revision)
    assert(m.requires.every(k=>seen.has(k)))
    const html=milestone(m,0,byId)
    if(m.revision){
      assert.match(m.date,/^\d{4}-\d\d-\d\d$/)
      const heading=html.match(/<h2>(.*?) <time datetime="([^"]+)">([1-9]\d? [A-Z][a-z]{2,3} \d{4})<\/time><\/h2>/)
      assert(heading,m.title)
      const [,title,iso,label]=heading
      assert.equal(title,esc(m.title))
      assert.equal(iso,m.date)
      assert(html.includes('href="'+commit+m.revision+'"'))
      assert.equal(Date.parse(label+' UTC'),Date.parse(m.date))
      const rendered=text(html)
      for(const topic of m.introduced??[])assert(rendered.includes(topic))
      verifyExtensions(m,html)
    }else{
      assert(!('date' in m || 'extensions' in m || html.includes('<time') || html.includes(commit)))
    }
    for(const id of m.unlocks){
      assert(roadmap.has(id)&&!placed.has(id),id)
      placed.add(id)
    }
    assert.deepEqual(stop(m,seen.size,byId),road[m.id],m.id)
    seen.add(m.id)
  }
  const open=atlas.slices.find(s=>s.id==='cube').cells.filter(t=>!t.methods.length).map(t=>t.id)
  assert.deepEqual(new Set(Object.keys(plan.corners)),new Set(open))
  for(const id of open)for(const field of ['fill','known','why'])assert(plan.corners[id][field]?.trim())
  assert.deepEqual(itinerary(rows).flatMap(m=>m.stars.map(s=>s.id)).sort(),rows.map(r=>r.id).sort())
}
auditRoad(journey)
// A later commit can carry an earlier date across the date line. Change
// only its date and check the day that a viewer actually gets.
{
  const plan=structuredClone(journey)
  const next=plan.milestones[1]
  next.date=new Date(Date.parse(plan.milestones[0].date)-86400000).toISOString().slice(0,10)
  // Rendering in the viewer's time zone would move the stop one day back.
  const html=milestone(next,1,new Map(rows.map(r=>[r.id,r])))
  const label=html.match(/<time [^>]+>(.*?)<\/time>/)[1]
  assert.equal(Date.parse(label+' UTC'),Date.parse(next.date))
}
function headers(draw){
  const seen=new Set()
  for(const [i,title] of floors.entries()){
    const html=draw(i)
    assert.equal(text(html.match(/<h2>(.*?)<\/h2>/)[1]),title,'Wrong level heading')
    const desc=text(html.match(/<p>(.*?)<\/p>/)[1])
    assert(desc && !/undefined/.test(desc) && !seen.has(desc),'Missing or repeated level description')
    seen.add(desc)
  }
}
headers(levelHeader)
assert.throws(()=>headers(i=>levelHeader((i+1)%floors.length)),/Wrong level heading/)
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
// Each evidence selector must make a visible difference to the reading.
// A selector that has lost its target should not survive as unused data.
function evidenceSelectors(data){
  const used=new Set()
  const tracked=Object.fromEntries(Object.entries(data).map(([id,row])=>[id,new Proxy(row,{
    get(target,key){
      used.add(key)
      return target[key]
    }
  })]))
  findingFacts(c,{...findings,review:{...findings.review,relations:tracked}})
  assert(used.size,'No relation selectors observed')
  return [...used].flatMap(field=>{
    const matches=Object.entries(data).filter(([,row])=>Object.hasOwn(row,field))
    assert(matches.length,'No relation carries '+field)
    return matches.map(([id,row])=>[id,row,field])
  })
}
const selectors=evidenceSelectors(relations)
const absent=selectors[0][2]
const incomplete=structuredClone(relations)
for(const row of Object.values(incomplete))delete row[absent]
assert.throws(()=>evidenceSelectors(incomplete),/No relation carries/)
for(const [id,relation,field] of selectors){
  assert(Object.hasOwn(relation,field),id+' lacks '+field)
  const original=relation[field]
  try{
    delete relation[field]
    const changed=renderInventory()
    assert.throws(()=>reviewed(changed),/Missing (novel|upstream) finding|Changed finding text/,
      'Unused '+field+' at '+id)
  }finally{
    relation[field]=original
  }
}
// Lose one placement at the source. Re-run the actual producer and
// check all three independent obligations against its output.
{
  const note=findings.notes.find(n=>n.place.kind==='headline')
  const {place}=note
  let projected
  try {
    note.place={kind:'excluded',reason:'No longer an independent finding'}
    projected=renderInventory()
  } finally {
    note.place=place
  }
  assert.throws(()=>account(findings.notes,projected),assert.AssertionError)
  assert.throws(()=>audit(projected),/Missing finding/)
  assert.throws(()=>reviewed(projected),/Missing (novel|upstream) finding/)
}
// Inspect the visible paths, ignoring ids, labels, stroke and metadata.
// Every kind/status combination must be readable even if the catalogue
// has yet to contain an example. Changing one trait must preserve the rest.
function auditDocks(draw){
  const shapes=new Map(),fixtures=new Map(),seen=new Set()
  const remember=(codes,key,value)=>{
    assert(value)
    if(codes.has(key))assert.equal(value,codes.get(key))
    else{
      assert(!new Set(codes.values()).has(value),'indistinguishable '+key)
      codes.set(key,value)
    }
  }
  const paths=svg=>Array.from(svg.matchAll(/<path [^>]*?\bd="([^"]+)"/g),m=>m[1]).join('|')
  for(const kind of kinds){
    for(const status of statuses){
      for(const novel of [true,false]){
        const svg=draw({kind,status,novel})
        remember(shapes,kind,paths(svg.match(/<path class="hull"[^>]+>/)?.[0]??''))
        remember(fixtures,status,paths(svg.match(/<path class="fitting"[^>]+>/)?.[0]??''))
        assert.equal(svg.includes('class="rediscovery"'),!novel)
        assert(!seen.has(paths(svg)))
        seen.add(paths(svg))
      }
    }
  }
  // Variation is independent of presentation order and wording, and
  // preserves the features a reader uses to recognise a category.
  const fleet=new Map(rows.map(r=>[r.id,r]))
  const reversed=new Map([...fleet].reverse().map(([id,r])=>[id,{...r,heading:id}]))
  const designs=new Set()
  for(const r of rows){
    const svg=draw(r,fleet)
    assert.equal(paths(svg),paths(draw(reversed.get(r.id),reversed)))
    assert.equal(paths(svg.match(/<path class="hull"[^>]+>/)[0]),shapes.get(r.kind))
    assert.equal(paths(svg.match(/<path class="fitting"[^>]+>/)[0]),fixtures.get(r.status))
    assert.equal(svg.includes('class="rediscovery"'),!r.novel)
    assert(!designs.has(paths(svg)),'Repeated module: '+r.id)
    designs.add(paths(svg))
  }
}
assert.deepEqual(modules,reservedModules,'Review and reserve new modules before release')
assert.deepEqual(allocateModules(rows),modules,'Every finding has a module')
// Neither copying the seed files nor overwriting them creates a reviewable
// preview. A new edition can allocate both assets before approval.
{
  const extra={...rows[0],id:'!new-finding'}
  const group=extra.kind+'/'+extra.status
  const preview=journeyAssets([...journey.milestones,{id:'!milestone'}],[...rows,extra])
  assert.deepEqual(Object.keys(preview).sort(),['dist/modules.json','dist/planets.json'])
  assert.equal(preview['dist/planets.json']['!milestone'],Math.max(...Object.values(issued))+1)
  const slot=preview['dist/modules.json'][group][extra.id]
  assert(Number.isInteger(slot) && !Object.values(modules[group]).includes(slot))
  assert.deepEqual(modules,reservedModules)
  assert.deepEqual(issued,reservedPlanets)
}
assert.deepEqual(allocateModules([]),modules,'Keep retired slots reserved')
// Force an earlier identifier to prefer exactly the slot of a published
// finding. Reprobing in id order would evict at least one familiar design.
{
  const fleet=new Map(rows.map(r=>[r.id,r]))
  const sample=rows[0],group=sample.kind+'/'+sample.status
  const occupied=modules[group]
  const contender=Array.from({length:256},(_,i)=>({...sample,id:'!early/'+i}))
    .find(r=>Object.values(occupied).includes(allocateModules([r],{})[group][r.id]))
  assert(contender && [...fleet.keys()].every(id=>contender.id<id))
  const larger=new Map([[contender.id,contender],...fleet])
  function kept(allocations){
    for(const [name,slots] of Object.entries(modules))
      for(const [id,slot] of Object.entries(slots))assert.equal(allocations[name][id],slot)
  }
  const saved=allocateModules(larger)
  kept(saved)
  assert.throws(()=>kept(allocateModules(larger,{})))
  assert.deepEqual(allocateModules([...larger.values()].reverse(),saved),saved)
  const newcomer=dock(contender,larger)
  for(const r of rows){
    assert.equal(dock(r,larger),dock(r,fleet))
    assert.notEqual(dock(r,larger),newcomer)
  }
  const collision={...occupied,[contender.id]:occupied[sample.id]}
  assert.throws(()=>allocateModules(larger,{...modules,[group]:collision}))
}
// Give every sample the same kind, status, novelty, subject and level.
// Compare the two end pieces and mounted arms independently of metadata.
function distinctDocks(draw){
  const ids=Object.keys(modules[rows[0].kind+'/'+rows[0].status])
  const like=Array.from({length:36},(_,i)=>({...rows[0],id:ids[i]??'same/'+i}))
  const fleet=new Map(like.map(r=>[r.id,r]))
  const signatures=[]
  for(const r of like){
    const svg=draw(r,fleet)
    const read=part=>[...svg.matchAll(new RegExp('<path class="'+part+'"[^>]* d="([^"]+)"','g'))].map(m=>m[1])
    const code=[...read('cap'),read('arm').join('|')]
    assert.equal(code.length,3)
    for(const other of signatures)assert(code.filter((x,i)=>x!==other[i]).length>=2,r.id)
    signatures.push(code)
  }
}
distinctDocks(dock)
assert.throws(()=>distinctDocks(r=>dock({...r,id:'fixed'})))
// Moving a correction's hull under a different family can leave every
// legend label intact. Read the drawings used by the findings themselves.
const keyHull=svg=>svg.match(/<path class="hull"[^>]* d="([^"]+)"/)[1]
const guide=moduleGuide()
// The key must use the same names and shapes as the actual stations,
// including statuses that currently have no rows.
function auditKey(html){
  const levels=[...html.matchAll(/<h4>(.*?)<\/h4>\s*<ul>(.*?)<\/ul>/gs)]
  const items=(list,shape)=>[...list.matchAll(/<li>(.*?)<\/li>/gs)]
    .map(([,item])=>[text(item),shape(item)])
  const fixture=svg=>svg.match(/<path class="fitting"[^>]* d="([^"]+)"/)[1]
  const sample=(kind,status)=>dock({kind,status,novel:true})
  assert.deepEqual(levels.map(([,title,list])=>[text(title),items(list,keyHull)]),
    floors.map(title=>[title,levelKinds[title].map(k=>[kindLabel(k),keyHull(sample(k,statuses[0]))])]))
  const fittings=html.match(/<section><h3>[^<]+<\/h3><ul>(.*?)<\/ul>/s)[1]
  assert.deepEqual(items(fittings,fixture),statuses.map(s=>[s,fixture(sample(kinds[0],s))]))
  const badge=html.match(/<ul class="discovery">(.*?)<\/ul>/s)[1]
  assert(text(badge) && badge.includes('class="rediscovery"'))
  for(const kind of kinds.filter(k=>k.endsWith('Erratum'))){
    const family=kind.slice(0,-'Erratum'.length)
    assert(Object.values(levelKinds).some(group=>group.includes(kind)&&group.includes(family)))
  }
}
auditKey(guide)
auditDocks(dock)
for(const change of [{kind:'Observation'},{status:'Checked'},{novel:true}])
  assert.throws(()=>auditDocks(row=>dock({...row,...change})))
// Each level starts with a different structure around its central hull.
function auditStations(draw){
  const wings=new Set()
  for(const floor of floors.keys()){
    const html=draw(floor)
    assert.equal(html.match(/class="levelStation"/g)?.length,1)
    assert(html.indexOf('class="levelStation"')<html.indexOf('<h2>'))
    const beforeHull=html.split('class="hull"')[0]
    const paths=[...beforeHull.matchAll(/<path [^>]*?\bd="([^"]+)"/g)].map(m=>m[1]).join('|')
    assert(paths&&!wings.has(paths))
    wings.add(paths)
    assert(!levelHeader(floor).includes('levelStation'),'Station leaked into Errata')
  }
}
const stopAt=floor=>landing({stars:rows.filter(r=>r.floor===floor&&r.pages.includes('mondrian'))},floor,false)
auditStations(stopAt)
assert.throws(()=>auditStations(()=>stopAt(0)))
assert.throws(()=>auditStations(i=>levelHeader(i)))
for(const floor of floors.keys()){
  const rs=rows.filter(r=>r.floor===floor)
  for(const row of rs){
    assert(dock(row).includes('data-dock="module"'),row.id)
    assert(!dock(row).includes('href="#sky-'))
  }
  for(const status of statuses)
    assert.deepEqual(rs.filter(r=>matches(r,{status})),rs.filter(r=>r.status===status))
}
console.log(rows.length+' findings resolve both ways, including '+errata.size+' corrections and '+roadmap.size+' roadmap entries')

if(zone===undefined)delete process.env.TZ
else process.env.TZ=zone

// Reading links glide continuously. The wheel quantises only its own scroll.
{
  // Both the vehicle and the reading must accelerate, coast and settle.
  // Bound changes of velocity independently of the easing polynomial.
  function journeyCurve(sample){
    const steps=2000
    let speed=0
    assert.equal(sample(0),0)
    for(let i=1;i<=steps;i++){
      const t=i/steps,p=sample(t)
      const next=(p-sample((i-1)/steps))*steps
      assert(next>0 && next<2,'cut or stall')
      assert(Math.abs(next-speed)<.05,'abrupt speed change')
      assert(Math.abs(p+sample(1-t)-1)<1e-10,'asymmetric acceleration')
      speed=next
    }
    assert(speed<.05 && sample(1)===1)
  }
  for(const curve of [ease,glide]){
    journeyCurve(curve)
    assert.throws(()=>journeyCurve(t=>curve(Math.round(t*60)/60)),/cut or stall/)
  }
  for(const count of [2,3,6,journey.milestones.length+1]){
    for(const pitch of [48,57,74]){
      for(let i=0;i<count;i++){
        for(const f of [-.49,0,.49])assert.equal(nearestStop((i+f)*pitch,pitch,count),i)
        assert.equal(nearestStop((i+.51)*pitch,pitch,count),Math.min(count-1,i+1))
        assert.equal(nearestStop((i-.51)*pitch,pitch,count),Math.max(0,i-1))
      }
      assert.equal(nearestStop(-pitch*5,pitch,count),0)
      assert.equal(nearestStop(pitch*(count+5),pitch,count),count-1)
    }
  }
}
