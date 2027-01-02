import { defaults, fields } from './settings.js'
import { incidentOffset, fitAnchor, smoothstep } from './labels.js'
import { atlas, slices } from './data.js'
import { resetPose, rotate, axisVector, spatial, lens, projectCamera } from './camera.js'
const cube = slices.get('cube')
export const vertices = cube.cells
export const byId = new Map(vertices.map((v) => [v.id, v]))
export const initialPoint = byId.get('id-product.id-product')
const tensor = (side) => ({
  label: side + ' tensor',
  meaning: side === 'Domain' ? 'how values combine inside the functor' : 'how values combine outside the functor',
  choices: ['Product', 'Sum'],
  value: (op) => op[side.toLowerCase()].tensor,
})
const orientation = (side) => ({
  label: side + ' orientation',
  meaning: side === 'Domain' ? 'the direction of the inner arrows' : 'the direction of the outer arrows',
  choices: ['Id', 'Dual'],
  value: (op) => op[side.toLowerCase()].orientation,
})
const x = tensor('Domain'),
  w = tensor('Codomain')

export const pairs = new Map(
  atlas.pairs.map((record) => [record.id, { ...record, a: byId.get(record.a), b: byId.get(record.b) }]),
)
export const pairFor = (a, b) => pairs.get([a.id, b.id].sort().join('~'))
export const { interactions, roundTripCases } = atlas

function chart(system, y, z) {
  const axes = [x, y, z, w]
  const layout = cube.charts[system]
  const coordinates = new Map(vertices.map(op => [op, layout.coordinates[op.id].map(bit => 2 * bit - 1)]))
  // Give physical wires a stable order, independent of endpoint names.
  const slot = (op) => coordinates.get(op).reduce((k, v) => 2 * k + Number(v > 0), 0)
  const corners = new Map(vertices.map((op) => [slot(op), op]))
  const edges = layout.flips
    .map(record => {
      const a = byId.get(record.a), b = byId.get(record.b)
      const pair = pairFor(a, b), axis = record.axis
      return slot(a) < slot(b) ? { a, b, axis, pair } : { a: b, b: a, axis, pair }
    })
    .sort((a, b) => a.axis - b.axis || slot(a.a) - slot(b.a))
  // Dualise one coordinate. The first axis is the most significant slot bit.
  const flip = (op, i) => corners.get(slot(op) ^ (1 << (axes.length - 1 - i)))
  // At the crossing, reflect the identity along the turning axis and
  // toggle W together. This graph automorphism leaves every physical
  // connector attached, including the hit targets for comparisons.
  const neighbours = new Map(vertices.map((op) => [op, [0, 1, 2].map((axis) => flip(op, axis))]))
  const product = { identity: (op) => op, edges, layer: -1 }
  const sum = [0, 1, 2].map((i) => {
    const identity = (op) => flip(flip(op, i), 3)
    const wires = edges.map(({ a, b, axis }) => {
      const from = identity(a),
        to = identity(b)
      return { a: from, b: to, axis, pair: pairFor(from, to) }
    })
    return { identity, edges: wires, layer: 1 }
  })
  const binding = (angle, axis) => {
    const phase = angle % (2 * Math.PI)
    return phase >= crossing && phase < 3 * crossing ? sum[axis] : product
  }
  return { axes, coordinates, slot, corners, flip, edges, binding, neighbours }
}

export const charts = {
  operational: chart(
    'operational',
    { label: 'Variance', meaning: 'how mapping works', choices: ['Covariant', 'Contravariant'], value: (op) => op.variance },
    { label: 'Direction', meaning: 'the direction of the operation', choices: ['Lax', 'Oplax'], value: (op) => op.direction },
  ),
  categorical: chart('categorical', orientation('Domain'), orientation('Codomain')),
}
export const otherChart = (name) => (name === 'categorical' ? 'operational' : 'categorical')

