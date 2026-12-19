import assert from 'node:assert/strict'
import { entries } from '../dist/data.js'
import { readRoute, writeRoute } from '../dist/model.js'
import { byId, dimensions, edges, flip, initialPoint, projectSpace, vertices } from '../dist/space.js'

const read = (hash) => readRoute(hash, () => 'Monad')
assert.equal(read('').mode, 'operations')
assert.equal(read('#operations').point, initialPoint)
assert.equal(read('#operations=unknown&projection=other').projection, 'nested')
assert.equal(read('#graph').mode, 'graph')
assert.equal(read('#view=1&mode=fine&selected=Monoidal').mode, 'graph')
assert.equal(read('#compare=1').mode, 'compare')
assert.equal(initialPoint.id, 'id-product.id-product')
assert.equal(vertices.length, 16)
assert.equal(byId.size, 16)
assert.equal(edges.length, 32)
assert.equal(new Set(edges.map(({ a, b }) => a.id + '/' + b.id)).size, 32)
assert.equal(edges.filter((e) => e.axis === 3).length, 8)
assert.equal(new Set(vertices.map((v) => v.signature)).size, 8)
assert.equal(new Set(vertices.map((v) => v.variance + v.signature)).size, 16)

for (const op of vertices) {
  if (op.relatedClass) assert(Object.hasOwn(entries, op.relatedClass))
  assert.equal(op.variance, op.domain.orientation === op.codomain.orientation ? 'Covariant' : 'Contravariant')
  assert.equal(op.direction, op.codomain.orientation === 'Id' ? 'Lax' : 'Oplax')
  for (const projection of ['nested', 'cube']) {
    const hash = writeRoute({ mode: 'operations', point: op, projection })
    assert.equal(read(hash).point, op)
    assert.equal(read(hash).projection, projection)
    assert.equal(read(hash).mode, 'operations')
  }
  for (const [axis, [side, field, choices]] of dimensions.entries()) {
    assert(choices.includes(op[side][field]))
    const neighbor = flip(op, axis)
    assert.notEqual(op[side][field], neighbor[side][field])
    assert.equal(flip(neighbor, axis), op)
    assert.equal(edges.filter((e) => e.axis === axis && (e.a === op || e.b === op)).length, 1)
  }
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
    if (i === 50) assert(frame.every((p) => p.opacity === 1))
  }
}
console.log('16 operations, 32 edges, shared URLs and fourth-axis rotation checked')
