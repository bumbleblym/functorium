import { defaults, fields } from '../dist/settings.js'
import { depthBands, edgeDepth, surfaces } from '../dist/surfaces.js'
import { compassLayout, lens } from '../dist/camera.js'
import assert from 'node:assert/strict'
import { align, rotate, interpolate, resetPose, spatial, projectCamera, orbit } from '../dist/camera.js'
import { fitAnchor, incidentOffset, labelPosition, vertexOpacity, vertexRadius, compassOpacity, compassClarity, textCover, shadeNames, edgeClarity } from '../dist/labels.js'
import {
  projectSpace,
  eversion,
  createEversion,
  labelFade,
  markerFrame,
  placeNames,
  charts,
  viewportRadius,
  defaultInnerScale,
  viewingAxis,
} from '../dist/space.js'
// In a stacked view keep the original cube at normal compass size.
// Enlarging a compass that would cover it should reclaim space gradually.
{
  const { value, max } = fields.compassSize
  const fit = size => viewportRadius(320, 300, 1, {
    stacked: true, compass: size && { distance: 120, reach: 74, arm: 30, size },
  })
  assert.equal(fit(value), fit())
  assert(fit(value) > fit((max + value) / 2) && fit((max + value) / 2) > fit(max))
}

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
        for (const p of outside) {
          const expected = projectCamera(q)(spatial(charts.operational.coordinates.get(p.op)))
          assert.equal(p.x, expected.x)
          assert.equal(p.y, expected.y)
        }
        assert(
          Math.abs(outside.reduce((sum, p) => sum + (p.x ** 2 + p.y ** 2) * p.divisor ** 2, 0) - 16 / 3) <
            1e-10,
        )
      }
      for (const p of layer(0)) {
        const other = back.find((v) => v.op === flip(p.op, 3))
        assert(Math.hypot(p.x - other.x, p.y - other.y) < 1e-9)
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

// Measured text boxes in CSS pixels. Exercise the bounds independently
// of fonts, and force both very large and extreme-aspect stages.
{
  const box = (axis, width, height = 13) => ({ axis, width, height })
  const product = box(0, 44)
  const legends = [
    { full: [product, box(1, 78), box(2, 32)], short: [product, box(1, 38), box(2, 32)] },
    { full: [product, box(1, 43, 25), box(2, 58, 25)], short: [product, box(1, 29, 25), box(2, 27, 25)] },
  ]
  const widths = layout=>layout.labels.map(row=>row[1].width)
  for(const [side,form] of [[320,'short'],[1440,'full']])
    assert.deepEqual(widths(compassLayout(side,side,100,legends)),legends.map(row=>row[form][1].width))
  for (const percent of [60, 100, 135]) {
    for (const [w, h] of [[280,195], [402,444], [402,874], [874,402], [350,2400],
                           [900,900], [960,800], [1440,900], [3840,2160], [3440,720]]) {
      const { x, y, lengths, labels, boundary } = compassLayout(w, h, percent, legends)
      assert(lengths.every(length=>length>0 && length<=Math.min(w,h)/2))
      const usual=compassLayout(w,h,100,legends)
      for(const [axis,length] of lengths.entries())
        assert(Math.abs(length/usual.lengths[axis]-percent/100)<1e-10)
      for (const { axis, width, height } of labels.flat()) {
        const reach = lengths[axis] + boundary
        assert(reach + width <= Math.min(x, w - x))
        assert(reach + height <= Math.min(y, h - y))
      }
    }
    let last
    for (let w=320;w<=1200;w+=0.25) {
      const p = compassLayout(w, w, percent, legends)
      if (last) assert(Math.hypot(p.x-last.x,p.y-last.y)<0.5)
      last=p
    }
  }
}

const home = projectSpace(0, 0).filter((p) => p.opacity)
const named = (name) => home.find((p) => p.op.className === name)
const near = named('Alt'),
  far = named('Undivise')
const edge = named('Apply').y - near.y
assert(Math.abs(near.x - named('Apply').x) < 1e-12)
assert(edge > 0 && home.every((p) => p.depth <= near.depth))
// The default pose separates neighbours and shows depth without hiding
// the rear face. The foreshortening amount is a preference.
assert(named('Unalt').x < near.x && near.x < named('Decide').x)
assert(near.y>named('Undecide').y)
assert(edge>far.y-named('Undecide').y && far.y>named('Undecide').y)
const rise = rotate(resetPose, [0, 1, 0])[2]
const homeElevation = Math.asin(rise)
// The original level lens is unchanged throughout the home band.
for (const q of [resetPose, ...[-1, 0, 1].map((s) => orbit(align(2, 1), s, s * homeElevation))]) {
  const up = rotate(q, [0, 1, 0])[2]
  for (const p of projectSpace(0, 0, q)) {
    const world = spatial(charts.operational.coordinates.get(p.op))
    const [x, y, z] = rotate(q, world)
    const divisor = 1 - lens() * (z - up * world[1])
    assert.equal(p.divisor, divisor)
    assert.equal(p.x, x / divisor / Math.sqrt(3))
    assert.equal(p.y, -y / divisor / Math.sqrt(3))
  }
}
// Compare opposite projected squares at the six compass stops. Include
// the poles with arbitrary heading, both layers and orthographic mode.
for (const i of [0, 1, 2])
  for (const sign of [-1, 1])
    for (const yaw of i === 1 ? [0, 0.83, -2.4] : [0])
      for (const percent of [0, 6, 12, 30])
        for (const scale of [1, 0.4]) {
          const pose = yaw ? orbit(align(i, sign), yaw, 0) : align(i, sign)
          const project = projectCamera(pose, percent)
          const side = (face) => {
            const point = (end) =>
              project([0, 1, 2].map((j) => scale * (j === i ? face * sign : j === (i + 1) % 3 ? end : 1)))
            const a = point(1),
              b = point(-1)
            return Math.hypot(a.x - b.x, a.y - b.y)
          }
          const ratio = side(1) / side(-1)
          const k = lens(percent) * scale
          assert(Math.abs(ratio - (1 + k) / (1 - k)) < 1e-12)
          if (percent) assert(ratio > 1)
        }

// Cross each boundary in free orbit. A one-sided finite difference
// catches either a jump in position or a kink in projected motion.
const pitch = (a) => [Math.cos(a / 2), Math.sin(a / 2), 0, 0]
for (const sign of [-1, 1]) {
  for (const angle of [0, homeElevation, Math.PI / 2, Math.PI - homeElevation]) {
    const sample = (delta) => {
      const p = projectCamera(pitch(sign * angle + delta), 30)([1, -1, 1])
      return [p.x, p.y, p.divisor]
    }
    const h = 1e-5
    const a = sample(-h),
      b = sample(0),
      c = sample(h)
    for (let i = 0; i < 3; i++) {
      assert(Math.abs(c[i] - a[i]) < 4 * h)
      assert(Math.abs((c[i] - b[i]) / h - (b[i] - a[i]) / h) < 5 * h)
    }
  }
  let last = 0
  for (let i = 0; i <= 100; ++i) {
    const t = i / 100
    const s = rise + (1 - rise) * t
    const q = pitch(sign * Math.asin(s))
    const amount = (1 - projectCamera(q)([0, sign, 0]).divisor) / (lens() * s)
    assert(amount >= last - 1e-12 && amount <= 1 + 1e-12)
    if(i===100)assert(Math.abs(amount-1)<1e-12)
    last = amount
  }
}
for (const sign of [-1, 1]) {
  const pole = orbit(resetPose, 0.72, sign * Math.PI)
  let q = pole
  for (let i = 0; i < 120; i++) {
    q = orbit(q, 0.04, sign * 0.05)
    const expected = orbit(pole, (i + 1) * 0.04, 0)
    assert(Math.hypot(...rotate(q, [1, 0, 0]).map((x, j) => x - rotate(expected, [1, 0, 0])[j])) < 1e-10)
  }
  const leave = orbit(q, 0, -sign * 0.03)
  assert(Math.abs(rotate(leave, [0, 1, 0])[2] - sign * Math.cos(0.03)) < 1e-9)
}
console.log('Home proportions, six signed face ratios, continuous elevation and upright orbit checked')

// Measure the two actual square faces and their four connectors in model
// units. No per-frame normalization can preserve these absolute lengths.
const poses = [resetPose, ...[0, 1, 2].flatMap((i) => [align(i, -1), align(i, 1)])]
for (let i = 1; i <= 24; i++) {
  const q = [Math.sin(i), Math.cos(i * 1.7), Math.sin(i * 0.7), Math.cos(i * 3.1)]
  poses.push(q.map((v) => v / Math.hypot(...q)))
}
for (const chart of Object.values(charts)) {
  for (const axis of [0, 1, 2]) {
    const binding = chart.binding(Math.PI / 2, axis)
    assert.equal(chart.binding((3 * Math.PI) / 2, axis).layer, -1)
    for (const [i, e] of chart.edges.entries()) {
      const other = binding.edges[i]
      assert.equal(other.axis, e.axis)
      for (const end of ['a', 'b']) {
        assert.equal(other[end], chart.flip(chart.flip(e[end], axis), 3))
        assert([other.pair.a, other.pair.b].includes(other[end]))
      }
    }
  }
  for (const { a, b, axis } of chart.edges) {
    const physical = chart.coordinates
      .get(a)
      .flatMap((v, i) => (v === chart.coordinates.get(b)[i] ? [] : [i]))
    assert.deepEqual(physical, [axis])
  }
}
// All 32 physical segments are identical, including their hit targets.
// Reversing an incomplete chart switch must retrace every identity.
for (const pose of poses)
  for (const nested of [0, 1]) {
    const frames = Object.entries(charts).map(([name, chart]) => {
      const points = new Map(
        projectSpace(0, nested, pose, undefined, -1, chart).map((p) => [
          p.op,
          { ...p, px: 240 * p.x, py: 240 * p.y },
        ]),
      )
      const wire = chart.edges.map(({ a, b }) =>
        [a, b].map((op) => {
          const { x, y, depth } = points.get(op)
          return [x, y, depth]
        }),
      )
      const frames = [0, 0.25, 0.5, 0.75, 1].map((t) => markerFrame(points, name, t))
      return { wire, frames }
    })
    assert.deepEqual(frames[0].wire, frames[1].wire)
    for (const [i, frame] of frames[0].frames.entries())
      for (const [op, p] of frame) {
        for (const field of ['px', 'py', 'depth']) assert.equal(p[field], frames[1].frames[i].get(op)[field])
        const from = frames[0].frames[0].get(op),
          to = frames[0].frames[4].get(op)
        const dx = to.px - from.px,
          dy = to.py - from.py
        const ox = p.px - from.px - (dx * i) / 4,
          oy = p.py - from.py - (dy * i) / 4
        const length = Math.hypot(dx, dy)
        assert(Math.abs(dx * ox + dy * oy) < 1e-8)
        assert(Math.hypot(ox, oy) <= Math.min(24, length / 4) + 1e-9)
        if (i === 2 && length > 1e-6) {
          const opposite = charts.operational.corners.get(charts.categorical.slot(op))
          const q = frame.get(opposite)
          assert(Math.hypot(p.px - q.px, p.py - q.py) > 1e-7)
          assert(Math.abs(p.px + q.px - from.px - to.px) < 1e-9)
          assert(Math.abs(p.py + q.py - from.py - to.py) < 1e-9)
        }
      }
  }
for (const pose of poses)
  for (const chart of Object.values(charts)) {
    const face = viewingAxis(pose)
    const side = (op) => chart.coordinates.get(op)[face.axis] * face.sign
    let previous = Infinity
    const frames = []
    for (let i = 0; i <= 80; i++) {
      const angle = Math.PI * (i / 80)
      const frame = projectSpace(angle, 0, pose, face, undefined, chart)
      const binding = chart.binding(angle, face.axis)
      assert.equal(labelFade(angle), i === 40 ? 0 : Math.cos(angle) ** 2)
      assert.equal(binding.layer, i < 40 ? -1 : 1)
      assert(frame.filter((p) => p.opacity).every((p) => chart.coordinates.get(p.op)[3] === binding.layer))
      frames.push(frame)
      // Undo the identity permutation to measure physical trajectories.
      const points = new Map(frame.filter((p) => p.opacity).map((p) => [binding.identity(p.op), p]))
      // Independent construction: rotate four-vectors, divide by the
      // perspective denominator, then measure and remove the mean.
      const projected = [...points.keys()].map((op) => {
        const xyz = chart.coordinates.get(op).slice(0, 3)
        const w = -side(op) * Math.sin(angle)
        xyz[face.axis] *= Math.cos(angle)
        assert(Math.abs(Math.hypot(...xyz, w) - Math.sqrt(3)) < 1e-12)
        return rotate(pose, spatial(xyz.map((v) => (4 * v) / (4 - w))))
      })
      const centre = [0, 1, 2].map((k) => projected.reduce((s, v) => s + v[k] / 8, 0))
      for (const [j, p] of [...points.values()].entries()) {
        const expected = projected[j].map((v, k) => v - centre[k])
        const actual = p.view
        assert(expected.every((v, k) => Math.abs(v - actual[k]) < 1e-10))
      }
      const distance = (u, v) => Math.hypot(...u.view.map((x, i) => x - v.view[i]))
      let connectors = 0
      for (const { a, b, axis } of chart.edges) {
        if (!points.has(a) || !points.has(b)) continue
        const u = points.get(a),
          v = points.get(b)
        if (axis === face.axis) {
          connectors++
          assert(distance(u, v) > 0.5)
        } else {
          const scale = 4 / (4 + side(a) * Math.sin(angle))
          assert(Math.abs(distance(u, v) - 2 * scale) < 1e-10)
        }
      }
      assert.equal(connectors, 4)
      const signed = [...points.entries()].reduce((s, [physical, p]) => s + (side(physical) * p.depth) / 8, 0)
      assert(signed < previous)
      previous = signed
      assert.equal(Math.sign(eversion(angle, face).axial), Math.sign(40 - i))
      if (i === 40) assert(Math.abs(signed) < 1e-10)
      for (const field of [0, 1, 2])
        assert(Math.abs([...points.values()].reduce((s, p) => s + p.view[field], 0)) < 1e-10)
      for (const p of points.values()) {
        const size = viewportRadius(300, 340, 1)
        assert(Math.abs(p.x) * size + 47 + 9 <= 150 && Math.abs(p.y) * size + 9 + 9 <= 170)
      }
    }
    for (const start of frames[0].filter((p) => p.opacity)) {
      const end = frames[80].find((p) => p.op === chart.flip(start.op, 3))
      assert.deepEqual([end.x, end.y, end.depth], [start.x, start.y, start.depth])
    }
    // During the second half the physical corners have already been
    // reflected. Compare by the outgoing corner, including its depth.
    for (let i = 0; i <= 80; i++) {
      const angle = Math.PI * (1 + i / 80)
      const second = projectSpace(angle, 0, pose, face, undefined, chart)
      const binding = chart.binding(angle, face.axis)
      assert.equal(binding.layer, i < 40 ? 1 : -1)
      assert.equal(labelFade(angle), i === 40 ? 0 : Math.cos(angle) ** 2)
      for (const first of frames[i].filter((p) => p.opacity)) {
        const counterpart = second.find((p) => p.op === chart.flip(first.op, 3))
        assert.equal(counterpart.opacity, 1)
        for (const field of ['x', 'y', 'depth']) assert(Math.abs(counterpart[field] - first[field]) < 1e-10)
      }
    }
  }
// At a near tie use the last plane, but never reuse a stale sign.
const almost = orbit(align(2, 1), Math.PI / 4 + 0.008, 0)
assert.equal(viewingAxis(almost).axis, 1)
assert.deepEqual(viewingAxis(almost, { axis: 2, sign: 1 }), { axis: 2, sign: -1 })
assert.equal(viewingAxis(orbit(almost, 0.03, 0), { axis: 2 }).axis, 1)
for (const pose of poses) {
  const turn = createEversion()
  turn.request(1, pose)
  const initial = turn.face
  turn.advance(225, pose)
  const before = turn.angle
  const changed = align(1, -1)
  for (const target of [0, 1, 0, 1, 0]) turn.request(target, changed)
  assert.equal(turn.angle, before)
  let count = 0,
    prev = before
  while (turn.running) {
    turn.advance(23, changed)
    const delta = (turn.angle - prev + 2 * Math.PI) % (2 * Math.PI)
    assert(delta > 0 && delta < 0.46)
    if (turn.angle < Math.PI && !count) assert.equal(turn.face, initial)
    if (labelFade(turn.angle) === 0) count++
    if (count >= 2) assert.deepEqual(turn.face, viewingAxis(changed))
    assert(Math.abs(turn.sum - (1 - Math.abs(turn.angle / Math.PI - 1))) < 1e-12)
    prev = turn.angle
  }
  assert.equal(count, 6)
  assert.equal(turn.angle, 2 * Math.PI)
  assert.equal(turn.sum, 0)
}
console.log('Circular 4D projection, normal ties and queued half-turns checked in both charts at 31 poses')

// Test both traversal directions. Every screen segment must stay on
// the correct side of every name, including during the crossing.
for (const pose of poses)
  for (const [angle, nested] of [
    [0, 1],
    [0.7, 0],
    [Math.PI / 2, 0],
    [2.5, 0],
    [Math.PI, 0],
  ]) {
    const chart = charts.operational
    const frame = new Map(
      projectSpace(angle, nested, pose, undefined, undefined, chart, undefined, { perspective: 30 }).map(
        (p) => [p.op, p],
      ),
    )
    const order = depthBands(frame)
    for (const { a, b } of chart.edges) {
      const u = frame.get(a),
        v = frame.get(b)
      if (!u.opacity || !v.opacity) continue
      let cursor = 0
      order.split(u, v, (band, start, end) => {
        assert.equal(start, cursor)
        assert(end > start && end <= 1)
        cursor = end
        for (const s of [start, end]) {
          const t = (s * u.divisor) / ((1 - s) * v.divisor + s * u.divisor)
          const z = u.depth + (v.depth - u.depth) * t
          for (const p of frame.values()) {
            if (!p.opacity || Math.abs(p.depth - z) < 1e-8) continue
            assert.equal(band > order.rank(p.depth), z > p.depth)
          }
        }
      })
      assert.equal(cursor, 1)
    }
  }
// Compare compact bands with exact projected depth in both projections
// and during transitions wherever a stroke can cover a dot, label or halo.
// Intervals must be contiguous even when markers share one plane.
// Maximum configured radius and edge weight, with inspection emphasis.
const clearance = vertexRadius(8, 1, 1, true) + (4 + 0.75) / 2
for (const [nested, angle, perspective] of [[1, 0], [0, 0, 30], [0, Math.PI, 0], [0.46, 0.7, 30]]) {
  let totalCuts = 0,
    retainedCuts = 0
  for (const chart of Object.values(charts))
    for (const pose of poses) {
      const frame = new Map(
        projectSpace(angle, nested, pose, undefined, 1, chart, undefined, perspective == null ? {} : { perspective }).map((p) => {
          const px = p.x * 120,
            py = p.y * 120,
            width = p.op.className.length * 8
          return [p.op, { ...p, px, py, width, height: 18 }]
        }),
      )
      for (const share of [0, 0.32, 0.5, 1]) {
        const markers = markerFrame(frame, chart === charts.operational ? 'operational' : 'categorical', share)
        placeNames(frame, markers, chart === charts.operational ? 'operational' : 'categorical', share, 9, Infinity, Infinity)
        const compact = depthBands(markers, true),
          full = depthBands(markers)
        for (const { a, b } of chart.edges) {
          const u = frame.get(a),
            v = frame.get(b)
          if (!u.opacity || !v.opacity) continue
          full.split(u, v, () => totalCuts++)
          let cursor = 0
          compact.split(u, v, (band, start, end) => {
            retainedCuts++
            assert.equal(start, cursor)
            assert(end > start && end <= 1)
            cursor = end
            for (let k = 0; k <= 16; k++) {
              const s = start + ((end - start) * k) / 16
              const x = u.px + (v.px - u.px) * s,
                y = u.py + (v.py - u.py) * s
              const z = edgeDepth(u, v, s)
              for (const p of markers.values()) {
                if (!p.opacity) continue
                const near =
                  (x - p.px) ** 2 + (y - p.py) ** 2 <= clearance ** 2 ||
                  (Math.abs(x - p.label.x) <= p.width / 2 + 6 && Math.abs(y - p.label.y) <= p.height / 2 + 6)
                if (near && Math.abs(z - p.depth) > 1e-8) assert.equal(band > full.rank(p.depth), z > p.depth)
              }
            }
          })
          assert.equal(cursor, 1)
        }
      }
    }
  assert(retainedCuts < totalCuts)
  console.log(`Perspective-correct wires at ${poses.length} poses, nested ${nested}, ${retainedCuts}/${totalCuts} segments`)
}

// Even the small depth-dependent perspective shift at an exact
// axis alignment must leave only one readable name per pair.
for (const chart of Object.values(charts))
  for (const axis of [0, 1, 2])
    for (const sign of [-1, 1]) {
      const pose = align([1, 0, 2][axis], sign * (axis === 2 ? -1 : 1))
      for (const perspective of [0, 6, 12, 30]) {
        const points = new Map(
          projectSpace(0, 1, pose, undefined, -1, chart, 0, { perspective }).map((p) => [
            p.op,
            { ...p, px: 150 * p.x, py: 150 * p.y },
          ]),
        )
        for (const edge of chart.edges.filter((e) => e.axis === axis)) {
          const [front, back] = [points.get(edge.a), points.get(edge.b)].sort((a, b) => b.depth - a.depth)
          assert.equal(chart.coordinates.get(front.op)[axis], sign)
          assert.equal(edgeClarity(front, back, 150), 1)
          assert.equal(edgeClarity(back, front, 150), 0)
        }
      }
    }
let lastClarity = 0
for (let i = 0; i <= 1000; i++) {
  const p = { px: 0, py: 0, depth: -1, scale: 1, view: [0, 0, -1] },
    q = { ...p, depth: 1, px: i / 10, view: [1, 0, 1] }
  const alpha = edgeClarity(p, q, 100)
  assert(alpha >= lastClarity && alpha - lastClarity < 0.006)
  assert.equal(edgeClarity(p, { ...q, px: 2 * q.px }, 200), alpha)
  lastClarity = alpha
}
assert.equal(lastClarity, 1)
const small = { px: 0, py: 0, height: 15, depth: -0.4, scale: 0.4, view: [0, 0, -0.4] }
assert.equal(edgeClarity(small, { ...small, px: 12, depth: 0.4, view: [0.3, 0, 0.4] }, 50), 0)
assert.equal(edgeClarity(small, { ...small, px: 21, depth: 0.4, view: [0.3, 0, 0.4] }, 50), 1)

// Fit to measured type, leaving room between cubes. The camera and
// selection must never feed back into the measured default.
const phone = { width: 402, height: 340, productWidth: 58, sumWidth: 80, labelHeight: 15, stacked: true }
function checkFit(fit) {
  const normal=fit(phone)
  const small=fit({ ...phone, width:296, height:178 })
  const large=fit({ ...phone, width:960, height:788 })
  assert(large<normal && normal<small,'inner labels do not adapt')
  assert(large>=fields.inner.min && small<=fields.inner.max)
  assert(fit({ ...phone, height:533 })<normal)
  assert(fit({ ...phone, labelHeight:17 })>normal)
  assert.equal(fit({ ...phone, zoom:2, pose:poses[5] }),normal,'zoom moves corners')
}
checkFit(defaultInnerScale)
assert.throws(()=>checkFit(()=>defaultInnerScale(phone)),/do not adapt/)
assert.throws(()=>checkFit(v=>defaultInnerScale({...v,width:v.width/(v.zoom??1)})),/zoom moves/)

// Switching the nested focus never moves a corner or drops a hit target.
for (const pose of poses) {
  const outer = new Map(
    projectSpace(0, 0, pose)
      .filter((p) => p.opacity)
      .map((p) => [p.op, p]),
  )
  for (const t of [0, 0.25, 0.5, 0.75, 1]) {
    const angle = t * Math.PI
    assert(projectSpace(angle, 0, pose).every((p) => p.emphasis === 1))
    const frame = projectSpace(0, 1, pose, undefined, 1, charts.operational, t)
    assert.equal(frame.length, 16)
    for (const p of frame) {
      const inner = p.op.codomain.tensor === 'Sum'
      const reference = outer.get(inner ? charts.operational.flip(p.op, 3) : p.op)
      assert.equal(p.opacity, 1)
      assert.equal(p.emphasis, inner ? t : 1 - t)
      assert.equal(p.scale, inner ? defaults.inner/100 : 1)
      for (const i of [0, 1, 2]) assert(Math.abs(p.view[i] - reference.view[i] * p.scale) < 1e-10)
    }
  }
}
console.log('Nested radius, layer emphasis and stationary corners checked across 31 poses')

// An outward label must pass smoothly through the centre along each
// direction and clear the marker when its anchor is away from the centre.
function checkLabels(place){
  assert.deepEqual(place(5,8,5,8,80,14),{x:5,y:8})
  for(const [dx,dy] of [[1,0],[0,1],[.6,.8]]){
    const sample=r=>place(dx*r,dy*r,0,0,90,16)
    let prior=sample(-24)
    for(let i=-2399;i<=2400;i++){
      const r=i/100, {x,y}=sample(r)
      assert(Math.hypot(x-prior.x,y-prior.y)<.25,'label jump')
      const outward=(x-dx*r)*dx+(y-dy*r)*dy
      if(r)assert(Math.sign(outward)===Math.sign(r),'label does not follow its ray')
      if(Math.abs(r)>20)assert(Math.abs(outward)>8,'label overlaps its marker')
      prior={x,y}
    }
  }
}
checkLabels(labelPosition)
assert.throws(()=>checkLabels((x,y,_,__,w,h)=>labelPosition(x,y,x,y,w,h)),/does not follow/)
assert.throws(()=>checkLabels((x,y,...args)=>labelPosition(Math.round(x),Math.round(y),...args)),/label jump/)
{
  const tip = (x, depth, visibility = 1) => ({ name: { x, y: 0 }, width: 40, height: 15, visibility, depth })
  const back = tip(0, -10)
  const front = tip(0, 10)
  assert.equal(compassClarity(front, [back]), 1)
  assert.equal(compassClarity(back, [front]), 0)
  assert.equal(compassClarity(back, [tip(0, 10, 0)]), 1)
  let last = 0
  for (let x = 0; x <= 40; x += 0.1) {
    const value = compassClarity(back, [tip(x, 10)])
    assert(value >= last && value-last < 0.01)
    last = value
  }
}
// Visibility propagates from front to back. The third label is not
// suppressed by an intermediate one that is itself entirely covered.
{
  const label = (x, depth, base = 1) => ({ x, y: 0, width: 40, height: 15, depth, base })
  const names = [label(0, 1), label(24, 0), label(48, -1)]
  shadeNames(names, 1)
  assert.deepEqual(names.map(n=>n.visible), [1,0,1])
  shadeNames(names, 0.5)
  assert.deepEqual(names.map(n=>n.visible), [0.5,0.25,0.375])
  names[0].base = 0
  shadeNames(names, 1)
  assert.deepEqual(names.map(n=>n.visible), [0,1,0])
  assert.equal(textCover(names[0], names[2]), 0)
  let last = 0
  for(let i=0;i<=5000;i++){
    const a = label(i/100,1), b = label(0,0)
    shadeNames([a,b],1)
    assert(b.visible>=last && b.visible-last<.002 && a.visible===1)
    last = b.visible
  }
  assert.equal(last, 1)
  // An unlabelled foreground dot still hides the rear caption. Measure
  // along the diagonal from the corner of the text box, then reverse.
  const rear = label(0, 0)
  const front = label(80, 1, 0)
  const disc = front.marker = { width: 0, height: 0, ink: 1, radius: 5 }
  last = 0
  for (let i = 0; i <= 400; i++) {
    const r = 4 + i / 100
    disc.x = 20 + 0.6 * r
    disc.y = 7.5 + 0.8 * r
    shadeNames([front, rear], 1)
    assert(rear.visible >= last && rear.visible - last < 0.006)
    if (r <= 5) assert(rear.visible < 1e-10)
    last = rear.visible
  }
  assert.equal(last, 1)
  disc.radius = 9
  shadeNames([front, rear], 1)
  assert.equal(rear.visible, 0)
  disc.ink = 0
  shadeNames([front, rear], 1)
  assert.equal(rear.visible, 1)
  disc.ink = 1
  front.depth = 0
  shadeNames([front, rear], 1)
  assert.equal(rear.visible, 1)
  for (const depth of [0,1e-6,-1e-6]) {
    const pair = [label(0,depth), label(0,0)].sort((a,b)=>b.depth-a.depth)
    shadeNames(pair,1)
    assert(pair[1].visible>0.999999)
  }
}
assert.equal(compassOpacity(0, 1), 0)
assert.equal(compassOpacity(1, 1), 1)
assert.equal(vertexOpacity(-1),defaults.rearOpacity/100)
assert.equal(vertexOpacity(1),1)
function checkMarkers(radius){
  for(const base of [1,3,6,8]){
    const focused=radius(base,0,1,false), selected=radius(base,0,1,true)
    assert(selected>focused,'missing selection')
    for(const z of [-1,0,1]){
      const rest=radius(base,z,0,false)
      assert(rest>0 && rest<focused,'missing emphasis')
      assert.equal(radius(base,z,1,false),focused)
      assert.equal(radius(base,z,1,true),selected)
    }
  }
}
checkMarkers(vertexRadius)
assert.throws(()=>checkMarkers((base,z,t)=>vertexRadius(base,z,t,false)),/missing selection/)
assert.equal(vertexOpacity(-1, 0.24), 0.24)
for (let i = 1; i <= 1000; i++) {
  const d = i / 1000
  assert(vertexOpacity(d) > vertexOpacity(d - 0.001))
  for (const f of [
    (r) => compassOpacity(r, 0),
    (r) => compassOpacity(0.7, r * 2 - 1),
    (r) => vertexOpacity(r * 2 - 1),
    (r) => vertexRadius(3, r * 2 - 1, 0, false),
  ]) {
    const change = f(d) - f(d - 0.001)
    assert(change >= -1e-12 && change < 0.006)
  }
}

// Each name follows only its incident rays. Sample both sides of the
// chart handover, signed axis stops and exact collapses.
function namedFrame(system, pose, nested, angle, share = Number(system === 'categorical')) {
  const frame = new Map(projectSpace(angle, nested, pose, viewingAxis(resetPose), undefined, charts[system])
    .map((p) => [p.op, { ...p, px: p.x * 180 + 250, py: p.y * 180 + 250, width: p.op.className.length * 8, height: 17 }]))
  const markers = markerFrame(frame, system, share)
  placeNames(frame, markers, system, share, 9, 500, 500)
  return markers
}
for (const system of Object.keys(charts))
  for (const nested of [0, 1])
    for (const angle of [0, Math.PI]) {
      const frame = namedFrame(system, resetPose, nested, angle)
      for (const [op, p] of frame) {
        if (!p.opacity) continue
        for (const adjacent of charts[system].neighbours.get(op)) {
          const q = frame.get(adjacent)
          for (let s = 0; s <= 128; s++) {
            const x = p.px + (q.px - p.px) * s / 128
            const y = p.py + (q.py - p.py) * s / 128
            assert(Math.max(Math.abs(x - p.label.x) - p.width/2, Math.abs(y - p.label.y) - p.height/2) > 1.75,
              op.className + ' incident edge clearance')
          }
        }
      }
    }
const origin = { px: 0, py: 0 }
for (const ray of [origin, {px: 100, py: 0}]) {
  const sample = (dx) => incidentOffset(origin, [ray, ray, {px: dx, py: 0}], 60, 18, 9)
  const a = sample(-1e-6), b = sample(1e-6)
  assert(Math.hypot(a.x-b.x, a.y-b.y) < 1e-4)
}
for (const angle of [0, Math.PI/2, Math.PI]) {
  const a = namedFrame('operational', resetPose, 1, angle, 0.5)
  const b = namedFrame('categorical', resetPose, 1, angle, 0.5)
  for (const [op, p] of a) {
    const other = b.get(op).label
    assert(Math.hypot(other.x-p.label.x, other.y-p.label.y)<1e-7)
  }
}
function measure(pose, nested, angle) {
  const points = [...namedFrame(nested ? 'categorical' : 'operational', pose, nested, angle).values()]
    .filter((p) => p.opacity)
    .map(({ px, py, width, depth, scale, label }) => [
      px, py, width, 17, depth / (Math.sqrt(3) * scale), 180 * scale, label,
    ])
  const corners = points.length
  for (let i = 0; i < 3; i++)
    for (const sign of [-1, 1]) {
      const [x, y, z] = rotate(
        pose,
        [0, 1, 2].map((k) => (k === i ? sign : 0)),
      )
      points.push([x * 30, y * 30, [45, 78, 32][i], 16, z, 30])
    }
  return points.map(([px, py, w, h, z, radius, label], index) => {
    const { x, y } = label ?? labelPosition(px, py, 0, 0, w, h)
    const opacity = index < corners ? vertexOpacity(z) : compassOpacity(Math.hypot(px, py) / radius, z)
    assert(Math.abs(x - px) <= 9 + w / 2 + 1e-9 && Math.abs(y - py) <= 9 + h / 2 + w / 4 + 1e-9)
    if (!label) assert((x - px) * px >= 0 && (y - py) * py >= 0)
    assert(opacity >= 0 && opacity <= 1)
    return { px, py, x, y, opacity }
  })
}
for (const axis of [
  [1, 0, 0],
  [0, 1, 0],
  [0, 0, 1],
  [-3, 1, 1],
]) {
  for (const nested of [0, 1])
    for (const angle of [0, Math.PI]) {
      const history = []
      const at = (step) => {
        const a = (step * Math.PI) / 360
        return measure(
          [Math.cos(a), ...axis.map((k) => (k * Math.sin(a)) / Math.hypot(...axis))],
          nested,
          angle,
        )
      }
      for (let step = 0; step <= 360; step++) {
        const frame = at(step)
        if (step)
          frame.forEach((p, i) => {
            const q = history[step - 1][i]
            assert(Math.hypot(p.x - q.x, p.y - q.y) < 18, [axis, step, i, p.x-q.x, p.y-q.y])
            assert(Math.abs(p.opacity - q.opacity) < 0.1)
          })
        history.push(frame)
      }
      for (let step = 360; step >= 0; step--) assert.deepEqual(at(step), history[step])
    }
}
console.log('Incident-edge clearance, continuous placement, fading and reversal checked over 16 full turns')

// Independent visibility test against the lens centre in view space.
for (const chart of Object.values(charts))
  for (const pose of poses) {
    for (const angle of [0, 0.8, Math.PI / 2, 2.1, Math.PI]) {
      const frame = projectSpace(angle, 1, pose, undefined, -1, chart)
      const solid = surfaces(chart, new Map(frame.map((p) => [p.op, p])))
      // Sample the affine divisor one unit along the viewing ray.
      // Its drop gives the inverse distance to the eye, even at a pole.
      const towardEye = rotate(
        pose.map((v, i) => (i ? -v : v)),
        [0, 0, 1],
      )
      const k = 1 - projectCamera(pose)(towardEye).divisor
      for (const { normal, points, visible } of solid.faces) {
        const offset = normal.reduce((s, n, i) => s + n * points[0].view[i], 0)
        assert.equal(visible, normal[2] - k * offset > 1e-9)
      }
      for (const { a, b, axis } of chart.edges)
        if (axis !== 3) {
          const adjacent = solid.faces.filter(({ points }) =>
            [a, b].every((op) => points.some((p) => p.op === op)),
          )
          assert.equal(adjacent.length, 2)
          assert.equal(
            solid.hidden(a, b),
            adjacent.every((f) => !f.visible),
          )
        }
      if (pose === resetPose && !angle) {
        assert.equal(solid.faces.filter((f) => f.visible).length, 6)
        assert.equal(chart.edges.filter((e) => e.axis !== 3 && solid.hidden(e.a, e.b)).length, 6)
        for (const f of solid.faces.filter((f) => f.visible))
          assert(f.points.some((p) => p.op.className.endsWith('Alt')))
      }
    }
  }

// The phone fit keeps every vertex and its halo inside the drawing
// (the area between symmetric toolbar strips), even while exchanging
// chart identities during an eversion or projection transition.
for (const [width, height] of [[320,259], [375,354], [402,340], [402,533]]) {
  for (const nested of [0, 0.5, 1]) {
    const opts = { stacked: true, productWidth: 58, sumWidth: 80, labelHeight: 15, nested }
    const radius = viewportRadius(width, height, 1, opts)
    assert.equal(viewportRadius(width, height, 1.25, opts), radius * 1.25)
    for (const pose of poses) {
      for (const angle of nested ? [0] : [0, Math.PI/3, Math.PI/2, 2*Math.PI/3, Math.PI]) {
        const frame = projectSpace(angle, nested, pose)
        const points = new Map(frame.map(p => [p.op, {
          ...p, px: width/2 + p.x * radius, py: height/2 + p.y * radius,
          width: 7.2 * p.op.className.length, height: 15,
        }]))
        for (const share of [0, 0.5, 1]) {
          const markers = markerFrame(points, 'operational', share)
          placeNames(points, markers, 'operational', share, 9, height, width)
          for (const p of markers.values()) {
            if (!p.opacity) continue
            assert(Math.min(p.px, width-p.px, p.py, height-p.py) >= 5)
            assert(Math.min(p.label.x, width-p.label.x) >= p.width/2 + 2)
            assert(Math.min(p.label.y, height-p.label.y) >= p.height/2 + 2)
          }
        }
      }
    }
  }
}

// Sum names only constrain the inner sphere in the nested projection.
for (const perspective of [0, 12, 30]) {
  const opts = { productWidth: 65, sumWidth: 95, labelHeight: 15, gap: 9, perspective, nested: 1 }
  const outer = viewportRadius(320, 420, 1, opts)
  assert(outer > viewportRadius(320, 420, 1, { ...opts, productWidth: 87 }))
  assert.equal(outer, viewportRadius(320, 420, 1, { ...opts, strength: 0.5 }))
  for (const innerRatio of [0.1, 0.4, 0.6, 0.9]) {
    const radius = viewportRadius(320, 420, 1, { ...opts, innerRatio })
    if (innerRatio === 0.9) assert(radius < outer)
    for (const pose of poses)
      for (const chart of Object.values(charts)) {
        for (const p of projectSpace(0, 1, pose, undefined, 1, chart, 1, { perspective, innerRatio })) {
          const width = p.op.codomain.tensor === 'Sum' ? 87 : 65
          const { x, y } = labelPosition(p.x * radius, p.y * radius, 0, 0, width, 15, 9)
          assert(Math.abs(fitAnchor(x+160,p.x*radius+160,320,width)-160) + width/2 + 2 <= 160)
          assert(Math.abs(fitAnchor(y+210,p.y*radius+210,420,15)-210) + 15/2 + 2 <= 210)
        }
      }
  }
}

// Stress the perspective and eversion endpoints, including the
// orthographic degeneracy and the largest permitted magnification.
for (const perspective of [0, 6, 12, 30])
  for (const strength of [0, 0.25, 0.5]) {
    const opts = { strength, perspective, labelWidth: 114, labelHeight: 20, gap: 24 }
    const r = viewportRadius(370, 260, 1, opts)
    for (const pose of poses) {
      const face = viewingAxis(pose)
      for (const t of [0, 0.4, 1.3, Math.PI / 2, 2.8, Math.PI]) {
        const frame = projectSpace(t, 0, pose, face, -1, charts.operational, 0, opts)
        for (const { x, y, divisor } of frame) {
          assert(divisor > 0)
          if (!perspective) assert.equal(divisor, 1)
          assert(Math.abs(x) * r + opts.labelWidth / 2 + opts.gap <= 185)
          assert(Math.abs(y) * r + opts.labelHeight / 2 + opts.gap <= 130)
        }
        if (t === Math.PI / 2) {
          const solid = surfaces(charts.operational, new Map(frame.map((p) => [p.op, p])))
          assert(solid.faces.every((f) => f.normal.every(Number.isFinite)))
          // Either the large square covers the image, or the smaller
          // square and four surrounding trapezoids tile it exactly.
          function area({ points }) {
            return (
              Math.abs(
                points.reduce((a, p, i) => {
                  const q = points[(i + 1) % 4]
                  return a + p.x * q.y - p.y * q.x
                }, 0),
              ) / 2
            )
          }
          const product = solid.faces.filter((f) => !f.layer)
          const frontArea = product.filter((f) => f.visible).reduce((s, f) => s + area(f), 0)
          assert(Math.abs(frontArea - Math.max(...product.map(area))) < 1e-9)
        }
      }
    }
  }
