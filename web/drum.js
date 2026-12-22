import { charts } from './space.js'

// Position is measured in detents. Eight tangent planes share a horizontal
// axis. Keep the turn count unwrapped even when a face comes round again.
const systemAt = (index) => (index % 2 ? 'categorical' : 'operational')
const wrap = (i) => ((i % 8) + 8) % 8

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

export function drumTurn(from, target, velocity = 0) {
  const distance = target - from
  // Carry the exact tangent into a new cubic Hermite segment. Shorten
  // very fast releases to prevent overshoot. A reversal can coast a
  // little in the old direction before pulling back to the new stop.
  const limit = velocity * distance > 0 ? 3 * Math.abs(distance) : 1
  const duration = Math.min(
    480,
    Math.max(100, 300 * Math.sqrt(Math.abs(distance))),
    velocity ? limit / Math.abs(velocity) : distance ? Infinity : 0,
  )
  const tangent = velocity * duration
  return (elapsed) => {
    if (elapsed >= duration) return { position: target, velocity: 0, moving: false }
    const t = elapsed / duration
    const rest = 1 - t
    return {
      position: from + distance * t * t * (3 - 2 * t) + tangent * t * rest ** 2,
      velocity: (6 * distance * t * rest + tangent * rest * (1 - 3 * t)) / duration,
      moving: true,
    }
  }
}

function field(system, axis, icon) {
  const { label, choices } = charts[system].axes[axis]
  const buttons = choices.map((choice) => {
    const text = choice.replace(/variant$/, '<span class="suffix">variant</span>')
    return `<button data-index="${axis}" data-value="${choice}" aria-label="${choice}" title="${choice}">${icon(choice)}<span>${text}</span></button>`
  })
  return `<td><div class="choice binary" data-dim="${axis}" role="group" aria-label="${label}">${buttons.join('')}</div></td>`
}
function headings(a, b, preview = '') {
  return `<thead><tr><td>${preview}</td><th scope="col">${a}</th><th scope="col">${b}</th></tr></thead>`
}
function facet(i, icon) {
  const system = systemAt(i)
  const categorical = system === 'categorical'
  const alternate = categorical ? 'Operational' : 'Categorical'
  const preview = `<button class="rowLabel peek" tabindex="-1" aria-label="${alternate}" title="${alternate}">
    ${icon(alternate)}<span>${categorical ? 'Op' : 'Cat'}</span></button>`
  const label = categorical ? 'Categorical' : 'Operational'
  return `<div class="facet" data-chart="${system}" style="--offset:${45 * i}deg">
    <table aria-label="${label} coordinates">
      ${categorical ? headings('Domain', 'Codomain', preview) : headings('Variance', 'Direction', preview)}
      <tbody><tr><th scope="row"><button class="rowLabel dial" aria-label="${label}" title="${label} · Drag or use ↑ and ↓ to change coordinates">
        ${icon(label)}<span>${categorical ? 'Cat' : 'Op'}</span></button></th>
        ${field(system, 1, icon)}${field(system, 2, icon)}</tr></tbody>
    </table>
  </div>`
}

