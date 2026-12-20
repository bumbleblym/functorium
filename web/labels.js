// All measurements here are CSS pixels. Geometry and selection are inputs
// to the renderer, never outputs of the label solver.
const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v))
const sq = (x) => x * x
const gap = 4
const dotClearance = 6

// Does the open rectangle about the proposed text cut a wire? Use the
// separating axes of a segment and a rectangle, without a slope division.
function cuts(x, y, rx, ry, { x1, y1, x2, y2 }) {
  const dx = x2 - x1,
    dy = y2 - y1
  return (
    Math.abs(x1 + x2 - 2 * x) < 2 * rx + Math.abs(dx) &&
    Math.abs(y1 + y2 - 2 * y) < 2 * ry + Math.abs(dy) &&
    Math.abs((x - x1) * dy - (y - y1) * dx) < rx * Math.abs(dy) + ry * Math.abs(dx)
  )
}

const rays = Array.from({ length: 24 }, (_, i) => {
  const a = (i * Math.PI) / 12
  return [Math.cos(a), Math.sin(a)]
})

// The ray through a vertex should first touch the padded text box at
// the dot. Fall back to nearby rays when that location isn't available.
function target(p, points, placed, wires, w, h, last) {
  const rx = p.width / 2,
    ry = p.height / 2
  const dx = p.px - w / 2,
    dy = p.py - h / 2
  const norm = Math.hypot(dx, dy)
  const ux = norm ? dx / norm : 0,
    uy = norm ? dy / norm : -1
  const reach = (x, y, pad) => Math.min((rx + pad) / Math.abs(x), (ry + pad) / Math.abs(y))
  const ideal = reach(ux, uy, 8)
  const ax = p.px + ux * ideal,
    ay = p.py + uy * ideal
  let best = Infinity
  function tryAt(x, y) {
    x = clamp(x, rx + 2, w - rx - 2)
    y = clamp(y, ry + 2, h - ry - 2)
    const distance = sq(Math.max(0, Math.abs(x - p.px) - rx)) + sq(Math.max(0, Math.abs(y - p.py) - ry))
    let cost = sq(x - ax) + sq(y - ay) + distance * 1.8
    if (last) cost += 0.35 * (sq(x - last.tx - p.px + last.px) + sq(y - last.ty - p.py + last.py))
    if (cost >= best) return
    for (const q of placed)
      if (Math.abs(x - q.tx) < rx + q.width / 2 + gap && Math.abs(y - q.ty) < ry + q.height / 2 + gap) return
    for (const q of points)
      if (Math.abs(x - q.px) < rx + dotClearance && Math.abs(y - q.py) < ry + dotClearance) return
    for (const wire of wires) {
      if (cuts(x, y, rx + 2, ry + 1, wire)) cost += points.length > 8 ? 1200 : 3200
      if (cost >= best) return
    }
    best = cost
    p.tx = x
    p.ty = y
  }
  tryAt(ax, ay)
  if (best < 175) return
  if (last) tryAt(last.tx + p.px - last.px, last.ty + p.py - last.py)
  for (const [x, y] of rays) {
    const r = reach(x, y, 8)
    for (const extra of [0, 10, 23, 40, 62]) tryAt(p.px + x * (r + extra), p.py + y * (r + extra))
  }
  // Tight clusters and extreme zoom can exhaust the neighbourhood.
  if (!isFinite(best)) {
    for (let y = ry + 2; y <= h - ry; y += 5) for (let x = rx + 2; x <= w - rx; x += 7) tryAt(x, y)
  }
  if (!isFinite(best)) {
    // If dots occupy every free patch, prefer a clear label slot.
    for (let y = ry + 2; y <= h - ry; y += 3)
      for (let x = rx + 2; x <= w - rx; x += 4) {
        const cost = sq(x - ax) + sq(y - ay)
        if (
          cost < best &&
          placed.every(
            (q) => Math.abs(q.tx - x) >= q.width / 2 + rx + 1 || Math.abs(q.ty - y) >= q.height / 2 + ry + 1,
          )
        ) {
          p.tx = x
          p.ty = y
          best = cost
        }
      }
    if (!isFinite(best)) {
      p.tx = clamp(ax, rx + 2, w - rx - 2)
      p.ty = clamp(ay, ry + 2, h - ry - 2)
    }
  }
}

