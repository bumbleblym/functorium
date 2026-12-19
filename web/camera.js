// Unit quaternions in scalar-first order. Camera axes are right, down, toward the viewer.
const normalize = (q) => {
  const norm = Math.hypot(...q)
  return q.map((x) => x / norm)
}
const turn = (i, t) => [Math.cos(t / 2), ...[0, 1, 2].map((j) => (i === j ? Math.sin(t / 2) : 0))]
const multiply = ([w, x, y, z], [a, b, c, d]) => [
  w * a - x * b - y * c - z * d,
  w * b + x * a + y * d - z * c,
  w * c - x * d + y * a + z * b,
  w * d + x * c - y * b + z * a,
]
export const resetPose = multiply(turn(0, 0.24), turn(1, 0.22))
export function rotate(q, vec) {
  return multiply(multiply(q, [0, ...vec]), [q[0], -q[1], -q[2], -q[3]]).slice(1)
}
export function align(i, sign) {
  return i === 0
    ? turn(1, (-sign * Math.PI) / 2)
    : i === 1
      ? turn(0, (sign * Math.PI) / 2)
      : turn(1, sign > 0 ? 0 : Math.PI)
}
export function interpolate(a, b, t) {
  const dot = a.reduce((v, x, i) => v + x * b[i], 0)
  const theta = Math.acos(Math.min(1, Math.abs(dot)))
  const k = (u) => (theta < 0.001 ? u : Math.sin(u * theta) / Math.sin(theta))
  return normalize(a.map((x, i) => k(1 - t) * x + (dot < 0 ? -1 : 1) * k(t) * b[i]))
}

const clamp = (n, lo, hi) => Math.max(lo, Math.min(n, hi))
// A projected corner may travel straight through another label. Keep the
// previous separation direction while the two rectangles pass each other.
// Split corrections evenly, leaving the wire positions untouched.
function separateLabels(points, w, h, previous) {
  const visible = points.filter((p) => p.opacity)
  const clampLabels = () => {
    for (const p of visible) {
      p.x = clamp(p.x, p.width / 2 + 2, w - p.width / 2 - 2)
      p.y = clamp(p.y, p.height / 2 + 2, h - p.height / 2 - 2)
    }
  }
  for (const p of visible) {
    const last = previous.get(p.button)
    if (!last) continue
    const distance = Math.hypot(last.x - p.px, last.y - p.py)
    const speed = 6 + 1.6 * Math.hypot(last.px - p.px, last.py - p.py)
    if (distance > speed) {
      p.x = last.x + ((p.px - last.x) * speed) / distance
      p.y = last.y + ((p.py - last.y) * speed) / distance
    }
  }
  for (let pass = 0; pass < 16; pass++) {
    clampLabels()
    let done = true
    for (let i = 0; i < visible.length; i++)
      for (let j = 0; j < i; j++) {
        const p = visible[i],
          q = visible[j]
        const dx = p.x - q.x,
          dy = p.y - q.y
        const x = (p.width + q.width) / 2 + 5 - Math.abs(dx)
        const y = (p.height + q.height) / 2 + 5 - Math.abs(dy)
        if (x < 0.1 || y < 0.1) continue
        done = false
        const axis = x < y ? 'x' : 'y'
        const move = (Math.sign(p[axis] - q[axis] || 1) * Math.min(x, y)) / 2
        // When the anchors cross, slide around the obstacle rather than
        // remaining pinned on the wrong side of its label.
        if (!pass && (p['p' + axis] - q['p' + axis]) * move < 0) {
          const tangent = axis === 'x' ? 'y' : 'x'
          const slide = Math.sign(p[tangent] - q[tangent] || 1) * Math.min(12, (axis === 'x' ? y : x) / 2)
          p[tangent] += slide
          q[tangent] -= slide
        }
        p[axis] += move
        q[axis] -= move
      }
    if (done) return true
  }
  return false
}

