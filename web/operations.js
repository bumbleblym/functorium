import { icon } from './icons.js'
import { setupToggles } from './toggles.js'
import { setupCoordinates } from './coordinates.js'
import { setupFormula } from './formula.js'
import { setupSheet } from './sheet.js'
import { setupPreferences, accentOn, canvasBrightness } from './preferences.js'
import { depthBands, surfaces, paintFaces, paintHalo, layerOpacity, extraDensity } from './surfaces.js'
import { setupEdges } from './edges.js'
import { neighbourhood } from './atlas.js'
import { slotOf } from './model.js'
import { binaryProvider, renderStudy, studyFor } from './study.js'
import { makeLights } from './light.js'
import { setupCamera } from './camera.js'
import { vertexOpacity, vertexRadius, edgeClarity, shadeNames, smoothstep, textSize } from './labels.js'
import {
  charts,
  vertices,
  projectSpace,
  viewportRadius,
  labelGap,
  defaultInnerScale,
  createEversion,
  labelFade,
  shortestWaves,
  markerFrame,
  placeNames,
} from './space.js'

const $ = (id) => document.getElementById(id)
const motionQuery = matchMedia('(prefers-reduced-motion: reduce)')

// One clock. Advance every live timeline before committing either view.
// Camera input can arrive several times between two display frames.
function scheduler(render) {
  const jobs = new Map()
  let raf,
    running = false,
    cameraDirty = false
  function request() {
    if (!raf) raf = requestAnimationFrame(run)
  }
  function run(time) {
    raf = null
    running = true
    for (const [name, job] of [...jobs]) {
      jobs.delete(name)
      job(time)
    }
    running = false
    render(cameraDirty)
    cameraDirty = false
  }
  return {
    queue(name, job) {
      jobs.set(name, job)
      request()
    },
    cancel(name) {
      jobs.delete(name)
    },
    get cameraMoving() {
      return cameraDirty || jobs.has('camera')
    },
    refresh(defer) {
      if (defer || running) {
        cameraDirty = true
        if (!running) request()
      } else render(true)
    },
  }
}

