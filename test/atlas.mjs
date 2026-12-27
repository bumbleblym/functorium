import assert from 'node:assert/strict'
import { sourceViews, agreement } from '../dist/facts.js'
import { ownerId, projectCatalogue as readWire, projectViews as projectCatalogue, witnessResult } from '../dist/laws.js'
import { frontendOnly } from '../snapshot.mjs'
import wire from '../dist/catalogue.json' with { type: 'json' }
import { quotesFor, pinLink, catalogue, atlas, declarations, entries, lawReadings, lawLocations, operations, operationsOf, providersOf, slices, structuralLinks } from '../dist/data.js'
import { byId, charts, initialPoint, vertices } from '../dist/space.js'
import { readRoute, writeRoute } from '../dist/model.js'
import { lawMarkup } from '../dist/markup.js'
import { binaryProvider, renderStudy } from '../dist/study.js'
import { neighbourhood, tableView, provisionGraph, operationDetails, comparisonStatus } from '../dist/atlas.js'
import downloads from '../dist/operations.json' with { type: 'json' }
import comparisons from '../dist/comparisons.json' with { type: 'json' }

const raw = sourceViews(wire)
if (wire.schemaVersion >= 14) {
  const facts = wire.lawBook.facts
  assert(!('claims' in wire.lawBook || 'observations' in wire.lawBook))
  const corrupt = fn => {
    const data = structuredClone(wire)
    fn(data.lawBook.facts)
    assert.throws(()=>readWire(data))
  }
  corrupt(f=>f.propositions.push(f.propositions[0]))
  corrupt(f=>f.propositions.find(r=>r.evidence.length).evidence.pop())
  corrupt(f=>f.propositions[0].attributions[0][0]=-1)
  corrupt(f=>f.propositions.find(r=>r.proposition.kind==='modelAt' &&
    r.attributions.some(([,c])=>!c.witness.startsWith('model/'))).proposition.contents[1]='unrelated')
  corrupt(f=>f.readings.find(r=>r.functorium).functorium[0].entry.coverageNotes.push({kind:'proposes'}))
  corrupt(f=>delete f.readings.find(r=>r.functorium).functorium[1].date)
  corrupt(f=>delete f.readings.find(r=>r.functorium).functorium[2].versions)
  corrupt(f=>delete f.propositions.find(r=>r.candidates).candidates)
  corrupt(f=>Object.values(f.propositions.find(r=>r.candidates).candidates)[0].contents='no witness')
  for (const [date,classes] of [['2026-12-14',['Phantom','AffineShape','SingletonShape']],
      ['2026-12-18',['Branch','Fallback','Union','TotalLookup']],
      ['2026-12-25',['ZipRetract','ZipAssociative','ZipIsomorphism']]])
    for (const cls of classes)
      assert(raw.lawBook.statements.some(s=>s.date<=date && s.conclusions.some(d=>
        d.kind==='proposes' && d.contents.kind==='introduce' && d.contents.contents[0]===cls)),cls)
  const report = facts.propositions.find(r=>r.evidence.some(([k])=>k==='nonempty-45'))
  assert.equal(agreement(report,wire.packages),'Reported and reproduced')
  assert.equal(agreement({...report,evidence:[]},wire.packages),'Reported but not reproduced')
  const earlier = structuredClone(report)
  for (const [,c] of earlier.attributions) if (c.review) c.about = {comonad:'0'}
  assert.equal(agreement(earlier,wire.packages),'Found but unreported')
  assert.equal(agreement({...earlier,evidence:[]},wire.packages),'Reported for another version')
  assert(catalogue.reports.some(r=>r.ref.lawOwner.class==='Key.Zip' && r.head[0].endsWith('.Maybe') && r.status==='Found but unreported'))
}
assert.equal(operations.size, atlas.operations.length)
assert(!catalogue.relationships.some(r => r.kind === 'superclass'))
assert.deepEqual(declarations, atlas.superclasses)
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

