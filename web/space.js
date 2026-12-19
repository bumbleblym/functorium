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

// Oblique cube projection. The vector n is in the null space of both
// screen axes. A half-turn in the n,w plane exchanges the two cubes while
// keeping the other three choices in the same screen positions at rest.
const dx = 0.22,
  dy = -0.2
const norm = Math.hypot(dx, dy, 1)
const n = [-dx / norm, -dy / norm, 1 / norm]

function projectPoint([x, y, z, w], angle, nested = 1) {
  const depth = x * n[0] + y * n[1] + z * n[2]
  const sin = Math.sin(angle),
    cos = Math.cos(angle)
  const delta = depth * (cos - 1) - w * sin
  const fourth = depth * sin + w * cos
  x += delta * n[0]
  y += delta * n[1]
  z += delta * n[2]
  // Tilt during the turn so the fourth-axis edges remain easy to follow.
  const tilt = sin * 0.59
  const u = x * Math.cos(tilt) + z * Math.sin(tilt)
  const v = z * Math.cos(tilt) - x * Math.sin(tilt)
  const scale = (1 - 0.39) / (1 + 0.39 * fourth)
  // In the overview give the inner cube a steeper depth axis, keeping
  // the two rows of labels apart even on short phone screens.
  const slope = dy - (w > 0 ? 0.2 * nested : 0)
  return [((u + dx * v) * scale) / (1 + dx), ((y + slope * v) * scale) / (1 - slope)]
}

// Fit the full wireframe during rotation. At rest, perspective maps the
// active cube to [-1,1] on both axes. The opposite layer fades in transit.
export function projectSpace(angle, nested, coordinates = charts.operational.coordinates) {
  const positions = vertices.map((op) => projectPoint(coordinates.get(op), angle, nested))
  const limit = Math.max(1, ...positions.flat().map(Math.abs))
  const turn = Math.abs(Math.sin(angle))
  return vertices.map((op, i) => {
    const [x, y] = positions[i]
    const slice = (1 - coordinates.get(op)[3] * Math.cos(angle)) / 2
    const opacity = Math.max(nested, Math.min(1, slice + 1.5 * turn))
    return { op, x: x / limit, y: y / limit, opacity: opacity < 0.001 ? 0 : opacity }
  })
}