export function setupOperations(update, openModal) {
  const { prefs, reduced, configure, appearanceChanged, setInnerDefault, compassChanged } =
    setupPreferences(refreshPreferences, motionQuery)
  function refreshPreferences() {
    sheet.motion()
    syncToggles()
    const modeChanged = $('gizmo').dataset.mode !== prefs.compass
    if (modeChanged || camera.size !== prefs.compassSize || space.dataset.labels !== prefs.labelSize)
      measure()
    else if (viewport) measureInner()
    paintStyle()
    if (!prefs.propagation) {
      lights.stop()
      route = null
    }
    if (point && reduced.matches) formula(point, 0)
    if (sample?.hidden) endSample()
    else if (reduced.matches && animation) move(false)
    else paint()
  }
  const space = $('space')
  const sheet = setupSheet(prefs, reduced, endSample, setBoundary)
  let selectionSource
  new MutationObserver(() => {
    appearanceChanged()
    paintStyle()
    paint()
  }).observe(document.documentElement, {
    attributes: true,
    attributeFilter: ['class'],
  })
  const drawing = $('drawing')
  function paintStyle() {
    const light = document.documentElement.classList.contains('light')
    drawing.style.setProperty('--rear-dashes', prefs.hiddenEdges === 'Dashed' ? '4 4' : 'none')
    drawing.style.setProperty('--bridge-dashes', prefs.bridges === 'Dashed' ? '4 5' : 'none')
    $('operations').style.setProperty('--accent', accentOn(prefs.accent, Number(light)))
    drawing.style.setProperty('--ink-boost', extraDensity(prefs.faceOpacity / 100))
    drawing.style.setProperty('--weight', prefs.thickness + 'px')
    drawing.style.setProperty('--rear', prefs.hiddenOpacity / 100)
  }
  paintStyle()
  const focusName = document.createElement('span')
  focusName.id = 'focusName'
  focusName.setAttribute('aria-hidden', 'true')
  drawing.append(focusName)
  const svg = $('geometry')
  let point, projection, system, chart, wires
  const turn = createEversion()
  let lastTurnTime = 0,
    sumShare = 0,
    nested = 0,
    animation = 0

  const element = (tag) => document.createElementNS(svg.namespaceURI, tag)
  const polygons = Array.from({ length: 12 }, () => element('polygon'))
  svg.append(...polygons)
  const lines = charts.operational.edges.map(() => ({
    parts: [],
    classes: new Set(['cubeEdge']),
    toggle(name, on) {
      if (this.classes.has(name) === on) return
      if (on) this.classes.add(name)
      else this.classes.delete(name)
      for (const part of this.parts) part.classList.toggle(name, on)
    },
  }))

  function surface() {
    const layer = element('svg')
    layer.setAttribute('aria-hidden', 'true')
    $('skeleton').append(layer)
    return layer
  }
  // Keep a path in each occupied (depth band, edge) slot. Moving
  // endpoints only change d. No SVG shadow trees to rebuild on rotation.
  const bands = []
  function paintWires(projected, order, selected) {
    // Shorten only ink. A chart exchange can lift the marker off its
    // corner, so release the clearance as the marker moves away.
    const corner = projected.get(selected.p.op)
    const clearance = Math.max(0, selected.radius + 1.75 -
      Math.hypot(corner.px - selected.p.px, corner.py - selected.p.py))
    for (const band of bands) if (band) band.used = 0
    wires.forEach(({ a, b }, i) => {
      const line = lines[i],
        u = projected.get(a),
        v = projected.get(b)
      line.parts.length = 0
      if (!u.opacity || !v.opacity) return
      const dx = v.px - u.px,
        dy = v.py - u.py,
        length = Math.hypot(dx, dy)
      const xy = (t) => u.px + t * dx + ',' + (u.py + t * dy)
      const trim = length ? Math.min(1, clearance / length) : 0
      const depth = (u.depth / u.scale + v.depth / v.scale) / 2
      const present = Math.min(u.opacity, v.opacity)
      const classes = [...line.classes].join(' ')
      order.split(u, v, (index, start, end) => {
        // Intersect each depth band with the remaining screen interval.
        // Keep the original arclength for dash phase, even across bands.
        if (u === corner) start = Math.min(end, Math.max(start, trim))
        if (v === corner) end = Math.max(start, Math.min(end, 1 - trim))
        if (!bands[index]) {
          const svg = surface()
          svg.style.zIndex = 3 * index + 1
          bands[index] = { svg, used: 0, paths: [] }
        }
        const band = bands[index]
        const part = (band.paths[i] ??= element('path'))
        band.used |= 1 << i
        if (!part.parentNode) {
          part.dataset.wire = i
          band.svg.append(part)
        }
        if (part.getAttribute('class') !== classes) part.setAttribute('class', classes)
        if (part.dataset.layer !== line.layer) part.dataset.layer = line.layer
        if (part.depth !== depth) {
          part.depth = depth
          part.style.setProperty('--depth', depth)
        }
        if (part.present !== present) {
          part.present = present
          part.style.setProperty('--present', present)
        }
        const path = 'M' + xy(start) + 'L' + xy(end)
        if (part.path !== path) {
          part.path = path
          part.setAttribute('d', path)
        }
        if (line.classes.has('rear') || line.layer === 'bridge') part.style.strokeDashoffset = -start * length
        line.parts.push(part)
      })
    })
    bands.forEach(({ paths, used }) =>
      paths.forEach((part, i) => {
        if (!(used & (1 << i)) && part.parentNode) part.remove()
      }),
    )
  }

  const frames = scheduler((cameraDirty) => {
    if (cameraDirty) {
      cancelPreview()
      edgeView.clearPreview()
      camera.orient()
    }
    if (cameraDirty || geometryChanged || slideDirty || !cache) paint()
    else if (layerChanged) paintLayer(cache)
    else {
      if (feedbackDirty) updateNames?.()
      lights.draw(cache.projected, route, waveTime, chart, cache.order)
    }
    feedbackDirty = false
    slideDirty = false
    if (settling) finish()
    else if (!animation && !picker.running) drawing.classList.remove('moving')
  })
  const formula = setupFormula(frames, prefs, reduced)
  const camera = setupCamera(drawing, frames, reduced, prefs, Object.values(charts).map(c => c.axes), compassChanged)
  let geometryChanged, layerChanged, settling
  let binding, updateNames
  const marks = new Map()
  const nodes = new Map()
  const slots = vertices.map((key) => {
    const dot = element('circle')
    dot.setAttribute('aria-hidden', 'true')
    const button = document.createElement('button')
    $('vertices').append(button)
    return { key, dot, button }
  })

  // Dot strokes and label padding can overlap on the inner cube. Use the
  // closest projected centre through the entire shared hit area, regardless
  // of SVG paint order. Coincident vertices retain separate text controls.
  const pickable = []
  function nearest(event, fallback) {
    const { left, top } = viewport
    const x = event.clientX - left,
      y = event.clientY - top
    // Keep the full label hit area except immediately over another dot.
    let best = event.currentTarget === marks.get(fallback).button ? 5 ** 2 : Infinity
    let choice
    for (const p of pickable) {
      const distance = (p.px - x) ** 2 + (p.py - y) ** 2
      if (distance < best || (distance === best && choice && p.depth > choice.depth)) {
        best = distance
        choice = p
      }
    }
    return choice?.op ?? fallback
  }

  let selectedClass, selectedOperation
  function markSelection(button, op) {
    button.setAttribute('aria-pressed', op === point)
    const binary = op.providers.includes(selectedClass) || op.operation === selectedOperation
    const unit = op.unitProviders.includes(selectedClass) || op.unit === selectedOperation
    button.classList.toggle('provided', binary)
    button.classList.toggle('unitProvided', unit)
  }
  function bindSlots(next) {
    updateNames = null
    binding = next
    wires = binding.edges
    wires.forEach(({ a, axis }, i) => {
      lines[i].layer = axis === 3 ? 'bridge' : a.codomain.tensor
    })
    for (const slot of slots) {
      const { key, dot, button } = slot
      const op = binding.identity(key)
      nodes.set(op, button)
      marks.set(op, slot)
      dot.dataset.layer = op.codomain.tensor
      button.dataset.point = op.id
      button.dataset.layer = op.codomain.tensor
      markSelection(button, op)
      button.textContent = op.className
      button.title = [
        op.className,
        op.relatedClass ? 'Provided by ' + op.relatedClass : 'open question',
        op.variance,
        op.direction,
        op.signature,
      ]
        .filter(Boolean)
        .join(' · ')
      button.setAttribute('aria-label', button.title)
      dot.dataset.point = op.id
      button.onfocus = () => {
        if (!touch) hover(op)
      }
      let pressed
      for (const el of [dot, button]) {
        el.onpointerdown = (event) => {
          pressed = nearest(event, op)
        }
        el.onclick = (event) => {
          const chosen = event.detail ? (pressed ?? nearest(event, op)) : op
          select(chosen, marks.get(chosen).button)
          pressed = null
        }
        // Real movement only. Reprojection under a stationary cursor can
        // generate enter/leave events, and taps synthesize mouse events.
        el.onpointermove = (event) => {
          if (event.buttons || event.pointerType === 'touch' || frames.cameraMoving) return
          const target = nearest(event, op)
          if (target !== preview) hover(target)
        }
        el.onpointerleave = () => hover(null)
      }
      button.onblur = () => {
        hover(null)
      }
    }
  }

  const edgeView = setupEdges(
    svg,
    lines,
    marks,
    (change, source) => {
      selectionSource = source
      update(change)
    },
    () => updateNames?.(),
    () => viewport,
    () => frames.cameraMoving,
  )
  const lights = makeLights(svg, nodes)
  for (const { dot } of slots) surface().append(dot)
  let route,
    waveTime = 0,
    categoricalShare = 0

  function select(next, source) {
    selectionSource = source
    update({ point: next, edge: null })
  }

  // A hold is a momentary inspection. Never push a route or change the
  // selected vertex. Capture keeps release and cancellation local.
  let holding = false
  let cancelHold = () => {}
  window.addEventListener('blur', () => cancelHold())
  function bindTensor(button) {
    let press,
      suppress = false
    function finish(cancel = false) {
      if (!press) return
      suppress = cancel || holding
      clearTimeout(press.timer)
      press = null
      cancelHold = () => {}
      holding = false
      hover(null)
      paint()
    }
    button.onpointerdown = (e) => {
      suppress = false
      if (projection !== 'nested' || e.button !== 0 || !e.isPrimary) return
      cancelHold()
      cancelHold = () => finish(true)
      button.setPointerCapture(e.pointerId)
      hover(null)
      press = {
        id: e.pointerId,
        x: e.clientX,
        y: e.clientY,
        timer: setTimeout(() => {
          holding = true
          paint()
        }, 450),
      }
    }
    button.onpointermove = (e) => {
      if (e.pointerId === press?.id && Math.hypot(e.clientX - press.x, e.clientY - press.y) > 8) finish(true)
    }
    button.onpointerup =
      button.onpointercancel =
      button.onlostpointercapture =
        (e) => {
          if (e.pointerId === press?.id) finish(e.type !== 'pointerup')
        }
    button.oncontextmenu = (e) => {
      if (press) e.preventDefault()
    }
    button.addEventListener(
      'click',
      (e) => {
        if (suppress && e.detail) e.stopImmediatePropagation()
        suppress = false
      },
      true,
    )
  }
  const selectors = $('selectors')
  let slideDirty = false,
    fromSlide = false
  const picker = setupCoordinates(selectors, frames, reduced, prefs, (name, blend, running, replace) => {
    sheet.cancel()
    cancelPreview()
    categoricalShare = blend
    slideDirty = true
    if (system !== name) {
      fromSlide = true
      update({ system: name }, replace)
      fromSlide = false
    }
    if (running) drawing.classList.add('moving')
    if (reduced.matches || !running) {
      paint()
      slideDirty = false
      if (!animation) drawing.classList.remove('moving')
    }
  })

  const syncToggles = setupToggles($('operations'), frames, reduced, prefs)
  for (const button of picker.buttons) {
    const axis = Number(button.dataset.index)
    const target = () => (button.getAttribute('aria-pressed') === 'true' ? null : chart.flip(point, axis))
    button.onclick = () => {
      if (target()) select(target())
    }
    button.onpointerenter = (e) => {
      if (e.pointerType !== 'touch' && !e.buttons && !holding && !picker.running) hover(target())
    }
    button.onfocus = () => {
      if (!touch && button.matches(':focus-visible')) hover(target())
    }
    button.onpointerleave = button.onblur = () => hover(null)
    if (axis === 3) bindTensor(button)
  }
  const modes = [...$('operations').querySelectorAll('[data-projection]')]
  for (const button of modes)
    button.onclick = () => {
      if (projection !== button.dataset.projection) update({ projection: button.dataset.projection })
    }

  // A reversible 120 ms ramp per affected operation. Only its ink and
  // radius change. The scheduler reuses the cached occlusion order.
  const feedback = new Map()
  let preview = null, feedbackDirty = false, touch = false
  function advanceFeedback(now) {
    let moving = false
    for (const [op, state] of feedback) {
      const dt = Math.max(0, now - state.time) * prefs.speed / 120
      state.time = Math.max(now, state.time)
      const goal = Number(op === preview)
      state.t = reduced.matches ? goal : Math.min(1, Math.max(0, state.t + (goal ? dt : -dt)))
      state.amount = smoothstep(0, 1, state.t)
      if (state.t !== goal) moving = true
      else if (!goal) feedback.delete(op)
    }
    feedbackDirty = true
    if (moving) frames.queue('feedback', advanceFeedback)
  }
  function cancelPreview() {
    if (preview || feedback.size) hover(null, true)
  }
  window.addEventListener('pointerdown', (e) => {
    touch = e.pointerType === 'touch'
    if (touch) cancelPreview()
  }, true)
  window.addEventListener('keydown', () => { touch = false }, true)
  window.addEventListener('pointercancel', cancelPreview, true)
  window.addEventListener('blur', cancelPreview)

  function hover(hovered, reset = false) {
    const target = hovered ?? point
    if (!target) return
    if (reset) {
      frames.cancel('feedback')
      feedback.clear()
      preview = null
    } else if (hovered !== preview) {
      const now = performance.now()
      if (preview) feedback.get(preview).time = now
      if (hovered) {
        const state = feedback.get(hovered) ?? { t: 0, amount: 0 }
        state.time = now
        feedback.set(hovered, state)
      }
      preview = hovered
      advanceFeedback(now)
    }
    for (const [op, { dot, button }] of marks) {
      dot.classList.toggle('active', op === hovered)
      button.classList.toggle('active', op === hovered)
    }
    wires.forEach(({ a, b }, i) => {
      const adjacent = a === target || b === target
      const connecting = hovered && adjacent && (a === point || b === point)
      lines[i].toggle('preview', !!hovered && adjacent)
      lines[i].toggle('adjacent', adjacent)
      lines[i].toggle('connecting', !!connecting)
    })
    updateNames?.()
  }

  let viewport, cache
  // Share the label font and shaping with the browser, including hidden
  // operations. Measure only on resize, font load or a label size change.
  const ruler = document.createElement('div')
  ruler.className = 'nameMetrics'
  ruler.setAttribute('aria-hidden', 'true')
  const samples = vertices.map((op) => {
    const span = document.createElement('span')
    span.textContent = op.className
    ruler.append(span)
    return [op, span]
  })
  drawing.append(ruler)
  function measure() {
    space.dataset.labels = prefs.labelSize
    $('gizmo').dataset.mode = prefs.compass
    const { width, height, left, top } = drawing.getBoundingClientRect()
    if (!width || !height) {
      viewport = null
      return
    }
    const landscape = $('operations').matches('.compact:not(.stacked)')
    const corners = []
    camera.measure()
    if (landscape) {
      for (const el of space.querySelectorAll('.spaceToolbar > *')) {
        const r = el.getBoundingClientRect()
        corners.push({ left: r.left - left, right: r.right - left, bottom: r.bottom - top })
      }
    }
    const widths = new Map(samples.map(([op, sample]) => [op, textSize(sample).width]))
    viewport = {
      width,
      height,
      widths,
      corners,
      // The compass shares the drawing in both compact orientations.
      compass: $('operations').classList.contains('compact') && camera.compass,
      stacked: $('operations').classList.contains('stacked'),
      left,
      top,
      productWidth: Math.ceil(
        Math.max(...vertices.filter((op) => op.codomain.tensor === 'Product').map((op) => widths.get(op))),
      ),
      sumWidth: Math.ceil(
        Math.max(...vertices.filter((op) => op.codomain.tensor === 'Sum').map((op) => widths.get(op))),
      ),
      labelHeight: textSize(samples[0][1]).height,
    }
    measureInner()
  }
  function measureInner() {
    setInnerDefault(defaultInnerScale({
      ...viewport, perspective: prefs.perspective, vertexRadius: prefs.radius,
    }))
  }
  function markerStyle(name, amount) {
    const { dot, button, prominent, p, opacity } = name
    if (dot.feedback !== amount) {
      dot.feedback = amount
      dot.style.setProperty('--feedback', amount)
      button.style.setProperty('--feedback', amount)
    }
    const radius = name.radius ?? vertexRadius(prefs.radius, name.z, amount, false)
    // Preserve the existing pick discs, independent of visual depth
    // and hover. The transparent stroke extends half its width outward.
    const hit = 9 + prefs.radius * (prominent ? 17 / 12 : 1)
    if (dot.radius !== radius || dot.hit !== hit) {
      dot.radius = radius
      dot.hit = hit
      dot.setAttribute('r', radius)
      dot.style.strokeWidth = 2 * (hit - radius) + 'px'
    }
    const alpha = opacity + amount * (p.exposed * p.opacity - opacity)
    name.marker.radius = radius
    name.marker.ink = alpha
    if (dot.ink !== alpha) {
      dot.ink = alpha
      dot.style.opacity = alpha
    }
  }

  let previousBackdrop
  function backdrop() {
    const light = document.documentElement.classList.contains('light')
    const brightness = canvasBrightness(light, sumShare)
    const key = [light, brightness, prefs.accent, prefs.rearOpacity]
    if (previousBackdrop && key.every((v, i) => v === previousBackdrop.key[i])) return previousBackdrop
    const canvas = 'color-mix(in srgb,white ' + brightness * 100 + '%,#111112)'
    space.style.backgroundColor = canvas
    $('vertices').style.setProperty('--canvas', canvas)
    $('gizmo').style.setProperty('--canvas', canvas)
    space.classList.toggle('bright', light)
    const ink = accentOn(prefs.accent, brightness)
    if (ink !== previousBackdrop?.ink) space.style.setProperty('--ink', ink)
    return (previousBackdrop = { key, ink, light, canvas, rearInk: prefs.rearOpacity / 100 })
  }
  function paint() {
    if (!viewport || !point) return
    const { width: w, height: h, widths, labelHeight } = viewport
    const { angle, face } = turn
    const frameBinding = chart.binding(angle, face?.axis ?? 0)
    const fade = labelFade(angle)
    drawing.classList.toggle('everting', fade < 1)
    $('vertices').style.setProperty('--fade', fade)
    lights.fade(fade)
    if (binding !== frameBinding) {
      bindSlots(frameBinding)
      edgeView.bind(wires)
      hover(null, true)
    }
    const backdropState = backdrop()
    const options = {
      perspective: prefs.perspective,
      nested,
      innerRatio: prefs.inner / 100,
      vertexRadius: prefs.radius,
    }
    const active =
      nested === 1
        ? 1
        : nested || (projection === 'nested' && !turn.running)
          ? chart.coordinates.get(point)[3]
          : binding.layer
    const key = [viewport, camera.pose, camera.zoom, chart, angle, face, active, ...Object.values(options)]
    const moved = !cache || key.some((item, i) => cache.key[i] !== item)
    const changed = moved || cache.blend !== categoricalShare
    if (moved) {
      // Fit only on lens, projection or viewport changes. The camera
      // quaternion, current selection and layer contrast never enter it.
      const fitKey = [camera.zoom, ...Object.values(options)]
      if (!viewport.fitKey || fitKey.some((v, i) => v !== viewport.fitKey[i])) {
        viewport.fitKey = fitKey
        viewport.radius = viewportRadius(w, h, camera.zoom, { ...viewport, ...options })
      }
      const radius = viewport.radius
      if (drawing.dataset.radius !== String(radius)) drawing.dataset.radius = radius
      const frame = projectSpace(
        angle,
        nested,
        camera.pose,
        face ?? { axis: 0, sign: 1 },
        active,
        chart,
        sumShare,
        options,
      )
      const projected = new Map()
      for (const v of frame) {
        const button = nodes.get(v.op)
        if (button.hidden === !!v.opacity) button.hidden = !v.opacity
        Object.assign(v, {
          px: w / 2 + v.x * radius,
          py: h / 2 + v.y * radius,
          width: widths.get(v.op),
          height: labelHeight,
        })
        projected.set(v.op, v)
      }
      const solid = surfaces(chart, projected)
      cache = { key, radius, projected, solid }
    }
    if (changed) {
      // A chart exchange moves identities and depth planes. The faces,
      // edge endpoints and uninterrupted hit paths remain stationary.
      cache.blend = categoricalShare
      cache.markers = markerFrame(cache.projected, system, categoricalShare)
      placeNames(cache.projected, cache.markers, system, categoricalShare, labelGap, h, w, viewport.corners)
      cache.order = depthBands(cache.markers, true)
    }
    const { radius, projected, markers, solid, order } = cache
    const chosen = markers.get(point).opacity ? markers.get(point) : markers.get(chart.flip(point, 3))
    const names = (cache.names = new Map())
    // The drawing and stage share a centre. Relative text bounds stay
    // independent of toolbars, viewport offsets and the sheet position.
    const ordered = []
    updateNames = () => {
      let hint = ''
      for (const name of ordered) {
        const { button, named, ink, clarity, p } = name
        const amount = feedback.get(p.op)?.amount ?? 0
        markerStyle(name, amount)
        name.focus = button.matches(':focus-visible')
        const paired = button.classList.contains('paired')
        // Restore available contrast before applying physical occlusion.
        const rest = named ? ink : 0
        const weight = named || name.focus ? amount : 0
        name.base = clarity * (paired && named ? 1 : rest + weight * (p.opacity - rest))
      }
      shadeNames(ordered, fade)
      for (const { button, alpha, focus } of ordered) {
        if (focus && !alpha) hint = button.textContent
        button.classList.toggle('unnamed', !alpha)
        if (button.alpha !== alpha) {
          button.style.setProperty('--visibility', alpha)
          button.alpha = alpha
        }
      }
      if (focusName.textContent !== hint) focusName.textContent = hint
      camera.shade(ordered)
    }
    for (const p of markers.values()) {
      const { op, px, py, depth, opacity, scale } = p
      const { button, dot } = marks.get(op)
      if (!opacity) {
        dot.style.pointerEvents = 'none'
        dot.ink = 0
        dot.style.opacity = 0
        dot.style.setProperty('--present', 0)
        dot.classList.remove('selected', 'counterpart')
        button.classList.remove('chosen', 'counterpart')
        continue
      }
      const selected = p === chosen
      const counterpart = holding && op === chart.flip(point, 3)
      dot.classList.toggle('counterpart', counterpart)
      button.classList.toggle('counterpart', counterpart)
      const { x, y } = p.label
      const z = depth / (Math.sqrt(3) * scale)
      const named =
        prefs.labels === 'All' ||
        (prefs.labels === 'Front' && solid.front.has(op)) ||
        (prefs.labels === 'Selected' && (selected || counterpart))
      const name = {
        button, dot, p, z, prominent: selected || counterpart, named, clarity: 1,
        x: x - w / 2, y: y - h / 2, width: p.width, height: p.height, depth,
        marker: { x: px - w / 2, y: py - h / 2, width: 0, height: 0 },
      }
      ordered.push(name)
      if (name.prominent) name.radius = vertexRadius(prefs.radius, z, fade, true)
      names.set(op, name)
      button.classList.toggle('chosen', selected)

      if (changed) {
        button.style.transform = 'translate(' + x + 'px,' + y + 'px) translate(-50%,-50%)'
        const band = order.rank(depth)
        button.style.zIndex = 3 * band + 3
        dot.parentNode.style.zIndex = 3 * band + 2
        // Suppress a covered dot and its hit area, never its nearer partner.
        let exposed = 1
        for (const other of markers.values()) {
          if (!other.opacity || other.depth <= depth) continue
          const squared = (px - other.px) ** 2 + (py - other.py) ** 2
          if (squared >= 36) continue
          const distance = Math.sqrt(squared)
          const cover = other.opacity * smoothstep(0, 0.1, other.depth - depth)
          exposed = Math.min(exposed, 1 - cover * (1 - smoothstep(2, 6, distance)))
        }
        if (dot.divisor !== p.divisor) {
          dot.divisor = p.divisor
          dot.dataset.divisor = p.divisor
        }
        dot.setAttribute('cx', px)
        dot.setAttribute('cy', py)
        p.exposed = exposed
        dot.style.setProperty('--present', exposed * opacity)
        dot.style.setProperty('--depth', depth / scale)
      }
      if (selected) dot.style.setProperty('--fade', fade)
      dot.classList.toggle('selected', selected)
    }
    ordered.sort((a, b) => b.depth - a.depth)
    // Visibility is a property of the physical edge. Changes in focus
    // and selection can emphasize a name but cannot exchange its ends.
    for (const { a, b, axis } of chart.edges) {
      if (axis === 3) continue
      const left = names.get(a),
        right = names.get(b)
      if (!left || !right) continue
      left.clarity = Math.min(left.clarity, edgeClarity(left.p, right.p, radius))
      right.clarity = Math.min(right.clarity, edgeClarity(right.p, left.p, radius))
    }
    wires.forEach(({ a, b, axis }, i) => {
      if (changed) lines[i].toggle('rear', axis !== 3 && solid.hidden(a, b))
    })
    if (changed || cache.selected !== chosen) {
      paintWires(projected, order, names.get(chosen.op))
      cache.selected = chosen
    }
    paintLayer(cache, backdropState, moved)
  }

  // Both sets of projected boxes use the stage centre as their origin.
  // Update only labels entering or leaving the moving clearance band.
  let sheetTop = Infinity
  function shadeBoundary(label, box) {
    const ink = smoothstep(1.75, 6.75, sheetTop - box.y - box.height / 2)
    if ((label.sheetInk ?? 1) === ink) return
    label.sheetInk = ink
    label.style.setProperty('--sheet-ink', ink)
    label.classList.toggle('sheetCovered', !ink)
  }
  function setBoundary(top) {
    if (sheetTop === top) return
    sheetTop = top
    if (!cache?.names) return
    for (const { label, box } of camera.tips) if (box) shadeBoundary(label, box)
    for (const name of cache.names.values()) shadeBoundary(name.button, name)
  }

  // A layer transfer changes contrast but no coordinates, splits or depth planes.
  function paintLayer(
    { projected, names, solid, order },
    { light, canvas, rearInk } = backdrop(),
    changed = false,
  ) {
    for (const v of projected.values()) {
      v.emphasis = holding ? 1 : 1 - nested * (v.op.codomain.tensor === 'Product' ? sumShare : 1 - sumShare)
    }
    const coatings = paintFaces(polygons, solid.faces, prefs, sumShare, nested, light, changed, canvas)
    const { width, height } = viewport
    function paintLabel(label, box) {
      shadeBoundary(label, box)
      paintHalo(label, box, coatings, width, height)
    }
    for (const { label, box } of camera.tips)
      if (box) paintLabel(label, box)
    pickable.length = 0
    for (const name of names.values()) {
      const { p, dot, prominent } = name
      paintLabel(name.button, name)
      const emphasis = projected.get(p.op).emphasis
      // Both layers share the same depth range for text. Only actual
      // overlaps and end-on edges can reduce a selected name's contrast.
      const depthInk = prominent ? 1 : vertexOpacity(p.depth / Math.sqrt(3), rearInk)
      name.ink = p.opacity * emphasis * depthInk
      // A layer can become invisible without any change of coordinates.
      // Native SVG hits and the nearest-centre tie breaker must agree.
      const alpha = p.exposed * p.opacity * layerOpacity(emphasis, prefs)
      const target = alpha > 0 && p.opacity >= 0.5
      if (target) pickable.push(p)
      dot.style.pointerEvents = target ? 'all' : 'none'
      name.opacity = alpha
    }
    let hitsChanged = changed
    wires.forEach(({ a, b, axis }, i) => {
      const u = projected.get(a),
        v = projected.get(b),
        line = lines[i]
      const present = Math.min(u.opacity, v.opacity)
      const opacity = axis === 3 ? prefs.bridgeOpacity / 100 : layerOpacity(u.emphasis, prefs)
      const omitted =
        opacity === 0 ||
        (axis === 3
          ? prefs.bridges === 'Hidden'
          : line.classes.has('rear') && (prefs.hiddenEdges === 'Hidden' || prefs.hiddenOpacity === 0))
      if (line.classes.has('omitted') !== omitted) {
        line.toggle('omitted', omitted)
        hitsChanged = true
      }
      const alpha = present * opacity
      for (const part of line.parts)
        if (part.alpha !== alpha) {
          part.alpha = alpha
          part.style.opacity = alpha
        }
    })
    updateNames()
    if (hitsChanged) edgeView.paint(projected)
    lights.draw(projected, route, waveTime, chart, order)
  }
  // Samples borrow the same clocks and projected layers as real changes.
  // Only show() can commit a point. No sample calls the route writer.
  const sum = $('previewSum'), eversion = $('replayEversion'), trace = $('replayTrace')
  let sample
  const selectedLayer = () => Number(point.codomain.tensor === 'Sum')
  function indicate(control) {
    sample = control
    sum.setAttribute('aria-pressed', sample === sum)
    for (const button of [eversion, trace]) {
      const playing = button === sample
      button.classList.toggle('playing', playing)
      button.textContent = (playing ? 'Stop ' : 'Replay ') + (button === trace ? 'trace' : 'turn')
    }
  }
  function endSample() {
    if (!sample) return
    indicate(null)
    move(false)
  }
  for (const control of [sum, eversion, trace]) {
    control.onclick = () => {
      const stop = control === sample
      endSample()
      if (stop || control.hidden) return
      sheet.reveal(control)
      indicate(control)
      if (control === trace) {
        // Traverse all three spatial axes, ending at the real selection.
        const opposite = [0, 1, 2].reduce((op, axis) => chart.flip(op, axis), point)
        move(true, opposite)
      } else move(control === eversion, null, 1 - selectedLayer())
    }
  }
  const panel = $('viewPanel')
  panel.addEventListener('toggle', e => {
    if (sample && !e.target.open && e.target.contains(sample)) endSample()
  }, true)
  for (const event of ['focusin', 'pointerdown']) panel.addEventListener(event, e => {
    if (sample && !sample.closest('details').contains(e.target)) endSample()
  })
  function finish() {
    settling = false
    animation = 0
    route = null
    lights.stop()
    if (!picker.running) drawing.classList.remove('moving')
    geometryChanged = layerChanged = false
    if (sample === eversion && sumShare !== selectedLayer()) return move(true)
    if (sample && sample !== sum) indicate(null)
    sheet.settled()
  }

  function move(animate, previous, endSum = selectedLayer()) {
    lights.stop()
    route =
      prefs.propagation && animate && !reduced.matches && previous && previous !== point
        ? shortestWaves(chart, previous, point)
        : null
    if (route) lights.start(route)
    frames.cancel('motion')
    settling = false
    const endNested = projection === 'nested' ? 1 : 0
    const startSum = sumShare
    const startNested = nested
    const motion = animate && !reduced.matches
    let last = performance.now(),
      elapsed = 0
    // A chart switch or a new operation need not restart an in-flight
    // turn. The clock advances only from animation frames.
    if (!motion || (!turn.running && (nested || endNested))) {
      turn.reset(endNested ? 0 : endSum)
    } else {
      if (!turn.running) lastTurnTime = last
      turn.request(endSum, camera.pose)
    }
    const spinning = turn.running
    const count = route?.waves.length ?? 0
    const mobile = sheet.compact
    const turnDuration = mobile ? 300 : 520
    const propagation = mobile ? 130 * count : 100 + count * 145
    const duration = Math.max(
      startNested === endNested ? 0 : 200,
      spinning ? turnDuration : 0,
      count ? propagation : mobile ? 140 : 180,
    )
    function tick(time, initial = false) {
      const oldAngle = turn.angle,
        oldNested = nested,
        oldSum = sumShare
      elapsed += Math.max(0, time - last) * prefs.speed
      last = Math.max(time, last)
      if (turn.running && time > lastTurnTime) {
        turn.advance((time - lastTurnTime) * prefs.speed * (1000 / turnDuration), camera.pose)
        lastTurnTime = time
      }
      const t = Math.min(1, elapsed / duration)
      const progress = t * t * (3 - 2 * t)
      waveTime = t * (count + 0.44) - 0.09
      sumShare = spinning ? turn.sum : t === 1 ? endSum : startSum + (endSum - startSum) * progress
      nested = spinning ? 0 : t === 1 ? endNested : startNested + (endNested - startNested) * progress
      geometryChanged = oldAngle !== turn.angle || oldNested !== nested
      layerChanged = sumShare !== oldSum
      if (initial) paint()
      // Finish a running eversion before splitting the two layers.
      if (spinning && !turn.running && endNested) return move(true)
      if (turn.running || t < 1) {
        animation = 1
        frames.queue('motion', tick)
      } else if (initial) finish()
      else settling = true
    }
    const visible = !$('derived').hidden && $('viewPanel').hidden
    formula(point, visible && motion ? duration : 0, last)
    if (motion && (spinning || sumShare !== endSum || nested !== endNested || route)) {
      drawing.classList.add('moving')
      tick(last, true)
    } else {
      elapsed = duration
      tick(last, true)
    }
  }

  const resize = () => {
    measure()
    paint()
  }
  // Fitting the drawing needs the compass envelope. Measure both once
  // even if the stage, drawing and font metrics all changed together.
  const bounds = new ResizeObserver(resize)
  for (const el of [space, drawing, camera.ruler]) bounds.observe(el)
  // The viewport can move without changing dimensions (e.g. safe insets).
  window.addEventListener('resize', () => {
    if (!viewport) return
    const { left, top } = drawing.getBoundingClientRect()
    Object.assign(viewport, { left, top })
  })
  document.fonts.addEventListener('loadingdone', resize)
  motionQuery.addEventListener('change', () => {
    configure()
    if (prefs.transitions !== 'System') return
    sheet.motion()
    syncToggles()
    if (sample?.hidden) endSample()
    else if (point && reduced.matches && sample !== sum) move(false)
  })
  const notation = () =>
    openModal(
      'notation',
      `
    <div class="modalTop">${icon('book')}<h2>Each cube edge changes a single setting</h2>
      <button data-close class="iconBtn" aria-label="Close notation">${icon('close')}</button>
    </div>
    <div class="modalBody">
      <p>Each corner represents an operation on 2 inputs or outputs, together with its unit or counit. For example, Apply pairs results. Its unit pairs with another input without changing that input’s values.</p>
      <h3>4 settings determine a type</h3>
      <dl>
        <dt>Product ×</dt><dd>A product holds both values in a pair. Its unit is the type with a single value.</dd>
        <dt>Sum +</dt><dd>A sum holds a single value tagged Left or Right. Its unit is Void, the type with no total values.</dd>
        <dt>Domain</dt><dd>This selects the product or sum inside the functor, such as a list of pairs.</dd>
        <dt>Codomain</dt><dd>This selects the product or sum outside the functor, such as a pair of lists.</dd>
        <dt>Orientation</dt><dd>Id keeps arrows. Dual reverses them.</dd>
        <dt>Variance</dt><dd>Matching orientations map results forward with fmap. Opposite orientations adapt inputs with contramap.</dd>
        <dt>Lax</dt><dd>The arrow points to the combination inside the functor, as in pairing 2 lists.</dd>
        <dt>Oplax</dt><dd>The arrow runs the other way, as in unzipping a list of pairs. A counit removes a unit after splitting.</dd>
      </dl>
      <h3>Names describe how the inputs fit together</h3>
      <dl>
        <dt><code>Apply</code></dt><dd>Apply pairs results.</dd>
        <dt><code>Alt</code></dt><dd>Alt combines alternatives.</dd>
        <dt><code>Divise</code></dt><dd>Divise sends each component of a pair to its own consumer.</dd>
        <dt><code>Decide</code></dt><dd>Decide uses a tag to choose a consumer.</dd>
        <dt><code>Sum</code> prefix</dt><dd>The outer combination is Either.</dd>
        <dt><code>Un</code> prefix</dt><dd>The arrow runs backwards. Reversing the type alone does not guarantee an inverse.</dd>
        <dt>Open question</dt><dd>No single class in this catalogue supplies the operation. A class link gives a construction. Its laws still need checking.</dd>
      </dl>
      <h3>Interaction</h3>
      <dl>
        <dt>Compare</dt><dd>Click a line or Tab to it and press Enter or Space.</dd>
        <dt>View settings</dt><dd>Adjust legibility and motion. Increase fade to make an element fainter. The nested view adds controls for the inner cube and its connections.</dd>
        <dt>Nested cubes</dt><dd>Tap the codomain tensor to switch layers. Hold either option to see both. Select a connecting edge to compare them.</dd>
        <dt>Single cube</dt><dd>Switch the codomain tensor to turn the cube inside out.</dd>
        <dt>Atlas</dt><dd>Use the layers icon at the top left to choose a chart. On the Cube, the adjacent buttons switch between single and nested cubes.</dd>
        <dt>Coordinate system</dt><dd>The wheel switches between Operational and Categorical. Drag vertically, tap a name, scroll or use ↑ and ↓. The operation stays selected.</dd>
        <dt>Rotate</dt><dd>Drag the cube or compass. Select a compass tip to face it.</dd>
        <dt>Zoom</dt><dd>Scroll or pinch over either view.</dd>
        <dt>Details</dt><dd>On small screens, tap or drag the handle for details. Use the arrow keys to adjust the sheet or Escape to dismiss.</dd>
        <dt>Keyboard</dt><dd>Focus the cube or compass. Arrows orbit, [ ] roll, + and − zoom.</dd>
        <dt>Reset</dt><dd>Double-click, choose Reset or press 0.</dd>
      </dl>
    </div>`,
    )

  function show(next, animate) {
    endSample()
    cancelHold()
    if (!fromSlide && (!animate || next.system !== system)) {
      picker.reset(next.system)
      categoricalShare = next.system === 'categorical' ? 1 : 0
    }
    const switched = system !== next.system
    system = next.system
    chart = charts[system]
    camera.legend(chart.axes)
    if (!point || (animate && !viewport)) {
      // The first selection and an immediate gesture need the grid now.
      // On return from another view, the sheet and drawing observers
      // measure the revealed grid before paint, including hidden resizes.
      sheet.measure()
      measure()
    }
    const previous = point
    point = next.point
    sum.hidden = !!selectedLayer()
    const current = chart.binding(turn.angle, turn.face?.axis ?? 0)
    const nextClass = next.focused ? slotOf(next.selected) : null
    const highlight = next.operation ?? (nextClass || next.edge ? null : point.operation)
    const changed = previous !== point || selectedClass !== nextClass || selectedOperation !== highlight
    selectedClass = nextClass
    selectedOperation = highlight
    if (binding !== current) bindSlots(current)
    else if (changed) for (const [op, button] of nodes) markSelection(button, op)
    if (projection !== next.projection) {
      projection = next.projection
      $('selectors').classList.toggle('nested', projection === 'nested')
      configure(projection)
    }
    picker.sync(point)
    for (const button of modes) button.setAttribute('aria-pressed', projection === button.dataset.projection)
    syncToggles(animate)
    if (previous !== point) {
      $('meaning').textContent = studyFor(point).interpretation.slice(point.className.length + 1)
      // Only the main sections are shared across operations. The number
      // of nested class disclosures depends on the selected cell.
      const sections = ':scope > details, :scope > .signature > details'
      const expanded = [...$('study').querySelectorAll(sections)].map((d) => d.open)
      $('study').innerHTML = renderStudy(point, system)
      $('study')
        .querySelectorAll(sections)
        .forEach((d, i) => {
          d.open = !!expanded[i]
        })
      $('structureName').textContent = point.className
      $('classLink').innerHTML = binaryProvider(point)
    }
    if (next.operation === point.unit) $('unitType').closest('details').open = true
    if (switched && previous === point) $('neighbourhood').innerHTML = neighbourhood(point, system)
    hover(null, true)
    edgeView.show(next, wires)
    sheet.change(next, selectionSource)
    selectionSource = null
    if (fromSlide) {
      route = null
      lights.stop()
    } else move(animate, next.edge ? null : previous)
  }
  return {
    show,
    pickerDuration: () => reduced.matches ? 0 : 160 / prefs.speed,
    notation,
    leave: () => {
      cancelPreview()
      picker.reset(system)
      cancelHold()
      sheet.dismiss(false)
    },
  }
}
