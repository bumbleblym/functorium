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
  const edges = [...pairs.values()]
    .filter((pair) => pair[system].length === 1)
    .map((pair) => ({ a: pair.a, b: pair.b, axis: pair[system][0], pair }))
  const flip = (op, i) => {
    const edge = edges.find((e) => e.axis === i && (e.a === op || e.b === op))
    return edge.a === op ? edge.b : edge.a
  }
  return { axes, coordinates, flip, edges }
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

// Rotate XYZ into view space first. A half-turn in view-depth/W then
// exchanges slices without moving a corner on either screen axis at rest.
export function projectSpace(angle, nested, coordinates = charts.operational.coordinates, pose = resetPose) {
  // A single XYZ cube starts at W = 0. During a half-turn the front
  // and back pass through the same depth and exchange order. Both layer
  // identities ride the same trajectory, with one visible at a time.
  const s = Math.sin(angle),
    c = Math.cos(angle)
  const active = angle < Math.PI / 2 ? -1 : 1
  return vertices.map((op) => {
    const [a, b, d, w] = coordinates.get(op)
    const [x, y, z] = rotate(pose, [a, b, d])
    const depth = z * c,
      fourth = z * s
    const perspective = 1 / (1 - 0.2 * fourth)
    const overview = 0.61 / (1 + 0.39 * w)
    const scale = perspective * (1 - nested) + overview * nested
    return {
      op,
      x: (x * scale) / Math.sqrt(3),
      y: (y * scale) / Math.sqrt(3),
      depth: depth * perspective * (1 - nested) + z * overview * nested,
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

export function interpolateChart(t) {
  if (t === 0) return charts.operational.coordinates
  if (t === 1) return charts.categorical.coordinates
  return new Map(
    vertices.map((op) => {
      const [x, y, z, w] = charts.operational.coordinates.get(op)
      // Chart changes exchange just the two Y positions on the positive Z face.
      return [
        op,
        z < 0 ? [x, y, z, w] : [x, y * Math.cos(t * Math.PI), z + 0.23 * y * Math.sin(t * Math.PI), w],
      ]
    }),
  )
}
