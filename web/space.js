import comparisons from './comparisons.json' with { type: 'json' }
import { resetPose, rotate } from './camera.js'
import operations from './operations.json' with { type: 'json' }

// The categorical key survives changes of chart, display name and export order.
const key = (side) => (side.orientation + '-' + side.tensor).toLowerCase()
export const vertices = operations.map((op) => ({ ...op, id: key(op.domain) + '.' + key(op.codomain) }))
export const byId = new Map(vertices.map((v) => [v.id, v]))
export const initialPoint = byId.get('id-product.id-product')
const tensor = (side) => ({
  label: side + ' tensor',
  choices: ['Product', 'Sum'],
  value: (op) => op[side.toLowerCase()].tensor,
})
const orientation = (side) => ({
  label: side + ' orientation',
  choices: ['Id', 'Dual'],
  value: (op) => op[side.toLowerCase()].orientation,
})
const x = tensor('Domain'),
  w = tensor('Codomain')

export const pairs = new Map(
  comparisons.pairs.map((record) => [record.id, { ...record, a: byId.get(record.a), b: byId.get(record.b) }]),
)
export const pairFor = (a, b) => pairs.get([a.id, b.id].sort().join('~'))
export const { interactions, roundTripCases } = comparisons

function chart(system, y, z) {
  const axes = [x, y, z, w]
  const coordinates = new Map(
    vertices.map((op) => [op, axes.map((axis) => (axis.value(op) === axis.choices[0] ? -1 : 1))]),
  )
  // Give physical wires a stable order, independent of endpoint names.
  const slot = (op) => coordinates.get(op).reduce((k, v) => 2 * k + Number(v > 0), 0)
  const corners = new Map(vertices.map((op) => [slot(op), op]))
  const edges = [...pairs.values()]
    .filter((pair) => pair[system].length === 1)
    .map((pair) => {
      const { a, b } = pair
      const axis = pair[system][0]
      return slot(a) < slot(b) ? { a, b, axis, pair } : { a: b, b: a, axis, pair }
    })
    .sort((a, b) => a.axis - b.axis || slot(a.a) - slot(b.a))
  const flip = (op, i) => {
    const edge = edges.find((e) => e.axis === i && (e.a === op || e.b === op))
    return edge.a === op ? edge.b : edge.a
  }
  // The same physical wire and hit target serve both codomain tensors.
  const oppositeEdges = edges.map(({ a, b, axis }) => {
    const from = flip(a, 3),
      to = flip(b, 3)
    return { a: from, b: to, axis, pair: pairFor(from, to) }
  })
  return { axes, coordinates, slot, corners, flip, edges, oppositeEdges }
}

export const charts = {
  operational: chart(
    'operational',
    { label: 'Variance', choices: ['Covariant', 'Contravariant'], value: (op) => op.variance },
    { label: 'Direction', choices: ['Lax', 'Oplax'], value: (op) => op.direction },
  ),
  categorical: chart('categorical', orientation('Domain'), orientation('Codomain')),
}
export const otherChart = (name) => (name === 'categorical' ? 'operational' : 'categorical')

// A cube with half-edge 1 always fits in a sphere of radius √3.
// Only viewport size and explicit zoom affect the orthographic scale.
export function viewportRadius(width, height, zoom) {
  const margin = width < 340 ? 26 : width < 520 ? 44 : 72
  return Math.max(1, Math.min(width / 2 - margin, height / 2 - 26)) * zoom
}

// Keep the same pair of faces throughout a turn, even if the user orbits.
// The best-facing normal starts within acos(1/√3) of the line of sight.
const basis = (axis, side) => [0, 1, 2].map((i) => (i === axis ? side : 0))
export function viewingAxis(pose) {
  const depths = [0, 1, 2].map((i) => rotate(pose, basis(i, 1))[2])
  const axis = depths.map(Math.abs).indexOf(Math.max(...depths.map(Math.abs)))
  return { axis, sign: Math.sign(depths[axis]) }
}

// In a frame spanning the two square faces, q is their signed separation
// in half-edges. Flatten the tilt as they meet, then reflect it. At q = -1
// only depth has changed sign, even for oblique views.
function eversion(pose, { axis, sign }, q) {
  const [nx, ny, nz] = rotate(pose, basis(axis, sign))
  const r = Math.hypot(nx, ny)
  const ex = r ? nx / r : 1,
    ey = r ? ny / r : 0
  const tilt = Math.atan2(r, nz) * q
  const sin = Math.sin(tilt),
    cos = Math.cos(tilt)
  const bulge = 1 - q * q
  return ([x, y, z], coords) => {
    if (Math.abs(q) === 1) return [x, y, z * q]
    const side = sign * coords[axis]
    // Tangent coordinates in the original face. A small counter-twist
    // gives the connectors visible through-motion even when viewed end-on.
    const u = (x * ex + y * ey) * nz - z * r
    const v = y * ex - x * ey
    const twist = (side > 0 ? 0.46 : -0.12) * q * bulge
    const scale = 1 + (side > 0 ? -0.54 : 0.18) * bulge
    const a = scale * (u * Math.cos(twist) - v * Math.sin(twist))
    const b = scale * (u * Math.sin(twist) + v * Math.cos(twist))
    const along = side * q * sin + a * cos
    return [along * ex - b * ey, along * ey + b * ex, side * q * cos - a * sin]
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
      result.set(op, { ...to, px: mix('px'), py: mix('py'), depth: mix('depth') })
    }
  }
  return result
}

const innerRatio = 0.32

export function projectSpace(
  angle,
  nested,
  pose = resetPose,
  axis = viewingAxis(pose),
  active = angle === Math.PI ? 1 : -1,
  chart = charts.operational,
) {
  const deform = eversion(pose, axis, 1 - (2 * angle) / Math.PI)
  return vertices.map((op) => {
    const coords = chart.coordinates.get(op),
      w = coords[3]
    const xyz = rotate(pose, coords.slice(0, 3))
    const ratio = w < 0 ? 1 : innerRatio
    // The same eased parameter turns a single cube and transfers attention
    // between nested layers. Their geometry and hit testing stay independent.
    const sum = angle / Math.PI
    const emphasis = 1 - nested * (w < 0 ? sum : 1 - sum)
    const scale = 1 - nested + ratio * nested
    const [x, y, depth] = deform(xyz, coords).map((v, i) => v * (1 - nested) + xyz[i] * nested * ratio)
    return {
      op,
      scale,
      emphasis,
      x: x / Math.sqrt(3),
      y: y / Math.sqrt(3),
      depth,
      opacity: w === active ? 1 : nested,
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
