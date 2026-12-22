import { defaults } from './preferences.js'
import { labelPosition, compassOpacity, textSize } from './labels.js'

// Unit quaternions in scalar-first order. Right-handed X right, Y up, Z toward the viewer.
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
// Chart order is tensor, variance/orientation, direction/orientation.
// The signed permutation has determinant +1 in both charts.
export const spatial = ([tensor, mapping, direction]) => [mapping, tensor, -direction]
export const axisVector = (i, sign) => spatial([0, 1, 2].map((j) => (i === j ? sign : 0)))

const orbitPose = (yaw, elevation) => multiply(turn(0, elevation), turn(1, yaw))
// At the nearest and furthest verticals, the perspective denominators
// are 1-q and 1+q. Solve the horizontal silhouette ratio by bisection.
function composition(width, height, perspective) {
  const q = perspective / (2 + perspective)
  let lo = 0,
    hi = Math.PI / 4
  for (let i = 0; i < 52; i++) {
    const yaw = (lo + hi) / 2
    const a = Math.cos(yaw) + Math.sin(yaw),
      b = Math.cos(yaw) - Math.sin(yaw)
    const left = a / (1 + (q * b) / a) - b / (1 - q)
    const right = a / (1 - (q * b) / a) + b / (1 - q)
    if (left / right < width) lo = yaw
    else hi = yaw
  }
  const yaw = (lo + hi) / 2
  const span = Math.cos(yaw) + Math.sin(yaw)
  const elevation = Math.atan((height * (1 + q) + q) / span)
  return { yaw, elevation, reach: span * Math.cos(elevation) }
}
const home = composition(1 / 2, 1 / 3, defaults.perspective / 100)
export const resetPose = orbitPose(home.yaw, home.elevation)
export const lens = (percent = defaults.perspective) => percent / (200 + percent) / home.reach

// Blend the level lens into full perspective above the home elevation.
// The quintic has zero first and second derivatives at both limits.
// Use the vertical component of the viewing direction, independent of roll.
const homeRise = Math.abs(rotate(resetPose, [0, 1, 0])[2])
export function projectCamera(pose, percent) {
  const up = rotate(pose, [0, 1, 0])[2]
  const t = clamp((Math.abs(up) - homeRise) / (1 - homeRise), 0, 1)
  const blend = t ** 3 * (10 - 15 * t + 6 * t * t)
  const correction = (1 - blend) * up
  const k = lens(percent)
  return (world) => {
    const view = rotate(pose, world)
    const [x, y, depth] = view
    const divisor = 1 - k * (depth - correction * world[1])
    return { x: x / divisor / Math.sqrt(3), y: -y / divisor / Math.sqrt(3), depth, divisor, view }
  }
}
export function orbit(pose, x, y) {
  const right = rotate(pose, [1, 0, 0]),
    front = rotate(pose, [0, 0, 1]),
    up = rotate(pose, [0, 1, 0])
  const reach = Math.hypot(right[2], front[2])
  const elevation = Math.atan2(up[2], reach)
  // Both depth components vanish at the poles. The horizontal screen
  // row still contains the full heading, even looking straight down.
  const yaw = reach < 1e-9 ? Math.atan2(front[0], right[0]) : Math.atan2(-right[2], front[2])
  return orbitPose(yaw + x, clamp(elevation + y, -Math.PI / 2, Math.PI / 2))
}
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

