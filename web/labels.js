import { defaults } from './settings.js'

// CSS pixels, in the same coordinate system as the projected point.
// Inside six pixels replace r by a quadratic matching both its value
// and slope at the boundary. Opposite tips then pass through the same
// finite centre, with no preferred direction when the projection vanishes.
export function labelPosition(x, y, cx, cy, width, height, gap = 9) {
  const dx = x - cx,
    dy = y - cy
  const r = Math.hypot(dx, dy)
  const length = r < 6 ? 3 + (r * r) / 12 : r
  return {
    x: x + (dx / length) * (gap + width / 2),
    y: y + (dy / length) * (gap + height / 2),
  }
}

// Round the join between a free anchor and a boundary over 12 CSS px.
// The value and slope agree on both sides of the shoulder.
export function atLeast(value, limit) {
  const distance = value - limit
  if (distance >= 6) return value
  return distance <= -6 ? limit : limit + (distance + 6) ** 2 / 24
}

export function fitAnchor(value, point, extent, size) {
  // Keep labels attached when the user explicitly zooms past an edge.
  const inset = size / 2 + Math.min(3, point, extent - point)
  return -atLeast(-atLeast(value, inset), inset - extent)
}

// Integrate free directions on the circle. Fixed quadrature avoids
// sorting rays or selecting a winning gap as the camera turns.
const directions = Array.from({ length: 24 }, (_, i) => {
  const angle = (i * Math.PI) / 12
  return { u: Math.cos(angle), v: Math.sin(angle) }
})

export function incidentOffset(p, neighbours, width, height, gap) {
  const half = width / 2
  let longest = 0
  const rays = neighbours.map((q) => {
    const dx = q.px - p.px
    const dy = q.py - p.py
    const length = Math.sqrt(dx * dx + dy * dy + 36)
    longest = Math.max(longest, length)
    return { dx: dx / length, dy: dy / length, length, influence: 0, support: 0 }
  })
  const rx = half + gap
  // Wide names need extra vertical clearance only on the side into
  // which a slanted edge projects. Parallel or vertical rays add none.
  // On a small inner cube the extra clearance can carry a rear name
  // across the opposite face. Ease it out while retaining the normal gap.
  const inner = 1 - smoothstep(0.7, 1, p.scale ?? 1)
  const cramped = 0.25 * inner * (1 - smoothstep(width, 2 * width, longest))
  // Project the text rectangle onto each edge normal once. Only the
  // offset of its centre changes across the 24 integration directions.
  let above = 0, below = 0
  const limit = Math.max(10, 0.34 * longest)
  for (const ray of rays) {
    const { dx, dy, length } = ray
    ray.influence = smoothstep(6, limit, length)
    ray.support = Math.abs(dy) * half + Math.abs(dx) * height / 2
    const slope = Math.abs(dx) * dy * ray.influence * (1 - cramped)
    above = Math.max(above, -slope)
    below = Math.max(below, slope)
  }
  above = height / 2 + gap + half * above
  below = height / 2 + gap + half * below
  let x = 0, y = 0, total = 0
  for (const { u, v } of directions) {
    const ry = v < 0 ? above : below
    let weight = 1
    for (const { dx, dy, influence, support } of rays) {
      const cosine = dx * u + dy * v
      // Outside the smooth shoulders the contribution is constant.
      if (cosine <= -0.65 || !influence) continue
      if (cosine >= 0.98) {
        weight *= 1 - influence
        continue
      }
      // Signed clearance along the edge normal, including the
      // support of the horizontal text rectangle on that normal.
      const room = Math.abs(dx * ry * v - dy * rx * u) - support
      const open = 1 - smoothstep(-0.55, 0.98, cosine)
      const covered = smoothstep(-0.65, 0.2, cosine) * (1 - smoothstep(-6, 6, room))
      weight *= 1 - influence * (1 - open * (1 - covered))
    }
    x += weight * u
    y += weight * v
    total += weight
  }
  // Opposite lobes can cancel. Keep the first moment continuous even
  // there, without a direction chosen from a previous frame.
  const norm = Math.sqrt(x * x + y * y + (0.16 * total) ** 2 + 1e-10)
  return { x: rx * x / norm, y: (y < 0 ? above : below) * y / norm }
}

export function smoothstep(lo, hi, value) {
  const t = Math.max(0, Math.min(1, (value - lo) / (hi - lo)))
  return t * t * (3 - 2 * t)
}

// Normalise each layer independently. An eversion can take a corner
// outside the ordinary sphere, so saturate at its two depth extremes.
const boundedDepth = (z) => Math.min(1, Math.max(-1, z))
export function vertexOpacity(depth, rear = defaults.rearOpacity / 100) {
  const t = (boundedDepth(depth) + 1) / 2
  return rear + (1 - rear) * t * (2 - t)
}