export function setupDrum(root, icon, frames, reduced, prefs, change) {
  root.innerHTML = `<div id="chartPicker" class="drum" role="region" aria-label="Coordinate system" aria-description="Drag vertically or use the mouse wheel or up and down arrows.">
    <div class="rotor">${Array.from({ length: 8 }, (_, i) => facet(i, icon)).join('')}</div>
  </div>
  <table class="tensors">
    ${headings('Domain', 'Codomain')}
    <tbody><tr><th scope="row"><div class="rowLabel">${icon('Tensor')}<span>Tensor</span></div></th>${field('operational', 0, icon)}${field('operational', 3, icon)}</tr></tbody>
  </table>`
  const stage = root.querySelector('.drum')
  const rotor = stage.firstElementChild
  const faces = [...rotor.children]
  const previews = faces.map((face) => face.querySelector('.peek'))
  const buttons = [...root.querySelectorAll('[data-index]')]
  let position = 0,
    stop,
    target = 0,
    turnVelocity = 0,
    running = false,
    lastPoint

  function activate(index) {
    const current = faces[wrap(index)]
    const previous = document.activeElement
    const focus = rotor.contains(previous)
    stop = index
    const system = systemAt(index)
    root.classList.toggle('categorical', system === 'categorical')
    for (const face of faces) {
      const active = face === current
      face.classList.toggle('current', active)
      face.setAttribute('aria-hidden', !active)
      face.inert = !active
      const dial = face.querySelector('.dial')
      const step = wrap(faces.indexOf(face) - index)
      // WebKit can paint composited descendants through a hidden backface.
      // Only the current plane and its two neighbours reach the aperture.
      face.hidden = step > 1 && step < 7
      dial.tabIndex = active ? 0 : -1
      if (active) dial.dataset.system = system
      else delete dial.dataset.system
      for (const b of face.querySelectorAll('[data-index]')) {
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

  function draw(value) {
    position = value
    rotor.style.setProperty('--angle', position * 45 + 'deg')
    const nearest = Math.round(position)
    if (nearest !== stop) activate(nearest)
    // Lighting falls off continuously with each surface normal.
    for (let i = nearest - 1; i <= nearest + 1; i++) {
      const angle = ((position - i) * Math.PI) / 4
      const cosine = Math.cos(angle)
      const shade = (1 - cosine) * 9
      // Limit the alternate name to the heading aperture. Its leading
      // edge travels with the facet, so a second copy never trails the dial.
      const shift = (1 - cosine) / 2 - Math.sin(angle) / (2 * Math.tan(Math.PI / 8))
      previews[wrap(i)].style.clipPath = 'inset(0 0 calc(var(--face) * ' + Math.max(0, shift) + ') 0)'
      faces[wrap(i)].style.backgroundColor = 'color-mix(in srgb,var(--text) ' + shade + '%,var(--panel))'
    }
  }
  function reset(name) {
    frames.cancel('drum')
    running = false
    turnVelocity = 0
    drag = null
    replace = false
    stage.classList.remove('dragging')
    target = name === 'categorical' ? 1 : 0
    draw(target)
  }
  // Each drag contributes at most one history entry, no matter how
  // many chart boundaries it crosses. All updates use the shared clock.
  let drag,
    suppress = false,
    replace = false
  function publish(value, moving) {
    const old = stop
    draw(value)
    running = moving
    change(systemAt(stop), (1 - Math.cos(Math.PI * position)) / 2, moving, replace)
    if (stop !== old) replace = true
  }
  function snap(destination, velocity = turnVelocity) {
    frames.cancel('drum')
    target = destination
    const sample = drumTurn(position, target, velocity)
    let last = performance.now(),
      elapsed = 0
    function tick(now) {
      elapsed += Math.max(0, now - last) * prefs.speed
      last = Math.max(last, now)
      const turn = sample(reduced.matches ? Infinity : elapsed)
      turnVelocity = turn.velocity
      publish(turn.position, turn.moving)
      if (running) frames.queue('drum', tick)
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
    const label = e.target.closest('.rowLabel')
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
    // Arc length at the centre of the front face per 45 degree step.
    const travel = (rotor.offsetHeight * Math.PI) / (8 * Math.tan(Math.PI / 8))
    drag = {
      id: e.pointerId,
      x: e.clientX,
      y: e.clientY,
      last: e.clientY,
      travel,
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
      frames.cancel('drum')
    }
    const dt = e.timeStamp - d.time
    if (dt > 0) {
      const speed = (d.last - e.clientY) / (dt * d.travel)
      d.velocity = dt > 75 ? speed : 0.35 * d.velocity + 0.65 * speed
      d.last = e.clientY
      d.time = e.timeStamp
    }
    d.value = d.origin + dy / d.travel
    frames.queue('drum', () => publish(d.value, true))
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
    const coast = Math.max(-0.38, Math.min(0.38, velocity * 110))
    publish(d.value, true)
    snap(Math.round(d.value + coast), velocity / prefs.speed)
  }
  stage.onpointercancel = stage.onpointerup = release
  stage.onlostpointercapture = (e) => {
    if (e.target === stage) release(e)
  }
  window.addEventListener('blur', () => {
    if (drag) release({ pointerId: drag.id })
  })
  for (const b of root.querySelectorAll('.tensors button')) b.dataset.axis = b.dataset.index
  function sync(point) {
    if (point !== lastPoint) {
      lastPoint = point
      for (const b of buttons) {
        const chart = charts[b.closest('.facet')?.dataset.chart ?? 'operational']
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