const { pairs, interactions, statuses, missingComparison, disagreements, roundTripCases } = atlas
if (raw.schemaVersion >= 14) {
  const forms = raw.relationships.filter(e=>e.kind==='equivalence')
  for (const {classId:c,presentationId:f} of forms) for (const {classId:d,presentationId:g} of forms) {
    const ops = id=>catalogue.concepts[id].operations
    if (f===g || !ops(g).every(op=>ops(f).includes(op))) continue
    const inherited = declarations.some(e=>e.classParent && e.subclass===c && e.superclass===d)
    for (const law of catalogue.concepts[g].laws)
      assert.equal(catalogue.concepts[f].laws.some(l=>l.name===law.name),!inherited,f+' '+law.name)
  }
}
const scoped = raw.schemaVersion >= 10
if (scoped) {
  const {pairs,interactions,disagreements,roundTripCases} = raw.atlas
  assert.deepEqual(comparisons,{pairs,interactions,disagreements,roundTripCases})
  assert(!('statuses' in raw.atlas || 'missingComparison' in raw.atlas))
  for (const i of interactions) for (const r of [...i.laws, ...[i.binary,i.unit].flatMap(p=>p ? Object.values(p) : [])])
    assert.deepEqual(Object.keys(r).sort(),['lawName','lawOwner'])
  const bad = structuredClone(raw)
  bad.atlas.interactions.at(-1).laws[0].lawName = 'not in the book'
  assert.throws(()=>projectCatalogue(bad),/Missing interaction target/)
  const duplicate = structuredClone(raw)
  const links = duplicate.atlas.interactions.at(-1).laws
  links.push(structuredClone(links[0]))
  assert.throws(()=>projectCatalogue(duplicate),/Duplicate law in interaction/)
  assert.equal(witnessResult({left:'a',right:'a'}),'Sampled')
  assert.equal(witnessResult({left:'a',right:'b'}),'Counterexample')
  const missing = structuredClone(raw)
  missing.lawBook.observations = missing.lawBook.observations.filter(t=>t.support!=='zip-apply')
  assert.throws(()=>projectCatalogue(missing),/Unbacked disagreement/)
  const variable = contents=>({kind:'variable',contents})
  const [x,y] = ['x','y'].map(variable)
  const term = {expressions:[x,y],premises:[{kind:'assuming',contents:[x,y]}]}
  const witness = (kind,pair,right='0',steps=[{kind:'hypothesis',contents:0}])=>
    witnessResult({left:'0',right,scope:{kind,contents:[kind==='proof'?steps:'Bool',pair]}},term)
  for (const [kind,level] of [['exhaustive','Checked'],['proof','Proved']]) {
    assert.equal(witness(kind,['0','1']),level)
    for (const pair of [null,['0','0']]) assert.equal(witness(kind,pair),'Vacuous')
  }
  assert.equal(witness('exhaustive',null,'1'),'Counterexample')
  assert.equal(witness('sampled',['0','1']),'Sampled')
  for (const steps of ['trust me',[],[{kind:'reflexivity'}],[{kind:'hypothesis',contents:1}]])
    assert.throws(()=>witness('proof',['0','1'],'0',steps),/Invalid law derivation/)
  assert.throws(()=>witness('proof',['0','1'],'1'),/Invalid law derivation/)
  const relabel = structuredClone(raw)
  const agreement = relabel.lawBook.observations.find(t=>t.scope.kind==='sampled' && t.left===t.right)
  agreement.scope = {kind:'proof',contents:[[{kind:'reflexivity'}],['0','1']]}
  assert.throws(()=>projectCatalogue(relabel),/Invalid law derivation/)
  if (raw.schemaVersion >= 13) {
    if (raw.schemaVersion>=14) {
      const invalid = (id,edit) => {
        const changed = structuredClone(wire)
        const claim = changed.lawBook.facts.propositions.map(r=>r.proposition).find(p=>
          p.kind==='hierarchy' && p.contents.kind==='fillSlot' && p.contents.contents[0]===id)
        edit(claim.contents.contents[2],changed.hierarchy.projection.slotParents)
        assert.throws(()=>readWire(changed),/slot|effect/i)
      }
      invalid('ComonadApply',b=>b.contents[1]='liftF2')
      invalid('ComonadZip',(b,p)=>{ b.contents='Functor'; p.ComonadZip[1]='Functor' })
      invalid('Traversable1',b=>b.contents='Pointed')
      const incomplete = structuredClone(wire)
      incomplete.lawBook.facts.propositions = incomplete.lawBook.facts.propositions.filter(({proposition:p})=>
        !(p.kind==='hierarchy' && p.contents.kind==='fillSlot' && p.contents.contents[0]==='AffineShape'))
      assert.throws(()=>readWire(incomplete),/effect|slot/i)
      invalid('SingletonShape',(_,p)=>p.SingletonShape.pop())
      invalid('AffineShape',b=>b.contents='Foldable')
    } else {
      const altered = structuredClone(raw)
      const proposals = altered.lawBook.statements.flatMap(s=>s.conclusions).filter(x=>x.kind==='proposes').map(x=>x.contents)
      const family = proposals.find(p=>p.kind==='slotFamily' && p.contents[0]==='ComonadApply')
      family.contents[3][0] = 'Missing'
      assert.throws(()=>projectCatalogue(altered),/Missing slot law/)
    }
    const lost = structuredClone(raw)
    const [law,heads] = lost.lawBook.trials.find(([,hs])=>hs.some(([,,w])=>w))
    const [head] = heads.find(([,,w])=>w)
    const same = (x,y)=>JSON.stringify(x)===JSON.stringify(y)
    const assessment = lost.lawAssessment.find(([r])=>same(r,law))
    lost.lawBook.observations = lost.lawBook.observations.filter(t=>!same(t.subject,law) || !same(t.instance,head))
    assessment[4] = assessment[4].filter(([h])=>!same(head,h))
    assessment[2] = assessment[2].filter(h=>!same(head,h))
    assert.throws(()=>projectCatalogue(lost),/Missing failed evaluation/)
  }
  if (raw.schemaVersion >= 12) {
    const forged = structuredClone(raw)
    const {assessments} = forged.hierarchy.projection
    const proposal = assessments['edge/Apply/ComonadApply']
    const [base,,,models] = proposal
    if (raw.schemaVersion>=13) {
      assert(models.length && models.every(([,,f,r])=>f==='Passed' && ['Witness','Contrast'].includes(r)))
      const role = models[0][3]
      models[0][3] = role==='Witness'?'Contrast':'Witness'
      assert.throws(()=>projectCatalogue(forged),/Inconsistent model expectation/)
      models[0][3] = role
    } else assert.deepEqual(models,[[['cartesian'],'ByType','Falsified'],[['pointwise'],'Checked','Passed']])
    proposal[0] = 'Checked'
    assert.throws(()=>projectCatalogue(forged),/Model level used as a general claim/)
    proposal[0] = base
    proposal[3] = models.slice(1)
    assert.throws(()=>projectCatalogue(forged),/Missing observed carrier/)
    proposal[3] = models
    models[0][2] = raw.schemaVersion>=13?'Falsified':'SampleOnly'
    assert.throws(()=>projectCatalogue(forged),/Inconsistent model finding/)
    models[0][2] = raw.schemaVersion>=13?'Passed':'Falsified'
    assessments['class/Fallback'][3] = []
    assert.throws(()=>projectCatalogue(forged),/Missing observed carrier/)
    const trial = structuredClone(raw)
    const row = trial.lawBook.observations.find(t=>t.support==='maybe-catch')
    const inputs = ['(False,Nothing)','(False,Just False)']
    if (raw.schemaVersion>=13) {
      assert.deepEqual(row.scope.evaluatedInputs,inputs.map(x=>[x]))
      row.scope.evaluatedInputs[1] = ['outside']
      assert.throws(()=>projectCatalogue(trial),/Invalid finite trial/)
      row.scope.evaluatedInputs[1] = [inputs[1]]
      const last = row.scope.axes[0].pop()
      assert.throws(()=>projectCatalogue(trial),/Invalid finite trial/)
      row.scope.axes[0].push(last)
      const proof = {kind:'proof',proofSteps:[{kind:'hypothesis',contents:0}],axes:[['0']],evaluatedInputs:[['0']]}
      const certify = ()=>witnessResult({input:'single',scope:proof,left:'1',right:'1'},term)
      assert.equal(certify(),'Vacuous')
      proof.evaluatedInputs.push(['1'])
      assert.throws(certify,/Invalid finite trial/)
    } else assert.deepEqual(row.scope.evaluatedInputs,inputs)
    assert.equal(row.right,'6')
    assert.equal(trial.lawBook.observations.find(t=>t.support==='list-distribution').right,'108375')
    row.scope.evaluatedInputs[1] = row.scope.evaluatedInputs[0]
    assert.throws(()=>projectCatalogue(trial),/Invalid finite trial/)
    row.scope = {kind:'exhaustive',contents:['Bool',['False','True']]}
    assert.throws(()=>projectCatalogue(trial),/Missing evaluated inputs/)
  }
  if (raw.schemaVersion >= 11) {
    const unmarked = structuredClone(raw)
    const required = unmarked.lawAssessment.find(([,rule,bad])=>rule==='AllInstances' && bad.length)
    required[2] = []
    assert.throws(()=>projectCatalogue(unmarked),/Missing law violation/)
    const changed = structuredClone(raw)
    const mixed = changed.lawAssessment.find(([,rule,,,heads])=>rule==='Conjecture' &&
      ['Falsified','Passed'].every(f=>heads.some(h=>h[2]===f)))
    assert(mixed)
    const success = mixed[4].find(([,level])=>level==='Checked')
    const heads = mixed[4], failure = heads.find(h=>h[2]==='Falsified')
    for (const row of [failure,success]) {
      mixed[4] = heads.filter(h=>h!==row)
      assert.throws(()=>projectCatalogue(changed),/Missing observed carrier/)
    }
    mixed[4] = [...heads,failure]
    assert.throws(()=>projectCatalogue(changed),/Duplicate carrier assessment/)
    mixed[4] = heads
    failure[2] = 'Untested'
    assert.throws(()=>projectCatalogue(changed),/Missing carrier failure/)
    failure[2] = 'Falsified'
    success[1] = 'Proved'
    assert.throws(()=>projectCatalogue(changed),/Unsupported carrier assessment/)
    success[1] = 'Checked'
    mixed[3] = 'Checked'
    assert.throws(()=>projectCatalogue(changed),/Carrier level used as a general claim/)
  }
} else {
  assert.deepEqual(comparisons, { pairs, interactions, statuses, missingComparison, disagreements, roundTripCases })
  assert.deepEqual(Object.keys(statuses).sort(), ['Counterexample','Extensional','Open','Required','Sampled'])
}
for (const i of interactions) {
  assert(scoped ? i.instance.length : i.instances.length)
  for (const id of i.members) {
    const { operation, unit } = byId.get(id)
    assert.deepEqual(i.keys[id], { operation, unit })
  }
  for (const evidence of [...i.laws, ...[i.binary,i.unit].flatMap(t => t ? [t.section,t.retraction] : [])])
    if (scoped) {
      const {lawOwner,lawName} = evidence.law
      const entry = catalogue.concepts[lawOwner.class]
      assert.equal(entry.laws.find(l=>l.name===lawName).equation,evidence.claim)
      assert(entry.instances.some(row=>row.type===evidence.instance))
    } else assert(statuses[evidence.status])
}
assert.equal(vertices.length, downloads.length)
// Several cells share a component. Pin its public name independently
// of the local spelling and the method which owns its route.
const cubeNames = {
  'id-product.id-product': ['zip','pure'],
  'id-sum.id-product': ['choice','zero'],
  'dual-product.id-product': ['divise','one'],
  'dual-sum.id-product': ['decide','zero'],
  'id-product.id-sum': ['sumApply','sumOne'],
  'id-sum.id-sum': ['unzip','sumOne'],
  'dual-product.id-sum': ['sumDivise','sumOne'],
  'dual-sum.id-sum': ['sumDecide','sumOne'],
  'id-product.dual-product': ['undivise','sumOne'],
  'id-sum.dual-product': ['sumDivise','sumOne'],
  'dual-product.dual-product': ['unzip','sumOne'],
  'dual-sum.dual-product': ['unalt','sumOne'],
  'id-product.dual-sum': ['sumUndivise','sumUnone'],
  'id-sum.dual-sum': ['sumUndecide','sumUnzero'],
  'dual-product.dual-sum': ['sumUnapply','sumUnone'],
  'dual-sum.dual-sum': ['sumUnalt','sumUnzero'],
}
assert.deepEqual(Object.fromEntries(vertices.map(c => [
  c.id, [operations.get(c.operation).name,operations.get(c.unit).name],
])), cubeNames)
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
for (const { operation, instance, left, right, evidence } of disagreements) {
  for (const m of [left,right]) {
    assert.equal(method(m.class,m.name), operation)
    assert(entries[m.class].instances.some(([t]) => t === m.class+' '+instance))
  }
  assert(operationDetails(operation,true).includes(evidence.claim))
}
const mzip = { class:'MonadZip', name:'mzip' }, lift = { class:'Apply', name:'liftF2' }
for (const [a,b] of [[mzip,lift],[lift,mzip]]) {
  assert.equal(comparisonStatus(pairing,'[]',a,b), 'Counterexample')
  assert.equal(comparisonStatus(pairing,'Maybe',a,b), 'Open')
  assert.equal(comparisonStatus(choice,'[]',a,b), 'Open')
  assert.equal(comparisonStatus(pairing,'[]',a,{ class:'Zip', name:'zip' }), 'Open')
}
const owner = (c,w) => byClass.get(c).find(e => e.witness === w).owner
assert.deepEqual(owner('RepeatWithIndex','irepeat'), { i:'RepeatWithIndex.i', f:'b' })
assert.deepEqual(owner('Adjunction','leftAdjunct'), { f:'a', u:'b' })
assert.deepEqual(owner('Traversable','traverse'), { t:'a' })
assert.deepEqual(owner('Representable',"zip'Representable"), { f:'f' })
const refs = c => catalogue.concepts[c].laws.flatMap(law => law.identifiers)
for (const [c,d,n] of [['Representable','Representable','index'],['Contra.Representable','Contra.Representable','index'],
                       ['Lookup','Indexable','index'],['Monad','Applicative','pure'],['Key.Zip','Key.Zip','zip'],['Join','Bind','join']])
  assert(refs(c).some(m => m.kind === (scoped && c==='Join' ? 'presentation' : 'method') && m.class === d && m.name === n), c+'.'+n)