export function setupCamera(drawing, frames, reduced, prefs, charts) {
  const $ = (id) => document.getElementById(id)
  const camera = { pose: resetPose, zoom: 1 }
  const gizmo = $('gizmo')
  const tips = []
  for (let i = 0; i < 3; i++)
    for (const sign of [-1, 1]) {
      const button = document.createElement('button')
      button.dataset.dim = i
      button.dataset.sign = sign
      button.onclick = () => ease(align([1, 0, 2][i], sign * (i === 2 ? -1 : 1)))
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
  const space = $('space')
  // Measure each spelling in the actual UI font, once per resize or font
  // change. Both legends share a single envelope, independent of pose.
  const ruler = document.createElement('div')
  ruler.className = 'compassMetrics'
  ruler.setAttribute('aria-hidden', 'true')
  gizmo.append(ruler)
  const names = new Map()
  const legends = charts.map((axes) => {
    const tiers = [0, 1, 2].map((level) =>
      tips.map(({ i, sign }) => {
        let text = tipName(axes[i], sign)
        if (level > 0) text = text.replace('Domain ', 'Dom ').replace('Codomain ', 'Cod ')
        if (level > 1) text = text.replace(/variant$/, '')
        if (!names.has(text)) {
          const span = document.createElement('span')
          span.textContent = text
          ruler.append(span)
          names.set(text, { text, span })
        }
        return names.get(text)
      }),
    )
    return { axes, tiers }
  })
  let sizes, radius, dimensions, gap, level
  function spell() {
    sizes = legends.find((l) => l.axes === dimensions).tiers[level]
    tips.forEach(({ label }, i) => {
      const name = sizes[i].text
      if (label.textContent !== name) label.textContent = name
    })
    orient()
  }
  function measure() {
    if (!dimensions || !gizmo.clientWidth) {
      sizes = null
      return
    }
    const css = getComputedStyle(gizmo)
    camera.size = prefs.compassSize
    radius = (Number(css.getPropertyValue('--arm')) * camera.size) / 100
    gap = Number(css.getPropertyValue('--tip-gap'))
    for (const name of names.values()) Object.assign(name, textSize(name.span))
    // At an axis stop the whole word lies beyond the tip. Prefer the
    // longest spelling whose centre fits in the left third of the stage.
    const inset = (n) => Math.ceil(radius + gap + n + 6)
    const width = (tier) =>
      inset(Math.max(...legends.flatMap((l) => l.tiers[tier].map((name) => name.width))))
    const budget = space.clientWidth / 3
    level = width(0) <= budget ? 0 : width(1) <= budget ? 1 : 2
    const bottom = inset(Math.max(...legends.flatMap((l) => l.tiers[level].map((name) => name.height))))
    gizmo.style.setProperty('--span-x', 2 * width(level) + 'px')
    gizmo.style.setProperty('--span-y', 2 * bottom + 'px')
    spell()
  }
  function orient() {
    drawing.dataset.zoom = camera.zoom.toFixed(4)
    drawing.dataset.pose = camera.pose.map((n) => n.toFixed(5)).join()
    if (!sizes) return
    for (const [index, { button, shaft, label, i, sign }] of tips.entries()) {
      const [u, v, z] = rotate(camera.pose, axisVector(i, sign))
      const x = u * radius,
        y = -v * radius
      const { width, height } = sizes[index]
      const name = labelPosition(x, y, 0, 0, width, height, gap)
      const visibility = compassOpacity(Math.hypot(u, v), z)
      shaft.style.transform = 'rotate(' + Math.atan2(y, x) + 'rad) scaleX(' + Math.hypot(x, y) + ')'
      shaft.style.opacity = 0.78 + 0.2 * z
      button.style.transform = 'translate(' + x + 'px,' + y + 'px) translate(-50%,-50%)'
      label.style.transform = 'translate(' + (name.x - x) + 'px,' + (name.y - y) + 'px) translate(-50%,-50%)'
      button.style.setProperty('--visibility', visibility)
      button.style.zIndex = Math.round(10 + z * 8)
      // The invisible tip remains clickable when its name fades. At
      // alignment, leave a ring of the back target around the front one.
      button.classList.toggle('endOn', Math.hypot(x, y) < 5)
      button.classList.toggle('front', z > 0)
    }
  }
  camera.measure = measure
  camera.orient = orient
  function tipName({ label, choices }, sign) {
    const value = choices[sign < 0 ? 0 : 1]
    return label.endsWith(' orientation') ? label.split(' ')[0] + ' ' + value : value
  }
  camera.legend = (next) => {
    if (dimensions === next && sizes) return
    dimensions = next
    for (const { button, i, sign } of tips) {
      const { label: name, choices } = dimensions[i]
      button.title = name + ' · ' + choices[sign < 0 ? 0 : 1]
      button.setAttribute('aria-label', 'Align with ' + button.title)
    }
    if (sizes) spell()
    else measure()
  }
  function ease(end, zoom = camera.zoom) {
    frames.cancel('camera')
    let last = performance.now(),
      elapsed = 0
    const from = camera.pose,
      z = camera.zoom
    function step(now) {
      elapsed += Math.max(0, now - last) * prefs.speed
      last = Math.max(now, last)
      const t = reduced.matches ? 1 : clamp(elapsed / 380, 0, 1),
        u = t * t * (3 - 2 * t)
      camera.pose = t === 1 ? end : interpolate(from, end, u)
      camera.zoom = z + (zoom - z) * u
      frames.refresh()
      if (t < 1) frames.queue('camera', step)
    }
    step(last)
  }
  function drag(x, y, roll = 0, defer = false) {
    frames.cancel('camera')
    if (roll) camera.pose = normalize(multiply(turn(2, -roll), camera.pose))
    else if (prefs.lock) camera.pose = orbit(camera.pose, x, y)
    else camera.pose = normalize(multiply(orbitPose(x, y), camera.pose))
    frames.refresh(defer)
  }
  function scale(factor, defer = false) {
    frames.cancel('camera')
    camera.zoom = clamp(camera.zoom * factor, 0.5, 2.5)
    frames.refresh(defer)
  }
  const reset = () => ease(resetPose, 1)
  $('cameraReset').onclick = reset
  function wheel(e) {
    e.preventDefault()
    scale(Math.exp(-e.deltaY * (e.deltaMode ? 0.04 : 0.0016)), true)
  }
  const touches = new Map()
  const distance = () => {
    const [a, b] = touches.values()
    return Math.hypot(a.x - b.x, a.y - b.y)
  }
  let dragged = false,
    velocity
  function down(e) {
    if (e.button !== 0) return
    frames.cancel('camera')
    velocity = null
    if (!touches.size) dragged = false
    touches.set(e.pointerId, { x: e.clientX, y: e.clientY, time: e.timeStamp })
    if (touches.size > 1) dragged = true
    // Keep a tap on its original control, even if a label is still moving.
    // Native capture also keeps an orbit alive outside either viewport.
    if (e.isTrusted)
      (e.target.closest('button,[role=button],[data-point]') || e.currentTarget).setPointerCapture(
        e.pointerId,
      )
  }
  function move(e) {
    const prev = touches.get(e.pointerId)
    if (!prev) return
    const dx = e.clientX - prev.x,
      dy = e.clientY - prev.y
    if (!dragged && Math.hypot(dx, dy) < 4) return
    dragged = true
    const d = touches.size === 2 ? distance() : 0
    touches.set(e.pointerId, { x: e.clientX, y: e.clientY, time: e.timeStamp })
    if (d > 0) {
      velocity = null
      scale(distance() / d, true)
      return
    }
    const speed = 0.009 * prefs.sensitivity
    const dt = Math.max(12, e.timeStamp - prev.time)
    velocity = { x: (dx * speed) / dt, y: (dy * speed) / dt, time: e.timeStamp }
    drag(dx * speed, dy * speed, 0, true)
  }
  function release(e) {
    if (
      !touches.delete(e.pointerId) ||
      touches.size ||
      !velocity ||
      e.type !== 'pointerup' ||
      e.timeStamp - velocity.time > 80 ||
      !prefs.inertia ||
      reduced.matches
    )
      return
    const { x, y } = velocity
    let last = performance.now(),
      decay = 1
    // Integrate exp(-t/tau) over the actual frame interval.
    function coast(now) {
      if (!prefs.inertia || reduced.matches) return
      const tau = 180,
        next = decay * Math.exp(-Math.max(0, now - last) / tau)
      const delta = tau * (decay - next)
      last = Math.max(last, now)
      decay = next
      drag(x * delta, y * delta)
      if (Math.hypot(x, y) * tau * decay > 0.0005) frames.queue('camera', coast)
    }
    frames.queue('camera', coast)
  }
  function keydown(e) {
    if (e.ctrlKey || e.metaKey || e.altKey) return
    const step = 0.18 * prefs.sensitivity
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
  // Coalesce continuous input. The keyboard still responds synchronously.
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
  const layout = new ResizeObserver(measure)
  layout.observe(space)
  layout.observe(ruler)
  return camera
}