// Bound the transverse term with local secants. Over each interval
// the axial denominator is smallest at the right endpoint, so the sum
// is bounded by a concave quadratic with an explicit maximum.
export function boundingRadius(k = 0.25) {
  if (!k) return Math.sqrt(3)
  const transverse = (s) => 2 / (1 - k * s) ** 2
  let peak = 3
  for (let i = 0; i < 32; i++) {
    const lo = i / 32,
      hi = (i + 1) / 32
    const slope = (transverse(hi) - transverse(lo)) * 32
    const a = 1 / (1 - (k * hi) ** 2) ** 2
    const s = Math.min(hi, Math.max(lo, slope / (2 * a)))
    peak = Math.max(peak, transverse(lo) + slope * (s - lo) + a * (1 - s * s))
  }
  return Math.sqrt(peak)
}

export const labelGap = 9
export function viewportRadius(
  width,
  height,
  zoom,
  {
    stacked = false,
    corners = [],
    compass,
    vertexRadius = defaults.radius,
    labelWidth = 94,
    productWidth = labelWidth,
    sumWidth = labelWidth,
    labelHeight = 18,
    gap = labelGap,
    perspective = defaults.perspective,
    strength = 0.25,
    nested = 0,
    innerRatio = defaults.inner / 100,
  } = {},
) {
  // Both full depth d and horizontal depth (average of d and its
  // reflection across the horizontal plane) are bounded by (R+d)/2.
  // Every lens blend therefore fits the same R/sqrt(1-kR) envelope.
  // On narrow stacked layouts, let fitAnchor use more of each name
  // inside the sphere. Keep more clearance when few names fit across
  // the stage or the outer sphere has no eversion allowance (Nested).
  const compact = stacked ? (1 - smoothstep(440, 620, width)) * (1 - 0.75 * nested) : 0
  const vertical = labelHeight / 2 + gap + 3
  const marker = Math.max(6, 1.6 * vertexRadius + 1)
  const roomY = height / 2 - vertical + compact * (vertical - marker)
  // Reserve the actual toolbar corners. Label anchors account for the
  // same rectangles locally, preserving the space between them.
  let clearance = Infinity
  for (const { left, right, bottom } of corners) {
    const dx = Math.max(0, width / 2 - right, left - width / 2)
    clearance = Math.min(clearance, Math.hypot(dx, height / 2 - bottom) - marker)
  }
  let reserve = 1
  if (compass) {
    // Stacked charts normally share the corner by fading names. As
    // the reader enlarges the compass, yield room to its hit targets.
    if (stacked) reserve = smoothstep(defaults.compassSize, fields.compassSize.max, compass.size)
    // On very tight stages the compass legends can yield to nearer
    // names. Always protect the arms, even with the largest markers.
    const { distance, arm, reach } = compass
    const room = distance - arm - marker
    const spare = smoothstep(1.25 * reach, 2.5 * reach, room)
    clearance = Math.min(clearance, room - spare * (reach - arm + 3))
  }
  const fit = (radius, text) => {
    const reclaim = compact * 0.4 * smoothstep(3, 5.5, width / text)
    const roomX = width / 2 - (0.53 - reclaim) * text - gap - 3
    const available = Math.min(roomX, roomY)
    const room = available - reserve * Math.max(0, available - clearance)
    return (Math.max(1, room) * Math.sqrt(3 * (1 - lens(perspective) * radius))) / radius
  }
  const outer = boundingRadius(strength * (1 - nested))
  const inner = outer * (1 - nested + innerRatio * nested)
  return Math.min(fit(outer, productWidth), fit(inner, sumWidth)) * zoom
}

// Aim for an inner radius of at least six lines or one long name,
// leaving a third of the outer radius between layers on tight stages.
// Use the unzoomed fit so camera gestures never change the proportions.
export function defaultInnerScale(viewport) {
  const { width, height, sumWidth, labelHeight } = viewport
  const radius = viewportRadius(width, height, 1, { ...viewport, nested: 1 })
  const target = Math.max(sumWidth, 6 * labelHeight) / radius
  // On short landscape stages allow a narrower gap between layers
  // when a long name would otherwise span both front uprights.
  const limit = viewport.corners?.length ? Math.min(0.8, Math.max(2 / 3, (sumWidth + 3) / radius)) : 2 / 3
  return Math.max(defaults.inner, Math.round(100 * Math.min(limit, target)))
}

