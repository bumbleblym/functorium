// Check the rendered reading order independently of the data projection. A
// subject must survive on a folded sheet, but cannot stand in for its claim.
import assert from 'node:assert/strict'
import { orionArticle, geminiArticle, guideArticle } from '../dist/articles.js'
import { catalogue, entries, contrasts, lawLocations, lawAddress } from '../dist/data.js'
import { candidates, proposalClaims } from '../dist/hierarchy.js'
import { esc } from '../dist/markup.js'

const page = (selected,layer='current') =>
  orionArticle({selected,layer,focused:true})
function heading(id,html) {
  const title=html.match(/<h1>(.*?)<\/h1>/s)?.[1].replaceAll('<wbr>','')
  assert.ok(title?.includes('<span class="subject">'+esc(id)+'</span>'),id+' lost its name')
  assert.match(title,/<span class="claim"> [^<]+<\/span>/,id+' has no claim')
}
function resultFirst(html) {
  const equation=html.indexOf('class="law"')
  const citation=html.indexOf('class="lawSource"')
  assert(equation>=0 && citation>equation,'source before result')
  assert(!/<code>[^<]*(?: ≡ | = | :: )/.test(html.replaceAll(/<pre[^>]*>.*?<\/pre>/gs,'')),
    'inline equation')
}
function readingCounts(d,html) {
  if(!d.readings?.length)return
  // Count distinct addresses in the inverse relation, independently of
  // each reading's list of claims. A source can state several laws.
  const total=new Set(d.readings.map(r=>JSON.stringify(r.source))).size
  const stating=new Set([...(lawLocations.get(d.id)?.values()??[])].flat().map(x=>JSON.stringify(x))).size
  const label=n=>n+' location'+(n===1?'':'s')
  const summary=html.split('data-readings="'+esc(d.id)+'"><summary>')[1]?.split('</summary>')[0]
  assert.equal(summary,'Source readings — '+label(total)+' read, '+label(stating)+' with laws for '+esc(d.id),d.id+' reading counts')
}
// Use only actual instance trials. Hand-picked examples and generic
// shape runs can still exist for laws outside this search.
const {blocks,trials}=catalogue.lawBook
const tried=new Map(trials.map(([ref,heads])=>[JSON.stringify(lawAddress(ref)),heads.length]))
const trialsFor=(owner,name)=>tried.get(JSON.stringify([owner,name]))??0
function checkSearch(d,html) {
  const missing=d.laws.filter(([l])=>!trialsFor(d.id,l.name))
  const gap=html.match(/<details class="searchGaps"><summary>(.*?)<\/summary><p>(.*?)<\/p>/)
  assert.equal(gap?.[1],missing.length ? 'Bounded search could not instantiate '+missing.length+' of '+
    d.laws.length+(d.laws.length===1?' law.':' laws.') : undefined,d.id+' search coverage')
  for(const [{name}] of d.laws){
    const tested=trialsFor(d.id,name)
    const verdict=html.split('data-assessment="'+esc(name)+'">')[1]
    const note=verdict?.match(/<p class="tested">(.*?)<\/p>/)?.[1]
    assert.equal(gap?.[2].includes('“'+esc(name.replaceAll(' · ',' — '))+'”')??false,!tested,d.id+' '+name)
    if(d.kind==='class')assert(note?.startsWith('Bounded search covered '+tested+' of '+d.instances.length+' '),d.id+' '+name)
  }
}
for(const d of Object.values(entries)) {
  const html=page(d.id)
  heading(d.id,html)
  if(d.inferred?.length) assert(html.includes('forall '+d.inferred.map(k=>'{'+k+'}').join(' ')+'.'),d.id+' lost kind binders')
  readingCounts(d,html)
  checkSearch(d,html)
  if(d.laws.length && d.lawSource) resultFirst(html)
  for(const t of d.cases) {
    const sample=html.split('data-support="'+esc(t.supportId)+'">')[1]?.split('</li>')[0]
    assert(sample?.includes('<pre>') && t.input.split('\n').every(line=>sample.includes(esc(line))),t.supportId)
    if(t.scope.kind==='exhaustive')assert(sample.includes('<p>'+esc(t.input)+'</p>'),t.supportId)
    if(t.outcome==='Differs' && !t.scope.evaluatedInputs) assert(sample.includes('≠') && sample.includes(esc(t.left)) && sample.includes(esc(t.right)))
  }
}
for(const id of candidates.keys()) heading(id,page(id,'proposed'))
for(const [a,b] of contrasts) {
  const html=geminiArticle(a,b)
  const title=html.match(/<h1>(.*?)<\/h1>/s)[1]
  assert(title.includes(esc(a)) && title.includes(esc(b)),title)
  if(entries[a].lawSource) resultFirst(html)
}
const allLaws=blocks.reduce((n,b)=>n+b.definitions.length,0)
const guide=guideArticle()
assert(guide.includes('Bounded search could not instantiate '+(allLaws-tried.size)+' of '+allLaws+' laws.'))
for(const {owner,definitions} of blocks)if(owner.set){
  const summary=guide.split('data-law-set="'+esc(owner.set)+'">')[1]?.split('</p>')[0]
  for(const {name} of definitions)
    assert.equal(summary?.includes('“'+esc(name.replaceAll(' · ',' — '))+'”')??false,!trialsFor(owner.set,name),owner.set+' '+name)
}
// An independent counterexample does not give Crosswalk an instance trial.
const crosswalk=page('Crosswalk')
assert.throws(()=>checkSearch(entries.Crosswalk,crosswalk.replace(/<details class="searchGaps">.*?<\/details>/,'')),/search coverage/)
assert.throws(()=>checkSearch(entries.Crosswalk,crosswalk.replace('“Identity”','“Other”')),/Crosswalk/)
// A shared module can state laws for a different owner. A count of
// nonempty locations or an undifferentiated total would mislead here.
const divisible=page('Divisible')
const allWritten=entries.Divisible.readings.filter(r=>r.entries.some(e=>e.disposition.kind==='written'))
for(const wrong of [divisible.replace(/Source readings — [^<]+/,'Source readings ('+entries.Divisible.readings.length+')'),
    divisible.replace(/\d+ locations with laws/,allWritten.length+' locations with laws')])
  assert.throws(()=>readingCounts(entries.Divisible,wrong),/reading counts/)
