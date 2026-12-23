import { expressions } from './formula.js'

// One non-modal surface. Its reserved grid track never changes height.
// The camera and coordinate controls remain operable outside the sheet.
export function setupSheet(prefs, reduced, endSample, setBoundary) {
  const $ = (id) => document.getElementById(id)
  const root = $('operations'),
    space = $('space'),
    sheet = $('sheet'),
    handle = $('sheetHandle'),
    caption = handle.firstElementChild,
    bar = $('sheetBar')
  const inspector = $('inspector'),
    panel = $('viewPanel'),
    trigger = $('viewToggle'),
    close = $('viewClose')
  const heading = close.parentNode
  let desktopScroll = 0, inspectorScroll = 0
  const groups = [...$('viewGroups').children], back = $('viewBack')
  const positions = new Map()
  let group, savedGroups, fullGroups, editing
  let compact,
    stacked,
    roomForSummary = false,
    folded = false,
    level = 0,
    title = '',
    formula = '',
    previous,
    pending,
    origin
  const focus = (el) => el?.focus({ preventScroll: true })
  function motion() {
    sheet.style.setProperty('--duration', reduced.matches ? '0ms' : 150 / prefs.speed + 'ms')
  }
  // Only the sheet animates --opening. Follow its native easing and
  // reversal without invalidating styles on the whole diagram each frame.
  let stageHalf, previewStop, boundaryFrame
  function boundaryAt(opening) {
    const overlap = opening - previewStop
    setBoundary(stacked && overlap > 0 ? stageHalf - overlap : Infinity)
  }
  function syncBoundary() {
    cancelAnimationFrame(boundaryFrame)
    if (!stacked) return setBoundary(Infinity)
    if (stageHalf == null) return
    if (gesture.opening != null) return boundaryAt(gesture.opening)
    const transition = sheet.getAnimations().find(a => a.transitionProperty === '--opening')
    if (!transition) return boundaryAt(Number(getComputedStyle(sheet).getPropertyValue('--opening')))
    const { effect } = transition
    const [start, end] = effect.getKeyframes().map(k => Number(k['--opening']))
    function followSnap() {
      const t = effect.getComputedTiming().progress ?? 1
      boundaryAt(start + (end - start) * t)
      if (t < 1) boundaryFrame = requestAnimationFrame(followSnap)
    }
    followSnap()
  }

  let indexHeight
  function scrollBounds() {
    if (panel.hidden) return
    const height = panel.clientHeight
    if (sheet.classList.contains('index')) {
      // Only the index hugs its contents. Inputs keep a fixed preview
      // height, even as an edit adds a reset action or reveals a hint.
      indexHeight = height + bar.offsetHeight + 1
      if (sheet.style.getPropertyValue('--index-stop') !== String(height)) {
        sheet.style.setProperty('--index-stop', height)
        syncBoundary()
      }
    }
    sheet.classList.toggle('moreAbove', panel.scrollTop > 0.5)
    sheet.classList.toggle('moreBelow', panel.scrollHeight - height - panel.scrollTop > 0.5)
  }
  const panelBounds = new ResizeObserver(scrollBounds)
  for (const el of [panel, ...panel.children]) panelBounds.observe(el)
  panel.addEventListener('scroll', scrollBounds)
  // The compact index, single-group preview and full editor all use
  // the same inputs. Preserve desktop disclosure state across resizes.
  function editor() {
    const adjusting = group && level === 1
    editing = level === 2 ? 'full' : group || 'index'
    sheet.classList.toggle('index', level === 1 && !group)
    sheet.classList.toggle('adjusting', !!adjusting)
    back.hidden = !adjusting
    caption.textContent = adjusting ? group.querySelector('summary').textContent : 'View settings'
    for (const section of groups) {
      section.classList.toggle('activeGroup', section === group)
      section.open = level === 1 ? section === group : section === group || fullGroups.includes(section)
    }
    if (adjusting) {
      $('viewImport').hidden = true
      $('viewStatus').textContent = ''
    }
    const start = level === 2 && group ? group.offsetTop - panel.offsetTop : 0
    panel.scrollTop = positions.get(editing) ?? start
    scrollBounds()
  }
  $('viewGroups').addEventListener('click', e => {
    const summary = e.target.closest('summary')
    if (!summary || !compact || level !== 1) return
    e.preventDefault()
    positions.delete('full')
    group = summary.parentElement
    snap(1)
    focus(handle)
  })
  back.onclick = () => {
    const previous = group.querySelector('summary')
    group = null
    snap(1)
    focus(previous)
  }
  // A full compact editor covers the drawing. Bring the same native
  // controls back to their adjustment stop before running a sample.
  function reveal(control) {
    if (!compact || level !== 2) return
    group = control.closest('details')
    snap(1)
    focus(control)
    control.scrollIntoView({ block: 'nearest' })
  }
  function snap(value) {
    endSample()
    // Record the outgoing scroll range before the next stop changes
    // the panel height or closes any disclosures.
    if (editing) {
      positions.set(editing, panel.scrollTop)
      if (editing === 'full') fullGroups = groups.filter(section => section.open)
    }
    gesture.reset()
    sheet.style.removeProperty('--opening')
    const operation = panel.hidden && !$('derived').hidden
    if (operation && value) folded = false
    const rest = operation && roomForSummary && !folded ? 1 : 0
    level = compact ? Math.max(value, rest) : 0
    sheet.classList.toggle('operation', operation)
    const previewing = operation || !!group
    root.dataset.sheet = ['collapsed', previewing ? 'preview' : 'half', 'expanded'][level]
    if (compact && !panel.hidden) editor()
    $('square').inert = compact && (operation || !panel.hidden) && level > 0 && (stacked || level === 2)
    if (operation && level) handle.setAttribute('aria-label', level === 1 ? 'Expand details' : 'Show preview')
    else if (!panel.hidden && group && level === 1)
      handle.setAttribute('aria-label', caption.textContent + ', expand all view settings')
    else handle.removeAttribute('aria-label')
    // An inert inspector cannot reliably supply an aria-describedby target.
    // Expose the formula on the handle only while the inspector is inert.
    if (operation && compact && !level) handle.setAttribute('aria-description', formula)
    else handle.removeAttribute('aria-description')
    if (operation && compact && level < 2) inspector.scrollTop = 0
    handle.setAttribute('aria-expanded', level > 0)
    inspector.inert = compact && (!level || !panel.hidden)
    motion()
    syncBoundary()
  }
  function settings(show, resizing = false) {
    const returning = !compact && !panel.hidden && !show
    if (returning) desktopScroll = panel.scrollTop
    if (show && !compact && !resizing) inspectorScroll = inspector.scrollTop
    panel.hidden = !show
    trigger.setAttribute('aria-expanded', show)
    if (!resizing) {
      $('viewImport').hidden = true
      $('viewStatus').textContent = ''
    }
    sheet.classList.toggle('settings', show)
    caption.textContent = show && compact ? 'View settings' : title
    handle.setAttribute('aria-controls', show ? 'viewPanel' : 'inspector')
    if (compact && show) {
      savedGroups = groups.filter(section => section.open)
      fullGroups = savedGroups
      positions.clear()
      bar.append(close)
      panel.scrollTop = 0
    } else if (close.parentNode !== heading) {
      heading.append(close)
      editing = group = null
      back.hidden = true
      sheet.classList.remove('index', 'adjusting')
      for (const section of groups) {
        section.open = savedGroups.includes(section)
        section.classList.remove('activeGroup')
      }
    }
    if (!compact && show) panel.scrollTop = desktopScroll
    if (returning) inspector.scrollTop = inspectorScroll
  }
  function dismiss(restore = true) {
    pending = null
    // Explicitly folding the summary lasts until the space changes or
    // the user opens it again. Outside interactions return to its rest.
    if (restore && panel.hidden && level === 1 && sheet.classList.contains('operation')) folded = true
    const target = panel.hidden ? origin : trigger
    settings(false)
    snap(0)
    if (restore)
      focus(
        target?.isConnected && target.getClientRects().length && !sheet.contains(target) ? target : handle,
      )
    origin = null
  }
  // Work in the actual grid below the navbar and safe areas. Allow a
  // 480px stage and a 340px inspector, with 500px for controls and study.
  // A shallow window can still fit two compact columns (240px + 272px).
  function layout(width, height) {
    const useSheet = width < 480 + 340 || height < 500
    const stack = useSheet && (width < 240 + 272 || height >= 500)
    if (useSheet === compact && stack === stacked) return
    roomForSummary = folded = false
    if (compact && useSheet && !panel.hidden) {
      stacked = stack
      root.classList.toggle('stacked', stacked)
      $('square').inert = stacked || level === 2
      return
    }
    const showingSettings = !panel.hidden
    const active = document.activeElement
    const focusedGroup = panel.contains(active) && active.closest('details')
    const importing = !$('viewImport').hidden
    if (!showingSettings) dismiss(false)
    else if (!compact) desktopScroll = panel.scrollTop
    compact = useSheet
    stacked = stack
    root.classList.toggle('stacked', stacked)
    root.classList.toggle('compact', compact)
    if (showingSettings) {
      settings(true, true)
      if (compact && focusedGroup && !active.matches('summary')) group = focusedGroup
      snap(importing ? 2 : 1)
      if (panel.contains(active) || active === handle || active === close) {
        const target = active.getClientRects().length ? active : compact ? handle : close
        focus(target)
        if (target === active) target.scrollIntoView({ block: 'nearest' })
      }
    } else snap(0)
  }
  // Cover only the controls and handle when stacked. Otherwise stay
  // in the right column, below the selectors wherever possible.
  let preview = 0
  function measure() {
    const height = root.getBoundingClientRect().height
    if (!height) return
    layout(root.clientWidth, height)
    if (!compact) return syncBoundary()
    // Share the actual grid centre, including container-query gaps, with
    // the equation. The selector tracks never move with the sheet.
    const [left, right] = [...$('selectors').querySelectorAll('.tensors .choice')].map(
      el => el.getBoundingClientRect(),
    )
    const grid = $('selectors').getBoundingClientRect()
    sheet.style.setProperty('--arrow-x', (left.right + right.left) / 2 - grid.left + 'px')
    // The formula needs its full orbit below the two-line interpretation.
    // Measure from the actual last row, including the selector gutter.
    const available = root.getBoundingClientRect().bottom - grid.bottom -
      parseFloat(getComputedStyle($('selectors')).marginBottom)
    const minimum = 160
    const fits = !stacked && available >= minimum
    preview = stacked
      ? height - $('space').getBoundingClientRect().height
      : Math.min(181, Math.max(minimum, available))
    sheet.style.setProperty('--preview', preview + 'px')
    const collapsed = bar.offsetHeight + 1
    // Pixel distances keep integer stops exact even on short landscapes.
    previewStop = preview - collapsed
    sheet.style.setProperty('--preview-stop', previewStop)
    sheet.style.setProperty('--overlap-stop', available - collapsed)
    sheet.style.setProperty('--half-stop', height / 2 - collapsed)
    sheet.style.setProperty('--full-stop', height - collapsed)
    // In stacked layouts the preview meets the bottom of the stage.
    stageHalf = (height - preview) / 2
    syncBoundary()
    if (fits !== roomForSummary) {
      roomForSummary = fits
      folded = false
      if (panel.hidden && !$('derived').hidden && level < 2) snap(0)
    }
  }
  const bounds = new ResizeObserver(measure)
  for (const el of [root, $('space'), $('selectors')]) bounds.observe(el)

  // Each state change replaces the pending request. The motion clock
  // calls settled only after both the last turn and the last light wave.
  function change(next, source) {
    const edgeChanged = previous?.edge !== next.edge
    const selected = source || (previous && previous.point !== next.point)
    const changedView = previous?.projection !== next.projection || previous?.system !== next.system
    title = next.edge ? next.edge.a.className + ' ↔ ' + next.edge.b.className : next.point.className
    formula = next.edge ? '' : expressions(next.point).join(' → ')
    if (previous?.point !== next.point || edgeChanged) inspectorScroll = inspector.scrollTop = 0
    pending = null
    if (panel.hidden && level === 1 && (source || roomForSummary) && !next.edge && !edgeChanged) {
      if (source) origin = source
    } else if (compact && (selected || edgeChanged || changedView)) {
      dismiss(false)
      if (source) pending = { target: source, edge: next.edge }
    }
    if (panel.hidden) caption.textContent = title
    if (compact && !level && !next.edge) handle.setAttribute('aria-description', formula)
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
  for (const event of ['pointerdown', 'wheel', 'keydown', 'dblclick', 'click'])
    space.addEventListener(event, cancel, true)
  trigger.onclick = () => {
    if (!panel.hidden) return dismiss()
    cancel()
    settings(true)
    snap(1)
    focus(compact ? handle : close)
  }
  $('sheetClose').onclick = close.onclick = () => dismiss()
  const inSettings = target => trigger.contains(target) || panel.contains(target)
  // The camera filters clicks after drags and pinches during capture.
  // A desktop editor stays available while testing the controls and vertices.
  space.addEventListener('click', (e) => {
    if (panel.hidden || inSettings(e.target)) return
    if (!compact && e.target.closest('button,#gizmo,[data-point]')) return
    dismiss(false)
  })
  document.addEventListener(
    'pointerdown',
    (e) => {
      if (inSettings(e.target) || (compact && sheet.contains(e.target))) return
      if (!panel.hidden && (space.contains(e.target) || $('theme').contains(e.target))) return
      if (!compact && $('square').contains(e.target)) return
      if (panel.hidden && level === 1 && roomForSummary && sheet.classList.contains('operation')) return
      if (root.dataset.sheet === 'preview' && e.target.closest('#vertices button,#skeleton circle[data-point]'))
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
  function step(delta = level === 2 ? -1 : 1) {
    cancel()
    if (!level) origin = handle
    if (level + delta <= 0) dismiss()
    else snap(Math.min(2, level + delta))
  }
  const gesture = bindSheetGestures({
    root, sheet, handle, step,
    scroller: () => compact && (panel.hidden ? inspector : panel),
    level: () => level,
    stops(height) {
      cancel()
      const middle = group || sheet.classList.contains('operation') ? height - preview :
        !panel.hidden && indexHeight ? height - Math.min(height / 2, indexHeight) : height / 2
      return [height - bar.offsetHeight - 1, middle, 0]
    },
    move(opening) {
      cancelAnimationFrame(boundaryFrame)
      sheet.style.setProperty('--opening', opening)
      boundaryAt(opening)
    },
    release(next, cancelled) {
      if (cancelled) snap(level)
      else if (next === 0) dismiss()
      else snap(next)
    },
  })
  return {
    measure,
    reveal,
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

// A handle moves between ordered stops, from folded to fully open. Each
// view owns the available stops, scroll area and effects of settling.
export function bindSheetGestures({ root, sheet, handle, scroller, level, stops: positions, step, move, release }) {
  let drag
  handle.onkeydown = (e) => {
    if (e.key !== 'ArrowDown' && e.key !== 'ArrowUp') return
    e.preventDefault()
    step(e.key === 'ArrowUp' ? 1 : -1)
  }
  let swiped = false
  handle.onclick = (e) => {
    if (swiped && e.detail) return
    step()
  }
  // Read the live transform once at grab time (including mid-snap).
  // Subsequent samples share this geometry for translation and title motion.
  function begin(id, y, time) {
    const stops = positions(sheet.offsetHeight)
    const start = sheet.getBoundingClientRect().top - root.getBoundingClientRect().top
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
    move(d.stops[0] - d.offset, d.stops[0])
  }
  function end(time, cancelled) {
    const d = drag
    drag = null
    if (!d?.active) return
    const current = level()
    if (cancelled) return release(current, true)
    const velocity = time - d.time < 85 ? Math.max(-2, Math.min(2, d.velocity)) : 0
    const travel = d.offset - d.stops[current]
    const predicted = d.offset + velocity * 110
    let next = d.stops.reduce(
      (best, y, i) => (Math.abs(y - predicted) < Math.abs(d.stops[best] - predicted) ? i : best),
      current,
    )
    if (next === current && (Math.abs(velocity) > 0.45 || Math.abs(travel) > Math.min(48, d.stops[0] * 0.18))) {
      next = Math.max(0, Math.min(d.stops.length - 1, current - Math.sign(Math.abs(velocity) > 0.45 ? velocity : travel)))
    }
    release(next, false)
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
      const content = scroller()
      touch =
        e.touches.length === 1 &&
        content && content.scrollTop <= 0 &&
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
    get opening() {
      return drag?.active ? drag.stops[0] - drag.offset : null
    },
    reset() {
      drag = touch = null
      sheet.classList.remove('dragging')
    },
  }
}