// A small dead band in the normal's dot product prevents near ties
// from alternating axes. Always recompute the sign for the current pose.
export function viewingAxis(pose, previous) {
  const depths = [0, 1, 2].map((i) => rotate(pose, axisVector(i, 1))[2])
  const scores = depths.map(Math.abs)
  const best = Math.max(...scores)
  const axis = previous && best - scores[previous.axis] <= 0.02 ? previous.axis : scores.indexOf(best)
  return { axis, sign: Math.sign(depths[axis]) }
}

// The requested tensor may already be several clicks ahead of the
// visible cube. Keep an integer count instead of retargeting an angle.
export function createEversion() {
  let pending = 0,
    start = 0,
    elapsed = 0
  const turn = {
    angle: 0,
    face: null,
    sum: 0,
    get running() {
      return pending > 0
    },
    reset(layer) {
      elapsed = pending = 0
      start = turn.sum = layer
      turn.angle = layer * Math.PI
    },
    request(layer, pose) {
      if (layer === (start + pending) % 2) return
      if (!pending) turn.face = viewingAxis(pose, turn.face)
      pending++
    },
    advance(ms, pose) {
      if (!pending || ms <= 0) return
      // Compress a burst without dropping a crossing or restarting
      // the current half-turn. Always paint the exact invisible frame.
      elapsed = Math.min(elapsed < 500 ? 500 : 1000, elapsed + ms * Math.min(4, pending))
      const t = elapsed / 1000
      const progress = t * t * (3 - 2 * t)
      turn.angle = (start + progress) * Math.PI
      turn.sum = start ? 1 - progress : progress
      if (t === 1) {
        start = 1 - start
        pending--
        elapsed = 0
        if (pending) turn.face = viewingAxis(pose, turn.face)
      }
    },
  }
  return turn
}

// Rotate a centred unit cube (w=0) in the signed face-normal/W plane.
// (s,0) -> (s cos θ, -s sin θ), then perspective-project from w=4.
// Subtracting the midpoint of the two projected face centres leaves the
// signed axial coordinate s cos θ / (1 - (sin θ / 4)^2). See ARCHITECTURE.
export const crossing = Math.PI / 2
export const labelFade = (angle) => (angle % Math.PI === crossing ? 0 : Math.cos(angle) ** 2)
export function eversion(angle, { axis, sign }, strength = 0.25) {
  const sine = angle % Math.PI === 0 ? 0 : Math.sin(angle)
  const cosine = angle % Math.PI === Math.PI / 2 ? 0 : Math.cos(angle)
  const axial = cosine / (1 - (sine * strength) ** 2)
  function project(xyz) {
    const w = -sign * xyz[axis] * sine
    const perspective = 1 / (1 - strength * w)
    return xyz.map((v, i) => v * (i === axis ? axial : perspective))
  }
  return { axis, axial, project }
}

// Blend offsets at the two physical corners, keeping the name attached
// to its marker on the same arc even when the active chart changes.
export function placeNames(projected, markers, system, share, gap, height, width, corners = []) {
  const chart = charts[system]
  const other = charts[otherChart(system)]
  const t = system === 'categorical' ? share : 1 - share
  for (const [op, p] of markers) {
    if (!p.opacity) continue
    const offset = (corner) => {
      const point = projected.get(corner)
      const neighbours = chart.neighbours.get(corner).map(o => projected.get(o))
      const shift = incidentOffset(point, neighbours, p.width, p.height, gap)
      if (!corners.length || point.scale === 1) return shift
      // Ease the deepest name toward its vertex before its anchor
      // reaches through the opposing face on a small inner cube.
      const { px, py, scale, depth } = point
      const line = p.height
      const rear = smoothstep(0.72, 0.9, -depth / (Math.sqrt(3) * scale))
      const down = Math.max(...neighbours.map(q => q.py - py))
      const tight = (1 - smoothstep(0.8, 1, scale)) * rear *
        (1 - smoothstep(2 * line, 3.5 * line, down)) * smoothstep(0, line, shift.y)
      shift.x += tight * ((px - width / 2) / 5 - shift.x)
      const tuck = Math.max(line, Math.min(line / 2 + gap, down - line / 2))
      shift.y += tight * (tuck - shift.y)
      return shift
    }
    const to = offset(op)
    const from = p === projected.get(op) ? to : offset(chart.corners.get(other.slot(op)))
    const dy = from.y + t * (to.y - from.y)
    const dx = from.x + t * (to.x - from.x)
    const x = fitAnchor(p.px + dx, p.px, width, p.width)
    let inset = 0
    for (const { left, right, bottom } of corners) {
      const distance = Math.max(left - x, x - right) - p.width / 2
      inset = Math.max(inset, bottom * (1 - smoothstep(3, 24, distance)))
    }
    p.label = {
      x,
      y: inset + fitAnchor(p.py + dy - inset, inset ? Math.max(3, p.py - inset) : p.py, height - inset, p.height),
    }
  }
}

