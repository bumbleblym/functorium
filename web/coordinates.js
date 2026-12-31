import { icon } from './icons.js'
import { charts } from './space.js'
import { smoothstep } from './labels.js'
import { spring } from './toggles.js'

// Signed steps stay unwrapped for repeated gestures in either direction.
// Leave a 24px target even at the rear name's 90% scale.
const visualStep = 27
const pointerStep = 56
// At an exact half-step count 28 px in either direction as a change.
const nearestStop = (value, origin) => value < origin ? -Math.round(-value) : Math.round(value)
const systemAt = (index) => (index % 2 ? 'categorical' : 'operational')

// WheelEvent has no portable gesture-end signal. Count the onset of a
// burst, a reversal, or renewed acceleration after the previous peak.
// A conventional wheel can send evenly spaced, identical notches.
export function wheelGestures() {
  let time = -Infinity,
    mode,
    sign = 0,
    previous = 0,
    peak = 0
  return ({ timeStamp, deltaY, deltaMode }) => {
    const gap = timeStamp - time
    const size = Math.abs(deltaY)
    const direction = Math.sign(deltaY)
    const notch = (deltaMode !== 0 || size >= 40) && size === previous && previous === peak && gap >= 45
    const renewed = previous <= peak * 0.45 && size >= Math.max(6, previous * 1.65, previous + 4)
    const start = mode !== deltaMode || gap >= 180 || direction !== sign || notch || renewed
    peak = start ? size : Math.max(size, peak)
    mode = deltaMode
    previous = size
    sign = direction
    time = timeStamp
    return start ? direction : 0
  }
}

export function slideTo(from, target, velocity = 0) {
  return (elapsed) => {
    // A unit step reaches the shared settling tolerance in about 185 ms.
    const state = spring(from, velocity, target, elapsed / 1000, 44)
    // A fast release can initially carry the slide away from its stop.
    // Ease just that excursion into the available half-step, preserving
    // the tangent at release without briefly committing the other chart.
    if (state.moving && Math.abs(from - target) <= 0.5) {
      const side = Math.sign(state.position - target)
      const start = Math.max(0, side * (from - target))
      const excursion = side * (state.position - target) - start
      if (excursion > 0) {
        const room = 0.5 - start
        const gain = room / Math.hypot(room, excursion)
        state.position = target + side * (start + excursion * gain)
        state.velocity *= gain ** 3
      }
    }
    return state
  }
}

function field(system, axis) {
  const { label, choices } = charts[system].axes[axis]
  const buttons = choices.map((choice) => {
    const text = choice.replace(/variant$/, '<span class="suffix">variant</span>')
    return `<button data-index="${axis}" data-value="${choice}" aria-label="${choice}" title="${choice}">${icon(choice)}<span>${text}</span></button>`
  })
  return `<div class="choice binary" data-dim="${axis}" role="group" aria-label="${label}">${buttons.join('')}</div>`
}
function chartRow(system) {
  const label = system === 'categorical' ? 'Categorical' : 'Operational'
  const short = label === 'Operational' ? 'Op' : 'Cat'
  const name =
    icon(label) + `<span>${short}<span class="chartSuffix">${label.slice(short.length)}</span></span>`
  return `<div class="chart" data-chart="${system}">
    <div class="names"><button class="rowLabel dial" aria-label="${label}" title="${label} · Coordinate system · Drag or use ↑ and ↓">
      ${name}
    </button></div>
    <div class="fields">${field(system, 1)}${field(system, 2)}</div>
  </div>`
}

