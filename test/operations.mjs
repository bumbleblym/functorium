import assert from 'node:assert/strict'
import { entries } from '../dist/data.js'
import { readRoute, writeRoute } from '../dist/model.js'
import { byId, charts, shortestWaves, initialPoint, projectSpace, vertices } from '../dist/space.js'

const read = (hash) => readRoute(hash, () => 'Monad')
assert.equal(read('').mode, 'operations')
assert.equal(read('#operations').point, initialPoint)
assert.equal(read('#operations=unknown&projection=other').projection, 'cube')
assert.equal(read('#graph').mode, 'graph')
assert.equal(read('#view=1&mode=fine&selected=Monoidal').mode, 'graph')
assert.equal(read('#compare=1').mode, 'compare')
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
  if (op.relatedClass) assert.equal(op.relatedClass, op.className)
}

// The fourth axis must swap layers without permuting the visible corners.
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

for (const op of vertices) {
  const depth = (angle) => projectSpace(angle, 0).find((p) => p.op === op).depth
  assert(Math.abs(depth(0) + depth(Math.PI)) < 1e-9)
  assert(Math.abs(depth(Math.PI / 2)) < 1e-9)
}