const apply=page('Apply')
assert.throws(()=>heading('Apply',apply.replace(/<span class="claim">.*?<\/span>/,'')),/has no claim/)
assert.throws(()=>resultFirst('<div class="lawSource"></div>'+apply),/source before result/)
assert.throws(()=>resultFirst(apply+'<code>fmap id ≡ id</code>'),/inline equation/)
assert.match(apply,/<table class="relations">.*?<th scope="row">Superclasses<\/th>.*?data-go="Functor"/s)
assert.match(page('MonadZip'),/mzip stops at the shorter input/)
assert.match(page('Functor'),/Mapping length over an optional string returns an optional number/)
for (const [owner,law] of [['MonadZip','Agreement with Apply pairing'],['ComonadApply','Extraction']]) {
  const html=page(owner)
  const evidence=html.split('data-assessment="'+law+'">')[1].split('<ul')[0]
  assert.match(evidence,/The checks (?:passed for .* and )?failed for [^<]+\./)
  assert.doesNotMatch(evidence,/ · /)
}
// The same descriptions also appear in searches and comparisons. Keep
// complete sentences in the catalogue instead of rewriting one view.
function checkDescription(description) {
  assert.doesNotMatch(description,/^(?:\w+s (?:over|a|the) |Not compared \()| — /,'fragmentary instance note')
  assert.match(description,/[.!?]$/)
}
for(const {instances} of Object.values(entries))
  for(const [,description] of instances)if(description)checkDescription(description)
assert.throws(()=>checkDescription('Maps over each element.'),/fragmentary instance note/)

// A carrier verdict, model result and interaction must all be able to
// disclose the exact judgement without loading a journey.
{
  const {lawEvidence} = await import('../dist/atlas.js')
  const check = (html,refs) => {
    assert(refs.length)
    for(const [address,revision] of refs)
      assert(html.includes(esc(JSON.stringify([address,revision]))),'Unlinked judgement '+address)
  }
  const trials = catalogue.atlas.interactions.flatMap(i=>[
    ...i.laws,...[i.binary,i.unit].filter(Boolean).flatMap(t=>[t.section,t.retraction])])
  for(const t of trials) check(lawEvidence(t),t.witness?.sourceRefs??t.sourceRefs)
  const proposal = catalogue.proposalCases.find(t=>t.key.startsWith('class/'))
  const claim = [...proposalClaims()].find(p=>p.key===proposal.key)
  check(page(claim.ids[0],'proposed'),proposal.sourceRefs)
  const evidence = catalogue.lawCases.find(t=>t.law.lawOwner.class)
  const html=page(evidence.law.lawOwner.class)
  check(html,evidence.sourceRefs)
  assert.throws(()=>check(html.replaceAll(evidence.sourceRefs[0][0],'wrong'),evidence.sourceRefs),/Unlinked judgement/)
}