export function setupCoordinates(root, frames, reduced, prefs, change) {
  root.innerHTML = `<div id="chartPicker" style="--step:${visualStep}px" role="region" aria-label="Coordinate system" aria-description="Drag vertically or use the mouse wheel or up and down arrows.">
    <div class="headings mapping" aria-hidden="true"><span>Variance</span><span>Direction</span></div>
    <div class="headings domains" aria-hidden="true"><span>Domain</span><span>Codomain</span></div>
    ${chartRow('operational')}${chartRow('categorical')}
  </div>
  <div class="tensors">
    <div class="rowLabel">${icon('Tensor')}<span>Tensor</span></div>
    ${field('operational', 0)}${field('operational', 3)}
  </div>`
  const stage = root.firstElementChild
  const rows = [...stage.querySelectorAll('.chart')]
  const dials = rows.map((row) => row.querySelector('.dial'))
  const buttons = [...root.querySelectorAll('[data-index]')]
  let position = 0,
    stop,
    target = 0,
    velocity = 0,
    running = false,
    lastPoint

  function activate(index) {
    const previous = document.activeElement
    const focus = stage.contains(previous)
    stop = index
    stage.dataset.system = systemAt(index)
    const current = rows[Number(index % 2 !== 0)]
    for (const row of rows) {
      const active = row === current
      row.classList.toggle('current', active)
      row.querySelector('.fields').inert = !active
      const dial = row.querySelector('.dial')
      dial.classList.toggle('peek', !active)
      dial.tabIndex = active ? 0 : -1
      dial.setAttribute('aria-pressed', active)
      for (const b of row.querySelectorAll('[data-index]')) {
        if (active) b.dataset.axis = b.dataset.index
        else delete b.dataset.axis
      }
    }
    if (focus)
      (
        current.querySelector('[data-index="' + previous.dataset.index + '"][aria-pressed=true]') ??
        current.querySelector('.dial')
      ).focus({ preventScroll: true })
  }

  function draw(value, nearest = Math.round(value)) {
    position = value
    if (nearest !== stop) activate(nearest)
    // A chart's two values move as one line. Wrap only at the fully
    // concealed endpoint. Both headings clear before the chart changes.
    const distance = Math.abs(position - nearest)
    stage.style.setProperty('--heading-alpha', Math.max(0, 1 - distance / 0.45))
    stage.style.setProperty('--heading-shift', position - nearest)
    for (const [i, row] of rows.entries()) {
      const offset = i - position - 2 * Math.floor((i - position + 1) / 2)
      row.style.setProperty('--offset', offset)
      row.style.setProperty('--away', Math.abs(offset))
      // Project the two names from opposite points on a shallow ellipse.
      // Only the rear name fades at the crossing. No copies or wrap jumps.
      const phase = Math.PI * offset
      const level = Math.cos(phase)
      // A pull down brings the upper name down the front of the wheel.
      const depth = -Math.sin(phase)
      const dial = dials[i]
      const opacity = (0.975 + 0.025 * level) * (1 - smoothstep(0.35, 0.93, -depth))
      const scale = 0.95 + 0.05 * level + 0.035 * depth
      dial.style.transform = 'translateY(' + visualStep * (level - 1) / 2 + 'px) scale(' + scale + ')'
      dial.style.opacity = opacity
      dial.style.pointerEvents = opacity < 0.2 ? 'none' : 'auto'
      row.style.zIndex = depth > 0 ? 1 : 0
    }
  }
  function reset(name) {
    frames.cancel('slide')
    running = false
    velocity = 0
    drag = null
    replace = false
    stage.classList.remove('dragging', 'sliding')
    target = name === 'categorical' ? 1 : 0
    draw(target)
  }
  // Each drag contributes at most one history entry, no matter how
  // many chart boundaries it crosses. All updates use the shared clock.
  let drag,
    suppress = false,
    replace = false
  function publish(value, moving, nearest) {
    const old = stop
    draw(value, nearest)
    if (running !== moving) stage.classList.toggle('sliding', moving)
    running = moving
    change(systemAt(stop), (1 - Math.cos(Math.PI * position)) / 2, moving, replace)
    if (stop !== old) replace = true
  }
  function snap(destination, initial = velocity) {
    frames.cancel('slide')
    target = destination
    const sample = slideTo(position, target, initial)
    let last = performance.now(),
      elapsed = 0
    function tick(now) {
      elapsed += Math.max(0, now - last) * prefs.speed
      last = Math.max(last, now)
      const turn = sample(reduced.matches ? Infinity : elapsed)
      velocity = turn.velocity
      // Keep the release decision at the exact midpoint on the first frame.
      publish(turn.position, turn.moving, Math.abs(turn.position - target) <= 0.5 ? target : undefined)
      if (running) frames.queue('slide', tick)
    }
    tick(last)
  }
  function step(delta) {
    if (drag?.active) return
    replace = false
    snap(target + delta)
  }

  stage.addEventListener(
    'click',
    (e) => {
      if (suppress && e.detail) {
        e.stopImmediatePropagation()
        e.preventDefault()
      }
      suppress = false
    },
    true,
  )
  stage.onclick = (e) => {
    const label = e.target.closest('.dial')
    if (label) step(label.classList.contains('peek') ? -1 : 1)
  }
  stage.onkeydown = (e) => {
    if (e.key !== 'ArrowUp' && e.key !== 'ArrowDown') return
    e.preventDefault()
    step(e.key === 'ArrowUp' ? -1 : 1)
  }
  const wheel = wheelGestures()
  stage.addEventListener(
    'wheel',
    (e) => {
      if (!e.deltaY || e.ctrlKey || e.metaKey || Math.abs(e.deltaX) > Math.abs(e.deltaY)) return
      e.preventDefault()
      const delta = wheel(e)
      if (delta) step(delta)
    },
    { passive: false },
  )

  stage.onpointerdown = (e) => {
    if (!e.isPrimary || e.button || drag) return
    suppress = false
    drag = {
      id: e.pointerId,
      x: e.clientX,
      y: e.clientY,
      last: e.clientY,
      time: e.timeStamp,
      velocity: 0,
      active: false,
    }
    e.target.setPointerCapture(e.pointerId)
  }
  function follow(e) {
    const d = drag
    if (!d || d.id !== e.pointerId) return
    const dy = d.y - e.clientY
    if (!d.active) {
      if (Math.abs(e.clientX - d.x) > 6) suppress = true
      if (Math.abs(dy) < 5) return
      d.active = suppress = true
      stage.setPointerCapture(e.pointerId)
      stage.classList.add('dragging')
      d.origin = position
      replace = false
      frames.cancel('slide')
    }
    const dt = e.timeStamp - d.time
    if (dt > 0) {
      const speed = (1000 * (d.last - e.clientY)) / (dt * pointerStep)
      d.velocity = dt > 75 ? speed : 0.35 * d.velocity + 0.65 * speed
      d.last = e.clientY
      d.time = e.timeStamp
    }
    d.value = d.origin + dy / pointerStep
    frames.queue('slide', () => publish(d.value, true, nearestStop(d.value, d.origin)))
  }
  stage.onpointermove = follow
  function release(e) {
    if (!drag || e.pointerId !== drag.id) return
    const d = drag
    drag = null
    if (!d.active) return
    stage.classList.remove('dragging')
    const cancelled = e.type !== 'pointerup'
    const velocity = cancelled || reduced.matches || e.timeStamp - d.time > 85 ? 0 : d.velocity
    if (!cancelled) d.value = d.origin + (d.y - e.clientY) / pointerStep
    const nearest = nearestStop(d.value, d.origin)
    publish(d.value, true, nearest)
    snap(nearest, velocity / prefs.speed)
  }
  stage.onpointercancel = stage.onpointerup = release
  stage.onlostpointercapture = (e) => {
    // Ignore capture transfer from a button to the slide as the drag starts.
    if (e.target === stage || !drag?.active) release(e)
  }
  window.addEventListener('blur', () => {
    if (drag) release({ pointerId: drag.id })
  })
  for (const b of root.querySelectorAll('.tensors button')) b.dataset.axis = b.dataset.index
  function sync(point) {
    if (point !== lastPoint) {
      lastPoint = point
      for (const b of buttons) {
        const chart = charts[b.closest('.chart')?.dataset.chart ?? 'operational']
        b.setAttribute('aria-pressed', chart.axes[b.dataset.index].value(point) === b.dataset.value)
      }
    }
  }
  return {
    reset,
    sync,
    buttons,
    get running() {
      return running
    },
  }
}
