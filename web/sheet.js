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
    sheet.style.setProperty('--duration', reduced.matches ? '0ms' : 180 / prefs.speed + 'ms')
  }
  function snap(value) {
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
      const target =
        source ||
        (next.edge && $('geometry').querySelector('.hit[aria-pressed=true]')) ||
        document.activeElement
      dismiss(false)
      if (next.edge ? edgeChanged : selected) pending = { target, edge: next.edge }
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
  handle.onpointerdown = (e) => {
    if (!e.isPrimary || e.button !== 0) return
    cancel()
    swiped = false
    handle.setPointerCapture(e.pointerId)
    drag = { id: e.pointerId, y: e.clientY, height: sheet.offsetHeight }
  }
  handle.onpointermove = (e) => {
    if (e.pointerId !== drag?.id) return
    const distance = drag.y - e.clientY
    if (!swiped && Math.abs(distance) < 6) return
    swiped = true
    sheet.classList.add('dragging')
    sheet.style.height =
      Math.max(bar.offsetHeight, Math.min(root.clientHeight, drag.height + distance)) + 'px'
  }
  function release(e) {
    if (e.pointerId !== drag?.id) return
    const distance = drag.y - e.clientY
    drag = null
    sheet.classList.remove('dragging')
    sheet.style.removeProperty('height')
    if (e.type === 'pointerup' && swiped && Math.abs(distance) > 25) {
      const steps = Math.abs(distance) > root.clientHeight * 0.55 ? 2 : 1
      step(Math.sign(distance) * steps)
    }
  }
  handle.onpointerup = handle.onpointercancel = handle.onlostpointercapture = release
  // A downward swipe starting at the top of the document also dismisses
  // it. Leave native scrolling and slider gestures alone.
  let touch
  sheet.addEventListener(
    'touchstart',
    (e) => {
      const scroller = panel.hidden ? inspector : panel
      touch =
        e.touches.length === 1 &&
        !scroller.scrollTop &&
        !e.target.closest('button,input,select,textarea,#sheetBar')
          ? e.touches[0]
          : null
    },
    { passive: true },
  )
  sheet.addEventListener('touchend', (e) => {
    const t = e.changedTouches[0]
    if (touch && t.clientY - touch.clientY > 65 && Math.abs(t.clientX - touch.clientX) < 45) step(-1)
    touch = null
  })
  sheet.ontouchcancel = () => {
    touch = null
  }
  return { change, settled, motion, dismiss, cancel }
}
