import assert from 'node:assert/strict'
import { entries } from '../dist/data.js'
import { readRoute, writeRoute } from '../dist/model.js'
import { byId, charts, pairFor, shortestWaves, initialPoint, projectSpace, vertices } from '../dist/space.js'
import { spring } from '../dist/toggles.js'
import { slideTo, wheelGestures } from '../dist/coordinates.js'

const wheel = wheelGestures()
let time = 0
const scroll = (deltas, dt = 12, deltaMode = 0) =>
  deltas.map((deltaY) => wheel({ timeStamp: (time += dt), deltaY, deltaMode })).filter(Boolean)
assert.deepEqual(scroll([2, 35, 102, 145, 108, 95, 68, 30, 12, 7, 3, 1]), [1])
assert.deepEqual(scroll([8, 38, 95, 70, 40, 10, 3]), [1]) // fresh impulse during decay
assert.deepEqual(scroll([-4, -125, -97, -60, -30, -1, 2, 16, 8, 1]), [-1, 1])
assert.deepEqual(scroll([3, 3, 3], 75, 1), [1, 1, 1])
assert.deepEqual(scroll([100, 100, 100], 80), [1, 1, 1])
assert.deepEqual(scroll([15, 15], 200), [1, 1])

const turn = slideTo(0, 1)
// At rest both controls must move towards the request, visibly cross the
// middle, then stop without overshooting or snapping straight to the end.
function settle(sample) {
  let prior=sample(0)
  assert.equal(prior.position,0)
  let travelling=false
  for(let ms=1;ms<=500;ms++){
    const state=sample(ms)
    assert(state.position>=prior.position && state.position<=1 && state.velocity>=0,'reversed')
    assert(state.position-prior.position<.1,'jump')
    if(!state.moving){
      assert(travelling,'no motion')
      assert.deepEqual(state,{position:1,velocity:0,moving:false})
      return
    }
    travelling ||= state.position>0 && state.position<1 && state.velocity>0
    prior=state
  }
  assert.fail('did not settle')
}
settle(turn)
settle(ms=>spring(0,0,1,ms/1000))
assert.throws(()=>settle(ms=>turn(ms?Infinity:0)),/jump/)
assert.throws(()=>settle(()=>turn(0)),/did not settle/)
assert.throws(()=>settle(ms=>turn(ms===40?0:ms)),/reversed/)
for (const t of [5, 50, 128, 183, 201]) {
  const { position, velocity } = turn(t)
  for (const target of [0, 2]) {
    const next = slideTo(position, target, velocity)
    assert.equal(next(0).position, position)
    assert.ok(Math.abs(next(0).velocity - velocity) < 1e-12)
    assert.deepEqual(next(500), { position: target, velocity: 0, moving: false })
  }
}
for (const from of [-1.51, -0.5, -0.49, 0.35, 0.49, 0.501, 1.92]) {
  const target = Math.round(from)
  for (const speed of [-160, -4, 0, 4, 160]) {
    const sample = slideTo(from, target, speed)
    assert.equal(sample(0).velocity, speed)
    for (let ms = 0; ms < 310; ms++)
      assert.equal(Math.round(sample(ms).position) || 0, target || 0)
    for (const time of [500, Infinity])
      assert.deepEqual(sample(time), { position: target, velocity: 0, moving: false })
  }
}
assert.ok(slideTo(0.3, 0, 5)(2).position > 0.3)
console.log('Wheel bursts, nearest chart, interrupted spring and velocity continuity checked')

