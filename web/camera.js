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

// The same basis vectors as the cube, with antipodal tips. Text follows
// the projected vector continuously, even as it crosses the vertical.
export function compass(pose, previous, radius, widths) {
  const axes = [0, 1, 2].map((i) => {
    const [x, y, z] = rotate(
      pose,
      [0, 1, 2].map((j) => +(i === j)),
    )
    const width = widths[i]
    const length = Math.max(0.4, Math.hypot(x, y))
    const tx = ((radius + 11 + width / 2) * x) / length
    const ty = ((radius + 16) * y) / length
    return { x, y, z, width, tx, ty }
  })
  for (const a of axes) {
    a.overlap =
      Math.hypot(a.x, a.y) * radius < 5 ||
      axes.some(
        (b) =>
          a !== b &&
          Math.min(Math.hypot(a.x - b.x, a.y - b.y), Math.hypot(a.x + b.x, a.y + b.y)) * radius < 10,
      )
  }
  // The closest legal position lies on a label or hub boundary. Solve
  // opposite labels together. The two outer columns always have space
  // for three names. Keep their previous positions as a weak preference.
  const placed = []
  for (const [i, p] of axes.entries()) {
    const edge = radius + 10 + p.width / 2,
      limit = radius + 16
    const bounds = [{ x: 0, y: 0, w: edge, h: radius + 13 }]
    for (const b of placed)
      for (const sign of [-1, 1])
        bounds.push({ x: b.labelX * sign, y: b.labelY * sign, w: (b.width + p.width) / 2 + 6, h: 22 })
    let cost = Infinity
    const last = previous[i]
    for (const x of [p.tx, ...bounds.flatMap((b) => [b.x - b.w, b.x + b.w])]) {
      if (Math.abs(x) > edge + 2) continue
      for (const y of [p.ty, limit, -limit, ...bounds.flatMap((b) => [b.y - b.h, b.y + b.h])]) {
        if (
          Math.abs(y) > limit ||
          bounds.some((b) => Math.abs(x - b.x) < b.w - 0.001 && Math.abs(y - b.y) < b.h - 0.001)
        )
          continue
        const score =
          (x - p.tx) ** 2 +
          (y - p.ty) ** 2 +
          (last ? 0.18 * ((x - last.labelX) ** 2 + (y - last.labelY) ** 2) : 0)
        if (score < cost) {
          cost = score
          p.labelX = x
          p.labelY = y
        }
      }
    }
    if (!isFinite(cost)) {
      // A vertical pair can block both outer columns at once. Stack
      // the remaining pair and its neighbours along their current side.
      const group = axes.map((a, j) => ({ a, dir: Math.sign(a.tx || previous[j]?.labelX || 1) }))
      group.sort((a, b) => a.dir * a.a.ty - b.dir * b.a.ty)
      group.forEach(({ a, dir }, k) => {
        a.labelX = dir * (radius + 10 + a.width / 2)
        a.labelY = dir * (k - 1) * 26
      })
      break
    }
    placed.push(p)
  }
  return axes
}

// A label can cross the vertical or pass another axis. Check swept
// rectangles so the whole route is safe, including between paint frames.
const gap = 21
function crosses(x, y, u, v, w, h) {
  // Time interval in [0,1] inside each slab of the forbidden rectangle.
  if (Math.min(x, u) >= w || Math.max(x, u) <= -w || Math.min(y, v) >= h || Math.max(y, v) <= -h) return false
  if (x === u || y === v) return true
  const a = (-w - x) / (u - x),
    b = (w - x) / (u - x),
    c = (-h - y) / (v - y),
    d = (h - y) / (v - y)
  return Math.max(Math.min(a, b), Math.min(c, d), 0) < Math.min(Math.max(a, b), Math.max(c, d), 1)
}
function clear(from, to, widths) {
  for (let i = 0; i < 3; i++) {
    const a = from[i],
      b = to[i]
    if (crosses(a.labelX, a.labelY, b.labelX, b.labelY, widths[i] / 2 + 1, gap / 2)) return false
    for (let j = 0; j < i; j++)
      for (const s of [-1, 1]) {
        const p = from[j],
          q = to[j]
        if (
          crosses(
            a.labelX - s * p.labelX,
            a.labelY - s * p.labelY,
            b.labelX - s * q.labelX,
            b.labelY - s * q.labelY,
            (widths[i] + widths[j]) / 2 + 1,
            gap,
          )
        )
          return false
      }
  }
  return true
}
function labelDistance(a, b) {
  let length = 0
  for (let i = 0; i < 3; i++)
    length = Math.max(length, Math.hypot(a[i].labelX - b[i].labelX, a[i].labelY - b[i].labelY))
  return length
}

