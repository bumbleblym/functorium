import assert from 'node:assert/strict'
import guide from '../dist/guide.json' with { type: 'json' }
import { entries } from '../dist/data.js'
import { interactions, vertices } from '../dist/space.js'

assert.equal(Object.keys(guide.studies).length, 16)
for (const ref of Object.values(guide.references)) {
  const url = ref.url ?? entries[ref.class ?? ref.paper].url
  assert(url.startsWith('https://'))
  if (ref.class) assert.match(url, /-\d+\.\d+.*\/docs\/.*#t:/)
}
const cited = new Set(['Retract', ...interactions.flatMap((i) => i.refs)])
for (const op of vertices) {
  const study = guide.studies[op.className]
  assert(study.interpretation && study.construction && study.boundary)
  assert(op.unitName && op.unitSignature && study.unitNote && study.unitBoundary)
  const base = op.variance === 'Covariant' ? 'Functor' : 'Contravariant'
  assert.equal(study.canonical, study.operationClasses.includes(base), op.className)
  if (study.canonical) {
    assert.equal(study.operationClasses[0], base)
    assert(guide.snippets.canonical.includes(op.operationName + ' ::'))
  }
  const others = study.canonical ? study.operationClasses.slice(1) : []
  assert.deepEqual(Object.keys(study.coincidingMethods).sort(), others.sort())
  assert(study.conversions.length >= 1)
  for (const c of study.conversions) assert(c.assumptions && c.proof && guide.snippets[c.code])
  const laws = guide.conditions[op.direction]
  assert.equal(laws.length, 4)
  for (const law of laws) assert.equal(law.paths.length, 2)
  for (const item of [study, ...laws, ...study.conversions]) {
    assert(item.refs.length > 0)
    for (const id of item.refs) assert(Object.hasOwn(guide.references, id))
  }
  assert.equal(op.relatedClass, study.operationClasses[0] ?? null, op.className)
  for (const classes of [study.operationClasses, study.extensions]) {
    assert.equal(new Set(classes).size, classes.length)
    for (const id of classes) {
      assert(study.refs.includes(id) && entries[id])
      assert.equal(guide.references[id].class, id)
    }
  }
  const expected = new Set([
    base, ...study.operationClasses, ...study.extensions,
    ...[...laws, ...study.conversions].flatMap((item) => item.refs),
  ])
  assert.deepEqual(new Set(study.refs), expected, op.className)
  assert.equal(study.refs.length, expected.size)
  assert.equal(study.refs.includes('ApplicativeProgrammingWithEffects'), op.className === 'Apply')
  for (const id of expected) cited.add(id)
}
assert.deepEqual(new Set(Object.keys(guide.references)), cited, 'Only cited works belong in the explorer')
const { Apply, Alt, Divise, Unapply, Unalt, SumUnalt } = guide.studies
assert(Apply.operationClasses.includes('Zip') && Apply.operationClasses.includes('Key.Zip'))
assert(Apply.operationClasses.includes('MonadZip'))
assert(!Apply.operationClasses.some((id) => ['Bind', 'Monad', 'ZipWithKey', 'ZipWithIndex'].includes(id)))
assert(Apply.operationClasses.includes('Representable') && !Apply.extensions.includes('Representable'))
assert(!Apply.operationClasses.includes('Repeat') && Apply.extensions.includes('Repeat'))
assert(Apply.extensions.includes('Monad'))
assert(Alt.operationClasses.includes('MonadPlus') && Alt.extensions.includes('MonadPlus'))
assert(!Alt.operationClasses.includes('Align') && Alt.extensions.includes('Align'))
assert.deepEqual(Divise.operationClasses, ['Divise', 'Divisible'])
for (const study of [Unapply, guide.studies.SumAlt]) {
  assert.deepEqual(study.operationClasses, ['Functor', 'Unzip', 'MonadZip'])
  assert.deepEqual(study.coincidingMethods, {
    Unzip: ['Data.Zip.unzip', 'Data.Zip.unzipWith'],
    MonadZip: ['Control.Monad.Zip.munzip'],
  })
}
assert.deepEqual(Unalt.operationClasses, ['Filterable', 'Unalign'])
assert.deepEqual(SumUnalt.operationClasses, [])
assert.deepEqual(SumUnalt.extensions, ['Comonad'])
console.log('Guide links, laws, units and compiled examples checked')
