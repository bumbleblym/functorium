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
