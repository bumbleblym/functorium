import operations from './operations.json' with { type: 'json' }

// Each control flips one bit. Coordinates, rather than array offsets or
// display names, identify the vertices in shared links.
export const dimensions = [
  ['domain', 'tensor', ['Product', 'Sum']],
  ['domain', 'orientation', ['Id', 'Dual']],
  ['codomain', 'orientation', ['Id', 'Dual']],
  ['codomain', 'tensor', ['Product', 'Sum']],
]
const key = (side) => (side.orientation + '-' + side.tensor).toLowerCase()
export const vertices = operations.map((op) => ({
  ...op,
  id: key(op.domain) + '.' + key(op.codomain),
  coords: dimensions.map(([side, field, choices]) => (op[side][field] === choices[0] ? -1 : 1)),
}))
export const byId = new Map(vertices.map((v) => [v.id, v]))
export const initialPoint = byId.get('id-product.id-product')

export function flip(vertex, axis) {
  return vertices.find((other) =>
    other.coords.every((value, i) => value === (i === axis ? -vertex.coords[i] : vertex.coords[i])),
  )
}

export const edges = vertices.flatMap((a) =>
  a.coords.flatMap((value, axis) => (value < 0 ? [{ a, b: flip(a, axis), axis }] : [])),
)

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
export function projectSpace(angle, nested) {
  const positions = vertices.map((op) => projectPoint(op.coords, angle, nested))
  const limit = Math.max(1, ...positions.flat().map(Math.abs))
  const turn = Math.abs(Math.sin(angle))
  return vertices.map((op, i) => {
    const [x, y] = positions[i]
    const slice = (1 - op.coords[3] * Math.cos(angle)) / 2
    const opacity = Math.max(nested, Math.min(1, slice + 1.5 * turn))
    return { op, x: x / limit, y: y / limit, opacity: opacity < 0.001 ? 0 : opacity }
  })
}