// Older downloaded snapshots keep their original tree and display checks.
const reviewed = raw.schemaVersion >= 8
// These fixtures describe the printer, independent of the source readings.
const fixture = text => reviewed ? text.split('\n').map(line =>
  line.startsWith('let ') ? line : line.replaceAll(' = ',' ≡ ')).join('\n') : text
const sets = new Map(catalogue.lawSets?.map(s => [s.id,s.conditions]))
const audited = !frontendOnly || !!catalogue.lawRecord || catalogue.lawReadings !== undefined
const oldSets = frontendOnly && catalogue.lawSets === undefined
const groups = [...Object.values(catalogue.concepts).map(c => c.laws), ...sets.values()]
const allLaws = groups.flat()
if (!oldSets) {
  assert.equal(sets.size,catalogue.lawSets.length)
  const proposed = new Set(raw.lawBook.statements.flatMap(s=>s.conclusions)
    .filter(d=>d.kind==='proposes' && d.contents.kind==='introduce').map(d=>d.contents.contents[0]))
  assert.deepEqual([...sets.keys()].filter(k=>!proposed.has(k)).sort(),['ApplicativeTransformation','ApplyTransformation'])
  assert.equal(sets.get('SingletonShape')[0].equation,'duplicate x ≡ x <$ x')
  assert(!catalogue.concepts.Comonad.laws.some(l=>l.name==='Singleton shape'))
  for (const laws of groups) assert.equal(new Set(laws.map(l=>l.name)).size,laws.length)
  for (const [key,owner,op] of [['ApplicativeTransformation','Applicative','<*>'],['ApplyTransformation','Apply','<.>']]) {
    const ls = sets.get(key)
    assert.deepEqual(ls.map(l => l.equation),audited ? [
      't (fmap f x) = fmap f (t x)', `t (f ${op} x) = t f ${op} t x`,
      ...(owner === 'Apply' ? [] : ['t (pure x) = pure x']),
    ].map(fixture) : [
      'h (fmap f x) = fmap f (h x)', `h (u ${op} v) = h u ${op} h v`,
      ...(owner === 'Apply' ? [] : ['h (pure x) = pure x']),
    ])
    for (const law of ls) for (const r of law.identifiers) {
      assert.equal(r.kind,'method')
      assert.equal(r.class,r.name === 'fmap' ? 'Functor' : owner)
      method(r.class,r.name)
    }
  }
  for (const cls of ['Traversable','Traversable1','Bitraversable']) {
    const uses = catalogue.concepts[cls].laws.flatMap(l => l.premises.filter(p => p.kind === 'transformation'))
    assert.deepEqual(uses.map(p=>p.contents),Array(audited && cls === 'Traversable' ? 2 : 1).fill([cls === 'Traversable1' ? 'ApplyTransformation' : 'ApplicativeTransformation',
      {kind:'variable',contents:audited ? 't' : 'h'}]))
  }
}
const legacy = frontendOnly && allLaws.every(l => l.expressions === undefined)
const lawOf = (owner, name) => (catalogue.concepts[owner]?.laws ?? sets.get(owner)).find(l => l.name === name)
for (const [cls,local,owner,name] of [
  ['Divise','both','Divise','divise'], ['Divisible','both','Divisible','divide'],
  ['Conclude','route','Decide','decide'], ['Decidable','route','Decidable','choose'],
  ['Conclude','none','Conclude','conclude'], ['Decidable','none','Decidable','lose'],
]) {
  if (legacy) assert(refs(cls).some(r => r.alias === local && r.class === owner && r.name === name))
  else {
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
if (scoped) {
  for (const c of Object.values(catalogue.concepts).filter(c=>c.kind==='presentation')) {
    for (const law of c.laws) assert(law.identifiers.some(r=>r.kind==='presentation'),law.name)
  }
  if (raw.schemaVersion >= 11) {
    for (const [form,owner,op] of [['Monoidal','Applicative','pair'],['Unit & join','Monad','join']]) {
      for (const name of ['Associativity','Naturality','Left unit','Right unit'])
        assert(lawOf(form,name).identifiers.some(r=>r.kind==='presentation' && r.class===owner && r.name===op),form+' '+name)
    }
    assert.deepEqual(catalogue.concepts['Sum unit'].laws.map(l=>l.name),['Left unit','Right unit'])
  }
  const alt = interactions.find(i=>i.title==='Alternative')
  if (raw.schemaVersion >= 11) {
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
const normalised = !frontendOnly || !!catalogue.lawCases
function attribution(id,name) {
  const credit = (sources[id]?.status ?? catalogue.lawCredits[id])[name]
  if (!normalised) return credit
  assert(['Required','Convention','Named','Ideal','Refuted','Conjecture'].includes(credit.verdict),id+' '+name)
  assert(!('readings' in credit))
  if (credit.source) {
    assert.equal(credit.verdict,credit.source === 'Proposed' ? 'Conjecture' : 'Required')
    return {source:credit.source,kind:credit.kind}
  }
  return {readings:lawLocations.get(id)?.get(name)}
}
const hasSpans = !frontendOnly || lawOf('Functor','Identity')?.spans !== undefined
// Independent regression fixtures for the original prose interpretations.
// Older downloaded snapshots have no rendering in the record itself.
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
  ["Alt · Agreement with Alternative", "(<!>) = (<|>)"],
  ["Plus · Agreement with Alternative", "zero = empty"],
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
  const entry = {passage:'f  x = y',equation:'f  x = y',rendered:'f  x = y',printed:'f x ≡ y',reasons:[]}
  const check = changes => verifyLink({...entry,...changes},entry.printed)
  check({})
  const reasons = [{kind:'interpretation',contents:'The source uses Boolean equality.'}]
  check({passage:"'f' x = y",equation:"'f' x = y",rendered:'f x = y'})
  check({passage:'f x == y',equation:'f x == y',rendered:'f x == y',reasons})
  for (const bad of [{passage:'f x = y'},{printed:'f x = y'},{reasons},
    ...['f x == y','fx = y'].map(equation => ({equation,passage:equation,rendered:equation}))])
    assert.throws(() => check(bad))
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
  if (raw.schemaVersion >= 10) {
    const covered = pairs => assert.deepEqual(new Set(pairs.map(([p]) => p.kind)),new Set(raw.lawBook.pinVocabulary))
    covered(examples)
    assert.throws(() => covered(examples.slice(1)))
  }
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
    if (!normalised) return ps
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
    if (!normalised) return d
    const locations = new Set()
    return {...d,entries:d.entries.flatMap(([at,ps]) => {
      assert(ps.length && !locations.has(JSON.stringify(at)))
      locations.add(JSON.stringify(at))
      return unpack(ps).map(row => [at,row])
    })}
  })
  const legacyPaper = frontendOnly && !concepts.Monoidal.source.citation
  if (!frontendOnly) assert(documents)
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
    if (reviewed) assert(lawRecord.documents.every(d => d.pin.kind !== 'moduleSource'))
    for (const {name:pkg, version, modules} of lawRecord.packages) {
      assert.equal(version,packages[pkg])
      const names = classes.filter(id => concepts[id].package === pkg).map(id => concepts[id].module)
      const referenced = raw.lawBook?.claims.filter(d => d.kind === 'refers').map(d => d.contents[0])
        .map(t => t.kind === 'within' ? t.contents[0] : t).filter(t => t.kind === 'moduleTarget').map(t => t.contents) ?? []
      assert.deepEqual(modules.map(m => m.name).sort(),[...new Set([...names,...referenced.filter(n => modules.some(m => m.name===n))])].sort())
      for (const m of modules) {
        if (normalised) {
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
        } else if (m.doc.length) {
          const anchors = new Set(m.classes.map(c => sources?.[c.name]?.section).filter(Boolean))
          assert(anchors.size <= 1)
          const at = anchors.size ? address('moduleSection',[m.name,...anchors]) : address('moduleHeader',m.name)
          expected.set(at,pkg)
          recorded.set(at,m.doc)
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
          if (normalised) {
            const source = m.sections.filter(([,ps]) => unpack(ps).some(({disposition:d}) =>
              d.kind==='written' && lawKey(d.contents)[0] === id &&
              (raw.lawBook?.articles[id]?.[1]?.kind !== 'forLaw' || lawKey(d.contents)[1] === raw.lawBook.articles[id][1].contents)))
            assert.equal(entries[id].section,source.length === 1 ? source[0][0] : undefined)
          } else assert.equal(!!entries[id].section,!!m.doc.length)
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
        if (raw.schemaVersion >= 9 && ['arXiv','doi','retrieved'].includes(pin.kind))
          assert.match(pin.contents.at(-1),/^[0-9a-f]{64}$/i)
        const {title,authors,year,url} = citation
        if (raw.schemaVersion >= 14) assert.equal(kind,undefined)
        else assert(['Paper','Report','Wiki','Proposal','LawLibrary','PackageDocs','Readme'].includes(kind))
        assert(title.trim() && url.trim() && authors.every(a => a.trim()))
        if (year !== undefined) assert(Number.isInteger(year) && year > 0)
        links.set(address('documentTarget',citation),[])
        assert(claims.length)
        for (const [at,entry] of claims) {
          if (at.kind === 'page') assert(Number.isInteger(at.contents) && at.contents > 0)
          else assert(['section','equation'].includes(at.kind) && at.contents.trim())
          const k = address('publication',[legacyPaper ? url : citation,at])
          expected.set(k,null)
          if (!recorded.has(k)) recorded.set(k,[])
          recorded.get(k).push(entry)
        }
      }
      for (const [id,{source}] of papers) {
        const url = legacyPaper ? source.url : source.citation.url
        const doc = documents.find(d => d.citation.url === url)
        if (raw.schemaVersion>=14) assert(['arXiv','doi'].includes(doc.pin.kind))
        else assert.equal(doc.kind,'Paper')
        const claims = doc.entries.filter(([,e]) =>
          e.disposition.kind === 'written' && lawKey(e.disposition.contents)[0] === id)
        assert(claims.length)
        if (!legacyPaper) {
          for (const [location] of claims)
            assert.deepEqual(source,{kind:'paper',citation:doc.citation,location})
          assert.equal(entries[id].url,reviewed ? pinLink(doc.pin)[1] : url)
        }
        if (id === 'Monoidal') {
          assert.deepEqual(doc.citation.authors,['Conor McBride','Ross Paterson'])
          assert.equal(doc.citation.year,2008)
          assert.match(entries[id].mod,/McBride.*Paterson/)
          assert.match(url,legacyPaper ? /Applicative\.pdf#page=/ : /Applicative\.pdf$/)
          assert(claims.some(([at]) => at.kind === 'section' && at.contents === '7'))
        }
      }
      if (!legacyPaper) {
        assert(papers.some(([id]) => id === 'Monoidal'))
        assert(documents.every(d => !d.citation.url.includes('#page=')))
        const paper = documents.find(d => d.citation.title === 'An Investigation of the Laws of Traversals')
        if (raw.schemaVersion>=14) assert(['arXiv','doi'].includes(paper.pin.kind))
        else assert.equal(paper.kind,'Paper')
        assert.deepEqual(paper.citation.authors,['Mauro Jaskelioff','Ondrej Rypacek'])
        assert.equal(paper.citation.year,2012)
        assert.equal(paper.citation.url,'https://arxiv.org/pdf/1202.2919')
        const related = recorded.get(address('moduleSection',['Data.Traversable',normalised ? 'also' : 'See also']))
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
  const current = [3,4,5,6,7,8,9,10,11,12,13,14].includes(raw.schemaVersion)
  const claims = new Set()
  const pending = new Set()
  for (const {source, entries:rows} of lawReadings) {
    const [pkg,version,location,at] = source.contents
    const cited = source.kind === 'citation'
    const doc = source.kind === 'document'
    const here = doc ? address('publication',[legacyPaper ? pkg.url : pkg,version])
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
      if (reviewed) {
        assert(Number.isInteger(row.firstLine) && row.firstLine > 0)
        assert(pinLink(row.pin)[1].startsWith('https://'))
        assert.equal('printed' in row,disposition.kind === 'written')
      }
      assert(passage.trim())
      const literal = lawRecord ? equation : code
      if (literal !== undefined) assert(literal.trim() && passage.includes(literal))
      if (lawRecord) assert.equal(code,undefined)
      if (disposition.kind === 'proposes') {
        assert(raw.schemaVersion >= 4 && !equation)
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
        if (reviewed) {
          verifyLink(row,printed)
          assert(quotesFor(owner,name).includes(row))
        } else assert(frontendOnly && printed)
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
          const reasons = { omitted:['Deprecated','InstanceSpecific'], outside:['Leastness','Operational','Totality','Complexity'] }
          assert(reasons[disposition.kind].includes(owner))
        }
      }
    }
  }
  if (reviewed) {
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
  if (normalised) {
    const at = (module,section) => recorded.get(section ? address('moduleSection',[module,section]) :
      address('moduleHeader',module))
    for (const [mod,section] of [['Data.Monoid'],['Data.Semigroup'],['Data.Functor.Contravariant.Divisible','divisible'],
      ['Data.Functor.Contravariant.Divisible','decidable'],['Data.Functor.Extend','definition']])
      assert(at(mod,section).some(e => e.disposition.kind==='written'))
    const fold = lawOf('Foldable','Right fold via list')
    assert.equal(fold.equation,fixture('foldr f z = List.foldr f z . toList'))
    if (current) {
      assert(from('Foldable','foldr').some(e => e.disposition.contents.lawName === fold.name))
      if (raw.schemaVersion >= 6) {
        for (const law of allLaws)
          assert.doesNotMatch(law.equation, /let \w+ = \\(\w+) -> \w+ \1 in\b/)
        const traversal = lawOf('Traversable','Empty constant traversal')
        assert.equal(traversal.equation,fixture('null ts = True  ⇒  traverse g ts = Const mempty'))
        assert(traversal.identifiers.some(r => r.name === 'traverse'))
      }
      const files = from('Witherable').filter(e => e.disposition.kind === 'refers')
        .map(e => e.disposition.contents[0]).filter(t => t.kind === 'pinned')
      for (const path of ['Laws.md','Properties.md'])
        assert(files.some(t => t.contents.kind === 'gitRevision' && t.contents.contents[2] === path))
      const suggestions = from('MonadFail').filter(e => e.wording?.kind === 'ideal')
      assert(suggestions.length)
      for (const {disposition,wording} of suggestions) {
        assert.equal(wording.kind,'ideal')
        assert(catalogue.lawCases.some(t => t.supportId.startsWith('search/') && t.outcome === 'Differs' &&
          !t.binds && JSON.stringify(t.law) === JSON.stringify(disposition.contents)))
      }
      for (const [,ls] of book) for (const law of ls) assert(!law.equation.includes('Function.'))
    }
    assert.deepEqual(fold.identifiers.filter(r => r.name === 'foldr').map(r => r.instance),[undefined,raw.schemaVersion >= 5 ? 'List' : '[]'])
    for (const c of catalogue.lawCases) {
      const [owner,law] = lawKey(c.law)
      assert(lawOf(owner,law))
      assert.equal(concepts[owner].instances.filter(i => current ? i.type === c.instance : i.type.split(' => ').at(-1) === c.instance).length,1)
      assert(c.input && c.left && c.right)
      assert.equal(c.outcome,c.left === c.right ? 'Agrees' : 'Differs')
    }
    if (raw.lawBook) {
      const {blocks,quotations,symbols,claims:links,observations,editorial} = raw.lawBook
      assert(current || (frontendOnly && raw.schemaVersion === 2))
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
      const local = reviewed ? raw.lawBook.statements.flatMap(s => s.conclusions.map(d => ({...d,text:s.rationale}))) : current ? editorial.flatMap(([q,ids]) => ids.map(i => ({...links[i].disposition,text:quotations[q]}))) : []
      const ourLaws = current ? local.filter(a => a.kind === 'original').map(a => a.contents) : editorial
      const originals = new Map(ourLaws.map(([r,source]) => [label(r),source]))
      const reasons = new Map(local.filter(a => a.kind === 'supports').map(({contents:[id,r,result],text}) =>
        [id,{law:label(r),result,text}]))
      for (const {contents:[law,name,role],text} of local.filter(a=>a.kind==='models'))
        reasons.set(['model',law,name].join('/'),{law,text,result:role==='Witness'?'Agrees':'Differs'})
      const assessments = new Map(raw.lawAssessment?.map(([r,scope,bad]) => [label(r),{scope,bad}]))
      if (current) {
        assert.equal(assessments.size,blocks.flatMap(b => b.definitions).length)
        if (raw.schemaVersion >= 5) {
          const keys = Object.values(concepts).flatMap(c => c.instances?.map(i => i.key) ?? [])
          assert(!JSON.stringify(keys).includes('GHC.Internal.'))
          if (raw.schemaVersion >= 6) {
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
                const visible = raw.schemaVersion >= 7 ? i.type : i.type.split(' => ').at(-1)
                assert.doesNotMatch(visible, /(?:^|\.)Internal\.|-internal[:-]/)
              }
          }
          if (raw.schemaVersion >= 7) {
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
        if (raw.schemaVersion >= 5) {
          assert(!('observations' in raw.hierarchy.evidence))
          const models = observations.filter(t => t.subject.proposal)
          assert(models.length && models.some(t => t.left !== t.right))
          for (const t of models) {
            const reason = reasons.get(t.support)
            assert(reason.text.trim() && reason.law === t.subject.proposal)
            const outcome = t.left === t.right ? 'Agrees' : 'Differs'
            if (raw.schemaVersion>=13) {
              const row = raw.hierarchy.projection.assessments[reason.law][3].find(([h])=>h[0]===t.instance[0])
              assert.equal(row[2]==='Falsified',reason.result!==outcome)
            } else assert.equal(reason.result,outcome)
            assert(raw.hierarchy.projection.assessments[reason.law])
          }
          for (const [r,scope,bad,level,heads] of raw.lawAssessment) {
            if (raw.schemaVersion >= 11) {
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
                  const tree = blocks.find(b=>Object.values(b.owner)[0]===id).definitions.find(d=>d.name===r.lawName)
                  assert.equal(f,'Passed')
                  assert(here.some(t=>witnessResult(t,tree)===l))
                }
                if (f==='SampleOnly') assert(here.some(t=>t.scope.kind==='sampled'))
                if (f==='Vacuous') assert(here.length && here.every(t=>witnessResult(t)==='Vacuous'))
              }
              continue
            }
            assert((scoped ? ['ByType','ByLaws','Checked','Proved'] : ['ByType','ByLaws','Supported']).includes(level))
            if (['Checked','Proved'].includes(level))
              assert(observations.some(t=>!t.subject.proposal && label(t.subject)===label(r) && witnessResult(t)===level))
            if (scope === 'Refuted' || bad.length) assert.equal(level,'ByType')
            if (level === 'Supported') assert(observations.some(t => label(t.subject)===label(r) && t.left===t.right))
          }
        }
      }
      const failures = new Set()
      for (const {owner,definitions} of blocks) for (const def of definitions) {
        assert.deepEqual(Object.keys(def).sort(),['expressions','name','premises'])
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
        const labels = current ? names.map(([n,args]) => [n.split(/[.:]/).at(-1),...args].join(' ')) : names
        assert.deepEqual(new Set(credit.named ?? []),new Set(labels))
        const cases = observations.filter(t => label(t.subject ?? t.law) === k)
        if (current) {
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
            if (raw.schemaVersion>=14) assert.deepEqual(ranges,[])
            else if (reviewed) assert.deepEqual(ranges,[witness.input,witness.left,witness.right])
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
          continue
        }
        if (kinds.has('denial')) assert(cases.some(t => t.support.kind === 'byQuotation' && t.left !== t.right))
        for (const t of cases) {
          assert(!('outcome' in t))
          assert(t.support.kind === 'byReason' ? t.support.contents.trim()
            : t.support.kind === 'byQuotation' && kinds.has('denial'))
          if (t.left !== t.right) failures.add(expected)
        }
        if (names.length) {
          for (const n of names) {
            const known = concepts[id].instances.map(i => i.type.split(' => ').at(-1))
              .filter(h => h.split(' ')[1].replace('(','') === n.split(' ')[0])
            for (const head of known) assert(cases.some(t => t.instance === head && t.left === t.right),head)
          }
          assert(cases.some(t => t.left !== t.right),k)
        }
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
  assert(from('Key.Zip').some(e => reviewed ? e.reasons?.some(r => r.kind === 'erratum') : e.correction))
  assert(from('Alternative').some(e => e.disposition.contents[0] === 'Leastness'))
  assert(from('Applicative').some(e => (e.disposition.contents.lawOwner?.class ?? e.disposition.contents.lawClass ?? e.disposition.contents[0]) === 'Monad'))
  for (const [c,m] of [['Category','.'],['Profunctor','.#'],['Profunctor','#.']])
    assert(from(c,m).some(e => e.disposition.kind === 'written'))
}


if (!frontendOnly || sources) {
  const classes = Object.keys(entries).filter(k => entries[k].kind === 'class')
  assert.deepEqual(Object.keys(sources).sort(), classes.sort())
  if (audited) auditBook(classes)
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
    const statuses = hasSpans ? labels.map(x => x.source) : labels
    if (hasSpans) {
      if (!audited) {
        assert(labels.every(x => ['Structural','Coherence'].includes(x.kind)))
        assert(statuses.every(x => ['Stated','Derived','Proposed','Corrected'].includes(x)))
      }
      if (reviewed && source.coverage === 'Documented') assert(laws.some(l => quotesFor(id,l.name).length))
      const declared = (byClass.get(id) ?? []).filter(e => e.basis === 'declared').map(e => e.witness)
      const ownMethods = rs => new Set(rs.filter(r => r.kind === 'method' && r.class === id && !r.instance).map(r => r.name))
      const named = ownMethods(refs(id))
      assert.equal(ownMethods([{kind:'method',class:id,instance:'Other',name:'probe'}]).size,0)
      assert.deepEqual(Object.keys(source.lawless).sort(),declared.filter(n => !named.has(n)).sort(),id)
      assert(Object.values(source.lawless).every(reason => reason.trim()))
    } else assert(statuses.every(x => ['Stated','Derived','Proposed','Coherence','Corrected'].includes(x)))
    if (source.coverage === 'Unspecified') assert(!statuses.includes('Stated'))
    if (source.coverage === 'Unspecified' || statuses.includes('Corrected')) assert(source.notes.length)
    assert(source.notes.every(n => n.trim()))
    assert.equal(entries[id].version,catalogue.packages[pkg])
    if (catalogue.lawRecord) assert(!('reviewedVersion' in source || 'section' in source))
    else assert.match(source.reviewedVersion, /^\d+(\.\d+)+$/)
  }
  assert.equal(sources.Traversable1.coverage, 'Unspecified')
  if (hasSpans) {
    assert.deepEqual(attribution('Applicative','Mapping'),audited ? {readings:[{kind:'classDoc',contents:'Applicative'}]} : {source:'Stated',kind:'Coherence'})
    assert.deepEqual(attribution('Monad','Mapping'),audited ? {readings:[{kind:'classDoc',contents:'Monad'}]} : {source:'Derived',kind:'Coherence'})
    assert.deepEqual(Object.keys(sources.Profunctor.lawless).sort(),audited ? [] : ['#.','.#'])
    assert.equal(lawOf('Foldable','Length').equation,fixture('length = getSum . foldMap (Sum . const 1)'))
    for (const [name,wrapper,op,unit] of [['Sum','Sum','+',0],['Product','Product','*',1]]) {
      if (audited) {
        assert.equal(lawOf('Foldable',name).equation,fixture(`${name.toLowerCase()} = get${wrapper} . foldMap' ${wrapper}`))
        assert.equal(lawOf('Foldable',name+' by left fold').equation,fixture(`${name.toLowerCase()} = foldl' (${op}) ${unit}`))
      } else assert.equal(lawOf('Foldable',name).equation,
        `${name.toLowerCase()} = get${wrapper} . foldMap' ${wrapper} = foldl' (${op}) ${unit}`)
    }
    for (const name of ['Maximum','Minimum']) {
      const eq = lawOf('Foldable',name+' on nonempty inputs')
      assert.match(eq.equation,/^null t [=≡] False +⇒ +Just /)
      assert(eq.identifiers.some(r => r.name === "foldMap'" && r.class === 'Foldable'))
    }
    assert.equal(lawOf('Monad','Associativity').equation,audited ? fixture('m >>= (\\x -> k x >>= h) = (m >>= k) >>= h') : '(m >>= f) >>= g = m >>= (\\x -> f x >>= g)')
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
  } else assert.equal(sources.Applicative.status.Mapping, 'Coherence')
  assert.match(sources.Alternative.notes.join(' '), /least/i)
  const symmetry = attribution('Key.Zip','Symmetry')
  if (audited) assert.deepEqual(symmetry.readings,[{kind:'classDoc',contents:'Key.Zip'}])
  else assert.equal(hasSpans ? symmetry.source : symmetry, 'Corrected')
  assert.equal(lawOf('Key.Zip','Symmetry').equation, fixture('zipWith (flip (,)) x y = zip y x'))
  assert.equal(lawOf('Category','Associativity').equation, audited ? fixture('f . (g . h) = (f . g) . h') : 'h . (g . f) = (h . g) . f')
  assert.equal(lawOf('Traversable','Composition').equation,
    fixture('traverse (Compose . fmap g . f) = Compose . fmap (traverse g) . traverse f'))
  for (const [cls,label,methods] of [
    ['Monad','Sequencing',[['Monad','>>'],['Applicative','*>']]],
    ['MonadPlus','Choice',[['MonadPlus','mplus'],['Alternative','<|>']]],
    ['Plus','Agreement with Alternative',[['Plus','zero'],['Alternative','empty']]],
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
  if (!legacy) {
    assert(!('alias' in ref))
    if (ref.kind === 'builtin') {
      assert.match(ref.module, /^[A-Z]\w*(\.[A-Z]\w*)*$/)
      assert.equal(ref.constructor, /^[A-Z:(\[]/.test(ref.name))
      if (!oldSets) assert.equal(ref.arity, !ref.constructor ? null :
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
        if (!oldSets) assert.equal(contents[1].length,contents[0].arity)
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
        if (!oldSets && contents.constructor === true) assert(args <= contents.arity,law.name)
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
      default: assert.fail('Unknown expression ' + kind)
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
        if (oldSets) {
          assert.equal(contents[0].kind,'class')
          refs.push(contents[0])
        } else assert(sets.has(contents[0]))
        term(contents[1])
        break
      default: assert.fail('Unknown premise ' + kind)
    }
  }
  assert(law.expressions.length >= 2)
  law.expressions.forEach(t => term(t))
  checkUsed(vars)
  checkUsed(locals)
  return refs
}

if (!legacy) {
  for (const law of allLaws) {
    assert.deepEqual(references(law),law.identifiers,law.name)
    const [lhs,rhs] = law.expressions
    const [partial,g] = lhs.kind === 'apply' ? lhs.contents : []
    const [dot,f] = partial?.kind === 'apply' ? partial.contents : []
    const inverse = law.premises.length === 0 && law.expressions.length === 2 &&
      f?.kind === 'ref' && g?.kind === 'ref' && dot.kind === 'ref' && dot.contents.kind === 'builtin' &&
      dot.contents.name === '.' && dot.contents.module === identity.module &&
      rhs.kind === 'ref' && rhs.contents.kind === 'builtin' && rhs.contents.name === 'id' &&
      rhs.contents.module === identity.module
    assert.equal(law.kind === 'leftInverse',inverse,law.name)
  }
  const ref = contents => ({kind:'ref', contents})
  assert.deepEqual(lawOf('Arrow','Identity').expressions, [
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
  assert.equal(lawOf('MonadPlus','Monoid identity').expressions.length,3)
  for (const side of ['some','many']) assert.equal(lawOf('Alternative','Repetition (least solutions) · '+side).expressions.length,2)
  const zip = lawOf('ZipWithKey','Keyed pairing').expressions[0]
  const lambda = zip.contents[0].contents[0].contents[1]
  assert.equal(lambda.kind, 'lambda')
  assert.deepEqual(lambda.contents[0], ['k','a','b'].map(contents => ({kind:'parameter', contents})))
  for (const pair of [lambda.contents[1],lambda.contents[1].contents[1]])
    assert.equal(pair.contents[0].contents[0].contents.name,'(,)')
}

// Prior export format, only for frontend-only snapshots.
function lawRefs({kind, contents}) {
  switch (kind) {
    case 'ref': return [contents]
    case 'variable': case 'symbol':
      assert.equal(typeof contents, 'string')
      assert(!/\s/.test(contents))
      return []
    case 'group': return lawRefs(contents)
    case 'lambda':
      assert(contents[0].length)
      return lawRefs(contents[1])
    case 'forApplicative': return lawRefs(contents[1])
    case 'apply': case 'pair': case 'leftSection': case 'rightSection':
    case 'equal': case 'given': case 'both': case 'implies':
      assert.equal(contents.length, 2)
      return contents.flatMap(lawRefs)
    case 'infix': case 'chain':
      assert.equal(contents.length, 3)
      return contents.flatMap(lawRefs)
    default: assert.fail('Unknown expression node ' + kind)
  }
}

if (legacy && allLaws.some(law => law.expression !== undefined)) {
  for (const law of allLaws) {
    assert.deepEqual(lawRefs(law.expression), law.identifiers, law.name)
    const [lhs, rhs] = law.expression.contents
    const [f, dot, g] = lhs.kind === 'infix' ? lhs.contents : []
    const inverse = law.expression.kind === 'equal' && f?.kind === 'ref' && g?.kind === 'ref' &&
      dot?.kind === 'ref' && dot.contents.kind === 'builtin' && dot.contents.name === '.' &&
      rhs.kind === 'ref' && rhs.contents.kind === 'builtin' && rhs.contents.name === 'id'
    assert.equal(law.kind === 'leftInverse', inverse, law.name)
  }
  const lawOf = (cls, name) => catalogue.concepts[cls].laws.find(law => law.name === name).expression
  const ref = contents => ({kind:'ref', contents})
  assert.deepEqual(lawOf('Arrow','Identity'), {kind:'equal', contents:[
    {kind:'apply', contents:[ref({kind:'method', class:'Arrow', name:'arr'}), ref(identity)]},
    ref(categoryId),
  ]})
  assert.equal(lawOf('MonadZip','Information preservation').kind, 'given')
  assert.equal(lawOf('Indexable','Present keys').kind, 'implies')
  assert.equal(lawOf('MonadPlus','Monoid identity').kind, 'chain')
  assert.equal(lawOf('Alternative','Repetition (least solutions)').kind, 'both')
  const zip = lawOf('ZipWithKey','Keyed pairing').contents[0]
  const lambda = zip.contents[0].contents[0].contents[1]
  assert.equal(lambda.kind, 'lambda')
  assert.deepEqual(lambda.contents[0], ['k','a','b'].map(contents => ({kind:'parameter', contents})))
  assert.equal(lambda.contents[1].contents[1].kind, 'pair')
}
for (const law of allLaws) {
  if (law.kind === undefined) continue
  assert.equal(law.kind, 'leftInverse')
  const [composition,outer,inner,result] = legacy
    ? [law.identifiers[1],law.identifiers[0],...law.identifiers.slice(2)] : law.identifiers
  assert.equal(law.identifiers.length, 4)
  assert.equal(composition.kind,'builtin')
  assert.equal(composition.name,'.')
  assert.deepEqual(result, identity)
  assert.equal(law.equation, (outer.alias ?? outer.name) + ' . ' + (inner.alias ?? inner.name) + fixture(' = id'))
}
assert.match(tableView(slices.get('closed'),null,pairing), /disagree on lists/)
const html = studies.get(initialPoint.id)
for (const text of ['Zip.zip','MonadZip.mzip','Disagreement','[(1,3),(2,4)]','Reader r'])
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
assert.deepEqual([...slices.keys()], ['cube','closed','strengths','distributive','fixed','composition','base'])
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
    assert(operations.get(row.operation).slices.includes(id))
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

if (!frontendOnly || entries.Traversing) {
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
