import assert from 'node:assert/strict'
import { canvasBrightness } from '../dist/preferences.js'
import { defaults, exportSettings, fields, readSettings, serialize } from '../dist/settings.js'
import { tone, tonalRange } from '../dist/surfaces.js'

// A portable snapshot must preserve absence as well as explicit values.
// Even a current default can be a deliberate override for an adaptive field.
for (const saved of [{}, { inner: defaults.inner }, { faceOpacity: defaults.faceOpacity },
                     { inner: 30, faceOpacity: 0, accent: '#162718', propagation: false }]) {
  assert.deepEqual(readSettings(exportSettings(saved)), saved)
}
// Walk the live schema instead of maintaining another list of slider defaults.
for (const [key, field] of Object.entries(fields)) {
  const values = field.options ?? (field.color ? ['#ABCDEF']
    : typeof field.value === 'boolean' ? [true, false] : [field.min, field.max])
  for (const value of values) {
    const saved = readSettings(serialize({ [key]: value }))
    assert.equal(saved[key] ?? defaults[key], value, key)
    assert.deepEqual(readSettings(exportSettings(saved)), saved, key)
  }
  if (field.step) for (const value of [field.min - field.step, field.max + field.step, field.min + field.step / 2])
    assert.throws(() => readSettings(serialize({ [key]: value })), /Invalid view setting/, key)
}
for (const sum of [0, 1])
  for (const light of [true, false])
    assert.equal(tone([0, 1, 0], defaults, sum, light), tone([0, 0, 1], defaults, sum, light))
const legacy = {
  faceOpacity: 25, shading: 30, inner: 40, labels: 'Front',
  backfaces: true, lock: false, inertia: true, vertexStyle: 'By codomain',
  offset: 16, eversion: 45, invertMaterial: false, invertLighting: true,
}
for (const obsolete of [{ invertBackground: true }, { background: 'Invert' }]) {
  const restored = readSettings(serialize({ ...legacy, ...obsolete }))
  assert.deepEqual(restored, { faceOpacity: 25, shading: 30, inner: 40, labels: 'Front' })
  assert.deepEqual(readSettings(exportSettings(restored)), restored)
}
assert.deepEqual(readSettings(serialize({ light: 'Ambient', shading: 20 })), {})
assert.deepEqual(readSettings(serialize({ shading: 20, light: 'Ambient' })), {})
assert.deepEqual(readSettings(serialize({ light: 'Camera', shading: 0 })), { light: 'Camera' })
for (const bad of [
  { invertBackground: 'false' },
  { invertBackground: false, background: 'Tint' },
  { background: 'Gray' },
  null,
  [],
  {},
  { accent: '#bad' },
  { propagation: 'true' },
  { faceOpacity: '9' },
  { hiddenEdges: 'Thin' },
  { invertMaterial: 0 },
  { faceOpacity: 22, eversion: 51 },
  { shading: '30', light: 'Ambient' },
  { unknown: true },
  { constructor: 'unused' },
  { pose: [1, 0, 0, 0] },
])
  assert.throws(() => readSettings(serialize(bad)))
for (const bad of [
  '{',
  '{"version":2,"settings":{"shading":1}}',
  '{"version":1,"settings":{"__proto__":{}}}',
])
  assert.throws(() => readSettings(bad))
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
