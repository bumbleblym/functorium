import { setupPreferences, accentOn, canvasBrightness } from './preferences.js'
import { surfaces, paintFaces, layerOpacity, extraDensity } from './surfaces.js'
import { setupEdges } from './edges.js'
import { renderStudy, studyFor } from './study.js'
import { makeLights } from './light.js'
import { setupCamera } from './camera.js'
import { labelPosition, vertexOpacity, smoothstep, textSize } from './labels.js'
import {
  charts,
  otherChart,
  vertices,
  projectSpace,
  viewportRadius,
  viewingAxis,
  crossing,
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
  const prefs = setupPreferences(() => {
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
  new MutationObserver(paint).observe(document.documentElement, {
    attributes: true,
    attributeFilter: ['class'],
  })
  const drawing = $('drawing')
  const svg = $('skeleton')
  let point, projection, system, chart, controls, wires, turnAxis
  let angle = 0,
    sumShare = 0,
    nested = 0,
    animation = 0

  const element = (tag) => document.createElementNS(svg.namespaceURI, tag)
  // Knock text out of the wire layer only. Transparent labels need no
  // painted backdrop, and the edge paths retain their full hit areas.
  const mask = element('mask')
  mask.id = 'wireClearance'
  mask.setAttribute('maskUnits', 'userSpaceOnUse')
  for (const name of ['width', 'height']) mask.setAttribute(name, '100%')
  mask.setAttribute('x', 0)
  mask.setAttribute('y', 0)
  const canvas = element('rect')
  canvas.setAttribute('fill', 'white')
  canvas.setAttribute('width', '100%')
  canvas.setAttribute('height', '100%')
  mask.append(canvas)
  const ink = element('g')
  ink.setAttribute('mask', 'url(#wireClearance)')
  const polygons = Array.from({ length: 12 }, () => element('polygon'))
  svg.append(mask, ...polygons, ink)
  const lines = charts.operational.edges.map(() => {
    const line = element('line')
    ink.append(line)
    return line
  })

  const camera = setupCamera(drawing, paint, reduced, prefs)
  let binding
  const marks = new Map()
  const nodes = new Map()
  const slots = vertices.map((key) => {
    const clearance = element('rect')
    mask.append(clearance)
    const dot = element('circle')
    dot.setAttribute('aria-hidden', 'true')
    const button = document.createElement('button')
    $('vertices').append(button)
    const cutout = element('circle')
    cutout.setAttribute('class', 'cutout')
    return { key, dot, button, clearance, cutout }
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
        if (prefs.labels !== 'All') paint()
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
        if (prefs.labels !== 'All') paint()
      }
    }
  }

  const edgeView = setupEdges(svg, lines, marks, update, highlight)
  const lights = makeLights(ink, nodes, $('derived'))
  for (const { dot, cutout } of slots) svg.append(dot, cutout)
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
  function setChart(name) {
    system = name
    chart = charts[name]
    for (const button of systems) button.setAttribute('aria-pressed', button.dataset.system === system)
    $('selectors').innerHTML = settings(system)
    controls = [...$('selectors').querySelectorAll('button')]
    for (const button of controls) {
      const axis = Number(button.dataset.axis)
      const target = () => (button.getAttribute('aria-pressed') === 'true' ? null : chart.flip(point, axis))
      button.onclick = () => {
        if (target()) select(target())
      }
      button.onmouseenter = button.onfocus = () => hover(target())
      button.onmouseleave = button.onblur = () => hover(null)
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
    const { width: w, height: h } = drawing.getBoundingClientRect()
    if (!w || !h || !point) return
    const forward = point.codomain.tensor === 'Sum'
    const frameBinding = chart.binding(angle, turnAxis.axis, forward)
    const fade = labelFade(angle)
    drawing.classList.toggle('everting', fade < 1)
    drawing.style.setProperty('--fade', fade)
    drawing.style.setProperty('--clearance', smoothstep(0, 0.15, fade))
    if (binding !== frameBinding) {
      bindSlots(frameBinding)
      edgeView.bind(wires)
      hover(null)
    }
    const light = document.documentElement.classList.contains('light')
    const brightness = canvasBrightness(prefs.background, light, sumShare)
    space.style.setProperty('--canvas', 'color-mix(in srgb,white ' + brightness * 100 + '%,#111112)')
    space.classList.toggle('bright', brightness > 0.42)
    space.classList.toggle('turning', brightness > 0.22 && brightness < 0.76)
    space.dataset.rear = prefs.hiddenEdges
    space.dataset.bridges = prefs.bridges
    space.dataset.labels = prefs.labelSize
    $('gizmo').dataset.mode = prefs.compass
    space.style.setProperty('--ink', accentOn(prefs.accent, brightness))
    $('operations').style.setProperty('--accent', accentOn(prefs.accent, Number(light)))
    drawing.style.setProperty('--ink-boost', extraDensity(prefs.faceOpacity / 100))
    drawing.style.setProperty('--weight', prefs.thickness + 'px')
    drawing.style.setProperty('--rear', prefs.hiddenOpacity / 100)
    const options = {
      perspective: prefs.perspective,
      strength: prefs.eversion / 100,
      forward,
      innerRatio: prefs.inner / 100,
      gap: prefs.offset,
    }
    const radius = viewportRadius(w, h, camera.zoom, { ...labelExtent(), ...options })
    drawing.dataset.radius = radius
    const frame = projectSpace(
      angle,
      nested,
      camera.pose,
      turnAxis,
      nested || projection === 'nested' ? chart.coordinates.get(point)[3] : binding.layer,
      chart,
      sumShare,
      options,
    )
    for (const v of frame) nodes.get(v.op).hidden = !v.opacity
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
    const chosen = markers.get(point).opacity ? markers.get(point) : markers.get(chart.flip(point, 3))
    pickable = []
    for (const p of markers.values()) {
      const { op, px, py, width, height, depth, opacity, scale, emphasis } = p
      const { button, dot, clearance, cutout } = marks.get(op)
      const selected = p === chosen
      const { x, y } = labelPosition(px, py, w / 2, h / 2, width, height, prefs.offset)
      const z = depth / (Math.sqrt(3) * scale)
      const layer = layerOpacity(emphasis, prefs)
      const ink = opacity * layer * (selected ? 1 : vertexOpacity(z, prefs.rearOpacity / 100))
      const named =
        prefs.labels === 'All' ||
        (prefs.labels === 'Front' && solid.front.has(op)) ||
        (prefs.labels === 'Selected' && selected) ||
        button.matches(':focus-visible')
      button.classList.toggle('unnamed', !named)
      button.classList.toggle('chosen', selected)

      button.style.transform = 'translate(' + x + 'px,' + y + 'px) translate(-50%,-50%)'
      button.style.setProperty('--visibility', ink)
      button.style.setProperty('--layer', layer * opacity)
      button.style.setProperty('--rank', selected ? 100 : Math.round(20 + z * 16 + 40 * emphasis))
      // Cut the full text box from every wire and pulse, even for faint
      // names. Only absent labels release their clearance.
      clearance.setAttribute('x', x - width / 2 - 2)
      clearance.setAttribute('y', y - height / 2 - 1)
      clearance.setAttribute('width', opacity && named ? width + 4 : 0)
      clearance.setAttribute('height', height + 2)

      const separation = Math.hypot(px - chosen.px, py - chosen.py)
      const exposed = selected ? 1 : smoothstep(2, 6, separation)
      dot.dataset.divisor = p.divisor
      dot.setAttribute('cx', px)
      dot.setAttribute('cy', py)
      const radius = prefs.radius + (selected ? 1.25 * fade : 0)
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
    wires.forEach(({ a, b, axis }, i) => {
      const u = projected.get(a),
        v = projected.get(b),
        line = lines[i]
      const rear = axis !== 3 && solid.hidden(a, b)
      line.classList.toggle('rear', rear)
      line.classList.toggle(
        'omitted',
        axis === 3 ? prefs.bridges === 'Hidden' : rear && prefs.hiddenEdges === 'Hidden',
      )
      line.style.setProperty('--depth', (u.depth / u.scale + v.depth / v.scale) / 2)
      line.setAttribute('x1', u.px)
      line.setAttribute('y1', u.py)
      line.setAttribute('x2', v.px)
      line.setAttribute('y2', v.py)
      const present = Math.min(u.opacity, v.opacity)
      line.style.setProperty('--present', present)
      line.style.opacity =
        present * (axis === 3 ? prefs.bridgeOpacity / 100 : layerOpacity(u.emphasis, prefs))
    })
    edgeView.paint(projected)
    lights.draw(projected, route, waveTime, chart)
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
    const endAngle = endNested ? 0 : endSum * Math.PI
    // At rest both representations have identical canonical positions.
    // Entering or leaving nested mode never initiates an eversion.
    const resting = angle === 0 || angle === Math.PI
    if (resting && (nested || endNested || !previous)) angle = endAngle
    const startSum = sumShare
    const endBlend = system === 'categorical' ? 1 : 0
    const startBlend = categoricalShare
    const startAngle = angle,
      startNested = nested
    // Choose the plane at rest. A reversal mid-flight retains the plane.
    if (!turnAxis || (resting && angle !== endAngle)) turnAxis = viewingAxis(camera.pose)
    let last = performance.now(),
      elapsed = 0
    const count = route?.waves.length ?? 0
    const duration = Math.max(
      !endNested ? Math.max(300, (1000 * Math.abs(endAngle - startAngle)) / Math.PI) : 300,
      startBlend === endBlend ? 0 : 520,
      count ? 300 + count * 215 : 0,
    )
    function tick(time) {
      elapsed += Math.max(0, time - last) * prefs.speed
      last = Math.max(time, last)
      const t = Math.min(1, elapsed / duration)
      let progress = t * t * (3 - 2 * t)
      const nextAngle = t === 1 ? endAngle : startAngle + (endAngle - startAngle) * progress
      // Sample the invisible crossing even if RAF skips past it. Do not
      // defer the final frame for reduced motion or immediate navigation.
      const crosses = t < 1 && (angle - crossing) * (nextAngle - crossing) < 0
      if (crosses) progress = (crossing - startAngle) / (endAngle - startAngle)
      waveTime = t * (count + 0.44) - 0.09
      categoricalShare = t === 1 ? endBlend : startBlend + (endBlend - startBlend) * progress
      angle = crosses ? crossing : nextAngle
      sumShare = t === 1 ? endSum : startSum + (endSum - startSum) * progress
      nested = t === 1 ? endNested : startNested + (endNested - startNested) * progress
      paint()
      if (t < 1) animation = requestAnimationFrame(tick)
      else {
        animation = 0
        route = null
        lights.stop()
        drawing.classList.remove('moving')
      }
    }
    if (
      animate &&
      !reduced.matches &&
      (angle !== endAngle || sumShare !== endSum || nested !== endNested || startBlend !== endBlend || route)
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
        <dt>Status</dt><dd>The four roots are Haskell classes. Prefixed names are proposed.</dd>
      </dl>
      <h3>Interaction</h3>
      <dl>
        <dt>Compare</dt><dd>Click a line or Tab to it and press Enter or Space.</dd>
        <dt>View settings</dt><dd>Use the sliders beside Reset to adjust rendering. The background, material and lighting options for Sum affect only the diagram.</dd>
        <dt>Nested cubes</dt><dd>Connecting edges join Product outside to Sum inside.</dd>
        <dt>Single cube</dt><dd>Switch the codomain tensor to turn the cube inside out.</dd>
        <dt>Rotate</dt><dd>Drag the cube or compass. Select a compass tip to face it.</dd>
        <dt>Zoom</dt><dd>Scroll or pinch over either view.</dd>
        <dt>Keyboard</dt><dd>Focus the cube or compass. Arrows orbit, [ ] roll, + and − zoom.</dd>
        <dt>Reset</dt><dd>Double-click, choose Reset or press 0.</dd>
      </dl>
    </div>`,
    )

  function show(next, animate) {
    if (next.system !== system) {
      setChart(next.system)
      if (!point) categoricalShare = system === 'categorical' ? 1 : 0
    }
    const previous = point
    point = next.point
    const current = chart.binding(angle, turnAxis?.axis ?? 0, point.codomain.tensor === 'Sum')
    if (binding !== current) bindSlots(current)
    camera.legend(chart.axes)
    projection = next.projection
    $('view-inner').closest('details').hidden = projection !== 'nested'
    for (const button of controls) {
      const dim = chart.axes[Number(button.dataset.axis)]
      button.setAttribute('aria-pressed', dim.value(point) === button.dataset.value)
    }
    for (const button of modes) button.setAttribute('aria-pressed', projection === button.dataset.projection)
    let i = 0
    for (const [v, button] of nodes) {
      i++
      button.setAttribute('aria-pressed', v === point)
      if (v === point) $('position').textContent = String(i).padStart(2, '0') + ' / 16'
    }
    $('meaning').textContent = studyFor(point).interpretation
    const unit = point.unitName + ' :: ' + point.unitSignature
    $('unitType').innerHTML = highlight(unit)
    $('copyUnit').dataset.copy = unit
    const expanded = [...$('study').querySelectorAll('details')].map((d) => d.open)
    $('study').innerHTML = renderStudy(point, highlight)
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
    $('opType').innerHTML = highlight(point.operationName + ' :: ' + point.signature)
    $('copyType').dataset.copy = point.operationName + ' :: ' + point.signature
    $('classLink').innerHTML = point.relatedClass
      ? '<button class="outline" data-go="' +
        point.relatedClass +
        '">' +
        icon('graph') +
        'Haskell class · ' +
        point.relatedClass +
        '</button>'
      : '<span>Proposed structural name. No class or laws assumed.</span>'
    hover(null)
    edgeView.show(next, wires)
    move(animate, next.edge ? null : previous)
  }
  return { show, notation }
}