// Only identities move between charts. The corners, wires, light paths
// and hit geometry always use the active chart's complete, stationary cube.
export function markerFrame(projected, system, categoricalShare) {
  const chart = charts[system],
    other = charts[otherChart(system)]
  const t = system === 'categorical' ? categoricalShare : 1 - categoricalShare
  if (t === 1) return projected
  const result = new Map()
  for (const [op, to] of projected) {
    const from = projected.get(chart.corners.get(other.slot(op)))
    if (from === to) result.set(op, to)
    else {
      const mix = (field) => from[field] * (1 - t) + to[field] * t
      // Opposing quadratic arcs separate an exchanging pair at mid-turn.
      // The perpendicular displacement vanishes end-on and is bounded by
      // both 1/4 of the projected edge and 24 CSS pixels.
      const dx = to.px - from.px,
        dy = to.py - from.py
      const bend = ((system === 'categorical' ? 1 : -1) * t * (1 - t)) / Math.hypot(1, dx / 96, dy / 96)
      result.set(op, { ...to, px: mix('px') - dy * bend, py: mix('py') + dx * bend, depth: mix('depth') })
    }
  }
  return result
}

export function projectSpace(
  angle,
  nested,
  pose = resetPose,
  face = viewingAxis(pose),
  active,
  chart = charts.operational,
  sum = 1 - Math.abs(1 - ((angle / Math.PI) % 2)),
  options = {},
) {
  const innerRatio = options.innerRatio ?? defaults.inner / 100
  const turn = eversion(angle, face, options.strength)
  const project = projectCamera(pose, options.perspective)
  const binding = chart.binding(angle, face.axis)
  return vertices.map((key) => {
    const op = binding.identity(key)
    const coords = chart.coordinates.get(key),
      w = chart.coordinates.get(op)[3]
    const corner = turn.project(coords.slice(0, 3))
    const scale = w < 0 ? 1 : 1 - nested + innerRatio * nested
    const emphasis = 1 - nested * (w < 0 ? sum : 1 - sum)
    return {
      op,
      scale,
      emphasis,
      ...project(spatial(corner.map((v) => v * scale))),
      opacity: w === (active ?? binding.layer) ? 1 : nested,
    }
  })
}

// An edge belongs to some shortest path iff both endpoints lie in the
// interval between the source and target. Orient it by distance from source.
export function shortestWaves(chart, source, target) {
  const distance = (a, b) => chart.axes.filter((d) => d.value(a) !== d.value(b)).length
  const length = distance(source, target)
  const steps = new Map()
  for (const op of vertices) {
    const step = distance(source, op)
    if (step + distance(op, target) === length) steps.set(op, step)
  }
  const waves = Array.from({ length }, () => [])
  for (const { a, b, axis } of chart.edges) {
    if (!steps.has(a) || !steps.has(b)) continue
    const [from, to] = steps.get(a) < steps.get(b) ? [a, b] : [b, a]
    waves[steps.get(from)].push({ from, to, axis })
  }
  return { steps, waves }
}
