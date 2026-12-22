import { defaults } from './preferences.js'
import { atLeast, labelPosition, compassOpacity, compassClarity, smoothstep, textSize, clearance } from './labels.js'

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

// Choose the hub once for both charts. Each arm reserves room for
// its own measured legend, including the two-line orientation names.
export function compassLayout(width, height, percent, legends, auto = true) {
  const side = Math.min(width, height)
  const s = Math.min(44, side / 20) * (percent / 100)
  const lengths = [1.25 * s, s, s]
  const room = smoothstep(420, 680, side)
  const margin = 6.75 + 9.5 * room // Include subpixel rounding at the boundary.
  const preferred = 6 + 3 * room - (auto ? 2 * (1 - smoothstep(300, 420, side)) : 0)
  const sized = (name) => ({
    ...name, gap: Math.max(preferred, name.height * 1.2 - lengths[name.axis] * 0.65),
  })
  const extent = (n, key) => lengths[n.axis] + n[key] + 2 + (n.gap - 2) * room
  let x = 0, y = 0
  const labels = legends.map(({ full, short }) => {
    const long = full.map(sized), brief = short.map(sized)
    const spare = width * (0.18 + 0.045 * room) - Math.max(...long.map(n => lengths[n.axis] + n.gap + n.width + margin))
    // Reserve the wider spelling gradually before changing the displayed text.
    const blend = auto ? smoothstep(-16, 0, spare) : 1
    const reach = (n, i, key) => {
      const compact = extent(brief[i], key)
      return compact + blend * (extent(n, key) - compact)
    }
    long.forEach((n, i) => {
      x = Math.max(x, reach(n, i, 'width'))
      y = Math.max(y, reach(n, i, 'height'))
    })
    return !auto || spare >= 0 ? long : brief
  })
  // Only compact layouts need a soft boundary. The rounded join
  // leaves a positive gap even at the longest horizontal projection.
  return { x: x + margin, y: y + margin, boundary: margin - 6 * room, lengths, labels }
}