// Anchor the selection first, including when depth reverses and the old
// front label would otherwise displace it. Then place the closest points.
// Displaced labels get a leader to their actual vertex. Never move wire geometry.
export function placeLabels(points, w, h, previous) {
  if (previous && separateLabels(points, w, h, previous)) return
  const placed = []
  const visible = points
    .filter((p) => p.opacity > 0)
    .sort((a, b) => Number(!!b.selected) - Number(!!a.selected) || b.depth - a.depth)
  for (const p of visible) {
    const { px, py, width, height } = p
    const left = width / 2 + 2,
      top = height / 2 + 2
    const put = (x, y) => {
      x = clamp(x, left, w - left)
      y = clamp(y, top, h - top)
      if (
        placed.some(
          (q) =>
            Math.abs(x - q.x) < (width + q.width) / 2 + 4 && Math.abs(y - q.y) < (height + q.height) / 2 + 4,
        )
      )
        return false
      Object.assign(p, { x, y })
      placed.push(p)
      return true
    }
    if (put(px, py)) continue
    // Fan out in screen space, including coincident front and back corners.
    for (let r = 8; r < Math.hypot(w, h); r += 8) {
      if (
        Array.from({ length: 16 }, (_, i) => (i * Math.PI) / 8).some((a) =>
          put(px + r * Math.cos(a), py + r * Math.sin(a)),
        )
      )
        break
    }
    if (placed.at(-1) !== p) {
      // At extreme zoom a greedy packing can exhaust the free space.
      // Reserve sorted rows, with leader lines, for this frame.
      const cols = Math.max(1, Math.floor(w / (Math.max(...visible.map((v) => v.width)) + 4)))
      const rows = Math.ceil(visible.length / cols)
      visible.sort((a, b) => a.py - b.py)
      for (let r = 0; r < rows; r++) {
        const row = visible.slice(r * cols, (r + 1) * cols).sort((a, b) => a.px - b.px)
        row.forEach((v, i) => {
          v.x = ((i + 0.5) * w) / row.length
          v.y = ((r + 0.5) * h) / rows
        })
      }
      return
    }
  }
}

// Project the same three basis vectors as the actual cube. The opposite
// ends are their negatives. Only the text may move to resolve collisions.
export function compass(pose, previous = [], radius = 33) {
  const axes = [0, 1, 2].map((i) => {
    const [x, y, z] = rotate(
      pose,
      [0, 1, 2].map((j) => +(i === j)),
    )
    // Retain the current text side near vertical, where x can be zero.
    const side = Math.abs(x) < 0.08 ? (previous[i]?.side ?? (y < 0 ? -1 : 1)) : Math.sign(x)
    return { x, y, z, side }
  })
  // Reflect the three right-hand labels for the left side. Follow each
  // endpoint vertically until another label or the toolbar limits travel.
  const column = axes.map((a, i) => ({ i, y: a.y * a.side * (radius + 9) })).sort((a, b) => a.y - b.y)
  const gap = 24
  // Share the displacement of a collision between adjacent labels.
  const [top, center, bottom] = column.map((p) => p.y)
  const middle = clamp(
    center + (Math.max(0, top + gap - center) - Math.max(0, center + gap - bottom)) / 2,
    gap - radius,
    radius - gap,
  )
  column[0].y = clamp(column[0].y, -radius, middle - gap)
  column[1].y = middle
  column[2].y = clamp(column[2].y, middle + gap, radius)
  for (const { i, y } of column) {
    const a = axes[i]
    a.labelY = a.side * y
    // Leave room for neighbouring dots near the label's baseline.
    let edge = Math.abs(a.x) * radius
    for (const b of axes) {
      const offset = Math.abs(y - Math.sign(b.x) * b.y * radius)
      edge = Math.max(edge, Math.abs(b.x) * radius - 2 * Math.max(0, offset - 12))
    }
    a.labelX = a.side * (edge + 12)
    a.overlap =
      Math.hypot(a.x, a.y) * radius < 5 ||
      axes.some(
        (b) =>
          a !== b &&
          Math.min(Math.hypot(a.x - b.x, a.y - b.y), Math.hypot(a.x + b.x, a.y + b.y)) * radius < 10,
      )
  }
  return axes
}