const read = (hash) => readRoute(hash, () => 'Monad')
assert.equal(read('').mode, 'operations')
assert.equal(read('#operations').point, initialPoint)
assert.equal(read('#operations=unknown&projection=other').projection, 'cube')
assert.equal(read('#orion').mode, 'orion')
assert.equal(read('#orion=functor&selected=Monoidal').mode, 'orion')
assert.equal(read('#gemini=1').mode, 'gemini')
assert.equal(initialPoint.id, 'id-product.id-product')
assert.equal(vertices.length, 16)
assert.equal(byId.size, 16)
const { edges, flip } = charts.operational
const edgeIds = (chart) => new Set(chart.edges.map(({ a, b }) => [a.id, b.id].sort().join('/')))
const shared = [...edgeIds(charts.categorical)].filter((key) => edgeIds(charts.operational).has(key))
assert.equal(shared.length, 24)
assert.equal(read('').system, 'operational')
for (const [system, chart] of Object.entries(charts)) {
  assert.equal(chart.edges.length, 32)
  assert.equal(edgeIds(chart).size, 32)
  for (const op of vertices) {
    for (const projection of ['nested', 'cube']) {
      const hash = writeRoute({ mode: 'operations', point: op, system, projection })
      assert.equal(read(hash).point, op)
      assert.equal(read(hash).system, system)
      assert.equal(read(hash).projection, projection)
    }
    const neighbors = new Set()
    for (const [i, axis] of chart.axes.entries()) {
      const neighbor = chart.flip(op, i)
      assert(axis.choices.includes(axis.value(op)))
      assert.notEqual(axis.value(op), axis.value(neighbor))
      assert.equal(chart.axes.filter((d) => d.value(op) !== d.value(neighbor)).length, 1)
      assert.equal(chart.flip(neighbor, i), op)
      assert.deepEqual(pairFor(op, neighbor)[system], [i])
      neighbors.add(neighbor)
    }
    assert.equal(neighbors.size, 4)
  }
}
assert.deepEqual(
  charts.operational.axes.map((_, i) => flip(initialPoint, i).className),
  ['Alt', 'Divise', 'Unapply', 'SumApply'],
)
const unapply = flip(initialPoint, 2)
assert.equal(charts.categorical.axes.filter((d) => d.value(initialPoint) !== d.value(unapply)).length, 2)
assert.equal(new Set(vertices.map((v) => v.signature)).size, 8)
assert.equal(new Set(vertices.map((v) => v.variance + v.signature)).size, 16)

for (const op of vertices) {
  if (op.relatedClass) assert(Object.hasOwn(entries, op.relatedClass))
  assert.equal(op.variance, op.domain.orientation === op.codomain.orientation ? 'Covariant' : 'Contravariant')
  assert.equal(op.direction, op.codomain.orientation === 'Id' ? 'Lax' : 'Oplax')
  assert.equal(op.operationName, op.className[0].toLowerCase() + op.className.slice(1))
  if (op.direction === 'Lax' && op.codomain.tensor === 'Product')
    assert.equal(op.relatedClass, op.className)
}

// Every identity returns to its original projected position in one turn.
const product = projectSpace(0, 0).filter((p) => p.opacity)
const sum = projectSpace(Math.PI, 0).filter((p) => p.opacity)
for (const layer of [product, sum]) {
  const points = new Set(layer.map((p) => p.op))
  assert.equal(points.size, 8)
  assert.equal(edges.filter((e) => points.has(e.a) && points.has(e.b)).length, 12)
}
for (const { op, x, y } of product) {
  assert.equal(op.codomain.tensor, 'Product')
  const other = sum.find((p) => p.op === flip(op, 3))
  assert(Math.hypot(other.x - x, other.y - y) < 1e-10)
}
for (let i = 0; i <= 100; i++) {
  for (const nested of [0, 1 - i / 100]) {
    const frame = projectSpace((i * Math.PI) / 100, nested)
    for (const { x, y, opacity } of frame) {
      assert(Math.abs(x) <= 1 && Math.abs(y) <= 1)
      assert(opacity >= 0 && opacity <= 1)
    }
    if (nested === 0) {
      const visible = new Set(frame.filter((p) => p.opacity).map((p) => p.op))
      assert.equal(visible.size, 8)
      assert.equal(edges.filter(({ a, b }) => visible.has(a) && visible.has(b)).length, 12)
    }
  }
}
console.log('16 operations, 32 edges, shared URLs and fourth-axis rotation checked')

for (const chart of Object.values(charts))
  for (const a of vertices)
    for (const b of vertices) {
      const { steps, waves } = shortestWaves(chart, a, b)
      const n = chart.axes.filter((axis) => axis.value(a) !== axis.value(b)).length
      assert.equal(steps.size, 2 ** n)
      assert.equal(waves.length, n)
      assert.equal(waves.flat().length, n * 2 ** (n - 1))
      waves.forEach((wave, i) =>
        wave.forEach(({ from, to, axis }) => {
          assert.equal(steps.get(from), i)
          assert.equal(steps.get(to), i + 1)
          assert.equal(chart.flip(from, axis), to)
        }),
      )
    }
