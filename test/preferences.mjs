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
for (const retired of [
  { backfaces:true }, { lock:false }, { inertia:true }, { vertexStyle:'By codomain' },
  { offset:16 }, { eversion:45 }, { invertMaterial:false }, { invertLighting:true },
  { invertBackground:true }, { background:'Invert' }, { light:'Ambient', shading:20 },
  { shading:20, light:'Ambient' },
]) assert.throws(()=>readSettings(serialize({faceOpacity:25,...retired})),/Invalid view setting/)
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
// Check background brightness throughout the tint transition.
function checkTint(tint) {
  for (let i=0;i<=100;i++) {
    const t=i/100, dark=tint(false,t), light=tint(true,t)
    assert(dark>=0 && dark<.5 && light>.5 && light<=1,'themes indistinguishable')
    assert(Math.abs(dark+light-1)<1e-10)
    if(i)assert(dark>tint(false,t-.01) && dark-tint(false,t-.01)<.01,'abrupt or missing tint')
  }
}
checkTint(canvasBrightness)
assert.throws(()=>checkTint((_,t)=>canvasBrightness(false,t)),/themes indistinguishable/)
assert.throws(()=>checkTint(light=>canvasBrightness(light,0)),/missing tint/)
for (const light of [true, false]) {
  for (const source of fields.light.options) {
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
  assert(contrast >= previous && contrast < .5,'face obscures the drawing')
  previous = contrast
}
