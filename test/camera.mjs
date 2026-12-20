import assert from 'node:assert/strict'
import { align, rotate, interpolate, resetPose, compass, labelPath } from '../dist/camera.js'
import { placeLabels } from '../dist/labels.js'
import { projectSpace, layout, charts, viewportRadius, viewingAxis } from '../dist/space.js'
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
      const { flip } = charts.operational
      const layer = (angle) => projectSpace(angle, 0, q).filter((p) => p.opacity)
      const back = layer(Math.PI)
      for (const nested of [0, 1]) {
        const outside = projectSpace(0, nested, q).filter((v) => v.op.codomain.tensor === 'Product')
        for (const { op, x, y } of outside) {
          const [u, v] = rotate(q, layout.get(op).slice(0, 3))
          assert(Math.hypot(x - u / Math.sqrt(3), y - v / Math.sqrt(3)) < 1e-10)
          assert(Math.hypot(x, y) <= 1 + 1e-10)
        }
        assert(Math.abs(outside.reduce((sum, p) => sum + p.x ** 2 + p.y ** 2, 0) - 16 / 3) < 1e-10)
      }
      for (const p of layer(0)) {
        const other = back.find((v) => v.op === flip(p.op, 3))
        assert(Math.hypot(p.x - other.x, p.y - other.y) < 1e-9)
      }
      const labels = projectSpace(0, 1, q).map(({ x, y, depth }) => ({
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
  for (const { a, b, axis } of chart.edges) {
    const physical = layout.get(a).flatMap((v, i) => (v === layout.get(b)[i] ? [] : [i]))
    assert.deepEqual(physical, chart === charts.categorical && axis === 2 ? [1, 2] : [axis])
  }
}
for (const pose of poses) {
  const face = viewingAxis(pose)
  const side = (op) => layout.get(op)[face.axis] * face.sign
  for (let i = 0; i <= 40; i++) {
    const angle = Math.PI * (i / 40)
    const frame = projectSpace(angle, 0, pose, face, -1)
    const points = new Map(frame.filter((p) => p.opacity).map((p) => [p.op, p]))
    const q = 1 - i / 20
    const distance = (a, b) =>
      Math.hypot((a.x - b.x) * Math.sqrt(3), (a.y - b.y) * Math.sqrt(3), a.depth - b.depth)
    let connectors = 0
    for (const { a, b, axis } of charts.operational.edges) {
      if (!points.has(a) || !points.has(b)) continue
      const u = points.get(a),
        v = points.get(b)
      assert(Math.hypot(u.x, u.y) <= 1 + 1e-10)
      assert(
        distance(
          u,
          frame.find((p) => p.op === charts.operational.flip(a, 3)),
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
console.log('Fixed projection and single-cube face crossing checked for both charts and 31 camera poses')

// Sample each leg of every label move, including a full revolution
// about each camera axis. The projected dots themselves never move
// independently of the signed basis vectors.
for (const widths of [
  [57, 84, 41],
  [57, 80, 92],
]) {
  const orbit = []
  for (let i = 0; i < 3; i++)
    for (let j = 0; j <= 120; j++) {
      const a = (j * Math.PI) / 120
      orbit.push([Math.cos(a), ...[0, 1, 2].map((k) => (k === i ? Math.sin(a) : 0))])
    }
  let last = []
  for (const q of [...poses, ...orbit]) {
    const tips = compass(q, last, 28, widths)
    for (const [i, p] of tips.entries()) {
      const axis = rotate(
        q,
        [0, 1, 2].map((k) => +(i === k)),
      )
      assert.deepEqual([p.x, p.y, p.z], axis)
    }
    if (!last.length) last = tips
    for (const stop of labelPath(tips, last, 134)) {
      for (let t = 0; t <= 16; t++) {
        const labels = []
        for (const [i, a] of stop.entries()) {
          const b = last[i]
          const x = b.labelX + ((a.labelX - b.labelX) * t) / 16
          const y = b.labelY + ((a.labelY - b.labelY) * t) / 16
          for (const sign of [-1, 1]) labels.push({ x: x * sign, y: y * sign, w: widths[i] })
        }
        for (const [i, a] of labels.entries()) {
          assert(Math.abs(a.x) + a.w / 2 <= 134 && Math.abs(a.y) <= 44)
          for (const b of labels.slice(i + 1))
            assert(
              Math.abs(a.x - b.x) >= (a.w + b.w) / 2 || Math.abs(a.y - b.y) >= 20.99,
              'Labels collide in motion',
            )
        }
      }
      last = stop
    }
  }
}

// In open space, the anchor is the ray from the drawing centre through
// the vertex. Leave eight pixels between its dot centre and the text.
const isolated = { px: 300, py: 150, opacity: 1, width: 60, height: 16 }
placeLabels([isolated], 400, 200)
assert.deepEqual([isolated.x, isolated.y], [332, 166])

// Exercise actual motion through end-on views and changes in depth order,
// with the same collision geometry that a browser supplies to the solver.
const principal = [
  [1, 0, 0],
  [0, 1, 0],
  [0, 0, 1],
]
const diagonal = [[-3, 1, 1]]
for (const [w, h, advance, height, axes, chart] of [
  [300, 260, 7.22, 15, principal, charts.operational],
  [900, 590, 8.43, 18, principal, charts.operational],
  // Oblique views through the inner cube can bring a stack of names
  // across an entire face at once, particularly with diagonal wires.
  [300, 250, 7.22, 15, diagonal, charts.categorical],
  [370, 270, 7.22, 15, diagonal, charts.categorical],
]) {
  const radius = viewportRadius(w, h, 1)
  for (const nested of [0, 1])
    for (const axis of axes) {
      let last = new Map()
      for (let degree = 0; degree <= 360; degree++) {
        const a = (degree * Math.PI) / 360
        const pose = [Math.cos(a), ...axis.map((k) => (Math.sin(a) * k) / Math.hypot(...axis))]
        const points = projectSpace(0, nested, pose).filter((p) => p.opacity)
        const segments = []
        const byOp = new Map()
        for (const p of points) {
          Object.assign(p, {
            button: p.op,
            px: w / 2 + p.x * radius,
            py: h / 2 + p.y * radius,
            width: Math.round(p.op.className.length * advance),
            height,
          })
          byOp.set(p.op, p)
        }
        for (const { a, b } of chart.edges) {
          const u = byOp.get(a),
            v = byOp.get(b)
          if (u && v) segments.push({ x1: u.px, y1: u.py, x2: v.px, y2: v.py })
        }
        placeLabels(points, w, h, last, segments)
        for (const [i, p] of points.entries()) {
          const q = last.get(p.op)
          if (q)
            assert(
              Math.hypot(p.x - q.x, p.y - q.y) <= Math.hypot(p.px - q.px, p.py - q.py) + 8.001,
              'Label jumped',
            )
          assert(
            Math.abs(p.x - w / 2) + p.width / 2 <= w / 2 && Math.abs(p.y - h / 2) + height / 2 <= h / 2,
            'Label clipped',
          )
          for (const other of points.slice(i + 1))
            assert(
              Math.abs(p.x - other.x) >= (p.width + other.width) / 2 || Math.abs(p.y - other.y) >= height,
              'Overlapping operation names',
            )
        }
        last = byOp
      }
    }
}
console.log('Radial placement, travel and name clearance checked over sixteen full rotations')
