import { charts, otherChart } from './space.js'

// Position is measured in detents. Eight tangent planes share a horizontal
// axis. Keep the turn count unwrapped even when a face comes round again.
const systemAt = (index) => (index % 2 ? 'categorical' : 'operational')
const wrap = (i) => ((i % 8) + 8) % 8

function field(system, axis, icon) {
  const { label, choices } = charts[system].axes[axis]
  const buttons = choices.map((choice) => {
    const text = choice.replace(/variant$/, '<i>variant</i>')
    return `<button data-index="${axis}" data-value="${choice}" aria-label="${choice}" title="${choice}">${icon(choice)}<span>${text}</span></button>`
  })
  return `<td><div class="choice binary" data-dim="${axis}" role="group" aria-label="${label}">${buttons.join('')}</div></td>`
}
function headings(a, b) {
  return `<thead><tr><td></td><th scope="col">${a}</th><th scope="col">${b}</th></tr></thead>`
}
function facet(i, icon) {
  const system = systemAt(i)
  const categorical = system === 'categorical'
  const label = categorical ? 'Categorical' : 'Operational'
  return `<div class="facet" data-chart="${system}" style="transform:rotateX(${-45 * i}deg) translateZ(var(--apothem))">
    <table aria-label="${label} coordinates">
      ${categorical ? headings('Domain', 'Codomain') : headings('Variance', 'Direction')}
      <tbody><tr><th scope="row"><button class="dial" aria-label="${label}" title="${label} · Drag or use ↑ and ↓ to change coordinates">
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
    <tbody><tr><th scope="row">Tensor</th>${field('operational', 0, icon)}${field('operational', 3, icon)}</tr></tbody>
  </table>
  <div class="readout" aria-live="polite"></div>`
  const stage = root.querySelector('.drum')
  const rotor = stage.firstElementChild
  const faces = [...rotor.children]
  const buttons = [...root.querySelectorAll('[data-index]')]
  const summary = root.querySelector('.readout')
  let position = 0,
    stop,
    target = 0,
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
      for (const field of face.querySelectorAll('.choice')) field.inert = !active
      const dial = face.querySelector('.dial')
      const step = wrap(faces.indexOf(face) - index)
      // WebKit can paint composited descendants through a hidden backface.
      // Cull the three planes entirely outside the aperture.
      face.hidden = step > 2 && step < 6
      dial.dataset.step = step === 7 ? -1 : step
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
    const names = system === 'categorical' ? ['Variance', 'Direction'] : ['Domain', 'Codomain']
    summary.innerHTML = names
      .map((name, i) => name + ' <span data-derived="' + (i + 1) + '"></span>')
      .join(' · ')
  }

  function draw(value) {
    position = value
    rotor.style.transform = 'translateZ(calc(-1 * var(--apothem))) rotateX(' + position * 45 + 'deg)'
    const nearest = Math.round(position)
    if (nearest !== stop) activate(nearest)
    // Lighting falls off continuously with each surface normal.
    for (let i = nearest - 2; i <= nearest + 2; i++) {
      const shade = (1 - Math.cos(((position - i) * Math.PI) / 4)) * 9
      faces[wrap(i)].style.backgroundColor = 'color-mix(in srgb,var(--text) ' + shade + '%,var(--panel))'
    }
  }
  function reset(name) {
    frames.cancel('drum')
    running = false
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
  function snap(destination, velocity = 0) {
    frames.cancel('drum')
    target = destination
    const from = position,
      distance = target - from
    const duration = Math.min(680, 520 * Math.sqrt(Math.abs(distance)))
    // A monotone cubic Hermite segment carries the release velocity
    // into the chosen stop, with zero velocity at the detent.
    const slope = Math.max(0, Math.min(3, (velocity * duration) / (distance || 1)))
    let last = performance.now(),
      elapsed = 0
    function tick(now) {
      elapsed += Math.max(0, now - last) * prefs.speed
      last = Math.max(last, now)
      const t = reduced.matches || !duration ? 1 : Math.min(1, elapsed / duration)
      const u = t * t * (3 - 2 * t) + slope * t * (1 - t) ** 2
      publish(t === 1 ? target : from + distance * u, t < 1)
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
    const dial = e.target.closest('.dial')
    if (!dial) return
    const offset = Number(dial.dataset.step)
    if (!offset) return step(1)
    replace = false
    snap(stop + offset)
  }
  stage.onkeydown = (e) => {
    if (e.key !== 'ArrowUp' && e.key !== 'ArrowDown') return
    e.preventDefault()
    step(e.key === 'ArrowUp' ? -1 : 1)
  }
  let wheelAt = -Infinity,
    wheelSign = 0
  stage.addEventListener(
    'wheel',
    (e) => {
      if (!e.deltaY || e.ctrlKey || e.metaKey || Math.abs(e.deltaX) > Math.abs(e.deltaY)) return
      e.preventDefault()
      const sign = Math.sign(e.deltaY)
      // Treat a trackpad's inertial tail as part of the same notch.
      if (sign !== wheelSign || e.timeStamp - wheelAt > 95 || e.deltaMode || Math.abs(e.deltaY) >= 90)
        step(sign)
      wheelSign = sign
      wheelAt = e.timeStamp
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
    snap(Math.round(d.value + coast), velocity)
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
    const other = charts[otherChart(systemAt(stop))]
    for (const span of summary.children) span.textContent = other.axes[span.dataset.derived].value(point)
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
