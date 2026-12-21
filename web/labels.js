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

export function smoothstep(lo, hi, value) {
  const t = Math.max(0, Math.min(1, (value - lo) / (hi - lo)))
  return t * t * (3 - 2 * t)
}

// Front-facing operation names stay opaque all the way to the centre.
// Only the back half fades. Nested layer contrast is applied separately.
export function vertexOpacity(depth, rear = 0.5) {
  return rear + (1 - rear) * smoothstep(-0.8, 0, depth)
}

// The two compass tips coincide end-on, so fade their names there.
export function compassOpacity(distance, depth) {
  return smoothstep(0.04, 0.32, distance) * (0.64 + 0.36 * smoothstep(-0.62, 0.22, depth))
}

// Read intrinsic CSS sizes, independent of the previous translated box.
export function textSize(element) {
  const css = getComputedStyle(element)
  return { width: parseFloat(css.width), height: parseFloat(css.height) }
}