// Keep the targets in slot order, independent of depth and selection.
// A chart switch and a hover must not reorganise a stationary drawing.
export function placeLabels(
  points,
  w,
  h,
  previous = new Map(),
  wires = [],
  { settle = false, immediate = false } = {},
) {
  const visible = points.filter((p) => p.opacity)
  const placed = []
  for (const p of visible) {
    const last = previous.get(p.button)
    if (!settle) target(p, visible, placed, wires, w, h, last?.opacity ? last : null)
    else {
      p.tx = last.tx
      p.ty = last.ty
    }
    p.x = p.tx
    p.y = p.ty
    placed.push(p)
  }
  // A new projection introduces a second set of labels at low opacity.
  // Never carry stale positions over a resize or a newly visible slot.
  if (immediate || !previous.size || visible.some((p) => !previous.get(p.button)?.opacity)) return
  for (const p of visible) {
    const a = previous.get(p.button)
    p.x = clamp(a.x, p.width / 2 + 2, w - p.width / 2 - 2)
    p.y = clamp(a.y, p.height / 2 + 2, h - p.height / 2 - 2)
  }
  for (const p of visible) {
    const a = previous.get(p.button)
    const speed = Math.hypot(p.px - a.px, p.py - a.py)
    const radius = 6 + speed
    const obstacles = []
    const line = { x1: p.x, y1: p.y, x2: p.tx, y2: p.ty }
    let blocked = false
    for (const q of visible) {
      function include(x, y, rx, ry, weight) {
        if (cuts(x, y, rx, ry, line)) blocked = true
        obstacles.push({ x, y, rx, ry, weight })
      }
      // Let the steering grid graze a name by less than half a cell.
      // Padding it here as well as in separate() closes narrow passages
      // and sends a label around the whole stack.
      if (q !== p) include(q.x, q.y, (p.width + q.width) / 2 - 2, (p.height + q.height) / 2 - 2, 130)
      include(q.px, q.py, p.width / 2 + dotClearance, p.height / 2 + dotClearance, 8)
    }
    let dx = p.tx - p.x,
      dy = p.ty - p.y
    if (blocked && Math.hypot(dx, dy) > 6) {
      const route = steer(p, w, h, obstacles, radius)
      dx = route.x
      dy = route.y
    }
    const d = Math.hypot(dx, dy)
    const step = d < 1 ? 1 : Math.min(0.65, radius / d)
    p.x += dx * step
    p.y += dy * step
  }
  avoid(visible, w, h, previous)
  return visible.some((p) => Math.hypot(p.x - p.tx, p.y - p.ty) > 0.1)
}

