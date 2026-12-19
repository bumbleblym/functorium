import assert from 'node:assert/strict'
import guide from '../dist/guide.json' with { type: 'json' }
import { entries } from '../dist/data.js'
import { vertices } from '../dist/space.js'

assert.equal(Object.keys(guide.studies).length, 16)
for (const ref of Object.values(guide.references)) {
  const url = ref.url ?? entries[ref.class ?? ref.paper].url
  assert(url.startsWith('https://'))
  if (ref.class) assert.match(url, /-\d+\.\d+.*\/docs\/.*#t:/)
}
for (const op of vertices) {
  const study = guide.studies[op.className]
  assert(study.interpretation && study.construction && study.boundary)
  assert(op.unitName && op.unitSignature && study.unitNote && study.unitBoundary)
  if (study.canonicalCode) assert(guide.snippets[study.canonicalCode])
  assert(study.conversions.length >= 1)
  for (const c of study.conversions) assert(c.assumptions && c.proof && guide.snippets[c.code])
  const laws = guide.conditions[op.direction]
  assert.equal(laws.length, 4)
  for (const law of laws) assert.equal(law.paths.length, 2)
  for (const item of [study, ...laws, ...study.conversions]) {
    assert(item.refs.length > 0)
    for (const id of item.refs) assert(Object.hasOwn(guide.references, id))
  }
  for (const id of study.extensions) assert(study.refs.includes(id) && entries[id])
}
console.log('Guide links, laws, units and compiled examples checked')
