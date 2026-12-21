// One non-modal surface. Its reserved grid track never changes height.
// The camera and coordinate controls remain operable outside the sheet.
export function setupSheet(prefs, reduced) {
  const $ = (id) => document.getElementById(id)
  const root = $('operations'),
    sheet = $('sheet'),
    handle = $('sheetHandle'),
    bar = $('sheetBar')
  const inspector = $('inspector'),
    panel = $('viewPanel'),
    trigger = $('viewToggle'),
    close = $('viewClose')
  const toolbar = panel.parentNode,
    heading = close.parentNode
  const stacked = matchMedia('(orientation: portrait) and (max-width: 1024px)')
  const phone = matchMedia('(max-width: 780px), (max-height: 560px)')
  let compact,
    level = 0,
    title = '',
    previous,
    pending,
    origin,
    drag
  const focus = (el) => el?.focus({ preventScroll: true })
  function motion() {
    sheet.style.setProperty('--duration', reduced.matches ? '0ms' : 150 / prefs.speed + 'ms')
  }
  function snap(value) {
    drag = null
    sheet.classList.remove('dragging')
    sheet.style.removeProperty('transform')
    level = compact ? value : 0
    root.dataset.sheet = ['collapsed', 'half', 'expanded'][level]
    handle.setAttribute('aria-expanded', level > 0)
    inspector.inert = compact && (!level || !panel.hidden)
    motion()
  }
  function settings(show) {
    panel.hidden = !show
    trigger.setAttribute('aria-expanded', show)
    $('viewImport').hidden = true
    $('viewStatus').textContent = ''
    sheet.classList.toggle('settings', compact && show)
    handle.textContent = show && compact ? 'View settings' : title
    handle.setAttribute('aria-controls', show ? 'viewPanel' : 'inspector')
    if (compact && show) {
      bar.append(close)
      panel.scrollTop = 0
    } else if (close.parentNode !== heading) heading.append(close)
  }
  function dismiss(restore = true) {
    pending = null
    const target = panel.hidden ? origin : trigger
    settings(false)
    snap(0)
    if (restore)
      focus(
        target?.isConnected && target.getClientRects().length && !sheet.contains(target) ? target : handle,
      )
    origin = null
  }
  function layout() {
    dismiss(false)
    compact = stacked.matches || phone.matches
    root.classList.toggle('stacked', stacked.matches)
    root.classList.toggle('compact', compact)
    ;(compact ? sheet : toolbar).append(panel)
    snap(0)
  }
  layout()
  for (const query of [stacked, phone]) query.addEventListener('change', layout)

  // Each state change replaces the pending request. The motion clock
  // calls settled only after both the last turn and the last light wave.
  function change(next, source) {
    const edgeChanged = previous?.edge !== next.edge
    const selected = source || (previous && previous.point !== next.point)
    const changedView = previous?.projection !== next.projection || previous?.system !== next.system
    title = next.edge ? next.edge.a.className + ' ↔ ' + next.edge.b.className : next.point.className
    if (selected || edgeChanged) inspector.scrollTop = 0
    pending = null
    if (compact && (selected || edgeChanged || changedView)) {
      dismiss(false)
      if (source) pending = { target: source, edge: next.edge }
    }
    if (panel.hidden) handle.textContent = title
    previous = next
  }
  function settled() {
    if (!pending || !compact || root.hidden) return
    const { target, edge } = pending
    pending = null
    origin = edge ? $('geometry').querySelector('.hit[aria-pressed=true]') || target : target
    snap(1)
    if (edge || target?.matches(':focus-visible')) focus(handle)
  }
  function cancel() {
    pending = null
  }
  for (const id of ['drawing', 'gizmo', 'cameraReset']) {
    for (const event of ['pointerdown', 'wheel', 'keydown', 'dblclick', 'click'])
      $(id).addEventListener(event, cancel, true)
  }
  trigger.onclick = () => {
    if (!panel.hidden) return dismiss()
    cancel()
    settings(true)
    snap(1)
    focus(compact ? handle : panel.querySelector('summary'))
  }
  $('sheetClose').onclick = close.onclick = () => dismiss()
  document.addEventListener(
    'pointerdown',
    (e) => {
      if (trigger.contains(e.target) || panel.contains(e.target) || (sheet.contains(e.target) && compact))
        return
      if (level || !panel.hidden) dismiss(false)
    },
    true,
  )
  document.addEventListener('keydown', (e) => {
    if (root.hidden || $('modal').open || e.key !== 'Escape') return
    cancel()
    if (level || !panel.hidden) {
      e.preventDefault()
      dismiss()
    }
  })
  panel.onkeydown = (e) => {
    if (e.key !== 'Escape') e.stopPropagation()
  }
  function step(delta) {
    cancel()
    if (!level) origin = handle
    if (level + delta <= 0) dismiss()
    else snap(Math.min(2, level + delta))
  }
  handle.onkeydown = (e) => {
    if (e.key !== 'ArrowDown' && e.key !== 'ArrowUp') return
    e.preventDefault()
    step(e.key === 'ArrowUp' ? 1 : -1)
  }
  let swiped = false
  handle.onclick = (e) => {
    if (swiped && e.detail) return
    step(level === 2 ? -1 : 1)
  }
  // Read the live transform once at grab time (including mid-snap).
  // All pointer and touch samples after that write a translation only.
  function begin(id, y, time) {
    cancel()
    const height = sheet.offsetHeight
    const start = sheet.getBoundingClientRect().top - root.getBoundingClientRect().top
    const stops = [height - bar.offsetHeight - 1, height / 2, 0]
    drag = { id, y, time, start, stops, velocity: 0, last: y, offset: start, active: false }
  }
  function follow(y, time) {
    const d = drag
    if (!d.active && Math.abs(y - d.y) < 4) return
    d.active = true
    const dt = time - d.time
    if (dt > 0) d.velocity = 0.3 * d.velocity + (0.7 * (y - d.last)) / dt
    d.last = y
    d.time = time
    d.offset = Math.max(0, Math.min(d.stops[0], d.start + y - d.y))
    sheet.classList.add('dragging')
    sheet.style.transform = 'translateY(' + d.offset + 'px)'
  }
  function end(time, cancelled) {
    const d = drag
    drag = null
    if (!d?.active) return
    if (cancelled) return snap(level)
    const velocity = time - d.time < 85 ? Math.max(-2, Math.min(2, d.velocity)) : 0
    const travel = d.offset - d.stops[level]
    const predicted = d.offset + velocity * 110
    let next = d.stops.reduce(
      (best, y, i) => (Math.abs(y - predicted) < Math.abs(d.stops[best] - predicted) ? i : best),
      level,
    )
    if (next === level && (Math.abs(velocity) > 0.45 || Math.abs(travel) > Math.min(48, d.stops[0] * 0.18))) {
      next = Math.max(0, Math.min(2, level - Math.sign(Math.abs(velocity) > 0.45 ? velocity : travel)))
    }
    if (next === 0) dismiss()
    else snap(next)
  }
  handle.onpointerdown = (e) => {
    if (!e.isPrimary || e.button !== 0) return
    swiped = false
    handle.setPointerCapture(e.pointerId)
    begin(e.pointerId, e.clientY, e.timeStamp)
  }
  handle.onpointermove = (e) => {
    if (e.pointerId !== drag?.id) return
    follow(e.clientY, e.timeStamp)
    swiped = drag.active
  }
  handle.onpointerup =
    handle.onpointercancel =
    handle.onlostpointercapture =
      (e) => {
        if (e.pointerId === drag?.id) end(e.timeStamp, e.type !== 'pointerup')
      }
  // Claim only downward, predominantly vertical movement at scrollTop zero.
  // All other gestures, especially range inputs, stay with the browser.
  let touch
  sheet.addEventListener(
    'touchstart',
    (e) => {
      const scroller = panel.hidden ? inspector : panel
      touch =
        e.touches.length === 1 &&
        scroller.scrollTop <= 0 &&
        !e.target.closest('button,input,select,textarea,a,#sheetBar')
          ? { origin: e.touches[0], time: e.timeStamp }
          : null
    },
    { passive: true },
  )
  sheet.addEventListener(
    'touchmove',
    (e) => {
      if (!touch || e.touches.length !== 1) return
      const t = e.touches[0]
      if (!drag) {
        const dx = t.clientX - touch.origin.clientX,
          dy = t.clientY - touch.origin.clientY
        if (Math.abs(dy) + Math.abs(dx) < 3) return
        if (dy <= Math.abs(dx) || !e.cancelable) {
          touch = null
          return
        }
        begin('content', touch.origin.clientY, touch.time)
      }
      if (drag.id !== 'content') return
      if (e.cancelable) e.preventDefault()
      follow(t.clientY, e.timeStamp)
    },
    { passive: false },
  )
  for (const event of ['touchcancel', 'touchend'])
    sheet.addEventListener(event, (e) => {
      touch = null
      if (drag?.id === 'content') end(e.timeStamp, event === 'touchcancel')
    })
  return {
    change,
    settled,
    motion,
    dismiss,
    cancel,
    get compact() {
      return compact
    },
  }
}
