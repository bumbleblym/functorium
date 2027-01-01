import assert from 'node:assert/strict'
import { sourceViews, agreement } from '../dist/facts.js'
import { ownerId, projectCatalogue as readWire, projectViews as projectCatalogue, witnessResult } from '../dist/laws.js'
import compact from '../dist/views.json' with { type: 'json' }
import publishedWire from '../dist/catalogue.json' with { type: 'json' }
import { anchoredCatalogue, mapClassIds } from '../dist/identities.js'
import { checkArticles } from '../dist/articles.js'
const wire = anchoredCatalogue(publishedWire)
const addresses = Object.keys(publishedWire.concepts)
checkArticles(addresses)
assert.throws(()=>checkArticles(addresses.slice(1)), /Unknown article/)
assert.throws(()=>checkArticles([...addresses,'unknown']), /Missing article/)
import { quotesFor, pinLink, catalogue, atlas, declarations, entries, lawReadings, lawLocations, operations, operationsOf, providersOf, slices, structuralLinks } from '../dist/data.js'
import { byId, charts, initialPoint, vertices } from '../dist/space.js'
import { readRoute, writeRoute } from '../dist/model.js'
import { esc, highlight, lawMarkup } from '../dist/markup.js'
import { binaryProvider, renderStudy } from '../dist/study.js'
import { lawEvidence, answer, parallelPair, neighbourhood, tableView, provisionGraph, operationDetails } from '../dist/atlas.js'
import publishedDownloads from '../dist/operations.json' with { type: 'json' }
import publishedComparisons from '../dist/comparisons.json' with { type: 'json' }