let lattice
// A small set of clear waypoints for crossings. Cache by measured text
// width so the common case of a direct move needs no search or reflow.
function waypoints(widths, half) {
  const key = widths.join() + ':' + half
  if (lattice?.key === key) return lattice.states
  const states = []
  const spots = widths.map((width) => {
    const edge = half - width / 2 - 2
    const result = []
    for (const labelX of [-edge, 0, edge])
      for (const labelY of [-44, -22, 0, 22, 44]) if (labelX || labelY) result.push({ labelX, labelY })
    return result
  })
  for (const a of spots[0])
    for (const b of spots[1])
      for (const c of spots[2]) {
        const state = [a, b, c]
        if (clear(state, state, widths)) states.push(state)
      }
  lattice = { key, states }
  return states
}
export function labelPath(axes, previous, half) {
  const widths = axes.map((p) => p.width)
  if (clear(previous, axes, widths)) return [axes]
  const pool = waypoints(widths, half)
  // Prefer a short detour and test the direct route again at every
  // waypoint. During a drag we always restart at the rendered positions.
  const seen = new Set()
  const queue = [{ state: previous, route: [], cost: 0 }]
  while (queue.length) {
    const { state, route } = queue.pop()
    if (clear(state, axes, widths)) return [...route, axes]
    for (const p of pool)
      if (!seen.has(p) && clear(state, p, widths)) {
        seen.add(p)
        queue.push({
          state: p,
          route: [...route, p],
          cost: labelDistance(p, axes) + 0.5 * labelDistance(p, state),
        })
      }
    queue.sort((a, b) => b.cost - a.cost)
  }
  // If custom fonts exhaust the clearance, still interpolate to the
  // final, non-overlapping positions.
  return [axes]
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
  let axes = [],
    positions = [],
    labelFrame = 0
  let paths
  function placeNames() {
    if (reduced.matches) paths = [axes]
    const goal = paths[0]
    const step = !positions.length || reduced.matches ? 1 : Math.min(1, 9 / labelDistance(positions, goal))
    if (step === 1) positions = paths.shift()
    else
      positions = positions.map((p, i) => ({
        labelX: p.labelX + step * (goal[i].labelX - p.labelX),
        labelY: p.labelY + step * (goal[i].labelY - p.labelY),
      }))
    renderTips()
    labelFrame = paths.length ? requestAnimationFrame(placeNames) : 0
  }
  function renderTips() {
    for (const { button, tip, i, sign, label } of tips) {
      const a = axes[i],
        p = positions[i]
      const lx = sign * p.labelX,
        ly = sign * p.labelY
      const x = sign * a.x * radius,
        y = sign * a.y * radius
      button.style.transform = 'translate(' + lx + 'px,' + ly + 'px) translate(-50%,-50%)'
      // Within the footprint shared by both charts, align shorter names
      // towards the stem. Slide through centre as the axis turns vertical.
      const inset = (button.offsetWidth - label.offsetWidth) / 2
      label.style.transform = 'translateX(' + inset * clamp((x - lx) / radius, -1, 1) + 'px)'
      tip.style.transform = 'translate(' + (x - lx) + 'px,' + (y - ly) + 'px)'
    }
  }
  let radius
  function orient() {
    if (!gizmo.clientWidth) {
      cancelAnimationFrame(labelFrame)
      positions = []
      return
    }
    const nextRadius = Math.max(26, gizmo.clientHeight / 2 - 29)
    if (radius !== nextRadius) positions = []
    radius = nextRadius
    const widths = [0, 1, 2].map((i) =>
      Math.max(tips[2 * i].button.offsetWidth, tips[2 * i + 1].button.offsetWidth),
    )
    axes = compass(camera.pose, axes, radius, widths)
    for (const { button, shaft, i, sign } of tips) {
      const a = axes[i]
      const x = sign * a.x * radius,
        y = sign * a.y * radius,
        z = sign * a.z
      shaft.style.transform = 'rotate(' + Math.atan2(y, x) + 'rad) scaleX(' + Math.hypot(x, y) + ')'
      shaft.style.opacity = 0.78 + 0.2 * z
      button.style.zIndex = Math.round(10 + z * 8)
      button.classList.toggle('back', z < -0.08)
      button.classList.toggle('overlap', a.overlap)
    }
    paths = positions.length && !reduced.matches ? labelPath(axes, positions, gizmo.clientWidth / 2) : [axes]
    cancelAnimationFrame(labelFrame)
    placeNames()
    drawing.dataset.zoom = camera.zoom.toFixed(4)
    drawing.dataset.pose = camera.pose.map((n) => n.toFixed(5)).join()
  }
  function refresh() {
    orient()
    paint()
  }
  function tipName({ label, choices }, sign) {
    const value = choices[sign < 0 ? 0 : 1]
    return label.endsWith(' orientation') ? label.split(' ')[0] + ' ' + value : value
  }
  camera.legend = (dimensions, alternate) => {
    for (const { button, label, i, sign } of tips) {
      const { label: name, choices } = dimensions[i]
      label.textContent = tipName(dimensions[i], sign)
      // Reserve room for either name. Relabelling must never reorient the
      // camera or restart an in-flight drag or collision-avoidance path.
      button.dataset.alternate = tipName(alternate[i], sign)
      const face = name === 'Domain orientation' ? ' on the Codomain Id face' : ''
      button.title = name + ' · ' + choices[sign < 0 ? 0 : 1] + face
      button.setAttribute('aria-label', 'Align with ' + button.title)
    }
    if (positions.length) renderTips()
    else orient()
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
  function wheel(e) {
    e.preventDefault()
    scale(Math.exp(-e.deltaY * (e.deltaMode ? 0.04 : 0.0016)))
  }
  const touches = new Map()
  const distance = () => {
    const [a, b] = touches.values()
    return Math.hypot(a.x - b.x, a.y - b.y)
  }
  let dragged = false
  function down(e) {
    if (e.button !== 0) return
    if (!touches.size) dragged = false
    touches.set(e.pointerId, { x: e.clientX, y: e.clientY })
    if (touches.size > 1) dragged = true
    // Keep a tap on its original control, even if a label is still moving.
    // Native capture also keeps an orbit alive outside either viewport.
    if (e.isTrusted)
      (e.target.closest('button,[role=button]') || e.currentTarget).setPointerCapture(e.pointerId)
  }
  function move(e) {
    const prev = touches.get(e.pointerId)
    if (!prev) return
    const dx = e.clientX - prev.x,
      dy = e.clientY - prev.y
    if (!dragged && Math.hypot(dx, dy) < 4) return
    dragged = true
    const d = touches.size === 2 ? distance() : 0
    touches.set(e.pointerId, { x: e.clientX, y: e.clientY })
    if (d > 0) scale(distance() / d)
    else drag(dx * 0.009, dy * 0.009)
  }
  function release(e) {
    touches.delete(e.pointerId)
  }
  function keydown(e) {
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
  // Both surfaces drive the same pose. refresh() projects the cube and
  // the six tips synchronously, before the browser can paint either one.
  for (const surface of [drawing, gizmo]) {
    surface.onpointerdown = down
    surface.onpointermove = move
    surface.onpointercancel = surface.onpointerup = release
    surface.onkeydown = keydown
    surface.ondblclick = reset
    surface.addEventListener('wheel', wheel, { passive: false })
    surface.addEventListener(
      'click',
      (e) => {
        if (dragged && e.detail) e.stopPropagation()
      },
      true,
    )
  }
  window.addEventListener('pointerup', release)
  window.addEventListener('blur', () => touches.clear())
  new ResizeObserver(orient).observe(gizmo)
  return camera
}