export function setupCamera(drawing, paint, reduced) {
  const $ = (id) => document.getElementById(id)
  const camera = { pose: resetPose, zoom: 1 }
  const gizmo = $('gizmo')
  const tips = []
  for (let i = 0; i < 3; i++)
    for (const sign of [-1, 1]) {
      const button = document.createElement('button')
      button.dataset.dim = i
      button.dataset.sign = sign
      button.onclick = () => ease(align(i, sign))
      const shaft = document.createElement('i')
      shaft.dataset.dim = i
      const tip = document.createElement('span')
      tip.setAttribute('aria-hidden', 'true')
      const label = document.createElement('span')
      button.append(tip, label)
      gizmo.prepend(shaft)
      gizmo.append(button)
      tips.push({ button, shaft, tip, label, i, sign })
    }
  let axes = []
  function orient() {
    const radius = Math.max(30, gizmo.clientHeight / 2 - 15)
    axes = compass(camera.pose, axes, radius)
    for (const { button, shaft, tip, i, sign } of tips) {
      const a = axes[i]
      const x = sign * a.x * radius,
        y = sign * a.y * radius,
        z = sign * a.z
      const side = sign * a.side
      const lx = sign * a.labelX,
        ly = sign * a.labelY
      shaft.style.transform = 'rotate(' + Math.atan2(y, x) + 'rad) scaleX(' + Math.hypot(x, y) + ')'
      shaft.style.opacity = 0.72 + 0.26 * z
      button.style.transform =
        'translate(' + lx + 'px,' + ly + 'px) translate(' + (side < 0 ? '-100%' : '0') + ',-50%)'
      button.style.zIndex = Math.round(10 + z * 8)
      button.classList.toggle('back', z < -0.08)
      button.classList.toggle('overlap', a.overlap)
      tip.style.left = side < 0 ? '100%' : '0'
      tip.style.transform = 'translate(' + (x - lx) + 'px,' + (y - ly) + 'px)'
      const end = lx - side * 4
      tip.style.setProperty(
        '--guide',
        'rotate(' + Math.atan2(ly - y, end - x) + 'rad) scaleX(' + Math.hypot(end - x, ly - y) + ')',
      )
    }
    drawing.dataset.zoom = camera.zoom.toFixed(4)
    drawing.dataset.pose = camera.pose.map((n) => n.toFixed(5)).join()
  }
  function refresh() {
    orient()
    paint()
  }
  camera.legend = (dimensions) => {
    for (const { button, label, i, sign } of tips) {
      const { label: name, choices } = dimensions[i]
      const value = choices[sign < 0 ? 0 : 1]
      label.textContent = name.endsWith(' orientation') ? name.split(' ')[0] + ' ' + value : value
      button.title = name + ' · ' + value
      button.setAttribute('aria-label', 'Align with ' + button.title)
    }
    orient()
  }
  let animation = 0
  function ease(end, zoom = camera.zoom) {
    cancelAnimationFrame(animation)
    const from = camera.pose,
      start = performance.now(),
      z = camera.zoom
    function step(now) {
      const t = reduced.matches ? 1 : clamp((now - start) / 380, 0, 1),
        u = t * t * (3 - 2 * t)
      camera.pose = t === 1 ? end : interpolate(from, end, u)
      camera.zoom = z + (zoom - z) * u
      refresh()
      if (t < 1) animation = requestAnimationFrame(step)
    }
    step(start)
  }
  function drag(x, y, roll = 0) {
    cancelAnimationFrame(animation)
    const delta = multiply(turn(2, roll), multiply(turn(0, -y), turn(1, x)))
    camera.pose = normalize(multiply(delta, camera.pose))
    refresh()
  }
  function scale(factor) {
    cancelAnimationFrame(animation)
    camera.zoom = clamp(camera.zoom * factor, 0.5, 2.5)
    refresh()
  }
  const reset = () => ease(resetPose, 1)
  $('cameraReset').onclick = reset
  drawing.ondblclick = reset
  drawing.addEventListener(
    'wheel',
    (e) => {
      e.preventDefault()
      scale(Math.exp(-e.deltaY * (e.deltaMode ? 0.04 : 0.0016)))
    },
    { passive: false },
  )
  const touches = new Map()
  const distance = () => {
    const [a, b] = touches.values()
    return Math.hypot(a.x - b.x, a.y - b.y)
  }
  let dragged = false
  drawing.onpointerdown = (e) => {
    if (e.button !== 0) return
    if (!touches.size) dragged = false
    touches.set(e.pointerId, { x: e.clientX, y: e.clientY })
    if (touches.size > 1) dragged = true
    if (!e.target.closest('button,[role=button]')) drawing.setPointerCapture(e.pointerId)
  }
  drawing.onpointermove = (e) => {
    const prev = touches.get(e.pointerId)
    if (!prev) return
    const dx = e.clientX - prev.x,
      dy = e.clientY - prev.y
    if (!dragged && Math.hypot(dx, dy) < 4) return
    dragged = true
    drawing.setPointerCapture(e.pointerId)
    const d = touches.size === 2 ? distance() : 0
    touches.set(e.pointerId, { x: e.clientX, y: e.clientY })
    if (d > 0) scale(distance() / d)
    else drag(dx * 0.009, dy * 0.009)
  }
  drawing.onpointercancel = drawing.onpointerup = (e) => touches.delete(e.pointerId)
  window.addEventListener('pointerup', (e) => touches.delete(e.pointerId))
  window.addEventListener('blur', () => touches.clear())
  drawing.addEventListener(
    'click',
    (e) => {
      if (dragged && e.detail) e.stopPropagation()
    },
    true,
  )
  drawing.onkeydown = (e) => {
    if (e.ctrlKey || e.metaKey || e.altKey) return
    const step = 0.18
    const act = {
      ArrowUp: () => drag(0, -step),
      ArrowDown: () => drag(0, step),
      ArrowLeft: () => drag(-step, 0),
      ArrowRight: () => drag(step, 0),
      '[': () => drag(0, 0, -step),
      ']': () => drag(0, 0, step),
      '+': () => scale(1.12),
      '=': () => scale(1.12),
      '-': () => scale(1 / 1.12),
      Home: reset,
      0: reset,
    }[e.key]
    if (typeof act === 'function') {
      e.preventDefault()
      act()
    }
  }
  new ResizeObserver(orient).observe(gizmo)
  return camera
}
