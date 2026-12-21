import assert from 'node:assert/strict'
import { defaults, parseSettings, serialize } from '../dist/preferences.js'
import { tone, tonalRange } from '../dist/surfaces.js'
assert.deepEqual(parseSettings(serialize(defaults)), defaults)
for (const bad of [
  null,
  [],
  {},
  { perspective: 31 },
  { shading: 1.25 },
  { faceOpacity: '9' },
  { hiddenEdges: 'Thin' },
  { invertMaterial: 0 },
  { unknown: true },
  { pose: [1, 0, 0, 0] },
])
  assert.throws(() => parseSettings(serialize(bad)))
for (const bad of [
  '{',
  '{"version":2,"settings":{"shading":1}}',
  '{"version":1,"settings":{"__proto__":{}}}',
])
  assert.throws(() => parseSettings(bad))
for (const light of [true, false]) {
  const sumTones = new Set()
  for (let bits = 0; bits < 8; bits++) {
    const prefs = {
      ...defaults,
      invertBackground: !!(bits & 1),
      invertMaterial: !!(bits & 2),
      invertLighting: !!(bits & 4),
    }
    const sample = (sum) => tone([0, 0, 1], prefs, sum, light)
    assert.equal(sample(0), tone([0, 0, 1], defaults, 0, light))
    assert.equal(
      sample(1),
      tone([0, 0, 1], { ...prefs, invertBackground: !prefs.invertBackground }, 1, light),
    )
    assert(Math.abs((sample(0) + sample(1)) / 2 - sample(0.5)) < 1e-10)
    sumTones.add(sample(1))
  }
  assert.equal(sumTones.size, 4)
}

let previous = 0
for (let opacity = 0; opacity <= 100; opacity++) {
  const alpha = opacity / 100
  if (opacity <= 15) assert.equal(tonalRange(alpha), 1)
  const contrast = alpha * tonalRange(alpha)
  assert(contrast >= previous && contrast <= 0.320001)
  previous = contrast
}