export function vertexRadius(base, depth, emphasis, selected) {
  const rest = base * (1 + boundedDepth(depth) / 6)
  const target = base * (selected ? 19 / 12 : 5 / 4)
  return rest + (target - rest) * emphasis
}

// Compare only the two ends of a physical edge. Normalizing by its
// unforeshortened length keeps the angular fade independent of zoom.
// Only the physically farther end yields, even during focus or selection.
export function edgeClarity(a, b, radius) {
  const side = (2 * radius * a.scale) / Math.sqrt(3)
  const length = Math.hypot(a.px - b.px, a.py - b.py)
  const behind = smoothstep(0, 0.5, (b.depth - a.depth) / a.scale)
  // Off-centre perspective rays can separate perfectly aligned corners
  // on screen. Also check the edge transverse to the camera axis.
  const transverse = Math.hypot(a.view[0] - b.view[0], a.view[1] - b.view[1]) / (2 * a.scale)
  const angular = smoothstep(0.08, 0.34, Math.min(length / side, transverse))
  // A small inner cube can have depth edges shorter than a line of
  // text even at the home pose. Keep broadside edges unaffected.
  const line = Math.max(a.height || 0, b.height || 0)
  const room = line ? smoothstep(0.9 * line, 1.85 * line, length) : 1
  const short = (1 - room) * (1 - smoothstep(0.57, 0.8, length / side))
  return 1 - behind * (1 - angular * (1 - short))
}

// Nearest distance between two centred rectangles, including diagonals.
export function clearance(a, b) {
  const dx = Math.abs(a.x - b.x) - (a.width + b.width) / 2
  const dy = Math.abs(a.y - b.y) - (a.height + b.height) / 2
  return Math.sqrt(Math.max(0, dx) ** 2 + Math.max(0, dy) ** 2)
}

// Screen-centred text boxes including the glyph halo. A few shared
// characters are enough to obscure a name, even on a long label.
export function textCover(a, b) {
  const dx = (a.width + b.width) / 2 + 1.75 - Math.abs(a.x - b.x)
  if (dx <= 0) return 0
  const dy = (a.height + b.height) / 2 + 1.75 - Math.abs(a.y - b.y)
  if (dy <= 0) return 0
  return smoothstep(0, Math.min(14, a.width, b.width), dx) *
    smoothstep(0, 0.62 * Math.min(a.height, b.height), dy)
}

// Process the front-to-back list once. Only the ink remaining after
// all nearer names and the eversion fade can obscure another label.
// A vanishing depth difference gives zero occlusion in either order.
export function shadeNames(names, fade) {
  for (let i = 0; i < names.length; i++) {
    const a = names[i]
    let alpha = a.base
    for (let j = 0; alpha && j < i; j++) {
      const b = names[j]
      const behind = smoothstep(0, 0.12, b.depth - a.depth)
      // Even an unlabelled vertex can cover text. Use its painted disc,
      // including live emphasis, independently of its pointer target.
      if (b.marker?.ink) {
        const gap = clearance(a, b.marker) - b.marker.radius
        if (gap < 3) alpha *= 1 - behind * smoothstep(0.15, 0.6, b.marker.ink) * (1 - smoothstep(0, 3, gap))
      }
      if (b.visible) alpha *= 1 - behind * b.visible * textCover(a, b)
    }
    a.alpha = alpha
    a.visible = alpha * fade
  }
}

// The two compass tips coincide end-on, so fade their names there.
export function compassOpacity(distance, depth) {
  return smoothstep(0.04, 0.32, distance) * (0.64 + 0.36 * smoothstep(-0.62, 0.22, depth))
}

// Measured label boxes only affect ink. The nearer name wins smoothly
// as the overlap grows, unless it is itself fading out end-on.
export function compassClarity(a, tips) {
  let visibility = a.visibility
  for (const b of tips) {
    if (b.depth <= a.depth) continue
    const x = (a.width + b.width) / 2 - Math.abs(a.name.x - b.name.x)
    const y = (a.height + b.height) / 2 - Math.abs(a.name.y - b.name.y)
    if (x <= 0 || y <= 0) continue
    const overlap = Math.min(1, x / Math.min(a.width, b.width)) * Math.min(1, y / Math.min(a.height, b.height))
    const cover = b.visibility * smoothstep(0, 5, b.depth - a.depth) * smoothstep(0, 0.72, overlap)
    visibility = Math.min(visibility, a.visibility * (1 - cover))
  }
  return visibility
}

// Read intrinsic CSS sizes, independent of the previous translated box.
export function textSize(element) {
  const css = getComputedStyle(element)
  return { width: parseFloat(css.width), height: parseFloat(css.height) }
}