function steer(p, w, h, obstacles, radius) {
  // A short, weighted grid search only runs for blocked moves. Inflate
  // obstacles by the label's half extents, then route its centre. Give
  // other moving text a higher cost than a dot. The grid guides the
  // direction of travel and never quantizes the displayed position.
  const unit = 5
  const x0 = Math.max(
    Math.ceil((p.width / 2 - p.x) / unit),
    Math.min(0, Math.floor((p.tx - p.x) / unit)) - 20,
  )
  const y0 = Math.max(
    Math.ceil((p.height / 2 - p.y) / unit),
    Math.min(0, Math.floor((p.ty - p.y) / unit)) - 11,
  )
  const x1 = Math.min(
    Math.floor((w - p.width / 2 - p.x) / unit),
    Math.max(0, Math.ceil((p.tx - p.x) / unit)) + 20,
  )
  const y1 = Math.min(
    Math.floor((h - p.height / 2 - p.y) / unit),
    Math.max(0, Math.ceil((p.ty - p.y) / unit)) + 11,
  )
  const cols = x1 - x0 + 3,
    rows = y1 - y0 + 3,
    n = cols * rows
  const start = 1 - x0 + (1 - y0) * cols
  const end =
    start +
    clamp(Math.round((p.tx - p.x) / unit), x0, x1) +
    clamp(Math.round((p.ty - p.y) / unit), y0, y1) * cols
  const cost = new Float64Array(n),
    weight = new Uint8Array(n),
    next = new Int32Array(n)
  weight.fill(1)
  cost.fill(Infinity)
  for (const r of obstacles) {
    const left = Math.max(x0, Math.ceil((r.x - p.x - r.rx) / unit))
    const right = Math.min(x1, Math.floor((r.x - p.x + r.rx) / unit))
    const top = Math.max(y0, Math.ceil((r.y - p.y - r.ry) / unit))
    const bottom = Math.min(y1, Math.floor((r.y - p.y + r.ry) / unit))
    for (let y = top; y <= bottom; y++)
      for (let x = left; x <= right; x++)
        weight[start + y * cols + x] = Math.max(weight[start + y * cols + x], r.weight)
  }
  const dirs = [1, -1, cols, -cols, 1 + cols, 1 - cols, cols - 1, -cols - 1]
  const queue = [end]
  const inQ = new Uint8Array(n)
  cost[end] = 0
  for (let j = 0; j < queue.length; j++) {
    const key = queue[j]
    inQ[key] = 0
    if (cost[key] >= cost[start]) continue
    for (let i = 0; i < 8; i++) {
      const k = key + dirs[i]
      if (k < cols || k >= n - cols || k % cols === 0 || k % cols === cols - 1) continue
      const d = cost[key] + (i < 4 ? 1 : Math.SQRT2) * weight[k]
      if (d < cost[k]) {
        cost[k] = d
        next[k] = key
        if (!inQ[k]) {
          queue.push(k)
          inQ[k] = 1
        }
      }
    }
  }
  let key = start
  for (let j = 0; j < 1 + radius / unit && key !== end; j++) key = next[key]
  return {
    x: ((key % cols) - (start % cols)) * unit,
    y: (Math.floor(key / cols) - Math.floor(start / cols)) * unit,
  }
}
function separate(a, b, fixed) {
  const dx = a.x - (fixed ? b.px : b.x),
    dy = a.y - (fixed ? b.py : b.y)
  const overlapX = a.width / 2 + (fixed ? dotClearance : b.width / 2 + gap) - Math.abs(dx)
  const overlapY = a.height / 2 + (fixed ? dotClearance : b.height / 2 + gap) - Math.abs(dy)
  if (overlapX <= 0.01 || overlapY <= 0.01) return false
  const horizontal = overlapX < overlapY
  const axis = horizontal ? 'x' : 'y'
  const sign = Math.sign((horizontal ? dx : dy) || 1)
  const amount = Math.min(overlapX, overlapY) * (fixed ? 1 : 0.5)
  a[axis] += sign * amount
  if (!fixed) b[axis] -= sign * amount
  return true
}
// Project overlapping rectangles apart, constraining each correction
// to the motion of the projected vertex plus a short screen-space step.
// In tight clusters leave the final passes for text-to-text clearance.
function avoid(points, w, h, previous) {
  for (let pass = 0; pass < 28; pass++) {
    let contact = false
    for (let i = 0; i < points.length; i++) {
      const p = points[i]
      if (pass < 8) for (const q of points) if (separate(p, q, true)) contact = true
      for (let j = 0; j < i; j++) if (separate(p, points[j], false)) contact = true
    }
    for (const p of points) {
      const a = previous.get(p.button)
      let x = clamp(p.x, p.width / 2 + 2, w - p.width / 2 - 2),
        y = clamp(p.y, p.height / 2 + 2, h - p.height / 2 - 2)
      if (a.width === p.width) {
        const limit = 8 + Math.hypot(a.px - p.px, a.py - p.py)
        const d = Math.hypot(x - a.x, y - a.y)
        if (d > limit) {
          x = a.x + ((x - a.x) * limit) / d
          y = a.y + ((y - a.y) * limit) / d
        }
      }
      contact ||= x !== p.x || y !== p.y
      p.x = x
      p.y = y
    }
    if (!contact) return
  }
  // In a dense crossing, a travel limit and a separation constraint
  // can conflict. Shorten the step towards the last clear layout. When
  // a layer switch changes the text widths only the new targets fit.
  const clash = () =>
    points.some((p, i) =>
      points
        .slice(i + 1)
        .some(
          (q) =>
            Math.abs(p.x - q.x) < (p.width + q.width) / 2 && Math.abs(p.y - q.y) < (p.height + q.height) / 2,
        ),
    )
  if (!clash()) return
  const resized = points.some((p) => previous.get(p.button).width !== p.width)
  for (let step = 0; step < 8; step++) {
    for (const p of points) {
      const last = previous.get(p.button)
      const fraction = step === 7 ? 0 : 0.5
      p.x = resized ? p.tx : last.x + (p.x - last.x) * fraction
      p.y = resized ? p.ty : last.y + (p.y - last.y) * fraction
    }
    if (resized || !clash()) return
  }
}
