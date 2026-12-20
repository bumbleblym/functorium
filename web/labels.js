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

// Distance and signed depth are fractions of this layer's radius.
// A muted compass needs a higher contrast floor than a cube label.
export function labelOpacity(distance, depth, floor = 0.4) {
  return smoothstep(0.04, 0.32, distance) * (floor + (1 - floor) * smoothstep(-0.62, 0.22, depth))
}

// Read intrinsic CSS sizes, independent of the previous translated box.
export function textSize(element) {
  const css = getComputedStyle(element)
  return { width: parseFloat(css.width), height: parseFloat(css.height) }
}
