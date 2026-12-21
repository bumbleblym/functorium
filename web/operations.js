import { setupPreferences, accentOn, canvasBrightness } from './preferences.js'
import { depthBands, surfaces, paintFaces, layerOpacity, extraDensity } from './surfaces.js'
import { setupEdges } from './edges.js'
import { renderStudy, studyFor } from './study.js'
import { makeLights } from './light.js'
import { setupCamera } from './camera.js'
import { labelPosition, vertexOpacity, edgeClarity, smoothstep, textSize } from './labels.js'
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
  return `<table aria-label="Operation coordinates">
    <thead>${categorical ? tensors : columns('Variance', 'Direction')}</thead>
    <tbody>
      <tr><th scope="row">${categorical ? 'Orientation' : 'Mapping'}</th>${field(1)}${field(2)}</tr>
      ${categorical ? '' : tensors}
      <tr><th scope="row">Tensor</th>${field(0)}${field(3)}</tr>
    </tbody>
  </table>
  <div class="readout" aria-live="polite">${readout(1)} · ${readout(2)}</div>`
}

const motionQuery = matchMedia('(prefers-reduced-motion: reduce)')

export function setupOperations(update, icon, highlight, openModal) {
  const { prefs, configure } = setupPreferences(() => {
    camera.orient()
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
  const root = $('operations')
  const stacked = matchMedia('(orientation: portrait) and (max-width: 1024px)')
  const phone = matchMedia('(max-width: 780px), (max-height: 560px)')
  const handle = $('sheetHandle')
  function expand(open) {
    root.classList.toggle('expanded', open)
    handle.setAttribute('aria-expanded', open)
    $('inspector').inert = root.classList.contains('compact') && !open
  }
  function layout() {
    root.classList.toggle('stacked', stacked.matches)
    root.classList.toggle('compact', stacked.matches || phone.matches)
    expand(false)
  }
  layout()
  for (const query of [stacked, phone]) query.addEventListener('change', layout)
  handle.onclick = () => expand(!root.classList.contains('expanded'))
  new MutationObserver(paint).observe(document.documentElement, {
    attributes: true,
    attributeFilter: ['class'],
  })
  const drawing = $('drawing')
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
  const ink = element('defs')
  const polygons = Array.from({ length: 12 }, () => element('polygon'))
  svg.append(...polygons, ink)
  const lines = charts.operational.edges.map((_, i) => {
    const line = element('line')
    line.classList.add('cubeEdge')
    line.id = 'edge-' + i
    ink.append(line)
    return line
  })

  function surface() {
    const layer = element('svg')
    layer.setAttribute('aria-hidden', 'true')
    $('skeleton').append(layer)
    return layer
  }
  // Reuse the complete styled line at each intersected depth, preserving
  // stroke width and dash phase. Only the ink is split, never the hit path.
  const bands = []
  function paintWires(projected, order) {
    bands.forEach((band) => (band.used = 0))
    wires.forEach(({ a, b }, i) => {
      const u = projected.get(a),
        v = projected.get(b)
      if (!u.opacity || !v.opacity) return
      const dx = v.px - u.px,
        dy = v.py - u.py
      order.split(u, v, (index, start, end) => {
        if (!bands[index]) {
          const svg = surface()
          svg.style.zIndex = 3 * index + 1
          bands[index] = { svg, used: 0 }
        }
        const band = bands[index]
        const part = band.svg.children[band.used++] ?? element('use')
        if (!part.parentNode) band.svg.append(part)
        const ref = '#' + lines[i].id
        if (part.getAttribute('href') !== ref) part.setAttribute('href', ref)
        const scale = end - start
        const x = u.px * (1 - scale) + start * dx,
          y = u.py * (1 - scale) + start * dy
        part.setAttribute('transform', 'matrix(' + [scale, 0, 0, scale, x, y].join(' ') + ')')
        part.setAttribute('stroke-dashoffset', -start * Math.hypot(dx, dy))
      })
    })
    bands.forEach(({ svg, used }) => {
      while (svg.childElementCount > used) svg.lastElementChild.remove()
    })
  }

  const camera = setupCamera(drawing, paint, reduced, prefs)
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
    const { left, top } = svg.getBoundingClientRect()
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
      lines[i].dataset.layer = axis === 3 ? 'bridge' : a.codomain.tensor
      lines[i].dataset.axis = axis
      lines[i].dataset.dim = axis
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
          select(event.detail ? (pressed ?? nearest(event, op)) : op)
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

  const edgeView = setupEdges(svg, lines, marks, update, highlight, () => updateNames?.())
  const lights = makeLights(svg, nodes, $('derived'))
  for (const { dot, cutout } of slots) surface().append(dot, cutout)
  let route,
    waveTime = 0,
    categoricalShare = 0

  function select(next) {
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
  function setChart(name) {
    system = name
    chart = charts[name]
    for (const button of systems) button.setAttribute('aria-pressed', button.dataset.system === system)
    varianceObserver.disconnect()
    $('selectors').innerHTML = settings(system)
    if (system === 'operational') {
      const group = $('selectors').querySelector('[data-dim="1"]')
      fitVariance(group)
      varianceObserver.observe(group)
    }
    controls = [...$('selectors').querySelectorAll('button')]
    for (const button of controls) {
      const axis = Number(button.dataset.axis)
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
      lines[i].classList.toggle('preview', !!hovered && adjacent)
      lines[i].classList.toggle('adjacent', adjacent)
      lines[i].classList.toggle('connecting', !!connecting)
    })
    updateNames?.()
  }

  // Reserve the longest name in either layer, including the currently
  // hidden one. This measurement never depends on a projected position.
  const metrics = document.createElement('canvas').getContext('2d')
  let font, extent
  function labelExtent() {
    const style = getComputedStyle(slots[0].button)
    const current = style.fontSize + ' ' + style.fontFamily
    if (font !== current) {
      metrics.font = font = current
      extent = {
        labelWidth: Math.ceil(Math.max(...vertices.map((op) => metrics.measureText(op.className).width))),
        labelHeight: Math.ceil(parseFloat(style.lineHeight)),
      }
    }
    return extent
  }
  function paint() {
    $('gizmo').dataset.mode = prefs.compass
    const { width: w, height: h } = drawing.getBoundingClientRect()
    if (!w || !h || !point) return
    const { angle, face } = turn
    const frameBinding = chart.binding(angle, face?.axis ?? 0)
    const fade = labelFade(angle)
    drawing.classList.toggle('everting', fade < 1)
    drawing.style.setProperty('--fade', fade)
    if (binding !== frameBinding) {
      bindSlots(frameBinding)
      edgeView.bind(wires)
      hover(null)
    }
    const light = document.documentElement.classList.contains('light')
    const brightness = canvasBrightness(prefs.background, light, sumShare)
    // Raise rear contrast smoothly on a mid-grey canvas. Apply this
    // before layer, end-on and eversion fades so none can be undone.
    const rear = prefs.rearOpacity / 100
    const boost = prefs.background === 'Invert' ? smoothstep(0, 0.5, Math.min(sumShare, 1 - sumShare)) : 0
    const rearInk = rear + boost * Math.max(0, 0.85 - rear)
    space.style.setProperty('--canvas', 'color-mix(in srgb,white ' + brightness * 100 + '%,#111112)')
    space.classList.toggle('bright', brightness > 0.42)
    space.classList.toggle('turning', brightness > 0.22 && brightness < 0.76)
    drawing.style.setProperty('--rear-dashes', prefs.hiddenEdges === 'Dashed' ? '4 4' : 'none')
    drawing.style.setProperty('--bridge-dashes', prefs.bridges === 'Dashed' ? '4 5' : 'none')
    space.dataset.labels = prefs.labelSize
    space.style.setProperty('--ink', accentOn(prefs.accent, brightness))
    $('operations').style.setProperty('--accent', accentOn(prefs.accent, Number(light)))
    drawing.style.setProperty('--ink-boost', extraDensity(prefs.faceOpacity / 100))
    drawing.style.setProperty('--weight', prefs.thickness + 'px')
    drawing.style.setProperty('--rear', prefs.hiddenOpacity / 100)
    const options = {
      perspective: prefs.perspective,
      strength: prefs.eversion / 100,
      nested,
      innerRatio: prefs.inner / 100,
      gap: prefs.offset,
    }
    const radius = viewportRadius(w, h, camera.zoom, { ...labelExtent(), ...options })
    drawing.dataset.radius = radius
    const frame = projectSpace(
      angle,
      nested,
      camera.pose,
      face ?? { axis: 0, sign: 1 },
      nested || (projection === 'nested' && !turn.running) ? chart.coordinates.get(point)[3] : binding.layer,
      chart,
      sumShare,
      options,
    )
    for (const v of frame) {
      nodes.get(v.op).hidden = !v.opacity
      if (holding) v.emphasis = 1
    }
    // Read all text bounds together, before writing any transforms.
    const projected = new Map()
    for (const v of frame) {
      const { width, height } = v.opacity ? textSize(nodes.get(v.op)) : { width: 0, height: 0 }
      Object.assign(v, { px: w / 2 + v.x * radius, py: h / 2 + v.y * radius, width, height })
      projected.set(v.op, v)
    }
    const solid = surfaces(chart, projected)
    paintFaces(polygons, solid.faces, prefs, sumShare, nested, light)
    const markers = markerFrame(projected, system, categoricalShare)
    const order = depthBands(markers)
    const chosen = markers.get(point).opacity ? markers.get(point) : markers.get(chart.flip(point, 3))
    const names = new Map()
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
      const { op, px, py, width, height, depth, opacity, scale, emphasis } = p
      const { button, dot, cutout } = marks.get(op)
      const selected = p === chosen
      const counterpart = holding && op === chart.flip(point, 3)
      dot.classList.toggle('counterpart', counterpart)
      button.classList.toggle('counterpart', counterpart)
      const { x, y } = labelPosition(px, py, w / 2, h / 2, width, height, prefs.offset)
      const z = depth / (Math.sqrt(3) * scale)
      const layer = layerOpacity(emphasis, prefs)
      // Only vertices and wires retain a floor on the inactive layer.
      const ink = opacity * emphasis * (selected || counterpart ? 1 : vertexOpacity(z, rearInk))
      const named =
        prefs.labels === 'All' ||
        (prefs.labels === 'Front' && solid.front.has(op)) ||
        (prefs.labels === 'Selected' && (selected || counterpart))
      names.set(op, { button, p, ink, named, clarity: 1 })
      button.classList.toggle('chosen', selected)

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
      const radius = prefs.radius + (selected || counterpart ? 1.25 * fade : 0)
      dot.setAttribute('r', radius)
      dot.style.opacity = exposed * opacity * layer
      const hollow =
        prefs.vertexStyle === 'Hollow' ||
        (prefs.vertexStyle === 'By codomain' && op.codomain.tensor === 'Sum')
      cutout.setAttribute('cx', px)
      cutout.setAttribute('cy', py)
      cutout.setAttribute('r', hollow ? Math.max(0.5, radius - 1.25) : 0)
      cutout.style.opacity = dot.style.opacity
      dot.style.setProperty('--present', exposed * opacity)
      const interactive = exposed > 0 && opacity >= 0.5
      dot.style.pointerEvents = interactive ? 'all' : 'none'
      if (interactive) pickable.push(p)
      dot.style.setProperty('--depth', depth / scale)
      dot.classList.toggle('selected', selected)
    }
    // Visibility is a property of the physical edge. Changes in focus
    // and selection can emphasize a name but cannot exchange its ends.
    for (const { a, b, axis } of chart.edges) {
      if (axis === 3) continue
      const left = names.get(a),
        right = names.get(b)
      left.clarity = Math.min(left.clarity, edgeClarity(left.p, right.p, radius))
      right.clarity = Math.min(right.clarity, edgeClarity(right.p, left.p, radius))
    }
    wires.forEach(({ a, b, axis }, i) => {
      const u = projected.get(a),
        v = projected.get(b),
        line = lines[i]
      const rear = axis !== 3 && solid.hidden(a, b)
      line.classList.toggle('rear', rear)
      const opacity = axis === 3 ? prefs.bridgeOpacity / 100 : layerOpacity(u.emphasis, prefs)
      line.classList.toggle(
        'omitted',
        opacity === 0 ||
          (axis === 3
            ? prefs.bridges === 'Hidden'
            : rear && (prefs.hiddenEdges === 'Hidden' || prefs.hiddenOpacity === 0)),
      )
      line.style.setProperty('--depth', (u.depth / u.scale + v.depth / v.scale) / 2)
      line.setAttribute('x1', u.px)
      line.setAttribute('y1', u.py)
      line.setAttribute('x2', v.px)
      line.setAttribute('y2', v.py)
      const present = Math.min(u.opacity, v.opacity)
      line.style.setProperty('--present', present)
      line.style.opacity = present * opacity
    })
    updateNames()
    edgeView.paint(projected)
    paintWires(projected, order)
    lights.draw(projected, route, waveTime, chart, order)
  }

  function move(animate, previous) {
    lights.stop()
    route =
      prefs.propagation && animate && !reduced.matches && previous && previous !== point
        ? shortestWaves(chart, previous, point)
        : null
    if (route) lights.start(route)
    cancelAnimationFrame(animation)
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
    const duration = Math.max(
      300,
      startBlend === endBlend ? 0 : 520,
      count ? Math.max(spinning ? 1000 : 0, 300 + count * 215) : 0,
    )
    function tick(time) {
      elapsed += Math.max(0, time - last) * prefs.speed
      last = Math.max(time, last)
      if (turn.running && time > lastTurnTime) {
        turn.advance((time - lastTurnTime) * prefs.speed, camera.pose)
        lastTurnTime = time
      }
      const t = Math.min(1, elapsed / duration)
      const progress = t * t * (3 - 2 * t)
      waveTime = t * (count + 0.44) - 0.09
      categoricalShare = t === 1 ? endBlend : startBlend + (endBlend - startBlend) * progress
      sumShare = spinning ? turn.sum : t === 1 ? endSum : startSum + (endSum - startSum) * progress
      nested = spinning ? 0 : t === 1 ? endNested : startNested + (endNested - startNested) * progress
      paint()
      // Finish a running eversion before splitting the two layers.
      if (spinning && !turn.running && endNested) return move(true)
      if (turn.running || t < 1) animation = requestAnimationFrame(tick)
      else {
        animation = 0
        route = null
        lights.stop()
        drawing.classList.remove('moving')
      }
    }
    if (
      motion &&
      (spinning || sumShare !== endSum || nested !== endNested || startBlend !== endBlend || route)
    ) {
      drawing.classList.add('moving')
      tick(last)
    } else {
      elapsed = duration
      tick(last)
    }
  }

  new ResizeObserver(paint).observe(drawing)
  motionQuery.addEventListener('change', () => {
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
        <dt>Rotate</dt><dd>Drag the cube or compass. Select a compass tip to face it.</dd>
        <dt>Zoom</dt><dd>Scroll or pinch over either view.</dd>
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
    const previous = point
    point = next.point
    const current = chart.binding(turn.angle, turn.face?.axis ?? 0)
    if (binding !== current) bindSlots(current)
    camera.legend(chart.axes)
    projection = next.projection
    $('selectors').classList.toggle('nested', projection === 'nested')
    configure(projection)
    for (const button of controls) {
      const dim = chart.axes[Number(button.dataset.axis)]
      button.setAttribute('aria-pressed', dim.value(point) === button.dataset.value)
    }
    for (const button of modes) button.setAttribute('aria-pressed', projection === button.dataset.projection)
    for (const [v, button] of nodes) button.setAttribute('aria-pressed', v === point)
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
    for (const field of $('selectors').querySelectorAll('[data-derived]')) {
      const dim = charts[otherChart(system)].axes[Number(field.dataset.derived)]
      field.textContent = dim.value(point)
    }
    $('classLink').innerHTML = point.relatedClass
      ? `<button class="outline" data-go="${point.relatedClass}" aria-label="Open ${point.relatedClass} in the class graph">${icon('graph')}Haskell class</button>`
      : 'Proposed'
    hover(null)
    edgeView.show(next, wires)
    handle.textContent = next.edge ? next.edge.a.className + ' ↔ ' + next.edge.b.className : point.className
    if (previous !== point || next.edge) $('inspector').scrollTop = 0
    if (next.edge || $('comparison').contains(document.activeElement)) expand(!!next.edge)
    move(animate, next.edge ? null : previous)
  }
  return { show, notation }
}
