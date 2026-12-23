import assert from 'node:assert/strict'
import { defaults, canvasBrightness, parseSettings, serialize } from '../dist/preferences.js'
import { tone, tonalRange } from '../dist/surfaces.js'
assert.deepEqual(parseSettings(serialize(defaults)), defaults)
assert.equal(Object.keys(defaults).length, 22)
assert.equal(defaults.faceOpacity, 18)
assert.equal(defaults.shading, 0)
assert.equal(defaults.perspective, 12)
assert.equal(defaults.rearOpacity, 50)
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
const legacy = {
  ...earlier, backfaces: true, lock: false, inertia: true, vertexStyle: 'By codomain',
  offset: 16, eversion: 45, invertMaterial: false, invertLighting: true,
}
for (const obsolete of [{ invertBackground: false }, { invertBackground: true }, { background: 'Invert' }]) {
  const restored = parseSettings(serialize({ ...legacy, ...obsolete }))
  assert.deepEqual(restored, { ...defaults, ...earlier })
  assert.deepEqual(parseSettings(serialize(restored)), restored)
}
assert.deepEqual(parseSettings(serialize({ light: 'Ambient', shading: 20 })), defaults)
assert.deepEqual(parseSettings(serialize({ light: 'Camera', shading: 0 })), { ...defaults, light: 'Camera' })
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
  { faceOpacity: 22, eversion: 51 },
  { shading: '30', light: 'Ambient' },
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
  const at = sum => canvasBrightness(light, sum)
  assert.equal(at(0), Number(light))
  assert.equal(at(1), light ? 0.95 : 0.05)
  for (let i = 1; i <= 100; i++) {
    const delta = (at(i / 100) - at((i - 1) / 100)) * (light ? -1 : 1)
    assert(Math.abs(delta - 0.0005) < 1e-10)
  }
  for (const source of ['Above', 'Below', 'Camera']) {
    const prefs = { ...defaults, light: source, shading: 30 }
    const sample = sum => tone([0, 0, 1], prefs, sum, light)
    assert(Math.abs(sample(0) + sample(1) - 1) < 1e-10)
    assert.equal(sample(0.5), 0.5)
    assert.notEqual(sample(0), tone([0, 1, 0], prefs, 0, light))
  }
}

let previous = 0
for (let opacity = 0; opacity <= 100; opacity++) {
  const alpha = opacity / 100
  if (opacity <= defaults.faceOpacity) assert.equal(tonalRange(alpha), 1)
  const contrast = alpha * tonalRange(alpha)
  assert(contrast >= previous && contrast <= 0.320001)
  previous = contrast
}
