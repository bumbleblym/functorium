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

function chart(y, z) {
  const axes = [x, y, z, w]
  const coordinates = new Map(
    vertices.map((op) => [op, axes.map((axis) => (axis.value(op) === axis.choices[0] ? -1 : 1))]),
  )
  const index = new Map(vertices.map((op) => [coordinates.get(op).join(), op]))
  const flip = (op, i) => {
    const coords = coordinates.get(op).slice()
    coords[i] *= -1
    return index.get(coords.join())
  }
  const edges = vertices.flatMap((a) =>
    coordinates.get(a).flatMap((v, axis) => (v < 0 ? [{ a, b: flip(a, axis), axis }] : [])),
  )
  return { axes, coordinates, flip, edges }
}

export const charts = {
  operational: chart(
    { label: 'Variance', choices: ['Covariant', 'Contravariant'], value: (op) => op.variance },
    { label: 'Direction', choices: ['Lax', 'Oplax'], value: (op) => op.direction },
  ),
  categorical: chart(orientation('Domain'), orientation('Codomain')),
}
export const otherChart = (name) => (name === 'categorical' ? 'operational' : 'categorical')

// Rotate XYZ into view space first. A half-turn in view-depth/W then
// exchanges slices without moving a corner on either screen axis at rest.
export function projectSpace(angle, nested, coordinates = charts.operational.coordinates, pose = resetPose) {
  const s = Math.sin(angle),
    c = Math.cos(angle),
    tilt = 0.6 * s
  const frame = vertices.map((op) => {
    const [a, b, d, w] = coordinates.get(op)
    const [x, y, z] = rotate(pose, [a, b, d])
    const depth = z * c - w * s
    const fourth = z * s + w * c
    const scale = 0.61 / (1 + 0.39 * fourth)
    const opacity = Math.max(nested, Math.min(1, (1 - w * c) / 2 + 1.5 * Math.abs(s)))
    return {
      op,
      x: (x * Math.cos(tilt) + depth * Math.sin(tilt)) * scale,
      y: y * scale,
      depth: (depth * Math.cos(tilt) - x * Math.sin(tilt)) * scale,
      opacity: opacity < 0.001 ? 0 : opacity,
    }
  })
  const limit = Math.max(1.22, ...frame.flatMap((p) => [Math.abs(p.x), Math.abs(p.y)]))
  return frame.map((p) => ({ ...p, x: p.x / limit, y: p.y / limit }))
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