export function setupCamera(drawing, frames, reduced, prefs, charts, compassChanged) {
  const $ = (id) => document.getElementById(id)
  const gizmo = $('gizmo')
  const resetButton = $('cameraReset')
  const tips = []
  const camera = { pose: resetPose, zoom: 1, tips }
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
    function legend(compact) {
      return tips.map(({ i, sign }) => {
        const { label, choices } = axes[i]
        let text = choices[sign < 0 ? 0 : 1]
        if (label.endsWith(' orientation')) {
          const side = label.split(' ')[0]
          const prefix = compact ? (side === 'Domain' ? 'Dom.' : 'Cod.') : side
          text = prefix + '\n' + text
        } else if (compact) text = text.replace(/variant$/, '')
        if (!names.has(text)) {
          const span = document.createElement('span')
          span.textContent = text
          ruler.append(span)
          names.set(text, { text, span, axis: i })
        }
        return names.get(text)
      })
    }
    return { full: legend(false), short: legend(true) }
  })
  let layout, sizes, dimensions, cubeNames = []
  function spell() {
    const chart = charts.indexOf(dimensions)
    sizes = layout.labels[chart]
    if (prefs.compass === 'Auto') compassChanged(sizes.some((n, i) => n.text !== legends[chart].full[i].text))
    tips.forEach(({ label }, i) => {
      const { text: name, gap } = sizes[i]
      label.style.setProperty('--tip-gap', gap)
      if (label.textContent !== name) label.textContent = name
    })
    orient()
    shade(cubeNames)
  }
  function measure() {
    const { width, height } = space.getBoundingClientRect()
    camera.size = prefs.compassSize
    if (!dimensions || !width || !height || gizmo.dataset.mode === 'Hidden') {
      camera.compass = null
      sizes = null
      return
    }
    for (const name of names.values()) Object.assign(name, textSize(name.span))
    layout = compassLayout(width, height, camera.size, legends, gizmo.dataset.mode !== 'Full')
    layout.cx = layout.x - width / 2
    layout.cy = height / 2 - layout.y
    // Support of a rotating arm and its text rectangle in the direction
    // of the stage centre. Use both legends, even during a chart change.
    const d = Math.hypot(layout.cx, layout.cy) || 1
    const u = Math.abs(layout.cx / d), v = Math.abs(layout.cy / d)
    const arm = Math.max(...layout.lengths)
    const reach = Math.max(...layout.labels.flat().map(({ axis, width, height, gap }) => {
      const length = layout.lengths[axis] + gap
      return Math.hypot(u * (length + width / 2), v * (length + height / 2)) +
        (u * width + v * height) / 2
    }))
    camera.compass = { distance: d, reach: prefs.compass === 'Lines only' ? arm : reach, arm }
    gizmo.style.left = layout.x + 'px'
    gizmo.style.bottom = layout.y + 'px'
    for (const tip of tips) tip.vector = axisVector(tip.i, tip.sign * layout.lengths[tip.i])
    spell()
  }
  function orient() {
    drawing.dataset.zoom = camera.zoom.toFixed(4)
    drawing.dataset.pose = camera.pose.map((n) => n.toFixed(5)).join()
    // Unit quaternions q and -q describe the same view.
    const alignment = camera.pose.reduce((dot, v, i) => dot + v * resetPose[i], 0)
    resetButton.classList.toggle('home', Math.abs(alignment) > 1 - 1e-10 && Math.abs(camera.zoom - 1) < 1e-6)
    if (!sizes) return
    for (const [index, item] of tips.entries()) {
      const { button, shaft, tip, label, i, vector } = item
      const [x, up, depth] = rotate(camera.pose, vector)
      const y = -up
      const length = layout.lengths[i]
      const z = depth / length
      const { width, height, gap } = sizes[index]
      const name = labelPosition(x, y, 0, 0, width, height, gap)
      name.x = atLeast(name.x, width / 2 + layout.boundary - layout.x)
      name.y = -atLeast(-name.y, height / 2 + layout.boundary - layout.y)
      const visibility = compassOpacity(Math.hypot(x, y) / length, z)
      shaft.style.transform = 'rotate(' + Math.atan2(y, x) + 'rad) scaleX(' + Math.hypot(x, y) + ')'
      shaft.style.opacity = 0.78 + 0.2 * z
      // Sibling labels share one stacking context above every invisible
      // tip. Transform children separately so the button cannot trap text.
      tip.style.transform = 'translate(' + x + 'px,' + y + 'px)'
      label.style.transform = 'translate(' + name.x + 'px,' + name.y + 'px) translate(-50%,-50%)'
      label.style.zIndex = Math.round(1000 + depth * 10)
      Object.assign(item, { x, y, depth, name, width, height, visibility })
      item.box = { x: layout.cx + name.x, y: layout.cy + name.y, width, height }
      // The invisible tip remains clickable when its name fades. At
      // alignment, leave a ring of the back target around the front one.
      button.classList.toggle('endOn', Math.hypot(x, y) < 5)
      button.classList.toggle('front', z > 0)
    }
    for (const item of tips) item.ink = compassClarity(item, tips)
  }
  function shade(names) {
    cubeNames = names
    if (!sizes) return
    for (const item of tips) {
      let alpha = item.ink
      for (const name of names) {
        // Yield to readable cube names, then recover as the last ink fades.
        if (!alpha || name.visible <= 0.05) continue
        const gap = clearance(item.box, name)
        if (gap < 7) alpha *= 1 - (1 - smoothstep(1, 7, gap)) * smoothstep(0.05, 0.4, name.visible)
      }
      if (alpha === item.alpha) continue
      item.alpha = alpha
      item.label.style.setProperty('--visibility', alpha)
      item.label.style.pointerEvents = alpha < 0.05 ? 'none' : ''
    }
  }
  camera.shade = shade
  camera.measure = measure
  camera.orient = orient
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
  resetButton.onclick = reset

  // Keep a single reversible envelope for a whole drag or wheel burst.
  // It never touches the drawing or the settings panel.
  const tools = [$('projectionPicker'), space.querySelector('.cameraTools')]
  let manipulating = false, progress = 0, lastFrame, wheelEnd, keyHeld
  function feedback(now) {
    const dt = Math.max(0, now - lastFrame) * prefs.speed
    lastFrame = Math.max(now, lastFrame)
    const target = Number(manipulating)
    const next = reduced.matches ? target : clamp(progress + (target ? dt / 110 : -dt / 160), 0, 1)
    if (next !== progress) {
      progress = next
      const amount = smoothstep(0, 1, progress)
      gizmo.style.setProperty('--orbit', amount)
      for (const control of tools) control.style.opacity = 1 - 0.18 * amount
    }
    if (progress !== target) frames.queue('orbit-feedback', feedback)
  }
  function manipulate(on) {
    if (manipulating === on) return
    manipulating = on
    lastFrame = performance.now()
    feedback(lastFrame)
  }
  function wheel(e) {
    e.preventDefault()
    if (touches.size) dragged = true
    manipulate(true)
    clearTimeout(wheelEnd)
    wheelEnd = setTimeout(() => { if (!touches.size && !keyHeld) manipulate(false) }, 150)
    scale(Math.exp(-e.deltaY * (e.deltaMode ? 0.04 : 0.0016)), true)
  }
  const touches = new Map()
  const distance = () => {
    const [a, b] = touches.values()
    return Math.hypot(a.x - b.x, a.y - b.y)
  }
  // Resolve the press once. The camera can still be moving on release.
  // Only transparent hit boxes compete by distance. At an exact axis
  // stop keep the near centre and far ring distinct.
  function pickTip(e) {
    const text = tips.find((item) => item.label === e.target)
    if (text) return text.button
    if (!sizes) return
    const hub = gizmo.getBoundingClientRect()
    const x = e.clientX - hub.left - hub.width / 2
    const y = e.clientY - hub.top - hub.height / 2
    let best = Infinity, match
    for (const item of tips) {
      const dx = x - item.x, dy = y - item.y
      const reach = item.depth > 0 && Math.hypot(item.x, item.y) < 5 ? 5 : 12
      if (Math.abs(dx) > reach || Math.abs(dy) > reach) continue
      const d = dx * dx + dy * dy
      if (d < best - 1e-6 || (Math.abs(d - best) < 1e-6 && item.depth > match.depth)) {
        match = item
        best = d
      }
    }
    return match?.button
  }
  let pressedTip
  let dragged = false,
    velocity
  function down(e) {
    if (e.button !== 0) return
    frames.cancel('camera')
    velocity = null
    if (!touches.size) {
      dragged = false
      pressedTip = gizmo.contains(e.target) ? pickTip(e) : null
    }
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
    manipulate(true)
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
    if (!touches.delete(e.pointerId) || touches.size) return
    if (!keyHeld) manipulate(false)
    if (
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
      if (act !== reset && e.isTrusted) {
        keyHeld = e.code || e.key
        manipulate(true)
      }
      act()
    }
  }
  // The unoccupied toolbar gap and both margins share the drawing's
  // orbit surface. Native controls keep their own gestures and scrolling.
  const control = (e) => e.target.closest('#projectionPicker,#cameraReset,#viewToggle')
  space.onpointerdown = (e) => {
    if (!control(e)) down(e)
  }
  space.onpointermove = move
  space.onpointercancel = space.onpointerup = release
  drawing.onkeydown = gizmo.onkeydown = keydown
  space.ondblclick = (e) => {
    if (!control(e)) reset()
  }
  space.addEventListener('wheel', (e) => {
    if (!control(e)) wheel(e)
  }, { passive: false })
  space.addEventListener(
    'click',
    (e) => {
      if (!e.detail || control(e)) return
      if (dragged) e.stopPropagation()
      else if (pressedTip && gizmo.contains(e.target) && !pressedTip.contains(e.target)) {
        e.stopPropagation()
        pressedTip.click()
      }
      pressedTip = null
    },
    true,
  )
  window.addEventListener('pointerup', release)
  window.addEventListener('keyup', (e) => {
    if ((e.code || e.key) !== keyHeld) return
    keyHeld = null
    if (!touches.size) manipulate(false)
  })
  window.addEventListener('blur', () => {
    touches.clear()
    keyHeld = null
    manipulate(false)
  })
  const observer = new ResizeObserver(measure)
  observer.observe(space)
  observer.observe(ruler)
  return camera
}
