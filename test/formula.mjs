import assert from 'node:assert/strict'
import { expressions, orbit, phase } from '../dist/formula.js'
import { vertices } from '../dist/space.js'

for (const op of vertices) {
  const name = op.className
  const outer = name.startsWith('Sum') ? 'F a + F b' : 'F a × F b'
  const inner = /alt|decide/i.test(name) ? 'F (a + b)' : 'F (a × b)'
  const expected = name.includes('Un') ? [inner, outer] : [outer, inner]
  assert.deepEqual(expressions(op), expected, name)
}

for (let step = 0; step < 2; step++) {
  const [front, back] = orbit(step + 0.5)
  const coming = step ? back : front
  const going = step ? front : back
  assert(coming.scale > 1 && going.scale < 1 && going.opacity === 0)
  assert(Math.abs(coming.x) < 1e-10 && coming.y > 0.8)
  for (const term of orbit(step)) assert(term.scale === 1 && term.opacity === 1 && !term.y)
  assert.equal(orbit(step)[step].x, -6)
}
assert.deepEqual(orbit(2), orbit(0))

// A second tap during a step adds zero instantaneous displacement and velocity.
for (const period of [2, 8]) {
  const clock = phase(period, 0)
  const at = t => clock.sample(t, 1)
  clock.add(0, 100)
  const before = at(39.999)
  const x = at(40)
  clock.add(40, 80)
  assert.equal(at(40), x)
  assert(Math.abs(at(40.001) + before - 2 * x) < 1e-9)
  assert.equal(at(120), 2 % period)
  for (let t = 120; t < 1118; t++) clock.add(t, 90)
  assert.equal(at(1210), 0)
  assert(!clock.moving)
}
