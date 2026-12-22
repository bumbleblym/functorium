// Exact critically damped response shared by switches and chart slides.
// Time is in seconds. A unit step settles in approximately 195 ms.
export function spring(from, speed, target, time) {
  if (Number.isFinite(time)) {
    const omega = 42
    const delta = from - target
    const tangent = speed + omega * delta
    const decay = Math.exp(-omega * time)
    const position = time ? target + (delta + tangent * time) * decay : from
    const velocity = (speed - omega * tangent * time) * decay
    if (Math.abs(position - target) >= 0.003 || Math.abs(velocity) >= 0.12)
      return { position, velocity, moving: true }
  }
  return { position: target, velocity: 0, moving: false }
}

// The two hit areas follow the committed value. The highlight and aperture
// over the captions move. Keep velocity when a press or a selection reverses.
export function setupToggles(root, frames, reduced, prefs) {
  const controls = [...root.querySelectorAll('.binary')].map((group) => {
    const row = group.closest('.chart')
    const other =
      row &&
      [...root.querySelectorAll('.chart [data-dim="' + group.dataset.dim + '"]')].find(
        (field) => field !== group,
      )
    return { group, row, other, velocity: 0 }
  })
  const moving = new Set()
  function paint(c) {
    c.group.style.setProperty('--position', c.x)
    c.other?.style.setProperty('--other', c.x)
  }
  function settle(c) {
    c.x = c.target
    c.velocity = 0
    moving.delete(c)
    paint(c)
  }
  function tick(time) {
    for (const c of moving) {
      const dt = (Math.max(0, time - c.time) * prefs.speed) / 1000
      c.time = Math.max(time, c.time)
      const state = spring(c.x, c.velocity, c.target, dt)
      if (reduced.matches || !state.moving) settle(c)
      else {
        c.x = state.position
        c.velocity = state.velocity
        paint(c)
      }
    }
    if (moving.size) frames.queue('switches', tick)
  }
  function aim(c, target, animate) {
    if (c.target === target && !moving.has(c)) return
    c.target = target
    if (c.x == null || !animate || reduced.matches || (c.row && !c.row.classList.contains('current'))) {
      settle(c)
      return
    }
    if (!moving.has(c)) {
      c.time = performance.now()
      moving.add(c)
      frames.queue('switches', tick)
    }
  }

  // Observe the native press without stealing capture from the coordinate
  // slide or the nested-layer hold. Only a valid click commits a value.
  let press, cancelled
  function finish(cancel) {
    if (!press) return
    const { control } = press
    if (cancel) cancelled = control
    press = null
    aim(control, control.selected, true)
  }
  for (const control of controls) {
    const { group } = control
    group.addEventListener('pointerdown', (e) => {
      if (!e.isPrimary || e.button || !e.target.closest('button')) return
      finish(true)
      cancelled = null
      press = { control, id: e.pointerId, bounds: e.target.closest('button').getBoundingClientRect() }
      if (!reduced.matches) aim(control, control.selected ? 0.93 : 0.07, true)
    })
    group.addEventListener(
      'click',
      (e) => {
        if (cancelled === control && e.detail) {
          e.preventDefault()
          e.stopImmediatePropagation()
        }
        cancelled = null
      },
      true,
    )
  }
  function track(e) {
    if (e.pointerId !== press?.id) return
    const { left, right, top, bottom } = press.bounds
    const outside = e.clientX < left || e.clientX > right || e.clientY < top || e.clientY > bottom
    if (outside || e.type !== 'pointermove') finish(outside || e.type !== 'pointerup')
  }
  for (const event of ['pointermove', 'pointerup', 'pointercancel'])
    window.addEventListener(event, track, true)
  window.addEventListener('lostpointercapture', (e) => {
    if (e.pointerId === press?.id) finish(true)
  })
  window.addEventListener('blur', () => finish(true))
  return function sync(animate = true) {
    for (const control of controls) {
      control.selected = Number(control.group.lastElementChild.getAttribute('aria-pressed') === 'true')
      if (press?.control !== control || reduced.matches) aim(control, control.selected, animate)
    }
  }
}
