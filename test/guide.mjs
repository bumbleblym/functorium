import assert from 'node:assert/strict'
import guide from '../dist/guide.json' with { type: 'json' }
import { entries, providersOf } from '../dist/data.js'
import { interactions, vertices } from '../dist/space.js'
import { studyFor } from '../dist/study.js'

function checkStudies(studies){
  assert.deepEqual(Object.keys(studies).sort(),vertices.map(op=>op.className).sort(),'wrong guide coverage')
}
checkStudies(guide.studies)
const missing={...guide.studies,unrelated:{}}
delete missing[vertices[0].className]
assert.throws(()=>checkStudies(missing),/wrong guide coverage/)
for (const ref of Object.values(guide.references)) {
  const url = ref.url ?? entries[ref.class ?? ref.paper].url
  assert(url.startsWith('https://'))
  if (ref.class) assert.match(url, /-\d+\.\d+.*\/docs\/.*#t:/)
}
function checkDiagrams(laws){
  const names=laws.map(law=>law.label)
  assert.equal(new Set(names).size,laws.length,'duplicate diagram')
  for(const law of laws){
    assert.equal(law.paths.length,2)
    assert.notEqual(...law.paths,'identical paths')
    const ends=law.paths.map(path=>{
      const points=path.split(/ →\[[^\]]+\] /)
      assert(points.length>1,'no arrow')
      return [points[0],points.at(-1)]
    })
    assert.deepEqual(...ends,'diagram endpoints disagree')
  }
  // Naturality, associativity and the two unitors. A doubled left
  // unitor cannot make up for a missing right one.
  for(const arrow of ['Fu','α','λ','ρ'])
    assert(laws.some(d=>d.paths.every(path=>path.includes(arrow)||arrow==='Fu'&&path.includes('F(u'))),
      'missing diagram for '+arrow)
}
for(const laws of Object.values(guide.conditions)){
  checkDiagrams(laws)
  const [law]=laws
  assert.throws(()=>checkDiagrams(laws.filter(d=>!d.paths[0].includes('ρ'))),/missing diagram/)
  assert.throws(()=>checkDiagrams([{...law,paths:[law.paths[0],law.paths[1]+'x']}]),/endpoints disagree/)
  assert.throws(()=>checkDiagrams([...laws,law]),/duplicate diagram/)
  assert.throws(()=>checkDiagrams([{...law,paths:law.paths.map(()=>law.paths[0])}]),/identical paths/)
}
const cited = new Set(['Retract', ...interactions.flatMap((i) => i.refs)])
for (const op of vertices) {
  const study = studyFor(op)
  assert.equal(study, guide.studies[op.className])
  assert(study.interpretation && study.construction && study.boundary)
  assert(op.unitName && op.unitSignature && study.unitNote && study.unitBoundary)
  const base = op.variance === 'Covariant' ? 'Functor' : 'Contravariant'
  assert.equal(study.mappingClass, base, op.className)
  assert.equal(study.canonical, study.operationClasses.includes(base), op.className)
  if (study.canonical) {
    assert(guide.snippets[op.operationName].startsWith(op.operationName + ' ::'))
  }
  const code = op.unitSignature.startsWith('Void -> ') ? 'fromVoid'
    : op.unitSignature.endsWith(' -> ()') ? 'discard' : null
  assert.equal(study.unitCode, code, op.className)
  if (code) assert(guide.snippets[code].startsWith(code + ' ::'))
  const others = study.canonical ? study.operationClasses.slice(1) : []
  assert.deepEqual(Object.keys(study.coincidingMethods).sort(), others.sort())
  assert(study.conversions.length >= 1)
  for (const c of study.conversions) assert(c.assumptions && c.proof && guide.snippets[c.code])
  const laws = guide.conditions[op.direction]
  for (const item of [...laws, ...study.conversions]) assert(item.refs.length > 0)
  assert.equal(op.relatedClass, study.operationClasses[0] ?? null, op.className)
  for (const [id, providers, classes] of [
    [op.operation, op.providers, study.operationClasses],
    [op.unit, op.unitProviders, study.unitClasses],
  ]) {
    assert.deepEqual(providers, classes, id)
    assert.deepEqual(providers, providersOf(id), id)
    if (providers.includes(base)) assert.equal(providers[0], base, id)
    for (const cls of classes) {
      assert(entries[cls])
      assert.equal(guide.references[cls].class, cls)
    }
  }
  const expected = new Set([
    base, ...study.operationClasses, ...study.unitClasses,
    ...[...laws, ...study.conversions].flatMap((item) => item.refs),
  ])
  assert.deepEqual(new Set(study.refs), expected, op.className)
  assert.equal(study.refs.length, expected.size)
  assert.equal(study.refs.includes('ApplicativeProgrammingWithEffects'), op.className === 'Apply')
  for (const id of expected) cited.add(id)
}
assert.deepEqual(new Set(Object.keys(guide.references)), cited, 'Only cited works belong in the explorer')
// Unit-only witnesses must never become operation links, even where
// there are several other providers or no operation provider at all.
for (const [name, id] of [['Apply', 'Repeat'], ['Alt', 'Align'], ['SumUnalt', 'Comonad']]) {
  const study = guide.studies[name]
  assert(study.unitClasses.includes(id) && !study.operationClasses.includes(id), name)
}
// A shared signature supplies the operation, independently of a unit or a law.
for (const [operation, first, second] of [['Alt', 'Alt', 'Alternative'], ['Decide', 'Decide', 'Decidable']]) {
  const study = guide.studies[operation]
  assert(study.operationClasses.includes(first) && study.operationClasses.includes(second))
  assert(!study.unitClasses.includes(first) && study.unitClasses.includes(second))
}
console.log('Guide links, laws, units and compiled examples checked')

assert.match(guide.snippets.Crosswalk1, /crosswalk1 :: Semialign f => .*\bt a -> f \(t b\)/)
