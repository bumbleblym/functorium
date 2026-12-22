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
      <tbody><tr><th scope="row"><button class="dial" aria-label="${label}" title="${label} · Change coordinates">
        ${icon(label)}<span>${categorical ? 'Cat' : 'Op'}</span></button></th>
        ${field(system, 1, icon)}${field(system, 2, icon)}</tr></tbody>
    </table>
  </div>`
}

export function setupDrum(root, icon, frames, reduced, prefs, change) {
  root.innerHTML = `<div id="chartPicker" class="drum" role="region" aria-label="Coordinate system">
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
    target = name === 'categorical' ? 1 : 0
    draw(target)
  }
  function turn(delta) {
    const from = position
    target += delta
    const start = performance.now()
    running = true
    function tick(now) {
      const t = reduced.matches ? 1 : Math.min(1, (Math.max(0, now - start) * prefs.speed) / 520)
      draw(t === 1 ? target : from + (target - from) * t * t * (3 - 2 * t))
      running = t < 1
      change(systemAt(stop), (1 - Math.cos(Math.PI * position)) / 2, running)
      if (running) frames.queue('drum', tick)
    }
    frames.cancel('drum')
    tick(start)
  }
  stage.onclick = (e) => {
    const dial = e.target.closest('.dial')
    if (dial) turn(Number(dial.dataset.step) === -1 ? -1 : 1)
  }
  stage.onkeydown = (e) => {
    if (e.key !== 'ArrowUp' && e.key !== 'ArrowDown') return
    e.preventDefault()
    turn(e.key === 'ArrowUp' ? -1 : 1)
  }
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
    turn,
    reset,
    sync,
    buttons,
    get running() {
      return running
    },
  }
}