const anchor = key => publishedWire.concepts[key]?.anchor ?? key
const comparisons = mapClassIds(publishedComparisons,anchor)
const downloads = mapClassIds(publishedDownloads,anchor)
assert(!Object.hasOwn(wire,"schemaVersion"))
const raw = sourceViews(wire)
{
  // Count the trees independently of the generated programs. For each
  // root arity choose one ordered subtree per edge with a shared budget.
  function trees(depth,budget){
    if(budget<0)return 0
    if(!depth)return 1
    function forest(n,b){
      if(!n)return 1
      let total=0
      for(let k=0;k<=b;k++) total+=(trees(depth-1,k)-trees(depth-1,k-1))*forest(n-1,b-k)
      return total
    }
    let total=0
    for(let n=0;n<=Math.min(3,budget);n++)total+=forest(n,budget-n)
    return total
  }
  const key=r=>JSON.stringify(r)
  function auditShapes(rows){
    const covered=new Set(rows.map(t=>key([t.law,t.head])))
    for(const [r,heads] of raw.lawBook.trials)for(const [h] of heads)
      assert(covered.has(key([r,h])),'Missing domain '+key([r,h]))
    const verdicts=raw.lawBook.statements.flatMap(s=>s.conclusions).filter(d=>d.kind==='judges')
    const failed=new Set(rows.filter(t=>t.failure).map(t=>key([t.law,t.head])))
    assert.equal(verdicts.length,failed.size)
    assert.deepEqual(new Set(verdicts.map(d=>key(d.contents.slice(0,2)))),failed)
    for(const t of rows){
      assert(t.cases>0 && t.prefixes<=t.cases)
      assert.equal(!!t.failure,!!t.difference)
      if(t.failure){
        const o=catalogue.lawCases.find(o=>o.supportId===t.failure)
        assert(o?.left!==o?.right && o.scope.kind==='genericProbe')
        assert(o.judgement.reason && ['RefutedInstance','LawBoundary','NotRequired'].includes(o.judgement.verdict))
        assert.equal(o.binds,o.judgement.verdict==='RefutedInstance')
      }
    }
    const runs=(id,name)=>rows.filter(t=>t.law.lawOwner.class===id&&t.law.lawName===name)
    for(const [id,name,depth] of [['Bind','Agreement with join',2],['Bind','Associativity',3],
      ['Bind','Kleisli associativity',3],['Monad','Associativity',3],['Monad','Flatten after mapping',2]]){
      const t=runs(id,name).find(t=>t.domain.carrier==='[]')
      assert.equal(t.cases,trees(depth,9))
      assert(!t.failure&&!t.prefixes)
    }
    const walks=runs('Crosswalk','Identity')
    assert.deepEqual(new Set(walks.map(t=>key(t.head))),new Set(Object.values(raw.concepts).find(c=>c.anchor==="Crosswalk").instances.map(i=>key(i.key))))
    const nested=walks.find(t=>t.domain.carrier==='Compose [] Maybe'&&t.difference==='shape')
    assert(nested?.failure)
    assert.equal(catalogue.lawCases.find(o=>o.supportId===nested.failure)?.judgement.verdict,'LawBoundary')
    assert(walks.some(t=>t.domain.carrier==='[]'&&!t.failure&&t.cases===4))
  }
  auditShapes(raw.lawBook.shapeTrials)
}
{
  const facts = wire.lawBook.facts
  assert(!('claims' in wire.lawBook || 'observations' in wire.lawBook))
  const corrupt = fn => {
    const data = structuredClone(wire)
    fn(data.lawBook.facts)
    assert.throws(()=>readWire(data))
  }
  corrupt(f=>f.propositions[0].attributions[0][0]=-1)
  corrupt(f=>{
    const [a,b] = f.readings.find(r=>r.functorium).functorium
    a.entry.sourceRef=b.entry.sourceRef
  })
  const reordered = structuredClone(wire)
  const modules = reordered.lawBook.facts.readings.filter(x=>x.module)
  // Moving a source past another must not reassign any of its claims.
  const [x,y] = modules.filter(x=>x.module.header.length)
  const swap = reordered.lawBook.facts.readings
  const a=swap.indexOf(x), b=swap.indexOf(y)
  swap[a]=y
  swap[b]=x
  const joined = data => {
    const {modules,claims}=sourceViews(data).lawBook
    return modules.find(([,m])=>m.name===x.module.name)[1].header.map(([,ids])=>ids.map(i=>claims[i]))
  }
  assert.deepEqual(joined(reordered),joined(wire))
  corrupt(f=>f.readings.find(r=>r.functorium).functorium[0].entry.coverageNotes.push({kind:'proposes'}))
  corrupt(f=>delete f.readings.find(r=>r.functorium).functorium[1].date)
  assert.throws(()=>readWire({...wire,nixpkgs:"missing"}),/locked package set/)
  corrupt(f=>delete f.propositions.find(r=>r.candidates).candidates)
  corrupt(f=>Object.values(f.propositions.find(r=>r.candidates).candidates)[0].contents='no witness')
  const own = f=>f.readings.find(r=>r.functorium).functorium
  for (const kind of ['firstCommit','designNotes']) {
    const entry = f=>own(f).find(x=>x.basis?.kind===kind)
    corrupt(f=>delete entry(f).basis)
    if (kind==='firstCommit') corrupt(f=>delete entry(f).basis.contents)
    else corrupt(f=>{entry(f).basis.contents='invented address'})
  }
  // A correction to an entry that introduced a class replaces the
  // parental claim, preserving the original date and source of the name.
  const next=structuredClone(wire)
  const log=own(next.lawBook.facts)
  const i=log.findIndex(x=>x.basis)
  const revised=structuredClone(log[i])
  revised.date='2099-01-01'
  revised.supersedes=log[i].entry.sourceRef[0]
  revised.entry.sourceRef=['d'.repeat(16),1]
  delete revised.basis
  revised.entry.quotationTextAt='Later correction'
  revised.entry.coverageNotes=[{kind:'explains',contents:'Functor'}]
  log.push(revised)
  const updated=sourceViews(next).lawBook.statements
  const introduction = updated.find(s=>s.rationale===log[i].entry.quotationTextAt)
  assert.equal(introduction.date,log[i].date)
  assert.deepEqual(introduction.conclusions.map(d=>d.contents.kind),['introduce'])
  assert.equal(updated.at(-1).rationale,'Later correction')
  const starts = raw.lawBook.statements.flatMap(s=>s.conclusions
    .filter(d=>d.kind==='proposes' && d.contents.kind==='introduce')
    .map(d=>[d.contents.contents[0],s.date]))
  assert(starts.length && new Map(starts).size===starts.length)
  for (const [id,date] of starts) assert.equal(wire.hierarchy.evidence.previous.introducedOn[id] < date,false,id)
  assert(own(facts).every(row=>!("versions" in row)))
  const report = facts.propositions.find(r=>r.evidence.some(([k])=>k==='nonempty-45'))
  assert.equal(agreement(report,wire.packages),'Reported and reproduced')
  assert.equal(agreement({...report,evidence:[]},wire.packages),'Reported but not reproduced')
  const earlier = structuredClone(report)
  for (const [,c] of earlier.attributions) if (c.review) c.about = {comonad:'0'}
  assert.equal(agreement(earlier,wire.packages),'Found but unreported')
  assert.equal(agreement({...earlier,evidence:[]},wire.packages),'Reported for another version')
  assert(catalogue.reports.some(r=>r.ref.lawOwner.class==='Key.Zip' && r.head[0].endsWith('.Maybe') && r.status==='Found but unreported'))
}
{
  // Count accesses instead of timing the runner. Reports join a law once,
  // and discovering its slot family reuses the ordinary printed identifiers.
  let references=0, expansions=0
  const reports=raw.reports.map(({ref,head},i)=>({head,status:i,get ref(){references++; return ref}}))
  const blocks=raw.lawBook.blocks.map(({owner,definitions})=>({owner,
    definitions:definitions.map(({terms,...tree})=>({...tree,get terms(){expansions++; return terms}}))}))
  // Split owners across non-adjacent blocks with separate owner objects.
  // Repartitioning the book must preserve law order, credits and slot families.
  const seen=new Set(), first=[], rest=[]
  for (const {owner,definitions} of blocks) {
    const id=ownerId(owner)
    if (!seen.has(id)) first.push({owner,definitions:definitions.slice(0,1)})
    for (const law of definitions.slice(seen.has(id)?0:1))
      rest.push({owner:{...owner},definitions:[law]})
    seen.add(id)
  }
  assert(rest.length)
  const view=projectCatalogue({...raw,reports,lawBook:{...raw.lawBook,blocks:first.concat(rest)}})
  assert.equal(references,raw.reports.length)
  const ordinary=blocks.reduce((n,b)=>n+b.definitions.length,0)
  const slotted=[...catalogue.slots.values()].reduce((n,s)=>n+s.equations.length,0)
  assert(expansions<=ordinary+slotted,'Reprinted a law to find its slot')
  assert.deepEqual(view.slots,catalogue.slots)
  assert.deepEqual(view.concepts,catalogue.concepts)
  assert.deepEqual(view.lawSets,catalogue.lawSets)
  const empty=projectCatalogue({...raw,reports:undefined})
  assert.deepEqual(empty.reports,[])
  // Distinguish every report, including repeated verdicts on different heads.
  for (const {owner,definitions} of blocks) {
    const id=ownerId(owner)
    const status=view.lawSources[id]?.status ?? view.lawCredits[id]
    const unreported=empty.lawSources[id]?.status ?? empty.lawCredits[id]
    const original=catalogue.lawSources[id]?.status ?? catalogue.lawCredits[id]
    for (const {name} of definitions) {
      const expected=raw.reports.flatMap(({ref},i)=>
        ownerId(ref.lawOwner)===id && ref.lawName===name ? [i] : [])
      const rows=expected.map((status,i)=>({...original[name].reports[i],status}))
      assert.deepEqual(status[name],{...original[name],reports:rows},id+' · '+name)
      assert.deepEqual(unreported[name],{...original[name],reports:[]})
    }
  }
}
assert.equal(operations.size, atlas.operations.length)
function checkOperationOrder(rows) {
  const ids=rows.map(o=>o.id)
  assert.deepEqual(ids,[...ids].sort(),'unstable catalogue order')
}
checkOperationOrder(wire.atlas.operations)
assert.throws(()=>checkOperationOrder(wire.atlas.operations.toReversed()),/unstable catalogue order/)
assert(!catalogue.relationships.some(r => r.kind === 'superclass'))
// Orion reads the compact views file. Compare it with the full download
// so a dropped declaration or a changed argument cannot hide behind an alias.
function checkDeclarations(rows) {
  assert.deepEqual(rows, wire.atlas.superclasses, 'superclass projection')
}
checkDeclarations(declarations)
// Load the real reader once with a faulty publication, leaving the
// download used as an independent reference intact.
async function staleProjection() {
  const saved=compact.atlas
  compact.atlas=structuredClone(saved)
  try {
    compact.atlas.superclasses.find(e=>e.binders.length).binders.pop()
    const op=compact.atlas.operations.find(op=>op.id===initialPoint.operation)
    op.signature=op.name
    compact.atlas.slices.find(s=>s.rows?.length).rows.pop()
    // Model a publisher joining the labels by transposed coordinates.
    // Keep every cell in place and run the faulty publication through the reader.
    for (const cell of compact.atlas.slices.find(s=>s.id==='cube').cells) {
      const [domain,codomain] = cell.id.split('.')
      cell.className = byId.get(codomain+'.'+domain).className
    }
    return await import('../dist/data.js?stale')
  } finally {
    compact.atlas=saved
  }
}
const stale=await staleProjection()
assert.throws(()=>checkDeclarations(stale.declarations),/superclass projection/)
for (const { subclass, superclass, arguments: args, binders, classParent } of declarations) {
  assert.equal(entries[superclass].kind, 'class')
  const plain = binders.length === 0 && args.every(arg => /^[a-z_][a-zA-Z0-9_']*$/.test(arg))
  assert.equal(classParent, plain, subclass)
  assert.equal(entries[subclass].parents.includes(superclass), plain, subclass)
}
for (const e of atlas.provisions) {
  assert.equal(entries[e.class].kind, 'class')
  assert(['declared','derived'].includes(e.basis) && e.signature && e.witness)
  assert(operations.has(e.operation))
  if (e.basis === 'declared') {
    const alias = 'method/' + e.class + '.' + e.witness
    assert.equal(readRoute('#op='+encodeURIComponent(alias)).operation, e.operation, alias)
  }
}
assert.match(atlas.derivedCoverage,/curated lower bound/i)
const quantified = declarations.find(e => e.subclass === 'Bifunctor' && e.superclass === 'Functor')
assert.deepEqual(quantified.binders, ['a'])
assert.deepEqual(quantified.arguments, ['p a'])
assert.equal(quantified.classParent, false)
assert.deepEqual(entries.Bifunctor.parents, [])
assert(entries.Bifunctor.def.includes(quantified.constraint))
const byOperation = Map.groupBy(atlas.provisions, edge => edge.operation)
const byClass = Map.groupBy(atlas.provisions, edge => edge.class)
for (const [id, op] of operations) {
  assert(op.name && op.signature && (op.slices.length || op.edges.length))
  const edges = byOperation.get(id) ?? []
  assert.deepEqual(op.edges, edges, id)
  const declared = new Set(edges.filter(e => e.basis === 'declared').map(e => e.class))
  const derived = new Set()
  for (const e of edges) {
    assert(Object.keys(e.owner).length > 0)
    if (e.basis === 'derived') {
      assert(!declared.has(e.class) && !derived.has(e.class), e.witness)
      derived.add(e.class)
    }
  }
  const providers = providersOf(id)
  assert.equal(new Set(providers).size, providers.length, id)
  assert.deepEqual(new Set(providers), new Set(edges.map(e => e.class)), id)
}
for (const [id, entry] of Object.entries(entries)) {
  if (entry.kind !== 'class') continue
  const expected = (byClass.get(id) ?? []).map(e => e.operation)
  assert.deepEqual(operationsOf(id), new Set(expected), id)
}

// Changing the printed layout cannot change which slots are applicable.
// Carrier labels come from the declaration's occurrence, even if the
// documentary key contains punctuation or has no dictionary today.
{
  const changed = structuredClone(wire)
  for (const t of Object.values(changed.atlas.namedHeads)) t.base = 'CarrierAlias'
  const test = readWire(changed)
  const labels = Object.values(test.lawSources).flatMap(s =>
    Object.values(s.status).flatMap(info=>info.named ?? []))
  assert(labels.length && labels.every(label=>label.startsWith('CarrierAlias')))
}
// Changing the term while keeping the same display must affect matching.
{
  const changed = structuredClone(raw)
  for (const e of changed.atlas.provisions) e.signature='display only'
  assert.deepEqual(projectCatalogue(changed).slots,catalogue.slots)
  const method = (c,n)=>changed.atlas.provisions.find(e=>e.class===c && e.witness===n)
  method('ComonadApply','<@>').term=method('Functor','fmap').term
  assert.throws(()=>projectCatalogue(changed),/slot method/)
}
{
  // Changing every dictionary id in lockstep must preserve every route.
  // Changing only the table leaves dangling references and must fail.
  const keys = Object.keys(publishedWire.concepts).filter(k=>publishedWire.concepts[k].kind==='class')
  const rename = k => keys.includes(k) ? 'class/opaque/'+k : k
  const concepts = Object.fromEntries(Object.entries(publishedWire.concepts).map(([k,c])=>[rename(k),c]))
  assert.throws(()=>readWire({...publishedWire,concepts}))
  const changed = mapClassIds(publishedWire,rename,true)
  assert.deepEqual(readWire({...changed,concepts}).concepts,catalogue.concepts,'article links should follow dictionary ids')
  // A quotation can literally contain an identity. Only typed links move.
  assert.equal(mapClassIds({quotationTextAt:keys[0]},rename).quotationTextAt,keys[0])
  const text = keys[0]
  const fresh = {newField:[{$class:text}],class:text,contents:text, untouched: {name:text,methods:[],doc:[]}}
  assert.deepEqual(mapClassIds(fresh,rename),{...fresh,newField:[rename(text)]})
  assert.throws(()=>mapClassIds({$class:text,extra:4},rename),/Invalid class/)
  assert.throws(()=>mapClassIds({['$'+text]:1,['$'+keys[1]]:2},()=>text),/Duplicate class/)
  const owners = new Set(keys)
  const requirements = publishedWire.atlas.provisions.flatMap(p=>p.term.context)
    .filter(p=>p.tag==='Requires').map(p=>p.contents[0].$class)
  assert(requirements.some(k=>owners.has(k)))
  assert(requirements.every(k=>k.startsWith('class/')||k.startsWith('local/')))
  assert(publishedWire.atlas.provisions.every(p=>owners.has(p.class.$class)))
}
for(const [symbol,c] of Object.entries(raw.concepts)) if(c.kind==='class'){
  const id=c.anchor
  const origin = publishedWire.lawBook.facts.readings.find(r=>r.module?.classes.some(c=>c.name.$class===symbol))
  assert.equal(symbol,['class',origin.package,origin.module.name,c.occurrence].join('/'))
  assert(c.occurrence && !c.occurrence.includes('.'),id)
  assert(entries[id].url.endsWith('#t:'+c.occurrence),id)
}

const { interactions, disagreements } = atlas
{
  const forms = raw.relationships.filter(e=>e.kind==='equivalence')
  for (const {classId:c,presentationId:f} of forms) for (const {classId:d,presentationId:g} of forms) {
    const ops = id=>catalogue.concepts[id].operations
    if (f===g || !ops(g).every(op=>ops(f).includes(op))) continue
    const inherited = declarations.some(e=>e.classParent && e.subclass===c && e.superclass===d)
    for (const law of catalogue.concepts[g].laws)
      assert.equal(catalogue.concepts[f].laws.some(l=>l.name===law.name),!inherited,f+' '+law.name)
  }
}

{
  const {pairs,interactions,roundTripCases} = raw.atlas
  assert(!("disagreements" in raw.atlas))
  assert.deepEqual(comparisons,{pairs,interactions,roundTripCases})
  assert(!('statuses' in raw.atlas || 'missingComparison' in raw.atlas))
  for (const i of interactions) for (const r of [...i.laws, ...[i.binary,i.unit].flatMap(p=>p ? Object.values(p) : [])])
    assert.deepEqual(Object.keys(r).sort(),['lawName','lawOwner'])
  const bad = structuredClone(raw)
  bad.atlas.interactions.at(-1).laws[0].lawName = 'not in the book'
  assert.throws(()=>projectCatalogue(bad),/Missing interaction target/)
  assert.equal(witnessResult({left:'a',right:'a'}),'Sampled')
  assert.equal(witnessResult({left:'a',right:'b'}),'Counterexample')
  for (const [kind,label] of [['proof','Proved'],['exhaustive','Checked']]) {
    const trial = {left:'2',right:'2',scope:{kind,axes:[['0','1']],evaluatedInputs:[['0'],['1']]}}
    // A renderer has no need to inspect certificates or count the domain.
    Object.defineProperty(trial.scope,'proofSteps',{get(){throw Error('Read a certificate')}})
    Object.defineProperty(trial.scope,'axes',{get(){throw Error('Replayed a domain')}})
    assert.equal(witnessResult(trial),label)
    trial.scope.evaluatedInputs.pop()
    assert.equal(witnessResult(trial),'Vacuous')
  }
  // This hypothetical projection could not be published. Its arrays and
  // references are still renderable without auditing the evidence again.
  const view = structuredClone(raw)
  const assessment = view.lawAssessment.find(r=>r[4].some(h=>h[2]==='Falsified'))
  assessment[3]='Checked'
  assessment[4]=[]
  const proposal = Object.values(view.hierarchy.projection.assessments).find(r=>r[3].length)
  proposal[0]='Proved'
  proposal[3]=[]
  const model = view.lawBook.observations.find(t=>t.subject.proposal && t.left===t.right)
  model.left='different'
  const result = projectCatalogue(view)
  assert(result.proposalCases.some(t=>t.key===model.subject.proposal && t.result==='Counterexample'))
  const [r]=assessment, id=ownerId(r.lawOwner)
  const status = (result.lawSources[id]?.status ?? result.lawCredits[id])[r.lawName]
  assert.equal(status.defaultLevel,'Checked')
  assert.deepEqual(status.carriers,[])
  const changed = structuredClone(wire)
  const unlinked = changed.lawBook.facts.propositions.find(r=>r.proposition.kind==='lawAt' && r.evidence.length)
  unlinked.evidence[0][0]='unlinked'
  assert(readWire(changed).lawCases.some(t=>t.supportId==='unlinked'))
  // Structural errors still fail at the point where rendering needs the data.
  assessment[4]=null
  assert.throws(()=>projectCatalogue(view),/Missing carrier assessments/)

}
for (const i of interactions) {
  assert(i.instance.length)
  for (const id of i.members) {
    const { operation, unit } = byId.get(id)
    assert.deepEqual(i.keys[id], { operation, unit })
  }
  for (const evidence of [...i.laws, ...[i.binary,i.unit].flatMap(t => t ? [t.section,t.retraction] : [])])
    {
      const {lawOwner,lawName} = evidence.law
      const entry = catalogue.concepts[lawOwner.class]
      const term = (entry?.laws ?? catalogue.lawSets.find(s=>s.id===lawOwner.set).conditions).find(l=>l.name===lawName)
      assert.equal(term.equation,evidence.claim)
      const {witness}=evidence
      if(witness?.scope.kind==='exhaustive')
        assert(lawEvidence(evidence).includes('<p>'+esc(witness.input)+'</p>'),witness.supportId)
      const owners = entry ? [entry] : term.identifiers.filter(r=>r.kind==='method').map(r=>catalogue.concepts[r.class])
      assert(owners.some(c=>c.instances.some(row=>row.type===evidence.instance)))
    }
}
// Read cells in publication order. Categorical rows are codomains and
// columns are domains, independent of the operational naming algorithm.
{
  const sides = ['Id','Dual'].flatMap(orientation =>
    ['Product','Sum'].map(tensor => ({orientation,tensor})))
  const rows = {
    Id: ['Apply','Alt','Divise','Decide'],
    Dual: ['Undivise','Undecide','Unapply','Unalt'],
  }
  const expected = sides.flatMap(codomain => sides.map((domain,column) => {
    const prefix = codomain.tensor === 'Sum' ? 'Sum' : ''
    return [domain,codomain,prefix + rows[codomain.orientation][column]]
  }))
  function checkOrder(cells, source) {
    const actual = cells.map(({domain,codomain,className}) => [domain,codomain,className])
    assert.deepEqual(actual, expected, source+' structural names in categorical order')
  }
  checkOrder(wire.atlas.slices.find(s=>s.id==='cube').cells, 'catalogue')
  checkOrder(downloads, 'operations')
  checkOrder(vertices, 'Atlas')
  assert.throws(()=>checkOrder(stale.slices.get('cube').cells, 'Atlas'), /structural names/)
}

// The publication hash binds names and signatures. Compare each displayed
// component to its published identity, including aliases from other cells.
function checkComponents(index){
  const published=new Map(wire.atlas.operations.map(op=>[op.id,op]))
  assert.equal(published.size,wire.atlas.operations.length,'duplicate operation key')
  assert.deepEqual(new Set(index.keys()),new Set(published.keys()))
  for(const [id,{name,signature}] of index){
    assert.equal(name,published.get(id).name,'wrong name for '+id)
    assert.equal(signature,published.get(id).signature,'wrong signature for '+id)
  }
}
checkComponents(operations)
assert.throws(()=>checkComponents(stale.operations),/wrong signature/)
const studies = new Map()
for (const [i, cell] of vertices.entries()) {
  for (const [key, value] of Object.entries(downloads[i])) assert.deepEqual(cell[key], value)
  assert.equal(byId.get(cell.mirror), charts.operational.flip(cell,1))
  assert.equal(byId.get(cell.converse), charts.operational.flip(cell,2))
  for (const [system,chart] of Object.entries(charts)) {
    const html = neighbourhood(cell,system)
    const rows = [...html.matchAll(/<div>([^<]+)<button data-cell="([^"]+)"/g)]
    const targets = chart.axes.map((_,i) => chart.flip(cell,i).id).concat(cell.mirror,cell.converse)
    assert.deepEqual(rows.map(([, ,id]) => id),[...new Set(targets)])
    for (const [i,{label}] of [...chart.axes,{label:'Polarity mirror'},{label:'Converse'}].entries())
      assert(rows.some(([,text,id]) => id === targets[i] && text.includes(label)),system+' '+cell.id+' '+label)
    assert(html.includes('data-trips="' + cell.converse + '"'))
  }
  assert.equal(binaryProvider(cell) === 'open question', !cell.providers.length, cell.id)
  const html = renderStudy(cell)
  studies.set(cell.id, html)
  const free = cell.unitSignature.startsWith('Void -> ') || cell.unitSignature.endsWith(' -> ()')
  assert.equal(cell.unitFree, free)
  assert.equal(html.includes('class="unitStatus">free'), free)
  assert.equal(html.includes('class="unitStatus">open question'), !free && !cell.unitProviders.length)
}
for (const link of structuralLinks) {
  if (link.basis === 'extension' && entries[link.from].kind === 'class') {
    assert(link.reason && link.evidence.length > 0)
    for (const id of link.evidence) assert([link.from,link.to].every(cls => providersOf(id).includes(cls)))
  } else assert.equal(link.evidence, undefined)
}
function method(cls, witness) {
  const matches = byClass.get(cls).filter(e => e.basis === 'declared' && e.witness === witness)
  assert.equal(matches.length, 1, cls + '.' + witness)
  return matches[0].operation
}
const pairing = initialPoint.operation
const choice = byId.get('id-sum.id-product').operation
assert(operationsOf('Apply').has(pairing))
assert(!operationsOf('Apply').has(choice))
assert.equal(method('Zip','zip'), pairing)
assert.equal(method('MonadZip','mzip'), pairing)
assert(operations.get(pairing).slices.includes('closed'))
for (const { operation, head, instance, left, right, evidence } of disagreements) {
  for (const m of [left,right]) {
    assert.equal(method(m.class,m.name), operation)
    assert(catalogue.concepts[m.class].instances.some(i=>JSON.stringify(i.key)===JSON.stringify(head)))
  }
  assert(operationDetails(operation,true).includes(esc(evidence.claim)))
}
// Disagreement labels must survive arbitrary changes to instance prose.
{
  const changed = structuredClone(raw)
  for (const c of Object.values(changed.concepts)) for (const i of c.instances) i.type = 'display only'
  assert.deepEqual(projectCatalogue(changed).atlas.disagreements.map(d=>d.instance),disagreements.map(d=>d.instance))
}
// A common pairing signature does not make mzip disagree with every
// other provider, or on every head.
assert.deepEqual(disagreements.filter(d=>[d.left,d.right].some(m=>m.class==='MonadZip'))
  .map(d=>[d.operation,d.instance,...[d.left,d.right].map(m=>m.class+'.'+m.name).sort(),d.evidence.status]),
  [[pairing,'[]','Apply.liftF2','MonadZip.mzip','Counterexample']])
const owner = (c,w) => byClass.get(c).find(e => e.witness === w).owner
assert.deepEqual(owner('RepeatWithIndex','irepeat'), { i:'RepeatWithIndex.i', f:'b' })
assert.deepEqual(owner('Adjunction','leftAdjunct'), { f:'a', u:'b' })
assert.deepEqual(owner('Traversable','traverse'), { t:'a' })
assert.deepEqual(owner('Representable',"zip'Representable"), { f:'f' })
const refs = c => catalogue.concepts[c].laws.flatMap(law => law.identifiers)
for (const [c,d,n] of [['Representable','Representable','index'],['Contra.Representable','Contra.Representable','index'],
                       ['Lookup','Indexable','index'],['Monad','Applicative','pure'],['Key.Zip','Key.Zip','zip'],['Join','Bind','join']])
  assert(refs(c).some(m => m.kind === (c==='Join' ? 'presentation' : 'method') && m.class === d && m.name === n), c+'.'+n)

// These fixtures describe the printer, independent of the source readings.
const fixture = text => text.split('\n').map(line =>
  line.startsWith('let ') ? line : line.replaceAll(' = ',' ≡ ')).join('\n')
const sets = new Map(catalogue.lawSets?.map(s => [s.id,s.conditions]))

const groups = [...Object.values(catalogue.concepts).map(c => c.laws), ...sets.values()]
const allLaws = groups.flat()
// Start from method declarations and live slot claims, independently of
// the bags. A provider is a projection of methods, never a second source.
{
  const {bags,members,lengths,effects}=atlas.parallel
  const declared=atlas.provisions.filter(p=>p.basis==='declared')
  assert.deepEqual(new Set(Object.keys(members).filter(id=>members[id].basis==='declared')),
    new Set(declared.map(e=>e.class+'.'+e.witness)))
  const supplied=raw.lawBook.statements.flatMap(s=>s.conclusions)
    .filter(d=>d.kind==='proposes' && d.contents.kind==='providesSlot')
  for (const {contents:{contents:[c,d,n]}} of supplied)
    assert.equal(members[c+'.'+n].source,d+'.'+n)
  for (const id of Object.keys(members))
    assert.equal(bags.filter(b=>b.members.includes(id)&&!Object.hasOwn(b.adapters,id)).length,1,id)
  for (const c of raw.atlas.slices.find(s=>s.id==='cube').cells) {
    for(const k of ['providers','unitProviders','relatedClass']) assert(!(k in c))
    for(const [ids,op] of [[c.methods,c.operation],[c.unitMethods,c.unit]])
      for(const id of ids) assert.equal(members[id].operation,op)
  }
  for(const m of Object.values(members)) if(m.source) {
    assert.equal(m.count,members[m.source].count)
    assert.deepEqual(m.observed,members[m.source].observed)
  }
  const native=k=>bags.find(b=>b.members.includes(k)&&!b.adapters[k])
  const one=native('Applicative.pure'), knot=native('Inplicative.knot')
  assert.equal(one.signature,knot.signature)
  assert.notDeepEqual(one.ownerKinds,knot.ownerKinds)
  assert.equal(one,native('Monad.return'))
  assert.equal(one,native('Repeat.repeat'))
  const transferred=bags.flatMap(b=>b.pairs).flatMap(p=>p.instances)
  assert(!transferred.some(t=>t.printed.includes('mconcat')&&t.from==='Applicative.pure'))
  assert(!transferred.some(t=>t.to==='Repeat.repeat'&&t.printed.includes('<*>')))
  assert(!transferred.some(t=>t.to==='Inplicative.knot'&&t.from==='Applicative.pure'))
  const zip=native('Zip.zip'), choose=native('Alt.<!>'), align=native('Semialign.align')
  assert.equal(new Set([zip,choose,align]).size,3)
  assert.equal(native('MonadZip.mzip'),zip)
  assert.notEqual(native('Apply.liftF2'),zip)
  assert.equal(zip.adapters['Apply.liftF2'],'lift (,)')
  for (const [k,f,op] of [['Apply.liftF2','×',(x,y)=>x*y],['MonadZip.mzip','min',Math.min],
      ['Zip.zip','min',Math.min],['Alternative.<|>','+',(x,y)=>x+y],['Semialign.align','max',Math.max]]) {
    assert.equal(members[k].count,f)
    assert.deepEqual(members[k].observed,lengths.flatMap(n=>lengths.map(m=>op(n,m))))
  }
  assert(lengths.includes(0)&&lengths.some(n=>n>2))
  assert(!members['ComonadApply.<@>'].count)
  for(const b of bags) {
    const keys=new Set(b.members)
    const seen=new Set()
    for(const k of keys) {
      assert.equal(b.logical.includes(k),['min','max'].includes(members[k].count))
      assert.equal(b.arithmetic.includes(k),['+','×'].includes(members[k].count))
    }
    for (const {left,right,laws,instances} of b.pairs) {
      assert(left!==right&&keys.has(left)&&keys.has(right))
      seen.add(JSON.stringify([left,right].sort()))
      for(const {from,to} of instances) assert(from!==to&&native(from)===native(to))
      for(const r of laws) {
        const refs=allLaws.find(l=>l.name===r.lawName &&
          (catalogue.concepts[ownerId(r.lawOwner)]?.laws??sets.get(ownerId(r.lawOwner))).includes(l)).identifiers
        for (const k of [left,right])
          assert(refs.some(v=>v.kind==='method'&&!v.instance&&v.class+'.'+v.name===k),k)
      }
    }
    assert.equal(seen.size,keys.size*(keys.size-1)/2)
    assert.equal(b.pairs.length,seen.size)
  }
  const checkLink=({left,right,laws})=>{
    assert(laws.length && left!==right)
    for(const r of laws){
      const owner=ownerId(r.lawOwner)
      const refs=(catalogue.concepts[owner]?.laws??sets.get(owner)).find(l=>l.name===r.lawName).identifiers
      for(const k of [left,right]) assert(refs.some(v=>v.kind==='method'&&!v.instance&&v.class+'.'+v.name===k),k)
    }
  }
  atlas.parallel.mixed.forEach(checkLink)
  for(const [a,b] of [['Plus.zero','Inplus.reject'],['Alt.<!>','Inalt.swerved']])
    assert(parallelPair(a,b).laws.length)
  assert.deepEqual(parallelPair('MonadZip.mzip','Monad.>>=').laws,[])
  assert.deepEqual(parallelPair('MonadZip.mzip','Zip.zip').laws,[])
  assert(parallelPair('MonadZip.mzip','Apply.liftF2').laws.some(r=>r.lawName==='Agreement with Apply pairing'))
  assert(parallelPair('ComonadZip.zip','Zip.zip').runs.includes('ComonadZip'))
  assert(choose.parameters.some(p=>p.to==='MonadPlus.mplus'&&p.law.lawOwner.set==='IdempotentSum'))
  assert(zip.parameters.some(p=>p.to==='MonadZip.mzip'&&p.law.lawOwner.set==='Product'))
  assert(parallelPair('Alt.<!>','Alternative.<|>').instances.some(q=>q.from==='Alt.<!>'&&
    q.law.lawName==='Associativity'&&q.printed.includes('<|>')&&!q.printed.includes('<!>')))
  assert(!parallelPair('Zip.zip','Alt.<!>').instances.length)
  const effect=k=>effects.find(e=>e.family==='Traversable.traverse'&&e.method===k)
  assert.deepEqual(effects.find(e=>e.method==='Crosswalk.sequenceL').missingIdentities,['Identity'])
  assert.equal(effect('Crosswalk.crosswalk').effect,'Align')
  assert.deepEqual(effect('Crosswalk.crosswalk').missingIdentities,['Identity'])
  assert.deepEqual(effect('Traversable1.traverse1').missingIdentities,[])
  assert.match(operationDetails(method('Crosswalk','crosswalk')), /no Align instance for Identity/)
  assert.match(operationDetails(pairing), /value="arithmetic">Sum or product/)
}

{
  assert.equal(sets.size,catalogue.lawSets.length)
  const proposed = new Set(raw.lawBook.statements.flatMap(s=>s.conclusions)
    .filter(d=>d.kind==='proposes' && d.contents.kind==='introduce').map(d=>d.contents.contents[0]))
  assert.deepEqual([...sets.keys()].filter(k=>!proposed.has(k)).sort(),['ApplicativeTransformation','ApplyTransformation'])
  assert.equal(sets.get('SingletonShape')[0].equation,'duplicate x ≡ x <$ x')
  assert(!catalogue.concepts.Comonad.laws.some(l=>l.name==='Singleton shape'))
  for (const laws of groups) assert.equal(new Set(laws.map(l=>l.name)).size,laws.length)
  for (const [key,owner,op] of [['ApplicativeTransformation','Applicative','<*>'],['ApplyTransformation','Apply','<.>']]) {
    const ls = sets.get(key)
    assert.deepEqual(ls.map(l => l.equation),[
      't (fmap f x) = fmap f (t x)', `t (f ${op} x) = t f ${op} t x`,
      ...(owner === 'Apply' ? [] : ['t (pure x) = pure x']),
    ].map(fixture))
    for (const law of ls) for (const r of law.identifiers) {
      assert.equal(r.kind,'method')
      assert.equal(r.class,r.name === 'fmap' ? 'Functor' : owner)
      method(r.class,r.name)
    }
  }
  for (const cls of ['Traversable','Traversable1','Bitraversable']) {
    const uses = catalogue.concepts[cls].laws.flatMap(l => l.premises.filter(p => p.kind === 'transformation'))
    assert.deepEqual(uses.map(p=>p.contents),Array(cls === 'Traversable' ? 2 : 1).fill([cls === 'Traversable1' ? 'ApplyTransformation' : 'ApplicativeTransformation',
      {kind:'variable',contents:'t'}]))
  }
}

const lawOf = (owner, name) => (catalogue.concepts[owner]?.laws ?? sets.get(owner)).find(l => l.name === name)
for (const [cls,local,owner,name] of [
  ['Divise','both','Divise','divise'], ['Divisible','both','Divisible','divide'],
  ['Conclude','route','Decide','decide'], ['Decidable','route','Decidable','choose'],
  ['Conclude','none','Conclude','conclude'], ['Decidable','none','Decidable','lose'],
]) {
  {
    const uses = catalogue.concepts[cls].laws.filter(l => l.identifiers.some(r => r.kind === 'local' && r.name === local))
    assert(uses.length)
    for (const law of uses) {
      const body = law.premises.find(p => p.kind === 'define' && p.contents[0] === local).contents[1]
      assert.equal(body.kind, 'apply')
      assert.deepEqual(body.contents[0], {kind:'ref',contents:{kind:'method',class:owner,name}})
      if (local === 'both') assert.equal(body.contents[1].kind,'lambda')
      else assert.equal(body.contents[1].contents.name,'id')
    }
  }
}
for (const name of ['id','.'])
  assert(refs('Category').some(r => r.kind === 'method' && r.class === 'Category' && r.name === name))
const identity = refs('Functor').find(r => r.kind === 'builtin' && r.name === 'id')
const categoryId = {kind:'method', class:'Category', name:'id'}
const identities = (cls, name) => lawOf(cls,name).identifiers.filter(r => r.name === 'id')
assert(identity)
assert.deepEqual(identities('Arrow','Identity'), [identity, categoryId])
for (const [cls, law] of [['Arrow','Independence'], ['ArrowChoice','Independence'], ['ArrowLoop','Sliding']])
  assert.deepEqual(identities(cls,law), [identity,identity])
assert.deepEqual(identities('ArrowApply','Evaluation'), [categoryId])
assert(refs('Monoidal').some(r => r.kind === 'presentation' && r.class === 'Applicative' && r.name === 'unit'))
{
  for (const c of Object.values(catalogue.concepts).filter(c=>c.kind==='presentation')) {
    for (const law of c.laws) assert(law.identifiers.some(r=>r.kind==='presentation'),law.name)
  }
  {
    for (const [form,owner,op] of [['Monoidal','Applicative','pair'],['Unit & join','Monad','join']]) {
      for (const name of ['Associativity','Naturality','Left unit','Right unit'])
        assert(lawOf(form,name).identifiers.some(r=>r.kind==='presentation' && r.class===owner && r.name===op),form+' '+name)
    }
    assert.deepEqual(catalogue.concepts['Sum unit'].laws.map(l=>l.name),['Left unit','Right unit'])
  }
  const alt = interactions.find(i=>i.title==='Alternative')
  {
    const requirements = catalogue.concepts.Alternative.laws.filter(l =>
      l.identifiers.some(r => r.class==='Alternative' && ['some','many'].includes(r.name)))
    assert(requirements.length >= 2)
    for (const l of requirements) assert(alt.laws.some(e => e.law.lawOwner.class==='Alternative' && e.law.lawName===l.name))
  }
  const verdict = name=>alt.laws.find(l=>l.law.lawName===name).status
  assert.equal(verdict('Left distribution (Apply)'),'Checked')
  assert.equal(verdict('Distribution over argument choice'),'Counterexample')
  assert.equal(verdict('Associativity'),'Open')
}
const sources = catalogue.lawSources

function attribution(id,name) {
  const credit = (sources[id]?.status ?? catalogue.lawCredits[id])[name]

  assert(['Required','Convention','Named','Ideal','Refuted','Conjecture'].includes(credit.verdict),id+' '+name)
  assert(!('readings' in credit))
  if (credit.source) {
    assert.equal(credit.verdict,credit.source === 'Proposed' ? 'Conjecture' : 'Required')
    return {source:credit.source,kind:credit.kind}
  }
  return {readings:lawLocations.get(id)?.get(name)}
}

// Independent regression fixtures for the original prose interpretations.
const verbal = new Map([
  ["Foldable · Maximum on nonempty inputs", "null t = False  ⇒  Just (maximum t) = fmap getMax (foldMap' (Just . Max) t)"],
  ["Foldable · Minimum on nonempty inputs", "null t = False  ⇒  Just (minimum t) = fmap getMin (foldMap' (Just . Min) t)"],
  ["Alternative · Associativity", "(x <|> y) <|> z = x <|> (y <|> z)"],
  ["Monad · Injection", "pure = return"],
  ["MonadPlus · Monoid identity", "mplus mzero m = m = mplus m mzero"],
  ["MonadPlus · Associativity", "mplus (mplus x y) z = mplus x (mplus y z)"],
  ["Semigroup · Associativity", "x <> (y <> z) = (x <> y) <> z"],
  ["Monoid · Identity of mappend", "mappend mempty x = x = mappend x mempty"],
  ["Monoid · Associativity of mappend", "mappend (mappend x y) z = mappend x (mappend y z)"],
  ["ArrowPlus · Associativity", "(f <+> g) <+> h = f <+> (g <+> h)"],
  ["ArrowPlus · Identity", "zeroArrow <+> f = f = f <+> zeroArrow"],
  ["Sum · Agreement with Alternative", "(<!>) = (<|>)"],
  ["Zero · Agreement with Alternative", "zero = empty"],
  ["Semigroupoid · Associativity", "o h (o g f) = o (o h g) f"],
  ["Divise · Associativity of splitting", "let both = divise (\\a -> (a, a)) in\nboth (both x y) z = both x (both y z)"],
  ["Decide · Reassociation", "let route = decide id in\nlet assocsum = either (either Left (Right . Left)) (Right . Right) in\nroute (route x y) z = contramap assocsum (route x (route y z))"],
  ["Divisible · Left unit", "let both = divide (\\a -> (a, a)) in\nboth conquer x = x"],
  ["Divisible · Right unit", "let both = divide (\\a -> (a, a)) in\nboth x conquer = x"],
  ["Decidable · Left unit", "let route = choose id in\nlet none = lose id in\nroute none x = contramap (either absurd id) x"],
  ["Decidable · Right unit", "let route = choose id in\nlet none = lose id in\nroute x none = contramap (either id absurd) x"],
  ["Inply · Pairing", "gathered = gather (,) id"],
  ["Inply · Reshaping", "gather f g x y = invmap (uncurry f) g (gathered x y)"],
  ["Inplicative · Left unit", "invmap snd ((,) ()) (gathered (knot ()) x) = x"],
  ["Inplicative · Right unit", "invmap fst (\\a -> (a, ())) (gathered x (knot ())) = x"],
  ["Inalt · Tagged choice", "swerved = swerve Left Right id"],
  ["Inalt · Reshaping", "swerve l r split x y = invmap (either l r) split (swerved x y)"],
  ["Inplus · Left unit", "invmap (either absurd id) Right (swerved (reject id) x) = x"],
  ["Inplus · Right unit", "invmap (either id absurd) Left (swerved x (reject id)) = x"],
  ["Align · Left unit", "align nil = fmap That"],
  ["Align · Right unit", "\\x -> align x nil = fmap This"],
  ["RepeatWithIndex · With Representable", "irepeat = tabulate"],
  ["Adjunction · Round trip", "rightAdjunct . leftAdjunct = id"],
  ["Adjunction · Reverse round trip", "leftAdjunct . rightAdjunct = id"],
  ["Contra.Adjunction · Round trip", "rightAdjunct . leftAdjunct = id"],
  ["Contra.Adjunction · Reverse round trip", "leftAdjunct . rightAdjunct = id"],
])

const comparison = text => text.trim().replace(/\s+/gu,' ').replaceAll('≡','=')

function verifyLink({passage,equation,rendered,printed,reasons},term) {
  assert(equation?.trim() && passage.includes(equation))
  assert.equal(printed,term)
  assert.equal(reasons.length === 0,comparison(rendered) === comparison(term))
  for (const r of reasons) {
    assert(['erratum','restated','notation','formalised','interpretation'].includes(r.kind))
    assert(r.contents.trim())
  }
}
{
  const examples = [
    [{kind:'moduleSource',contents:['pkg','2','A.B']},'https://hackage-content.haskell.org/package/pkg-2/docs/src/A.B.html#line-5'],
    [{kind:'release',contents:['pkg','1']},'https://hackage.haskell.org/package/pkg-1'],
    [{kind:'releaseFile',contents:['pkg','2','README.md']},'https://hackage-content.haskell.org/package/pkg-2/src/README.md'],
    [{kind:'gitRevision',contents:['https://github.com/a/b','a'.repeat(40),'x.md']},'https://github.com/a/b/blob/'+'a'.repeat(40)+'/x.md#L5'],
    [{kind:'arXiv',contents:['1202.2919v1','a'.repeat(64)]},'https://arxiv.org/abs/1202.2919v1'],
    [{kind:'doi',contents:['10.1234/paper','a'.repeat(64)]},'https://doi.org/10.1234/paper'],
    [{kind:'doi',contents:'10.1234/paper'},'https://doi.org/10.1234/paper'],
    [{kind:'arXiv',contents:'1202.2919v1'},'https://arxiv.org/abs/1202.2919v1'],
    [{kind:'retrieved',contents:['https://site','2025-01-01',null,null]},'https://site'],
    [{kind:'retrieved',contents:['https://site','2025-01-01','https://archive',null]},'https://archive'],
  ]
  assert.deepEqual(new Set(examples.map(([p])=>p.kind)),new Set(raw.lawBook.pinVocabulary))
  for (const [pin,url] of examples) assert.equal(pinLink(pin,undefined,5)[1],url)
  const fragment = pinLink({kind:'moduleSource',contents:['pkg','2','A.B']},undefined,5,'-- x == g y')[1]
  assert(fragment.endsWith('#line-5:~:text=%2D%2D%20x%20%3D%3D%20g%20y'))
}

// Check the tree independently of the flat index consumed by the inspector.
// Derive section and publication addresses from the record. Class and method
// inventories come from the catalogue and GHC's declared provisions.
function auditBook(classes) {
  const { lawRecord, lawCredits, packages, concepts } = catalogue
  function unpack(ps) {

    const rows = [], seen = new Set()
    for (const {quotationText,assertions} of ps) {
      const site = JSON.stringify([quotationText,assertions[0]?.pin,assertions[0]?.firstLine])
      assert(quotationText.trim() && assertions.length && !seen.has(site))
      seen.add(site)
      for (const a of assertions) rows.push({passage:quotationText,...a})
    }
    return rows
  }
  const documents = lawRecord?.documents?.map(d => {

    const locations = new Set()
    return {...d,entries:d.entries.flatMap(([at,ps]) => {
      assert(ps.length && !locations.has(JSON.stringify(at)))
      locations.add(JSON.stringify(at))
      return unpack(ps).map(row => [at,row])
    })}
  })

  assert(documents)
  const owners = new Map(catalogue.relationships.filter(r => r.kind === 'equivalence')
    .map(r => [r.presentationId,r.classId]))
  const transformations = { ApplicativeTransformation: 'Applicative', ApplyTransformation: 'Apply' }
  function lawKey({lawClass,lawOwner,lawName}) {
    if (lawOwner) {
      assert.equal(Object.keys(lawOwner).length,1)
      const [kind] = Object.keys(lawOwner)
      const id = lawOwner[kind]
      assert(kind === 'class' ? classes.includes(id) : kind === 'presentation' ? owners.has(id) :
        kind === 'set' && sets.has(id))
      return [id,lawName]
    }
    const {kind,contents} = lawName
    assert(classes.includes(lawClass))
    if (kind === 'classLaw') return [lawClass,contents]
    const [id] = contents
    assert(['presentationLaw','transformationLaw'].includes(kind))
    assert.equal(lawClass,kind === 'presentationLaw' ? owners.get(id) : transformations[id])
    return contents
  }
  const book = new Map([...Object.entries(concepts).map(([k,c]) => [k,c.laws]), ...sets])
  assert.deepEqual(Object.keys(lawCredits).sort(), [...book.keys()].filter(k => !classes.includes(k)).sort())
  // Keep the original regression corpus as independent printer fixtures.
  // None of these equations participates in resolving an assertion.
  if (raw.lawBook) {
    const printed = new Map([...book].flatMap(([id,ls]) =>
      ls.map(l => [id + ' · ' + l.name,l.equation])))
    for (const [label,text] of verbal) assert.equal(printed.get(label),fixture(text),label)
  }
  const key = ({kind, contents}) => JSON.stringify([kind, contents])
  const links = new Map()
  const expected = new Map()
  const recorded = new Map()
  const address = (kind,contents) => key({kind,contents})
  for (const id of classes) {
    if (documents) {
      links.set(address('classTarget',id),[])
      links.set(address('moduleTarget',concepts[id].module),[])
    }
    const pkg = concepts[id].package
    expected.set(address('classDoc',id),pkg)
    for (const edge of byClass.get(id) ?? []) if (edge.basis === 'declared')
      expected.set(address('methodDoc',[id,edge.witness]),pkg)
  }
  const papers = Object.entries(concepts).filter(([,c]) => c.source?.kind === 'paper')
  if (lawRecord) {
    assert.equal(catalogue.lawReadings,undefined)
    assert.deepEqual(lawRecord.packages.map(p => p.name).sort(),Object.keys(packages).sort())
    assert(lawRecord.documents.every(d => d.pin.kind !== 'moduleSource'))
    for (const {name:pkg, version, modules} of lawRecord.packages) {
      assert.equal(version,packages[pkg])
      const names = classes.filter(id => concepts[id].package === pkg).map(id => concepts[id].module)
      const referenced = raw.lawBook?.claims.filter(d => d.kind === 'refers').map(d => d.contents[0])
        .map(t => t.kind === 'within' ? t.contents[0] : t).filter(t => t.kind === 'moduleTarget').map(t => t.contents) ?? []
      assert.deepEqual(modules.map(m => m.name).sort(),[...new Set([...names,...referenced.filter(n => modules.some(m => m.name===n))])].sort())
      for (const m of modules) {
        {
          if (!links.has(address('moduleTarget',m.name))) links.set(address('moduleTarget',m.name),[])
          for (const [name,ps] of m.instances ?? []) {
            const at = address('instanceDoc',[m.name,name])
            expected.set(at,pkg)
            recorded.set(at,unpack(ps))
          }
          const header = address('moduleHeader',m.name)
          expected.set(header,pkg)
          recorded.set(header,unpack(m.header))
          for (const [k,ps] of m.sections) {
            const at = address('moduleSection',[m.name,k])
            assert(k.trim() && !expected.has(at))
            expected.set(at,pkg)
            recorded.set(at,unpack(ps))
          }
          for (const [cls,doc,methods] of m.additional ?? []) {
            for (const [at,ps] of [[address('otherClassDoc',[m.name,cls]),doc],
                ...methods.map(([n,rows]) => [address('otherMethodDoc',[m.name,cls,n]),rows])]) {
              if (ps) {
                expected.set(at,pkg)
                recorded.set(at,unpack(ps))
              }
            }
          }
          for (const [n,ps] of m.functions ?? []) if (ps) {
            const at = address('functionDoc',[m.name,n])
            expected.set(at,pkg)
            recorded.set(at,unpack(ps))
          }
        }
        if (m.seeAlso) {
          assert(m.seeAlso.length)
          const at = address('moduleSection',[m.name,'See also'])
          expected.set(at,pkg)
          recorded.set(at,m.seeAlso)
        }
        assert.deepEqual(m.classes.map(c => c.name).sort(),
          classes.filter(id => concepts[id].package === pkg && concepts[id].module === m.name).sort())
        for (const {name:id,doc,methods} of m.classes) {
          {
            const source = m.sections.filter(([,ps]) => unpack(ps).some(({disposition:d}) =>
              d.kind==='written' && lawKey(d.contents)[0] === id &&
              (raw.lawBook?.articles[id]?.[1]?.kind !== 'forLaw' || lawKey(d.contents)[1] === raw.lawBook.articles[id][1].contents)))
            assert.equal(entries[id].section,source.length === 1 ? source[0][0] : undefined)
          }
          recorded.set(address('classDoc',id),unpack(doc))
          const declared = (byClass.get(id) ?? []).filter(e => e.basis === 'declared').map(e => e.witness)
          assert.deepEqual(methods.map(([name]) => name).sort(),declared.sort(),id)
          for (const [name,claims] of methods) recorded.set(address('methodDoc',[id,name]),unpack(claims))
        }
      }
    }
    if (documents) {
      assert.equal(lawRecord.papers,undefined)
      assert.equal(new Set(documents.map(d => d.citation.url)).size,documents.length)
      for (const {kind,citation,entries:claims,pin} of documents) {
        if (['arXiv','doi','retrieved'].includes(pin.kind))
          assert.match(pin.contents.at(-1),/^[0-9a-f]{64}$/i)
        const {title,authors,year,url} = citation
        assert.equal(kind,undefined)
        assert(title.trim() && url.trim() && authors.every(a => a.trim()))
        if (year !== undefined) assert(Number.isInteger(year) && year > 0)
        links.set(address('documentTarget',citation),[])
        assert(claims.length)
        for (const [at,entry] of claims) {
          if (at.kind === 'page') assert(Number.isInteger(at.contents) && at.contents > 0)
          else assert(['section','equation'].includes(at.kind) && at.contents.trim())
          const k = address('publication',[citation,at])
          expected.set(k,null)
          if (!recorded.has(k)) recorded.set(k,[])
          recorded.get(k).push(entry)
        }
      }
      for (const [id,{source}] of papers) {
        const url = source.citation.url
        const doc = documents.find(d => d.citation.url === url)
        assert(['arXiv','doi'].includes(doc.pin.kind))
        const claims = doc.entries.filter(([,e]) =>
          e.disposition.kind === 'written' && lawKey(e.disposition.contents)[0] === id)
        assert(claims.length)
        {
          for (const [location] of claims)
            assert.deepEqual(source,{kind:'paper',citation:doc.citation,location})
          assert.equal(entries[id].url,pinLink(doc.pin)[1])
        }
        if (id === 'Monoidal') {
          assert.deepEqual(doc.citation.authors,['Conor McBride','Ross Paterson'])
          assert.equal(doc.citation.year,2008)
          assert.match(entries[id].mod,/McBride.*Paterson/)
          assert.match(url,/Applicative\.pdf$/)
          assert(claims.some(([at]) => at.kind === 'section' && at.contents === '7'))
        }
      }
      {
        assert(papers.some(([id]) => id === 'Monoidal'))
        assert(documents.every(d => !d.citation.url.includes('#page=')))
        const paper = documents.find(d => d.citation.title === 'An Investigation of the Laws of Traversals')
        assert(['arXiv','doi'].includes(paper.pin.kind))
        assert.deepEqual(paper.citation.authors,['Mauro Jaskelioff','Ondrej Rypacek'])
        assert.equal(paper.citation.year,2012)
        assert.equal(paper.citation.url,'https://arxiv.org/pdf/1202.2919')
        const related = recorded.get(address('moduleSection',['Data.Traversable','also']))
        assert(related.some(({passage,disposition:d}) =>
          d.kind === 'refers' && key(d.contents[0]) === address('documentTarget',paper.citation)))
        const names = paper.entries.map(([at,e]) => {
          assert.deepEqual(at,{kind:'page',contents:45})
          assert.equal(e.disposition.kind,'written')
          const [id,name] = lawKey(e.disposition.contents)
          assert.equal(id,'Traversable')
          const credits = attribution('Traversable',name).readings
          // A class may have readings in several sections. Follow this
          // particular law to its module and check the declaration there.
          const cites = (location,law) => location.kind === 'moduleSection' &&
            location.contents[0] === concepts[id].module && recorded.get(key(location))?.some(({disposition:d}) => {
              if (d.kind !== 'written') return false
              const [owner,title] = lawKey(d.contents)
              return owner === id && title === law
            })
          const sections = credits.filter(location => cites(location,name))
          assert.equal(sections.length,1,name)
          const [section] = sections
          assert(!cites(section,'missing law'))
          if (entries[id].section) assert.equal(section.contents[1],entries[id].section)
          return name
        })
        assert.deepEqual(names.sort(),['Composition','Identity','Naturality'])
      }
    } else {
      assert.deepEqual(lawRecord.papers.map(p => p.citation.owner).sort(),papers.map(([id]) => id).sort())
      for (const {citation:{owner,title,url},entries:claims} of lawRecord.papers) {
        assert.deepEqual(concepts[owner].source,{kind:'paper',title,url})
        assert(claims.length)
        for (const [at,entry] of claims) {
          assert(at.trim())
          const k = address('publication',[owner,at])
          expected.set(k,null)
          if (!recorded.has(k)) recorded.set(k,[])
          recorded.get(k).push(entry)
        }
      }
    }
  } else {
    for (const [id,{section}] of Object.entries(sources)) if (section) {
      const {module,package:pkg} = concepts[id]
      expected.set(address('moduleSection',[module,section]),pkg)
    }
    for (const [id] of papers) expected.set(address('publication',id),null)
  }

  const claims = new Set()
  const pending = new Set()
  for (const {source, entries:rows} of lawReadings) {
    const [pkg,version,location,at] = source.contents
    const cited = source.kind === 'citation'
    const doc = source.kind === 'document'
    const here = doc ? address('publication',[pkg,version])
      : cited ? address('publication',lawRecord ? [pkg,at] : pkg) : key(location)
    let target = here
    if (doc) {
      target = address('documentTarget',pkg)
    } else if (cited) {
      assert.deepEqual(concepts[pkg].source,{kind:'paper',title:version,url:location})
      if (pkg === 'Monoidal') {
        assert.match([version,at].join(' '),/McBride.*Paterson.*Section 7/)
        assert.match(location,/Applicative\.pdf#page=/)
      }
    } else {
      assert.equal(source.kind,'haddock')
      if (documents) {
        const {kind,contents} = location
        target = kind === 'moduleHeader' ? address('moduleTarget',contents)
          : ['moduleSection','instanceDoc','functionDoc','otherClassDoc','otherMethodDoc'].includes(kind) ? address('moduleTarget',contents[0])
          : address('classTarget',kind === 'classDoc' ? contents : contents[0])
      }
      assert.equal(expected.get(here),pkg)
      assert.equal(version,packages[pkg])
    }
    assert(expected.delete(here),here)
    if (lawRecord) assert.deepEqual(rows,recorded.get(here))
    if (documents) assert(links.has(target),target)
    else links.set(here,[])
    for (const row of rows) {
      const {passage,code,equation,disposition} = row
      {
        assert(Number.isInteger(row.firstLine) && row.firstLine > 0)
        assert(pinLink(row.pin)[1].startsWith('https://'))
        assert.equal('printed' in row,disposition.kind === 'written')
      }
      assert(passage.trim())
      const literal = lawRecord ? equation : code
      if (literal !== undefined) assert(literal.trim() && passage.includes(literal))
      if (lawRecord) assert.equal(code,undefined)
      if (disposition.kind === 'proposes') {
        assert(!equation)
        const {kind,contents:[from,to]} = disposition.contents
        const levels = raw.hierarchy.projection.assessments
        if (kind==='restate') {
          assert(levels['restate/'+from+'/'+to])
        } else {
          assert.equal(kind,'requireParent')
          assert(levels['edge/'+from+'/'+to])
        }
        continue
      }
      const [owner,name] = documents && disposition.kind === 'written'
        ? lawKey(disposition.contents) : disposition.contents
      if (disposition.kind === 'written') {
        const printed = book.get(owner).find(l => l.name === name).equation
        {
          verifyLink(row,printed)
          assert(quotesFor(owner,name).includes(row))
        }
        claims.add(JSON.stringify([owner,name,here]))
      } else {
        assert(name.trim())
        if (disposition.kind === 'refers') {
          if (owner.at) assert(['section','page','equation'].includes(owner.at.kind) && owner.at.contents)
          if (['pinned','packageFile'].includes(owner.kind)) pending.add(owner.unread)
          if (owner.kind === 'pinned') {
            const {kind,contents} = owner.contents
            if (kind === 'gitRevision') {
              assert.match(contents[0],/^https:/)
              assert.match(contents[1],/^[0-9a-f]{40}$/)
              assert(contents[2] && !contents[2].includes('..'))
            } else assert(['doi','arXiv','release','releaseFile','moduleSource','archived','retrieved'].includes(kind))
          } else if (owner.kind === 'packageFile') assert(packages[owner.contents[0]] && owner.contents[1])
          else links.get(target).push(key(owner))
        }
        else {
          const reasons = { omitted:['Deprecated','InstanceSpecific'], outside:['Leastness','Operational','Totality','Complexity','QuantifiedHypothesis'] }
          assert(reasons[disposition.kind].includes(owner))
        }
      }
    }
  }
  {
    for (const [id,{kind,contents}] of raw.lawBook.pending) {
      if (kind === 'release' || (kind === 'releaseFile' && /^readme(?:[.]|$)/i.test(contents[2]))) {
        assert.equal(contents[1],packages[contents[0]])
        pending.add(id)
      }
    }
    assert.deepEqual([...pending].sort(),raw.lawBook.pending.map(([id]) => id).sort())
  }
  assert.deepEqual([...expected.keys()],[])
  const active = new Set(), visited = new Set()
  function visit(at) {
    if (visited.has(at)) return
    assert(links.has(at) && !active.has(at),at)
    active.add(at)
    links.get(at).forEach(visit)
    active.delete(at)
    visited.add(at)
  }
  for (const at of links.keys()) visit(at)
  for (const [id,laws] of book) {
    const labels = sources[id]?.status ?? lawCredits[id]
    assert.deepEqual(Object.keys(labels).sort(),laws.map(l => l.name).sort())
    for (const name of Object.keys(labels)) {
      const credit = attribution(id,name)
      if (credit.readings) {
        assert.deepEqual(Object.keys(credit),['readings'])
        assert(credit.readings.length)
        for (const loc of credit.readings)
          assert(claims.delete(JSON.stringify([id,name,key(loc)])), id + ' · ' + name)
      } else {
        assert.deepEqual(quotesFor(id,name),[])
        assert(['Derived','Proposed','Corrected'].includes(credit.source))
        assert(['Structural','Coherence'].includes(credit.kind))
      }
    }
  }
  assert.deepEqual([...claims],[])
  const from = (cls,method) => lawReadings.find(({source:{contents:[,,l]}}) =>
    l.kind === (method ? 'methodDoc' : 'classDoc') && key(l) === key({kind:l.kind,contents:method?[cls,method]:cls})).entries
  {
    const at = (module,section) => recorded.get(section ? address('moduleSection',[module,section]) :
      address('moduleHeader',module))
    for (const [mod,section] of [['Data.Monoid'],['Data.Semigroup'],['Data.Functor.Contravariant.Divisible','divisible'],
      ['Data.Functor.Contravariant.Divisible','decidable'],['Data.Functor.Extend','definition']])
      assert(at(mod,section).some(e => e.disposition.kind==='written'))
    const fold = lawOf('Foldable','Right fold via list')
    assert.equal(fold.equation,fixture('foldr f z = List.foldr f z . toList'))
    {
      assert(from('Foldable','foldr').some(e => e.disposition.contents.lawName === fold.name))
      {
        for (const law of allLaws)
          assert.doesNotMatch(law.equation, /let \w+ = \\(\w+) -> \w+ \1 in\b/)
        const traversal = lawOf('Traversable','Empty constant traversal')
        assert.equal(traversal.equation,fixture('null ts = True  ⇒  traverse g ts = Const mempty'))
        assert(traversal.identifiers.some(r => r.name === 'traverse'))
      }
      const references = from('Witherable').filter(e => e.disposition.kind === 'refers')
        .map(e => e.disposition.contents[0])
      function checkFiles(targets, readings) {
        for (const path of ['Laws.md','Properties.md']) {
          const file = documents.find(d => d.pin.kind==='gitRevision' && d.pin.contents[2]===path)
          assert(file && file.entries.length, 'Missing document '+path)
          assert(targets.some(t=>t.kind==='documentTarget' && t.contents.url===file.citation.url),
            'Unresolved document '+path)
          for (const [at,entry] of file.entries) {
            assert(readings.some(({source,entries}) => source.kind==='document' &&
              key(source.contents)===key([file.citation,at]) && entries.some(e => e.firstLine===entry.firstLine && e.passage===entry.passage)), 'Missing reading '+path)
            assert(pinLink(file.pin,undefined,entry.firstLine)[1].endsWith('#L'+entry.firstLine))
          }
        }
      }
      const sourcesRead = entries.Witherable.readings
      checkFiles(references,sourcesRead)
      assert.throws(()=>checkFiles([],sourcesRead),/Unresolved document/)
      assert.throws(()=>checkFiles(references,sourcesRead.filter(r=>r.entries.some(e=>
        e.disposition.kind==='written'))),/Missing reading Properties/)
      const suggestions = from('MonadFail').filter(e => e.wording?.kind === 'ideal')
      assert(suggestions.length)
      for (const {disposition,wording} of suggestions) {
        assert.equal(wording.kind,'ideal')
        assert(catalogue.lawCases.some(t => t.supportId.startsWith('search/') && t.outcome === 'Differs' &&
          !t.binds && JSON.stringify(t.law) === JSON.stringify(disposition.contents)))
      }
      for (const [,ls] of book) for (const law of ls) assert(!law.equation.includes('Function.'))
    }
    assert.deepEqual(fold.identifiers.filter(r => r.name === 'foldr').map(r => r.instance),[undefined,'List'])
    const classOf = new Map([...raw.lawBook.contexts,...raw.relationships.filter(e=>e.kind==='equivalence').map(e=>[e.presentationId,e.classId])])
    for (const c of catalogue.lawCases) {
      const [owner,law] = lawKey(c.law)
      assert(lawOf(owner,law))
      assert.equal(concepts[classOf.get(owner) ?? owner].instances.filter(i => i.type === c.instance).length,1)
      assert(c.input && c.left && c.right)
      assert.equal(c.outcome,c.left === c.right ? 'Agrees' : 'Differs')
    }
    if (raw.lawBook) {
      const {blocks,quotations,symbols,claims:links,observations,editorial} = raw.lawBook

      assert.equal(new Set(quotations).size,quotations.length)
      for (const table of [symbols.map(([r]) => r),links])
        assert.equal(new Set(table.map(r => JSON.stringify(r))).size,table.length)
      assert(Object.values(raw.concepts).every(c => !('laws' in c || 'source' in c || 'module' in c)))
      const written = new Map()
      const label = r => r.proposal ?? JSON.stringify(lawKey(r))
      for (const {entries} of lawReadings) for (const {passage,disposition,wording} of entries) {
        if (disposition.kind !== 'written') continue
        const k = label(disposition.contents)
        if (!written.has(k)) written.set(k,[])
        written.get(k).push({passage,...wording})
      }
      const local = raw.lawBook.statements.flatMap(s => s.conclusions.map(d => ({...d,text:s.rationale})))
      const ourLaws = local.filter(a => a.kind === 'original').map(a => a.contents)
      const originals = new Map(ourLaws.map(([r,source]) => [label(r),source]))
      const reasons = new Map(local.filter(a => a.kind === 'supports').map(({contents:[id,r,result],text}) =>
        [id,{law:label(r),result,text}]))
      for (const {contents:[law,name,role],text} of local.filter(a=>a.kind==='models'))
        reasons.set(['model',law,name].join('/'),{law,text,result:role==='Witness'?'Agrees':'Differs'})
      const assessments = new Map(raw.lawAssessment?.map(([r,scope,bad]) => [label(r),{scope,bad}]))
      {
        assert.equal(assessments.size,blocks.flatMap(b => b.definitions).length)
        {
          const keys = Object.values(concepts).flatMap(c => c.instances?.map(i => i.key) ?? [])
          assert(!JSON.stringify(keys).includes('GHC.Internal.'))
          {
            const addresses = [keys, ...reasons.keys(), ...observations.map(t => [t.support,t.instance]),
              ...raw.lawBook.trials.map(([,heads]) => heads), ...raw.lawAssessment.map(([,scope,bad]) => [scope,bad])]
            assert.doesNotMatch(JSON.stringify(addresses), /-internal[:-]|[:.]Internal\./)
            const heads = concepts.Functor.instances.flatMap(i => i.key ?? [])
            for (const key of ['base:GHC.Generics.Par1','base:GHC.Generics.:*: a b','base:GHC.Conc.STM',
              'base:Data.Tuple.Solo','containers:Data.Sequence.Seq','nonempty-containers:Data.Sequence.NonEmpty.NESeq'])
              assert(heads.includes(key), key)
            const max = concepts.Monoid.instances.filter(i => /\bMax a\)$/.test(i.type))
            assert.deepEqual(max.map(i => i.key),[['base:Data.Semigroup.Max a']])
            for (const c of Object.values(concepts).filter(c => c.kind === 'class'))
              for (const i of c.instances) {
                assert(i.key.length > 0 && i.key.every(k => k.trim()))
                const visible = i.type
                assert.doesNotMatch(visible, /(?:^|\.)Internal\.|-internal[:-]/)
              }
          }
          {
            for (const [r] of symbols) if (r.kind === 'builtin')
              assert.doesNotMatch(r.module+'.'+r.name, /(?:^|\.)Internal\.|-internal[:-]/)
          }
          const last = concepts.Alt.instances.filter(i => /\bLast$/.test(i.type))
          assert(last.length >= 2)
          assert.equal(new Set(last.map(i => JSON.stringify(i.key))).size,last.length)
          assert(last.every(i => i.key[0].includes(':')))
        }
        const context = owner => owner.class ?? (owner.presentation
          ? raw.relationships.find(e=>e.presentationId===owner.presentation).classId
          : raw.lawBook.contexts.find(([k])=>k===owner.set)[1])
        assert(raw.lawBook.trials.length)
        for (const [r,heads] of raw.lawBook.trials) {
          assert(assessments.has(label(r)) && heads.length)
          const keys = concepts[context(r.lawOwner)].instances.map(i => JSON.stringify(i.key))
          for (const [h,n] of heads) assert(n>0 && keys.includes(JSON.stringify(h)))
        }
        for (const id of reasons.keys()) assert(observations.some(t => t.support === id))
        {
          assert(!('observations' in raw.hierarchy.evidence))
          const models = observations.filter(t => t.subject.proposal)
          assert(models.length && models.some(t => t.left !== t.right))
          for (const t of models) {
            const reason = reasons.get(t.support)
            assert(reason.text.trim() && reason.law === t.subject.proposal)
            const outcome = t.left === t.right ? 'Agrees' : 'Differs'
            {
              const row = raw.hierarchy.projection.assessments[reason.law][3].find(([h])=>h[0]===t.instance[0])
              assert.equal(row[2]==='Falsified',reason.result!==outcome)
            }
            assert(raw.hierarchy.projection.assessments[reason.law])
          }
          for (const [r,scope,,level,heads] of raw.lawAssessment) {
            assert.equal(level,['Desirable','AllInstances'].includes(scope)?'ByLaws':'ByType')
            const cases = observations.filter(t=>!t.subject.proposal && label(t.subject)===label(r))
            const same = (x,y)=>JSON.stringify(x)===JSON.stringify(y)
            for (const row of cases)
              assert.equal(heads.filter(([head])=>same(head,row.instance)).length,1)
            const id = Object.values(r.lawOwner)[0]
            const credit = (sources[id]?.status ?? lawCredits[id])[r.lawName]
            assert(!('level' in credit))
            for (const c of credit.carriers) {
              const declared = concepts[context(r.lawOwner)].instances.find(i=>same(i.key,c.head))
              if (declared) assert.equal(c.instance,declared.type)
              else {
                assert(['Untested','LazyOnly','Falsified'].includes(c.finding))
                assert.match(c.instance,/no catalogued instance/)
                assert(!cases.some(t=>same(t.instance,c.head)))
              }
            }
            assert.deepEqual(credit.carriers.map(c=>[c.head,c.level,c.finding]),heads)
            for (const [head,l,f] of heads) {
              const here = cases.filter(t=>same(t.instance,head))
              if (here.some(t=>t.left!==t.right)) assert.deepEqual([l,f],['ByType','Falsified'])
              if (['Proved','Checked'].includes(l)) {
                assert.equal(f,'Passed')
                assert(here.some(t=>witnessResult(t)===l))
              }
              const generic = credit.shapes.some(t=>same(t.head,head))
              assert.notEqual(f,'SampleOnly')
              if (f==='GenericAgreement') {
                assert(here.some(t=>t.scope.kind==='sampled'))
                assert(generic)
              }
              if (f==='Vacuous') assert(here.length && here.every(t=>witnessResult(t)==='Vacuous'))
            }
          }
        }
      }
      const failures = new Set()
      for (const {owner,definitions} of blocks) for (const def of definitions) {
        assert.deepEqual(Object.keys(def).sort(),['name','premises','terms'])
        const id = Object.values(owner)[0]
        const k = JSON.stringify([id,def.name])
        const rows = written.get(k) ?? []
        assert.notEqual(!!rows.length,originals.has(k),k)
        const credit = (sources[id]?.status ?? lawCredits[id])[def.name]
        const kinds = new Set(rows.map(r => r.kind))
        const expected = originals.has(k) ? (originals.get(k)==='Proposed' ? 'Conjecture' : 'Required')
          : kinds.has('required') ? 'Required' : kinds.has('ideal') ? 'Ideal'
          : kinds.has('only') ? 'Named' : kinds.has('denial') ? 'Refuted' : 'Qualified'
        assert.equal(credit.verdict,expected,k)
        const names = rows.filter(r => r.kind === 'only').flatMap(r => r.contents)
        const labels = names.map(([,args,base]) => [base,...args].join(' '))
        assert.deepEqual(new Set(credit.named ?? []),new Set(labels))
        const cases = observations.filter(t => label(t.subject ?? t.law) === k)
        const only = names.map(([n,args]) => [n,...args.map((_,i) => String.fromCharCode(97+i))].join(' '))
        const heads = kind => rows.filter(r => r.kind === kind).flatMap(r => r.contents)
          .map(([n,args]) => [n,...args.map((_,i) => String.fromCharCode(97+i))].join(' '))
        const lazy = heads('upToLaziness')
        const eligible = head => !lazy.includes(head[0]) && (expected === 'Required' || (head.length === 1 && only.includes(head[0])))
        const failed = cases.filter(t => t.left !== t.right && eligible(t.instance))
        const {bad,scope} = assessments.get(k)
        assert.equal(scope,{Required:'AllInstances',Named:'Restricted',Ideal:'Desirable',
          Refuted:'Refuted',Conjecture:'Conjecture',Qualified:'Qualified'}[expected])
        assert.deepEqual(new Set(bad.map(h => JSON.stringify(h))),new Set([...failed.map(t => JSON.stringify(t.instance)),...heads('failsAt').map(n => JSON.stringify([n]))]))
        for (const {passage,contents:[id,...ranges]} of rows.filter(r => r.kind === 'denial')) {
          const witness = cases.find(t => t.support === id)
          assert(witness && witness.left !== witness.right)
          assert.deepEqual(ranges,[])
        }
        for (const t of cases) {
          assert(!('outcome' in t))
          const reason = reasons.get(t.support)
          if (reason) {
            assert(reason.text.trim() && reason.law === k)
            assert.equal(reason.result,t.left === t.right ? 'Agrees' : 'Differs')
          } else assert(rows.some(r => r.kind === 'denial' && r.contents[0] === t.support))
          if (t.left !== t.right) failures.add(expected)
        }
        for (const h of only) {
          if (concepts[id].instances.some(i => i.key.length === 1 && i.key[0] === h))
            assert(cases.some(t => t.instance[0] === h && t.left === t.right),h)
        }
        if (only.length) assert(cases.some(t => t.left !== t.right),k)
      }
      for (const verdict of ['Required','Named','Ideal','Refuted']) assert(failures.has(verdict))
    }
  }
  if (lawRecord) {
    for (const name of ['List order','Emptiness','Membership','Strict right fold'])
      assert.deepEqual(attribution('Foldable',name),{source:'Proposed',kind:'Coherence'})
    assert(from('Monad').some(e => e.disposition.kind === 'refers' &&
      key(e.disposition.contents[0]) === address(documents ? 'classTarget' : 'classDoc','Applicative')))
    for (const cls of ['Monad','Arrow']) {
      const excerpt = sources[cls].passage
      for (const {passage} of from(cls)) assert(excerpt.includes(passage), passage)
      for (const edge of byClass.get(cls)) if (edge.basis === 'declared')
        for (const {passage} of from(cls,edge.witness)) assert(excerpt.includes(passage),passage)
    }
  }
  assert.deepEqual(from('Functor','fmap'),[])
  assert(from('Key.Zip').some(e => e.reasons?.some(r => r.kind === 'erratum')))
  assert(from('Alternative').some(e => e.disposition.contents[0] === 'Leastness'))
  assert(from('Applicative').some(e => e.disposition.contents.lawOwner.class === 'Monad'))
  for (const [c,m] of [['Category','.'],['Profunctor','.#'],['Profunctor','#.']])
    assert(from(c,m).some(e => e.disposition.kind === 'written'))
}

{
  const classes = Object.keys(entries).filter(k => entries[k].kind === 'class')
  assert.deepEqual(Object.keys(sources).sort(), classes.sort())
  auditBook(classes)
  for (const id of classes) {
    const source = sources[id]
    const { laws, package: pkg } = catalogue.concepts[id]
    assert(laws.length > 0)
    assert.deepEqual(entries[id].lawSource, source)
    assert(['Documented', 'Descriptive', 'Unspecified'].includes(source.coverage))
    assert.match(entries[id].version, /^\d+(\.\d+)+$/)
    assert(source.passage.trim())
    assert.deepEqual(Object.keys(source.status).sort(), laws.map(l => l.name).sort())
    const labels = Object.values(source.status)
    const statuses = labels.map(x => x.source)
    {

      if (source.coverage === 'Documented') assert(laws.some(l => quotesFor(id,l.name).length))
      const declared = (byClass.get(id) ?? []).filter(e => e.basis === 'declared').map(e => e.witness)
      const ownMethods = rs => new Set(rs.filter(r => r.kind === 'method' && r.class === id && !r.instance).map(r => r.name))
      const named = ownMethods(refs(id))
      assert.equal(ownMethods([{kind:'method',class:id,instance:'Other',name:'probe'}]).size,0)
      assert.deepEqual(Object.keys(source.lawless).sort(),declared.filter(n => !named.has(n)).sort(),id)
      assert(Object.values(source.lawless).every(reason => reason.trim()))
    }
    if (source.coverage === 'Unspecified') assert(!statuses.includes('Stated'))
    if (source.coverage === 'Unspecified' || statuses.includes('Corrected')) assert(source.notes.length)
    assert(source.notes.every(n => n.trim()))
    assert.equal(entries[id].version,catalogue.packages[pkg])
    if (catalogue.lawRecord) assert(!('reviewedVersion' in source || 'section' in source))
    else assert.match(source.reviewedVersion, /^\d+(\.\d+)+$/)
  }
  assert.equal(sources.Traversable1.coverage, 'Unspecified')
  {
    assert.deepEqual(attribution('Applicative','Mapping'),{readings:[{kind:'classDoc',contents:'Applicative'}]})
    assert.deepEqual(attribution('Monad','Mapping'),{readings:[{kind:'classDoc',contents:'Monad'}]})
    assert.deepEqual(Object.keys(sources.Profunctor.lawless).sort(),[])
    assert.equal(lawOf('Foldable','Length').equation,fixture('length = getSum . foldMap (Sum . const 1)'))
    for (const [name,wrapper,op,unit] of [['Sum','Sum','+',0],['Product','Product','*',1]]) {
      {
        assert.equal(lawOf('Foldable',name).equation,fixture(`${name.toLowerCase()} = get${wrapper} . foldMap' ${wrapper}`))
        assert.equal(lawOf('Foldable',name+' by left fold').equation,fixture(`${name.toLowerCase()} = foldl' (${op}) ${unit}`))
      }
    }
    for (const name of ['Maximum','Minimum']) {
      const eq = lawOf('Foldable',name+' on nonempty inputs')
      assert.match(eq.equation,/^null t [=≡] False +⇒ +Just /)
      assert(eq.identifiers.some(r => r.name === "foldMap'" && r.class === 'Foldable'))
    }
    assert.equal(lawOf('Monad','Associativity').equation,fixture('m >>= (\\x -> k x >>= h) = (m >>= k) >>= h'))
    const markup = lawMarkup(lawOf('Arrow','Identity'))
    assert.match(markup,/data-ref="builtin" title="[^"]+\.id">(?:Function\.)?id<\/span> [=≡] <span class="method" data-ref="method" title="Category.id">id<\/span>/)
    assert(lawMarkup(lawOf('Applicative','Composition')).includes('&lt;*&gt;'))
    for (const law of allLaws) {
      const seen = []
      const text = law.spans.map(run => {
        if (typeof run === 'string') return run
        const [i, token] = run
        assert(Number.isInteger(i) && law.identifiers[i])
        const ref = law.identifiers[i]
        const prefix = ref.kind === 'builtin' && token.startsWith('Function.') ? 'Function.' : ref.instance ? (ref.instance === '[]' ? 'List' : ref.instance) + '.' : ''
        assert(token === prefix + ref.name || (ref.name === '(,)' && token === ','))
        seen.push(ref)
        return token
      }).join('')
      assert.equal(text,law.equation)
      const multiset = refs => refs.map(r => JSON.stringify(r)).sort()
      assert.deepEqual(multiset(seen),multiset(law.identifiers),law.name)
    }
  }
  assert.match(sources.Alternative.notes.join(' '), /least/i)
  const symmetry = attribution('Key.Zip','Symmetry')
  assert.deepEqual(symmetry.readings,[{kind:'classDoc',contents:'Key.Zip'}])
  assert.equal(lawOf('Key.Zip','Symmetry').equation, fixture('zipWith (flip (,)) x y = zip y x'))
  assert.equal(lawOf('Category','Associativity').equation, fixture('f . (g . h) = (f . g) . h'))
  assert.equal(lawOf('Traversable','Composition').equation,
    fixture('traverse (Compose . fmap g . f) = Compose . fmap (traverse g) . traverse f'))
  for (const [cls,label,methods] of [
    ['Monad','Sequencing',[['Monad','>>'],['Applicative','*>']]],
    ['MonadPlus','Choice',[['MonadPlus','mplus'],['Alternative','<|>']]],
    ['Zero','Agreement with Alternative',[['Plus','zero'],['Alternative','empty']]],
    ['ComonadApply','Agreement with Applicative',[['Applicative','<*>'],['ComonadApply','<@>']]],
    ['Traversable','Monadic traversal',[['Traversable','mapM'],['Traversable','traverse']]],
  ]) assert.deepEqual(lawOf(cls,label).identifiers,methods.map(([owner,name])=>({kind:'method',class:owner,name})))
  assert.deepEqual(identities('ArrowChoice','Fanin'), [identity,identity])
}
const lifted = new Set([
  ...(sources ? identities('ArrowChoice','Fanin') : []),
  identities('Arrow','Identity')[0], ...identities('Arrow','Independence'),
  ...identities('ArrowChoice','Independence'), ...identities('ArrowLoop','Sliding'),
  // The local sum associator composes Left and Right at (->).
  ...lawOf('ArrowChoice','Reassociation').identifiers.filter(r => r.name === '.'),
])
for (const id of Object.keys(entries)) for (const ref of refs(id)) {
  if (['id','.'].includes(ref.name) && !lifted.has(ref) &&
      ['Category','Arrow','ArrowChoice','ArrowZero','ArrowApply','ArrowLoop','ArrowPlus'].includes(id)) {
    assert.deepEqual(ref, {kind:'method',class:'Category',name:ref.name})
    method(ref.class,ref.name)
  } else if (['id','.','<$>'].includes(ref.name)) assert.equal(ref.kind,'builtin')
  {
    assert(!('alias' in ref))
    if (ref.kind === 'builtin') {
      assert.match(ref.module, /^[A-Z]\w*(\.[A-Z]\w*)*$/)
      assert.equal(ref.constructor, /^[A-Z:(\[]/.test(ref.name))
      assert.equal(ref.arity, !ref.constructor ? null :
        ['[]','()','Nothing','False','True'].includes(ref.name) ? 0 : ['(,)',':','These'].includes(ref.name) ? 2 : 1)
      continue
    }
    if (ref.kind === 'local') continue
    if (ref.kind === 'class') {
      assert.equal(ref.name,ref.class)
      assert.equal(entries[ref.class].kind,'class')
      continue
    }
  }
  if (ref.kind === 'presentation') {
    assert.equal(entries[id].kind,'presentation')
    assert(catalogue.concepts[id].operations.includes(ref.name))
    assert(catalogue.relationships.some(e => e.presentationId === id && e.classId === ref.class))
  } else if (ref.kind !== 'builtin') method(ref.class,ref.name)
}

// Check lexical scope independently and collect references in application
// order (operator before arguments), including constructor patterns.
function references(law) {
  const refs = [], locals = new Set(), vars = new Set(), used = new Set()
  const checkUsed = scope => {
    for (const name of scope) assert(used.has(name),law.name+' unused '+name)
  }
  const bind = (scope,n) => {
    assert.match(n,/^[a-z][\w']*$/)
    assert(!scope.has(n) && !locals.has(n), law.name)
    scope.add(n)
  }
  function pattern({kind,contents},scope) {
    switch (kind) {
      case 'parameter': return bind(scope,contents)
      case 'wildcard': return
      case 'lazy': return pattern(contents,scope)
      case 'match':
        assert.equal(contents[0].kind,'builtin')
        assert(contents[0].constructor)
        assert.equal(contents[1].length,contents[0].arity)
        refs.push(contents[0])
        return contents[1].forEach(p => pattern(p,scope))
      default: assert.fail('Unknown pattern ' + kind)
    }
  }
  function term({kind,contents},scope = vars,args = 0) {
    switch (kind) {
      case 'ref':
        assert(['method','builtin','presentation','local'].includes(contents.kind))
        if (contents.kind === 'local') {
          assert(locals.has(contents.name))
          used.add(contents.name)
        }
        if (contents.constructor === true) assert(args <= contents.arity,law.name)
        refs.push(contents)
        return
      case 'natural':
        assert(Number.isSafeInteger(contents) && contents >= 0)
        return
      case 'variable':
        assert(scope.has(contents),law.name)
        used.add(contents)
        return
      case 'apply':
        assert.equal(contents.length,2)
        term(contents[0],scope,args+1)
        return term(contents[1],scope)
      case 'lambda': {
        assert(contents[0].length)
        const inner = new Set(scope)
        contents[0].forEach(p => pattern(p,inner))
        term(contents[1],inner)
        for (const n of inner) if (!scope.has(n)) assert(used.delete(n),law.name+' unused '+n)
        return
      }
      default: assert.fail('Unknown term ' + kind)
    }
  }
  for (const {kind,contents} of law.premises) {
    switch (kind) {
      case 'forAll':
        assert(contents.length)
        contents.forEach(n => bind(vars,n))
        break
      case 'define':
        term(contents[1])
        assert(!vars.has(contents[0]))
        bind(locals,contents[0])
        break
      case 'assuming':
        assert.equal(contents.length,2)
        contents.forEach(t => term(t))
        break
      case 'strict': term(contents); break
      case 'transformation':
        assert(sets.has(contents[0]))
        term(contents[1])
        break
      default: assert.fail('Unknown premise ' + kind)
    }
  }
  assert(law.terms.length >= 2)
  law.terms.forEach(t => term(t))
  checkUsed(vars)
  checkUsed(locals)
  return refs
}

{
  for (const law of allLaws) {
    assert.deepEqual(references(law),law.identifiers,law.name)
    const [lhs,rhs] = law.terms
    const [partial,g] = lhs.kind === 'apply' ? lhs.contents : []
    const [dot,f] = partial?.kind === 'apply' ? partial.contents : []
    const inverse = law.premises.length === 0 && law.terms.length === 2 &&
      f?.kind === 'ref' && g?.kind === 'ref' && dot.kind === 'ref' && dot.contents.kind === 'builtin' &&
      dot.contents.name === '.' && dot.contents.module === identity.module &&
      rhs.kind === 'ref' && rhs.contents.kind === 'builtin' && rhs.contents.name === 'id' &&
      rhs.contents.module === identity.module
    assert.equal(law.kind === 'leftInverse',inverse,law.name)
  }
  const ref = contents => ({kind:'ref', contents})
  assert.deepEqual(lawOf('Arrow','Identity').terms, [
    {kind:'apply', contents:[ref({kind:'method', class:'Arrow', name:'arr'}), ref(identity)]},
    ref(categoryId),
  ])
  for (const [cls,n] of [['Arrow','first'],['ArrowChoice','left']]) {
    const law = lawOf(cls,'Lifting')
    assert.deepEqual(law.identifiers.filter(r => r.name === n).map(r => r.kind),['method','builtin'])
  }
  for (const cls of ['Arrow','ArrowChoice','ArrowLoop','MonadZip','Monoidal','Semigroupal']) {
    const operators = law => law.identifiers.filter(r => ['***','+++'].includes(r.name))
    const arrow = cls === 'Arrow' ? ['Parallel composition','Fanout'] : cls === 'ArrowChoice' ? ['Split','Fanin'] : []
    const methods = sources ? arrow.map(n => lawOf(cls,n)) : []
    for (const law of methods)
      assert.deepEqual(operators(law), [{ kind:'method', class:cls, name:cls === 'Arrow' ? '***' : '+++' }])
    const lifted = catalogue.concepts[cls].laws.filter(l => !methods.includes(l)).flatMap(operators)
    assert(lifted.length && lifted.every(r => r.kind === 'builtin'))
  }
  for (const [cls,n] of [['MonadZip','Information preservation'],['Indexable','Present keys']])
    assert(lawOf(cls,n).premises.some(p => p.kind === 'assuming'))
  assert.equal(lawOf('MonadPlus','Monoid identity').terms.length,3)
  for (const side of ['some','many']) assert.equal(lawOf('Alternative','Repetition (least solutions) · '+side).terms.length,2)
  const zip = lawOf('ZipWithKey','Keyed pairing').terms[0]
  const lambda = zip.contents[0].contents[0].contents[1]
  assert.equal(lambda.kind, 'lambda')
  assert.deepEqual(lambda.contents[0], ['k','a','b'].map(contents => ({kind:'parameter', contents})))
  for (const pair of [lambda.contents[1],lambda.contents[1].contents[1]])
    assert.equal(pair.contents[0].contents[0].contents.name,'(,)')
}

for (const law of allLaws) {
  if (law.kind === undefined) continue
  assert.equal(law.kind, 'leftInverse')
  const [composition,outer,inner,result] = law.identifiers
  assert.equal(law.identifiers.length, 4)
  assert.equal(composition.kind,'builtin')
  assert.equal(composition.name,'.')
  assert.deepEqual(result, identity)
  assert.equal(law.equation, (outer.alias ?? outer.name) + ' . ' + (inner.alias ?? inner.name) + fixture(' = id'))
}
assert.match(tableView(slices.get('closed'),null,pairing), /disagree on lists/)
const html = studies.get(initialPoint.id)
for (const text of ['Zip.zip','MonadZip.mzip','MonadZip and Apply disagree on lists','[(1,3),(2,4)]','Reader r'])
  assert(html.includes(text), text)
assert(!studies.get('id-sum.id-product').includes('MonadZip.mzip'))
const fix = method('MonadFix','mfix')
assert.equal(operations.get(fix).name, 'mfix')
assert.deepEqual(operations.get(fix).slices, [])
assert(provisionGraph('MonadFix').includes('mfix'))

// Lower bounds on discovered components. Methods with the same local
// name can have unrelated types. Changing binder names or order is fine.
function includesMethod(slice, cls, witness, direction) {
  const id = method(cls,witness)
  const row = slices.get(slice).rows.find(r => r.operation === id)
  assert.equal(row?.direction, direction, slice+' / '+cls+'.'+witness)
}
for (const [cls, names] of [
  ['ComonadEnv',['ask']], ['ComonadStore',['pos','peek','peeks']], ['ComonadTraced',['trace']],
  ['Representable',['index']], ['Indexable',['index']], ['Foldable',['toList','foldr','null','length']],
]) for (const name of names) includesMethod('fixed',cls,name,'oplax')
for (const [cls, name] of [['Representable','tabulate'],['RepeatWithIndex','irepeat'],['MonadFail','fail']])
  includesMethod('fixed',cls,name,'lax')
assert.equal(method('Foldable','foldr'), method('Foldable','toList'))
// Lists carry a bare element. The reader returns it, excluding continuations.
for (const [cls, name] of [
  ['FoldableWithKey','toKeyedList'], ['Foldable1','toNonEmpty'],
  ['Contra.Representable','index'], ['Contra.Representable','tabulate'],
  ['Comonad','extract'], ['Lookup','lookup'],
]) includesMethod('fixed',cls,name,undefined)

for (const [cls, name] of [
  ['Crosswalk','sequenceL'], ['Traversable1','sequence1'], ['Traversable','sequenceA'], ['Traversable','sequence'],
]) includesMethod('distributive',cls,name,'lax')
for (const name of ['distribute','distributeM']) includesMethod('distributive','Distributive',name,'oplax')
// The mapping argument contracts. An extra index still changes the shape.
for (const [cls, mapping, exchange] of [
  ['Traversable','traverse','sequenceA'], ['Traversable','mapM','sequence'],
  ['Traversable1','traverse1','sequence1'], ['Crosswalk','crosswalk','sequenceL'],
  ['Distributive','collect','distribute'], ['Distributive','collectM','distributeM'],
]) assert.equal(method(cls,mapping), method(cls,exchange), cls + '.' + mapping)
assert.notEqual(method('Traversable','traverse'), method('Traversable','mapM'))
for (const [cls, name] of [['TraversableWithIndex','itraverse'], ['TraversableWithKey','traverseWithKey']])
  includesMethod('distributive',cls,name,undefined)

const inverse = new Set(['index','tabulate'].map(name => method('Representable',name)))
// The remaining tables have explicit closed coordinates.
const expected = {
  closed: ['f (a -> b) -> f a -> f b'],
  strengths: ['(c, f a) -> f (c, a)','Either c (f a) -> f (Either c a)','(c -> f a) -> f (c -> a)'],
  composition: ['f (f a) -> f a','a -> f a','-f a -> f (f a)','-f a -> a'],
  base: ['(a -> b) -> f a -> f b','-(a -> b) -> f b -> f a',
         '=(a -> b) -> (b -> a) -> f a -> f b','=f a -> f b'],
}
// Membership must agree in both directions. Do not require a particular
// picker order. A duplicate disappears silently on conversion to a Map.
function checkSlices(source,index,available=slices){
  const ids=new Set(source.map(s=>s.id))
  assert.equal(source.length,ids.size,'duplicate slice')
  assert.deepEqual(new Set(available.keys()),ids,'unreachable slice')
  const membership=new Map()
  for(const slice of source){
    const members=slice.cells?slice.cells.flatMap(c=>[c.operation,c.unit]):slice.rows.map(r=>r.operation)
    for(const id of members){
      assert(index.has(id),'unknown operation in '+slice.id)
      if(!membership.has(id))membership.set(id,new Set())
      membership.get(id).add(slice.id)
    }
  }
  for(const [id,op] of index)assert.deepEqual(op.slices.toSorted(),[...membership.get(id)??[]].sort(),
    'wrong slice membership for '+id)
}
const sourceSlices=wire.atlas.slices
checkSlices(sourceSlices,operations)
assert.throws(()=>checkSlices(sourceSlices,stale.operations,stale.slices),/wrong slice membership/)
for (const [id, slice] of slices) {
  if (id === 'cube') continue
  const signatures = expected[id]
  const { rows } = slice
  assert.equal(new Set(rows.map(r => r.operation)).size, rows.length)
  const prefix = {lax:'',oplax:'-',strong:'='}
  if (signatures) assert.deepEqual(rows.map(r => prefix[r.direction]+r.signature).sort(), signatures.sort(), id)
  for (const row of rows) {
    const hash = '#slice='+id+'&op='+encodeURIComponent(row.operation)
    const route = readRoute(hash)
    assert.equal(route.operation,row.operation)
    assert.deepEqual(readRoute(writeRoute(route)),route)
    assert(row.direction in prefix && row.signature)
    assert.deepEqual(row.requires, row.name === 'phantom' ? ['Functor','Contravariant'] : [])
    assert.deepEqual(row.strong, inverse.has(row.operation) ? ['Representable'] : [])
  }
  assert.match(tableView(slice,'Apply',null), /<th>Lax<\/th><th>Oplax<\/th><th>Strong<\/th>/)
}
assert.equal(slices.get('composition').rows.find(r => r.name==='pure').operation, initialPoint.unit)
const strength = slices.get('strengths').rows.find(r => r.name === 'product strength').operation
assert.equal(strength, method('Functor','fmap'))
assert(operations.get(strength).slices.includes('base'))
assert.deepEqual(byOperation.get(strength).filter(e => e.class === 'Functor').map(e => e.witness), ['fmap'])
console.log(operations.size,'atlas operations, provision edges, coordinate aliases and slice boundaries checked')

{
  const provision = (cls, method) => {
    const rows = atlas.provisions.filter(e => e.class === cls && e.witness === method && e.basis === 'declared')
    assert.equal(rows.length, 1, cls + '.' + method)
    return rows[0]
  }
  for (const [a,b,x,y] of [
    ['Arrow','first','Strong',"first'"], ['ArrowChoice','left','Choice',"left'"],
    ['ArrowLoop','loop','Costrong','unfirst'], ['Arrow','***','ProductProfunctor','***!'],
    ['ArrowChoice','+++','SumProfunctor','+++!'],
  ]) assert.equal(provision(a,b).operation,provision(x,y).operation)
  assert.match(provision('Traversing','wander').signature,/^\(forall f\. Applicative f =>/)
  assert.notEqual(provision('Traversing','wander').operation,provision('Mapping','roam').operation)
  assert.notEqual(provision('Arrow','first').operation,provision('Choice',"left'").operation)
}

// The same canonical slot can have different binders at different dictionaries.
for (const [id,text] of [
  ['Functor.fmap','(a -> b) -> f a -> f b'],
  ['Comonad.extract','w a -> a'], ['ComonadEnv.ask','w a -> e'],
  ['Monad.>>=','m a -> (a -> m b) -> m b'],
  ['Adjunction.leftAdjunct','(f a -> b) -> a -> u b'],
  ['Traversable.traverse','Applicative g => (a -> g b) -> t a -> g (t b)'],
  ['Traversing.wander','(forall g. Applicative g => (a -> g b) -> c -> g d) -> p a b -> p c d']
]) {
  const {class:c,name}=atlas.parallel.members[id]
  const native=atlas.parallel.bags.find(b=>b.members.includes(id)&&!b.adapters[id])
  assert.equal(native.display[id],text)
  assert.equal(atlas.provisions.find(e=>e.class===c&&e.witness===name).display,text)
}
for(const b of atlas.parallel.bags)assert.deepEqual(Object.keys(b.display).sort(),b.members.slice().sort())
for(const s of Object.values(atlas.parallel.slots))
  for(const trial of s.trials)assert.doesNotMatch(trial.failure??'',/View (True|False)/)

// Check what the reader actually sees. The wire intentionally retains
// canonical names for comparison alongside the declaration's binders.
{
  const {bags,members}=atlas.parallel
  const check=(html,expected)=>assert(html.includes(expected),expected)
  for(const [id,op] of operations) {
    const html=operationDetails(id)
    for(const e of op.edges.filter(e=>e.basis==='declared')){
      const code=s=>esc(e.class+'.'+e.witness)+' <span>∷ '+esc(s)+'</span>'
      check(html,code(e.display))
      if(e.signature!==e.display)assert(!html.includes(code(e.signature)))
    }
    for (const [i,b] of bags.entries()) {
      const k=b.members.find(x=>members[x].operation===id)
      if(!k||!b.pairs.length)continue
      const code=s=>'data-bag="'+i+'"><summary><code>'+esc(s)+'</code>'
      check(html,code(b.display[k]))
      if(b.signature!==b.display[k])assert(!html.includes(code(b.signature)))
    }
  }
  for(const s of slices.values())if(s.rows?.length){
    const html=tableView(s)
    for(const r of s.rows){
      const code=t=>'<code>'+highlight(t)+'</code></th>'
      const row=html.split('data-row="'+esc(r.operation)+'"')[1].split('</tr>')[0]
      check(row,code(r.display))
      const canonical=operations.get(r.operation).signature
      if(r.display!==canonical)assert(!row.includes(code(canonical)))
    }
  }
}

// A label or a list of identifiers is not an explanation of a result.
for (const [id,op] of operations) {
  const html = operationDetails(id)
  const title = html.match(/<h2>(.*?)<\/h2>/s)[1]
  assert(title.startsWith(esc(op.name)+' '),title)
  assert.doesNotMatch(html,/Parallel slots|Outside the named slices| · .* ≠ /)
}
for (const {operation,evidence} of disagreements) {
  const html = operationDetails(operation)
  assert(html.includes('<pre class="law">'+esc(evidence.claim)+'</pre>'))
  assert(html.includes(esc(evidence.witness.left+' ≠ '+evidence.witness.right)))
}
for (const [id,html] of studies) {
  const conversions = html.split('Alternative presentations').at(-1)
  assert.match(conversions,/<details><summary>Proof sketch<\/summary>/,id)
  assert.doesNotMatch(html,/<p><code>back |<p><code>.* · /)
  assert(html.includes('Both routes') && html.indexOf('Both routes')<html.indexOf('class="routes"'),id)
  const op = byId.get(id)
  for (const cls of [...op.providers,...op.unitProviders]) {
    const entry=entries[cls]
    assert(html.includes(esc(cls+' · '+entry.pkg+' '+entry.version)),cls)
    assert(html.includes(highlight(entry.example)),cls)
  }
}

for (const slice of slices.values()) if (slice.rows) {
  const html = tableView(slice)
  assert.match(html,/^<h1>[^<]+<\/h1>\s*<p>[^<]+[.]<\/p>/)
  assert(!html.startsWith('<h1>'+slice.name+'</h1>'))
}
for (const pair of [...atlas.parallel.mixed,...atlas.parallel.bags.flatMap(b=>b.pairs)]) {
  const html = answer(pair.left,pair.right)
  assert(!html.includes('undefined'))
  if (pair.laws.length) assert(html.includes('<pre class="law">'))
  for (const run of pair.runs ?? []) for (const [,result] of catalogue.slots.get(run).results) {
    assert(html.includes('<small>'+esc(result.domain)+'</small>'),result.domain)
    assert(html.includes(result.result==='Counterexample' ? 'A counterexample was found.' : 'The check passed.'))
  }
}
