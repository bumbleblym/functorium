import assert from 'node:assert/strict'
import { defaults, canvasBrightness, parseSettings, serialize } from '../dist/preferences.js'
import { tone, tonalRange } from '../dist/surfaces.js'
assert.deepEqual(parseSettings(serialize(defaults)), defaults)
assert.equal(defaults.background, 'Tint')
assert.equal(defaults.faceOpacity, 18)
assert.equal(defaults.shading, 0)
assert.equal(defaults.perspective, 12)
assert.equal(defaults.rearOpacity, 32)
assert.equal(defaults.inner, 46)
assert.equal(defaults.inactive, 14)
assert.equal(defaults.bridgeOpacity, 20)
const earlier = {
  faceOpacity: 25, shading: 30, perspective: 6, rearOpacity: 50,
  inner: 40, inactive: 20, bridgeOpacity: 28,
}
assert.deepEqual(parseSettings(serialize(earlier)), { ...defaults, ...earlier })
for (const sum of [0, 1])
  for (const light of [true, false])
    assert.equal(tone([0, 1, 0], defaults, sum, light), tone([0, 0, 1], defaults, sum, light))
assert.equal(defaults.compass, 'Auto')
for (const compass of ['Full', 'Lines only', 'Hidden', 'Auto']) {
  const old = parseSettings(serialize({ compass, labels: 'Front' }))
  assert.equal(old.compass, compass)
  assert.equal(old.labels, 'Front')
}
assert(defaults.invertMaterial && defaults.invertLighting)
for (const invertBackground of [true, false]) {
  const restored = parseSettings(serialize({ invertBackground, faceOpacity: 15 }))
  assert.deepEqual(restored, {
    ...defaults,
    background: invertBackground ? 'Invert' : 'Unchanged',
    faceOpacity: 15,
  })
  assert.deepEqual(parseSettings(serialize(restored)), restored)
}
for (const bad of [
  { invertBackground: 'false' },
  { invertBackground: false, background: 'Tint' },
  { background: 'Gray' },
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
  for (const background of ['Unchanged', 'Tint', 'Invert']) {
    const at = (sum) => canvasBrightness(background, light, sum)
    const end = { Unchanged: 0, Tint: 0.05, Invert: 1 }[background]
    assert.equal(at(0), Number(light))
    assert.equal(at(1), light ? 1 - end : end)
    assert(Math.abs(at(0.5) - (at(0) + at(1)) / 2) < 1e-10)
    for (let i = 1; i <= 100; i++) {
      const delta = (at(i / 100) - at((i - 1) / 100)) * (light ? -1 : 1)
      assert(delta >= 0 && delta < 0.035)
      if (background === 'Tint') assert(Math.abs(delta - 0.0005) < 1e-10)
    }
    for (let bits = 0; bits < 4; bits++) {
      const prefs = {
        ...defaults,
        background,
        shading: 30,
        invertMaterial: !!(bits & 2),
        invertLighting: !!(bits & 1),
      }
      const sample = (sum) => tone([0, 0, 1], prefs, sum, light)
      assert.equal(sample(0), tone([0, 0, 1], { ...defaults, shading: 30 }, 0, light))
      assert.equal(sample(1), tone([0, 0, 1], { ...prefs, background: 'Unchanged' }, 1, light))
      assert(Math.abs((sample(0) + sample(1)) / 2 - sample(0.5)) < 1e-10)
      sumTones.add(sample(1))
    }
  }
  assert.equal(sumTones.size, 4)
}

let previous = 0
for (let opacity = 0; opacity <= 100; opacity++) {
  const alpha = opacity / 100
  if (opacity <= defaults.faceOpacity) assert.equal(tonalRange(alpha), 1)
  const contrast = alpha * tonalRange(alpha)
  assert(contrast >= previous && contrast <= 0.320001)
  previous = contrast
}
