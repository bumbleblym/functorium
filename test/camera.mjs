import assert from 'node:assert/strict'
import { align, rotate, interpolate, resetPose, placeLabels, compass } from '../dist/camera.js'
import { projectSpace, charts, viewportRadius, viewingAxis } from '../dist/space.js'
for (const i of [0, 1, 2])
  for (const sign of [-1, 1]) {
    const pose = align(i, sign)
    const axis = rotate(
      pose,
      [0, 1, 2].map((j) => (i === j ? sign : 0)),
    )
    assert(Math.abs(axis[2] - 1) < 1e-10)
    for (let j = 0; j <= 20; j++) {
      const q = interpolate(resetPose, pose, j / 20)
      assert(Math.abs(Math.hypot(...q) - 1) < 1e-10)
      for (const { coordinates, flip } of Object.values(charts)) {
        const layer = (angle) => projectSpace(angle, 0, coordinates, q).filter((p) => p.opacity)
        const back = layer(Math.PI)
        for (const nested of [0, 1]) {
          const outside = projectSpace(0, nested, coordinates, q).filter(
            (v) => v.op.codomain.tensor === 'Product',
          )
          for (const { op, x, y } of outside) {
            const [u, v] = rotate(q, coordinates.get(op).slice(0, 3))
            assert(Math.hypot(x - u / Math.sqrt(3), y - v / Math.sqrt(3)) < 1e-10)
            assert(Math.hypot(x, y) <= 1 + 1e-10)
          }
          assert(Math.abs(outside.reduce((sum, p) => sum + p.x ** 2 + p.y ** 2, 0) - 16 / 3) < 1e-10)
        }
        for (const p of layer(0)) {
          const other = back.find((v) => v.op === flip(p.op, 3))
          assert(Math.hypot(p.x - other.x, p.y - other.y) < 1e-9)
        }
        const labels = projectSpace(0, 1, coordinates, q).map(({ x, y, depth }) => ({
          px: 150 + x * 105,
          py: 153 + y * 129,
          depth,
          width: 75,
          height: 25,
          opacity: 1,
        }))
        placeLabels(labels, 300, 306)
        for (const [k, a] of labels.entries())
          for (const b of labels.slice(k + 1)) assert(Math.abs(a.x - b.x) >= 75 || Math.abs(a.y - b.y) >= 25)
      }
    }
  }

for (const [width, height] of [
  [300, 340],
  [864, 442],
  [1100, 800],
]) {
  const radius = viewportRadius(width, height, 1)
  assert(radius < Math.min(width, height) / 2)
  assert.equal(viewportRadius(width, height, 1.25), radius * 1.25)
}

// Measure the two actual square faces and their four connectors in model
// units. No per-frame normalization can preserve these absolute lengths.
const poses = [resetPose, ...[0, 1, 2].flatMap((i) => [align(i, -1), align(i, 1)])]
for (let i = 1; i <= 24; i++) {
  const q = [Math.sin(i), Math.cos(i * 1.7), Math.sin(i * 0.7), Math.cos(i * 3.1)]
  poses.push(q.map((v) => v / Math.hypot(...q)))
}
for (const chart of Object.values(charts)) {
  for (const [i, e] of chart.edges.entries()) {
    const other = chart.oppositeEdges[i]
    assert.equal(other.axis, e.axis)
    assert.equal(other.a, chart.flip(e.a, 3))
    assert.equal(other.b, chart.flip(e.b, 3))
    assert([other.pair.a, other.pair.b].includes(other.a))
    assert([other.pair.a, other.pair.b].includes(other.b))
  }
  for (const pose of poses) {
    const face = viewingAxis(pose)
    const side = (op) => chart.coordinates.get(op)[face.axis] * face.sign
    for (let i = 0; i <= 40; i++) {
      const angle = Math.PI * (i / 40)
      const frame = projectSpace(angle, 0, chart.coordinates, pose, face, -1)
      const points = new Map(frame.filter((p) => p.opacity).map((p) => [p.op, p]))
      const q = 1 - i / 20
      const distance = (a, b) =>
        Math.hypot((a.x - b.x) * Math.sqrt(3), (a.y - b.y) * Math.sqrt(3), a.depth - b.depth)
      let connectors = 0
      for (const { a, b, axis } of chart.edges) {
        if (!points.has(a) || !points.has(b)) continue
        const u = points.get(a),
          v = points.get(b)
        assert(Math.hypot(u.x, u.y) <= 1 + 1e-10)
        assert(
          distance(
            u,
            frame.find((p) => p.op === chart.flip(a, 3)),
          ) < 1e-10,
        )
        if (axis === face.axis) {
          connectors++
          assert(distance(u, v) > 0.5)
          if (i === 20) {
            assert(Math.abs(u.depth) + Math.abs(v.depth) < 1e-10)
            assert(Math.abs(distance(u, v) - 0.72 * Math.sqrt(2)) < 1e-10)
          }
        } else {
          const size = 1 + (side(a) > 0 ? -0.54 : 0.18) * (1 - q * q)
          assert(Math.abs(distance(u, v) - 2 * size) < 1e-10)
        }
      }
      assert.equal(connectors, 4)
      const center = (dir) =>
        [...points.values()].filter((p) => side(p.op) === dir).reduce((sum, p) => sum + p.depth / 4, 0)
      if (i !== 20) assert.equal(Math.sign(center(1) - center(-1)), Math.sign(q))
      for (const field of ['x', 'y', 'depth'])
        assert(Math.abs([...points.values()].reduce((sum, p) => sum + p[field], 0)) < 1e-10)
    }
  }
}
console.log('Fixed projection and single-cube face crossing checked for both charts and 31 camera poses')

let last = []
for (const pose of poses) {
  for (let j = 0; j <= 32; j++) {
    const q = interpolate(resetPose, pose, j / 32)
    const tips = compass(q, last)
    assert.equal(new Set(tips.map((p) => p.row)).size, 3)
    for (const [i, p] of tips.entries()) {
      const axis = rotate(
        q,
        [0, 1, 2].map((k) => +(i === k)),
      )
      assert(Math.abs(axis[2] - p.z) < 1e-10)
      assert(Math.hypot(p.x, p.y) >= 0.5)
      for (const other of tips.slice(i + 1))
        for (const sign of [-1, 1]) {
          assert(Math.hypot(p.x - sign * other.x, p.y - sign * other.y) >= 0.55)
        }
    }
    last = tips
  }
}
