import { setupSheet } from './sheet.js'
import { setupPreferences, accentOn, canvasBrightness } from './preferences.js'
import { depthBands, surfaces, paintFaces, layerOpacity, extraDensity } from './surfaces.js'
import { setupEdges } from './edges.js'
import { renderStudy, studyFor } from './study.js'
import { makeLights } from './light.js'
import { setupCamera } from './camera.js'
import { labelPosition, vertexOpacity, edgeClarity, smoothstep } from './labels.js'
import {
  charts,
  otherChart,
  vertices,
  projectSpace,
  viewportRadius,
  createEversion,
  labelFade,
  shortestWaves,
  markerFrame,
} from './space.js'

const $ = (id) => document.getElementById(id)
const tensor = (side) => (side.tensor === 'Product' ? '×' : '+')
const arrow = (op, outside, inside) =>
  op.direction === 'Lax' ? outside + ' → ' + inside : inside + ' → ' + outside

function equation(op) {
  const symbol = (side) => '<b>' + tensor(side) + '</b>'
  return arrow(op, 'F a ' + symbol(op.codomain) + ' F b', 'F (a ' + symbol(op.domain) + ' b)')
}

// The first row changes interpretation. The second always holds the
// tensors. Keep the full variance names available to assistive technology.
function settings(system) {
  const categorical = system === 'categorical'
  function field(axis) {
    const { label, choices } = charts[system].axes[axis]
    const buttons = choices.map((choice) => {
      const text = choice.replace(/variant$/, '<span>variant</span>')
      return `<button data-axis="${axis}" data-value="${choice}" aria-label="${choice}">${text}</button>`
    })
    return `<td><div class="choice" data-dim="${axis}" role="group" aria-label="${label}">${buttons.join('')}</div></td>`
  }
  function columns(a, b) {
    return `<tr><td></td><th scope="col">${a}</th><th scope="col">${b}</th></tr>`
  }
  const tensors = columns('Domain', 'Codomain')
  const summary = categorical ? ['Variance', 'Direction'] : ['Domain', 'Codomain']
  const readout = (i) => `<span>${summary[i - 1]} <span data-derived="${i}"></span></span>`
  return `<div class="drum"><table aria-label="Mapping coordinates">
    <thead>${categorical ? tensors : columns('Variance', 'Direction')}</thead>
    <tbody><tr><th scope="row">${categorical ? 'Orientation' : 'Mapping'}</th>${field(1)}${field(2)}</tr></tbody>
  </table></div>
  <table class="tensors" aria-label="Tensor coordinates">
    <thead>${tensors}</thead>
    <tbody><tr><th scope="row">Tensor</th>${field(0)}${field(3)}</tr></tbody>
  </table>
  <div class="readout" aria-live="polite"><div>${readout(1)} · ${readout(2)}</div></div>`
}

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
    refresh(defer) {
      if (defer || running) {
        cameraDirty = true
        if (!running) request()
      } else render(true)
    },
  }
}

