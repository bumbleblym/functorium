import assert from 'node:assert/strict'
import { expressions, orbit, phase } from '../dist/formula.js'
import { vertices } from '../dist/space.js'

function checkExpression(op,shown) {
  const name = op.className
  const outer = name.startsWith('Sum') ? 'F a + F b' : 'F a × F b'
  const inner = /alt|decide/i.test(name) ? 'F (a + b)' : 'F (a × b)'
  const expected = name.includes('Un') ? [inner, outer] : [outer, inner]
  assert.deepEqual(shown, expected, name)
}

for(const op of vertices){
  const shown=expressions(op)
  checkExpression(op,shown)
  assert.throws(()=>checkExpression(op,shown.toReversed()),assert.AssertionError)
}
function checkOrbit(sample){
  for (let step = 0; step < 2; step++) {
    const [front, back] = sample(step + 0.5)
    const coming = step ? back : front
    const going = step ? front : back
    assert(coming.scale > 1 && going.scale < 1 && going.opacity === 0)
    assert(Math.abs(coming.x) < 1e-10 && coming.y > 1.3)
    for (const term of sample(step)) assert(term.scale === 1 && term.opacity === 1 && !term.y)
    const [left,right]=[sample(step)[step],sample(step)[1-step]]
    assert(left.x<0 && right.x>0)
    assert(Math.abs(left.x+right.x)<1e-10)
  }
  assert.deepEqual(sample(2), sample(0))
  for (let i = 0; i <= 2000; i++) {
    for (const { x, y, scale, opacity } of sample(i / 1000)) {
      // The approaching expression clears the arrow, including at its
      // leading and trailing glyphs. The far side has already faded.
      if (Math.abs(x) <= 5 && opacity) assert(y > 0.75)
      if (Math.abs(x) <= 4.5 && opacity) assert(y > 0.89)
      if (Math.abs(x) <= 1.5 && opacity) assert(y > 1.25)
      if (opacity) {
        assert(y * 18 + 12.15 * scale < 37)
        assert(y * 18 - 12.15 * scale > -26)
      }
    }
  }
}
checkOrbit(orbit)
assert.throws(()=>checkOrbit(t=>orbit(t).map(p=>({...p,x:0}))),assert.AssertionError)
assert.throws(()=>checkOrbit(t=>orbit(t).map(p=>({...p,opacity:1}))),assert.AssertionError)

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