export function setupOperations(update, icon, highlight, openModal) {
  const { prefs, configure } = setupPreferences(() => {
    sheet.motion()
    switchTiming()
    const modeChanged = $('gizmo').dataset.mode !== prefs.compass
    if (modeChanged || space.dataset.labels !== prefs.labelSize) measure()
    if (modeChanged || camera.size !== prefs.compassSize) camera.measure()
    paintStyle()
    if (!prefs.propagation) {
      lights.stop()
      route = null
    }
    if (reduced.matches && animation) move(false)
    else paint()
  })
  const reduced = {
    get matches() {
      return prefs.transitions === 'Off' || (prefs.transitions === 'System' && motionQuery.matches)
    },
  }
  const space = $('space')
  const sheet = setupSheet(prefs, reduced)
  function switchTiming() {
    space
      .querySelector('.spaceToolbar')
      .style.setProperty('--switch', (reduced.matches ? 0 : 195 / prefs.speed) + 'ms')
  }
  switchTiming()
  let selectionSource
  new MutationObserver(() => {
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
  let point, projection, system, chart, controls, wires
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
  function paintWires(projected, order) {
    for (const band of bands) if (band) band.used.clear()
    wires.forEach(({ a, b }, i) => {
      const line = lines[i],
        u = projected.get(a),
        v = projected.get(b)
      line.parts.length = 0
      if (!u.opacity || !v.opacity) return
      const dx = v.px - u.px,
        dy = v.py - u.py,
        length = Math.hypot(dx, dy)
      const xy = (t) => [u.px + t * dx, u.py + t * dy].join(',')
      const depth = (u.depth / u.scale + v.depth / v.scale) / 2
      const present = Math.min(u.opacity, v.opacity)
      const classes = [...line.classes].join(' ')
      order.split(u, v, (index, start, end) => {
        if (!bands[index]) {
          const svg = surface()
          svg.style.zIndex = 3 * index + 1
          bands[index] = { svg, used: new Set(), paths: [] }
        }
        const band = bands[index]
        const part = (band.paths[i] ??= element('path'))
        band.used.add(i)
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
        part.setAttribute('d', 'M' + xy(start) + 'L' + xy(end))
        if (line.classes.has('rear') || line.layer === 'bridge') part.style.strokeDashoffset = -start * length
        line.parts.push(part)
      })
    })
    bands.forEach(({ paths, used }) =>
      paths.forEach((part, i) => {
        if (!used.has(i) && part.parentNode) part.remove()
      }),
    )
  }

  const frames = scheduler((cameraDirty) => {
    if (cameraDirty) camera.orient()
    if (cameraDirty || geometryChanged || !cache) paint()
    else if (layerChanged) paintLayer(cache)
    else lights.draw(cache.projected, route, waveTime, chart, cache.order)
    if (settling) finish()
  })
  const camera = setupCamera(drawing, frames, reduced, prefs)
  let geometryChanged, layerChanged, settling
  let binding, updateNames
  const marks = new Map()
  const nodes = new Map()
  const slots = vertices.map((key) => {
    const dot = element('circle')
    dot.setAttribute('aria-hidden', 'true')
    const button = document.createElement('button')
    $('vertices').append(button)
    const cutout = element('circle')
    cutout.setAttribute('class', 'cutout')
    return { key, dot, button, cutout }
  })

  // Dot strokes and label padding can overlap on the inner cube. Use the
  // closest projected centre through the entire shared hit area, regardless
  // of SVG paint order. Coincident vertices retain separate text controls.
  let pickable = []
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
      button.setAttribute('aria-pressed', op === point)
      nodes.set(op, button)
      marks.set(op, slot)
      dot.dataset.layer = op.codomain.tensor
      button.dataset.point = op.id
      button.dataset.layer = op.codomain.tensor
      button.textContent = op.className
      button.title = [
        op.className,
        op.relatedClass ? 'Haskell class' : 'Proposed',
        op.variance,
        op.direction,
        op.signature,
      ]
        .filter(Boolean)
        .join(' · ')
      button.setAttribute('aria-label', button.title)
      dot.dataset.point = op.id
      button.onfocus = () => {
        hover(op)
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
        el.onmouseenter = el.onmousemove = (event) => {
          const target = nearest(event, op)
          if (!marks.get(target).dot.classList.contains('active')) hover(target)
        }
      }
      dot.onmouseleave = button.onmouseleave = () => hover(null)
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
    highlight,
    () => updateNames?.(),
    () => viewport,
  )
  const lights = makeLights(svg, nodes, $('derived'))
  for (const { dot, cutout } of slots) surface().append(dot, cutout)
  let route,
    waveTime = 0,
    categoricalShare = 0

  function select(next, source) {
    selectionSource = source
    update({ point: next, edge: null })
  }

  const systems = [...$('chartPicker').querySelectorAll('button')]
  for (const button of systems)
    button.onclick = () => {
      if (system !== button.dataset.system) update({ system: button.dataset.system })
    }
  function fitVariance(group) {
    if (!group.clientWidth) return
    group.classList.remove('compact')
    const end = group.lastElementChild.getBoundingClientRect().right
    const margin = group.firstElementChild.getBoundingClientRect().left - group.getBoundingClientRect().left
    group.classList.toggle('compact', end > group.getBoundingClientRect().right - margin + 0.02)
  }
  const varianceObserver = new ResizeObserver((entries) => {
    for (const { target } of entries) fitVariance(target)
  })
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
  let faces = []
  function roll() {
    if (!faces.length) return
    const progress = system === 'categorical' ? categoricalShare : 1 - categoricalShare
    const sign = system === 'categorical' ? 1 : -1
    for (const { incoming, outgoing } of faces) {
      if (progress === 1) {
        outgoing.remove()
        incoming.style.transform = incoming.style.opacity = ''
        continue
      }
      for (const [element, step] of [
        [outgoing, -progress],
        [incoming, 1 - progress],
      ]) {
        const angle = (step * sign * Math.PI) / 2
        // Normalize the projected heights of the two rotating faces
        // so even their shared mid-frame fits inside one fixed row.
        const k = 1 / (Math.abs(Math.sin(angle)) + Math.cos(angle))
        element.style.transform =
          'translateY(' + 50 * k * Math.sin(angle) + '%) rotateX(' + angle + 'rad) scaleY(' + k + ')'
        element.style.opacity = Math.cos(angle)
      }
    }
    if (progress === 1) faces = []
  }

  // Keep the tensor controls mounted, including their focus and gestures.
  // An outgoing face is inert and has no control identifiers.
  function changeRows() {
    const template = document.createElement('template')
    template.innerHTML = settings(system)
    const first = !selectors.firstElementChild
    if (first) selectors.append(template.content)
    else {
      faces = ['.drum', '.readout'].map((selector) => {
        const container = selectors.querySelector(selector)
        const outgoing = container.firstElementChild
        const incoming = template.content.querySelector(selector).firstElementChild
        outgoing.inert = true
        outgoing.setAttribute('aria-hidden', 'true')
        outgoing.querySelectorAll('[data-axis],[data-derived],[data-dim]').forEach((el) => {
          for (const key of ['axis', 'derived', 'dim', 'value']) delete el.dataset[key]
        })
        container.replaceChildren(incoming, outgoing)
        return { outgoing, incoming }
      })
    }
    selectors.classList.toggle('categorical', system === 'categorical')
    return first
  }

  let swipe,
    suppressTap = false
  selectors.addEventListener('pointerdown', (e) => {
    suppressTap = false
    if (!e.isPrimary || e.button !== 0 || !e.target.closest('.drum')) return
    swipe = { id: e.pointerId, x: e.clientX, y: e.clientY }
    e.target.setPointerCapture(e.pointerId)
  })
  selectors.addEventListener('pointercancel', () => {
    swipe = null
  })
  selectors.addEventListener('pointerup', (e) => {
    if (swipe?.id !== e.pointerId) return
    const x = e.clientX - swipe.x,
      y = e.clientY - swipe.y
    swipe = null
    if (Math.abs(x) < 36 || Math.abs(x) < 1.5 * Math.abs(y)) return
    suppressTap = true
    update({ system: otherChart(system) })
  })
  selectors.addEventListener(
    'click',
    (e) => {
      if (suppressTap && e.detail) e.stopImmediatePropagation()
      suppressTap = false
    },
    true,
  )

  function setChart(name) {
    system = name
    chart = charts[name]
    for (const button of systems) button.setAttribute('aria-pressed', button.dataset.system === system)
    varianceObserver.disconnect()
    const first = changeRows()
    if (system === 'operational') {
      const group = $('selectors').querySelector('[data-dim="1"]')
      fitVariance(group)
      varianceObserver.observe(group)
    }
    controls = [...selectors.querySelectorAll('button[data-axis]')]
    for (const button of controls) {
      const axis = Number(button.dataset.axis)
      if (!first && (axis === 0 || axis === 3)) continue
      const target = () => (button.getAttribute('aria-pressed') === 'true' ? null : chart.flip(point, axis))
      button.onclick = () => {
        if (target()) select(target())
      }
      button.onpointerenter = (e) => {
        if (e.pointerType === 'mouse' && !holding) hover(target())
      }
      button.onfocus = () => {
        if (button.matches(':focus-visible')) hover(target())
      }
      button.onpointerleave = button.onblur = () => hover(null)
      if (axis === 3) bindTensor(button)
    }
  }
  const modes = [...$('operations').querySelectorAll('[data-projection]')]
  for (const button of modes)
    button.onclick = () => {
      if (projection !== button.dataset.projection) update({ projection: button.dataset.projection })
    }

  function hover(hovered) {
    const target = hovered ?? point
    if (!target) return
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
  const metrics = document.createElement('canvas').getContext('2d')
  function measure() {
    space.dataset.labels = prefs.labelSize
    $('gizmo').dataset.mode = prefs.compass
    const { width, height, left, top } = drawing.getBoundingClientRect()
    if (!width || !height) {
      viewport = null
      return
    }
    const style = getComputedStyle(slots[0].button)
    metrics.font = style.fontSize + ' ' + style.fontFamily
    const widths = new Map(vertices.map((op) => [op, metrics.measureText(op.className).width]))
    viewport = {
      width,
      height,
      widths,
      left,
      top,
      productWidth: Math.ceil(
        Math.max(...vertices.filter((op) => op.codomain.tensor === 'Product').map((op) => widths.get(op))),
      ),
      sumWidth: Math.ceil(
        Math.max(...vertices.filter((op) => op.codomain.tensor === 'Sum').map((op) => widths.get(op))),
      ),
      labelHeight: parseFloat(style.lineHeight),
    }
  }
  let previousBackdrop
  function backdrop() {
    const light = document.documentElement.classList.contains('light')
    const brightness = canvasBrightness(prefs.background, light, sumShare)
    const key = [light, brightness, prefs.accent, prefs.rearOpacity, prefs.background]
    if (previousBackdrop && key.every((v, i) => v === previousBackdrop.key[i])) return previousBackdrop
    const canvas = 'color-mix(in srgb,white ' + brightness * 100 + '%,#111112)'
    space.style.backgroundColor = canvas
    $('vertices').style.setProperty('--canvas', canvas)
    $('gizmo').style.setProperty('--canvas', canvas)
    space.classList.toggle('bright', brightness > 0.42)
    space.classList.toggle('turning', brightness > 0.22 && brightness < 0.76)
    const ink = accentOn(prefs.accent, brightness)
    if (ink !== previousBackdrop?.ink) space.style.setProperty('--ink', ink)
    const rear = prefs.rearOpacity / 100
    const boost = prefs.background === 'Invert' ? smoothstep(0, 0.5, Math.min(sumShare, 1 - sumShare)) : 0
    return (previousBackdrop = { key, ink, light, canvas, rearInk: rear + boost * Math.max(0, 0.85 - rear) })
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
      hover(null)
    }
    const backdropState = backdrop()
    const options = {
      perspective: prefs.perspective,
      strength: prefs.eversion / 100,
      nested,
      innerRatio: prefs.inner / 100,
      gap: prefs.offset,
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
      cache.order = depthBands(cache.markers)
    }
    const { radius, projected, markers, solid, order } = cache
    const chosen = markers.get(point).opacity ? markers.get(point) : markers.get(chart.flip(point, 3))
    const names = (cache.names = new Map())
    updateNames = () => {
      let hint = ''
      for (const name of names.values()) {
        const { button } = name
        const focus = button.matches(':focus-visible')
        const active = button.classList.contains('active')
        const paired = button.classList.contains('paired')
        if (focus && !name.clarity) hint = button.textContent
        name.reveal = active || paired || focus
        name.enabled = (name.named && (name.ink > 0 || name.reveal)) || focus
      }
      if (focusName.textContent !== hint) focusName.textContent = hint
      for (const { button, p, ink, enabled, clarity, reveal } of names.values()) {
        const visible = enabled && p.opacity && clarity > 0
        button.classList.toggle('unnamed', !visible)
        button.style.setProperty('--visibility', (reveal ? 1 : ink) * clarity)
      }
    }
    pickable = []
    for (const p of markers.values()) {
      const { op, px, py, width, height, depth, opacity, scale } = p
      const { button, dot, cutout } = marks.get(op)
      if (!opacity) {
        dot.style.pointerEvents = 'none'
        dot.style.opacity = cutout.style.opacity = 0
        dot.style.setProperty('--present', 0)
        dot.classList.remove('selected', 'counterpart')
        button.classList.remove('chosen', 'counterpart')
        continue
      }
      const selected = p === chosen
      const counterpart = holding && op === chart.flip(point, 3)
      dot.classList.toggle('counterpart', counterpart)
      button.classList.toggle('counterpart', counterpart)
      const { x, y } = labelPosition(px, py, w / 2, h / 2, width, height, prefs.offset)
      const z = depth / (Math.sqrt(3) * scale)
      const named =
        prefs.labels === 'All' ||
        (prefs.labels === 'Front' && solid.front.has(op)) ||
        (prefs.labels === 'Selected' && (selected || counterpart))
      names.set(op, { button, dot, cutout, p, z, prominent: selected || counterpart, named, clarity: 1 })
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
          const distance = Math.hypot(px - other.px, py - other.py)
          const cover = other.opacity * smoothstep(0, 0.1, other.depth - depth)
          exposed = Math.min(exposed, 1 - cover * (1 - smoothstep(2, 6, distance)))
        }
        dot.dataset.divisor = p.divisor
        dot.setAttribute('cx', px)
        dot.setAttribute('cy', py)
        p.exposed = exposed
        dot.style.setProperty('--present', exposed * opacity)
        dot.style.setProperty('--depth', depth / scale)
        dot.style.pointerEvents = exposed > 0 && opacity >= 0.5 ? 'all' : 'none'
      }
      if (selected) dot.style.setProperty('--fade', fade)
      const radius = prefs.radius + (selected || counterpart ? 1.25 * fade : 0)
      if (dot.radius !== radius) {
        dot.radius = radius
        dot.setAttribute('r', radius)
      }
      const hollow =
        prefs.vertexStyle === 'Hollow' ||
        (prefs.vertexStyle === 'By codomain' && op.codomain.tensor === 'Sum')
      if (hollow && opacity) {
        cutout.setAttribute('cx', px)
        cutout.setAttribute('cy', py)
      }
      if (hollow || cutout.hasAttribute('r'))
        cutout.setAttribute('r', hollow ? Math.max(0.5, radius - 1.25) : 0)
      if (p.exposed > 0 && opacity >= 0.5) pickable.push(p)
      dot.classList.toggle('selected', selected)
    }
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
    if (changed) paintWires(projected, order)
    paintLayer(cache, backdropState, moved)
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
    paintFaces(polygons, solid.faces, prefs, sumShare, nested, light, changed, canvas)
    for (const name of names.values()) {
      const { p, dot, cutout, z, prominent } = name
      const emphasis = projected.get(p.op).emphasis
      name.ink = p.opacity * emphasis * (prominent ? 1 : vertexOpacity(z, rearInk))
      dot.style.opacity = p.exposed * p.opacity * layerOpacity(emphasis, prefs)
      if (prefs.vertexStyle !== 'Filled') {
        cutout.style.fill = canvas
        cutout.style.opacity = dot.style.opacity
      }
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
  function finish() {
    settling = false
    animation = 0
    route = null
    lights.stop()
    drawing.classList.remove('moving')
    geometryChanged = layerChanged = false
    sheet.settled()
  }

  function move(animate, previous) {
    lights.stop()
    route =
      prefs.propagation && animate && !reduced.matches && previous && previous !== point
        ? shortestWaves(chart, previous, point)
        : null
    if (route) lights.start(route)
    frames.cancel('motion')
    settling = false
    const endNested = projection === 'nested' ? 1 : 0
    const endSum = point.codomain.tensor === 'Sum' ? 1 : 0
    const startSum = sumShare
    const endBlend = system === 'categorical' ? 1 : 0
    const startBlend = categoricalShare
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
    const turnDuration = mobile ? 420 : 1000
    const propagation = mobile ? 185 * count : 300 + count * 215
    const duration = Math.max(
      startNested === endNested ? 0 : 300,
      startBlend === endBlend ? 0 : 520,
      spinning ? turnDuration : 0,
      count ? propagation : mobile ? 185 : 300,
    )
    function tick(time, initial = false) {
      const oldAngle = turn.angle,
        oldBlend = categoricalShare,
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
      categoricalShare = t === 1 ? endBlend : startBlend + (endBlend - startBlend) * progress
      sumShare = spinning ? turn.sum : t === 1 ? endSum : startSum + (endSum - startSum) * progress
      nested = spinning ? 0 : t === 1 ? endNested : startNested + (endNested - startNested) * progress
      geometryChanged = oldAngle !== turn.angle || oldBlend !== categoricalShare || oldNested !== nested
      layerChanged = sumShare !== oldSum
      if (initial || oldBlend !== categoricalShare) roll()
      if (initial) paint()
      // Finish a running eversion before splitting the two layers.
      if (spinning && !turn.running && endNested) return move(true)
      if (turn.running || t < 1) {
        animation = 1
        frames.queue('motion', tick)
      } else if (initial) finish()
      else settling = true
    }
    if (
      motion &&
      (spinning || sumShare !== endSum || nested !== endNested || startBlend !== endBlend || route)
    ) {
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
  new ResizeObserver(resize).observe(drawing)
  // The viewport can move without changing dimensions (e.g. safe insets).
  window.addEventListener('resize', () => {
    if (!viewport) return
    const { left, top } = drawing.getBoundingClientRect()
    Object.assign(viewport, { left, top })
  })
  document.fonts.addEventListener('loadingdone', () => {
    camera.measure()
    resize()
  })
  motionQuery.addEventListener('change', () => {
    sheet.motion()
    switchTiming()
    if (point && reduced.matches) move(false)
  })
  const notation = () =>
    openModal(
      'notation',
      `
    <div class="modalTop">${icon('book')}<h2>Notation</h2>
      <button data-close class="iconBtn" aria-label="Close notation">${icon('close')}</button>
    </div>
    <div class="modalBody">
      <h3>Mathematics</h3>
      <dl>
        <dt>Vertex</dt><dd>A binary operation and its unit or counit.</dd>
        <dt>Edge</dt><dd>One of the four active coordinates changes. No law follows from adjacency.</dd>
        <dt>Product ×</dt><dd>A pair <code>(a, b)</code> with unit <code>()</code>.</dd>
        <dt>Sum +</dt><dd>A choice <code>Either a b</code> with unit <code>Void</code>.</dd>
        <dt>Domain</dt><dd>The tensor inside <code>F (a ⊗ b)</code>.</dd>
        <dt>Codomain</dt><dd>The tensor between <code>F a</code> and <code>F b</code>.</dd>
        <dt>Orientation</dt><dd>Id keeps arrows. Dual reverses them.</dd>
        <dt>Variance</dt><dd>Matching orientations give covariant mapping. Opposite ones give contravariant mapping.</dd>
        <dt>Lax</dt><dd>Codomain Id. The arrow points towards <code>F (a ⊗ b)</code>.</dd>
        <dt>Oplax</dt><dd>Codomain Dual. Reverse the lax arrow.</dd>
      </dl>
      <h3>Names</h3>
      <dl>
        <dt><code>Apply</code></dt><dd>Covariant with domain Product.</dd>
        <dt><code>Alt</code></dt><dd>Covariant with domain Sum.</dd>
        <dt><code>Divise</code></dt><dd>Contravariant with domain Product.</dd>
        <dt><code>Decide</code></dt><dd>Contravariant with domain Sum.</dd>
        <dt><code>Sum</code> prefix</dt><dd>Use Sum in the codomain.</dd>
        <dt><code>Un</code> prefix</dt><dd>Reverse the arrow. Neither round trip is assumed.</dd>
        <dt>Proposed</dt><dd>The four roots name Haskell classes. Prefixed names describe structural signatures here and imply no class instance or laws.</dd>
      </dl>
      <h3>Interaction</h3>
      <dl>
        <dt>Compare</dt><dd>Click a line or Tab to it and press Enter or Space.</dd>
        <dt>View settings</dt><dd>Use the sliders beside Reset to adjust rendering. The background, material and lighting options for Sum affect only the diagram.</dd>
        <dt>Nested cubes</dt><dd>Tap the codomain tensor to switch layers. Hold either option to see both. Select a connecting edge to compare them.</dd>
        <dt>Single cube</dt><dd>Switch the codomain tensor to turn the cube inside out.</dd>
        <dt>Coordinates</dt><dd>Use the toolbar or swipe across the first selector row to switch systems.</dd>
        <dt>Rotate</dt><dd>Drag the cube or compass. Select a compass tip to face it.</dd>
        <dt>Zoom</dt><dd>Scroll or pinch over either view.</dd>
        <dt>Details</dt><dd>On small screens, tap or drag the handle for details. Use the arrow keys to adjust the sheet or Escape to dismiss.</dd>
        <dt>Keyboard</dt><dd>Focus the cube or compass. Arrows orbit, [ ] roll, + and − zoom.</dd>
        <dt>Reset</dt><dd>Double-click, choose Reset or press 0.</dd>
      </dl>
    </div>`,
    )

  function show(next, animate) {
    cancelHold()
    if (next.system !== system) {
      setChart(next.system)
      if (!point) categoricalShare = system === 'categorical' ? 1 : 0
    }
    if (!viewport || !animate) measure()
    const previous = point
    point = next.point
    const current = chart.binding(turn.angle, turn.face?.axis ?? 0)
    if (binding !== current) bindSlots(current)
    camera.legend(chart.axes)
    if (projection !== next.projection) {
      projection = next.projection
      $('selectors').classList.toggle('nested', projection === 'nested')
      configure(projection)
    }
    for (const button of controls) {
      const dim = chart.axes[Number(button.dataset.axis)]
      button.setAttribute('aria-pressed', dim.value(point) === button.dataset.value)
    }
    for (const button of modes) button.setAttribute('aria-pressed', projection === button.dataset.projection)
    for (const [v, button] of nodes) button.setAttribute('aria-pressed', v === point)
    if (previous !== point) {
      $('meaning').textContent = studyFor(point).interpretation
      const expanded = [...$('study').querySelectorAll('details')].map((d) => d.open)
      $('study').innerHTML = renderStudy(point, highlight, icon)
      $('study')
        .querySelectorAll('details')
        .forEach((d, i) => {
          d.open = !!expanded[i]
        })
      $('equation').innerHTML = equation(point)
      $('structureName').textContent = point.className
      $('classLink').innerHTML = point.relatedClass
        ? `<button class="outline" data-go="${point.relatedClass}" aria-label="Open ${point.relatedClass} in the class graph">${icon('graph')}Haskell class</button>`
        : 'Proposed'
    }
    for (const field of $('selectors').querySelectorAll('[data-derived]')) {
      const dim = charts[otherChart(system)].axes[Number(field.dataset.derived)]
      field.textContent = dim.value(point)
    }
    hover(null)
    edgeView.show(next, wires)
    sheet.change(next, selectionSource)
    selectionSource = null
    move(animate, next.edge ? null : previous)
  }
  return {
    show,
    notation,
    leave: () => {
      cancelHold()
      sheet.dismiss(false)
    },
  }
}
