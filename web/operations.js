import { setupEdges } from './edges.js'
import { renderStudy, studyFor } from './study.js'
import { makeLights } from './light.js'
import { setupCamera } from './camera.js'
import { placeLabels } from './labels.js'
import {
  charts,
  otherChart,
  vertices,
  projectSpace,
  viewportRadius,
  viewingAxis,
  shortestWaves,
  layout,
} from './space.js'

const $ = (id) => document.getElementById(id)
const tensor = (side) => (side.tensor === 'Product' ? '×' : '+')
const variance = (op) => (op.variance === 'Covariant' ? '⁺' : '⁻')
const arrow = (op, outside, inside) =>
  op.direction === 'Lax' ? outside + ' → ' + inside : inside + ' → ' + outside

function equation(op) {
  const symbol = (side) => '<b>' + tensor(side) + '</b>'
  return arrow(op, 'F a ' + symbol(op.codomain) + ' F b', 'F (a ' + symbol(op.domain) + ' b)')
}

// Keep all six fields in place. Only the four active coordinates have
// buttons. Variance describes the mapping, so it sits outside the table.
function settings(system) {
  function field(axis, owner = system) {
    const { label, choices } = charts[owner].axes[axis]
    if (owner !== system) return `<span class="readout" data-derived="${axis}"></span>`
    return `<div class="choice" data-dim="${axis}" role="group" aria-label="${label}">
      ${choices.map((choice) => `<button data-axis="${axis}" data-value="${choice}">${choice}</button>`).join('')}
    </div>`
  }
  return `<table aria-label="Domain and codomain">
    <thead><tr><td></td><th scope="col">Domain</th><th scope="col">Codomain</th></tr></thead>
    <tbody>
      <tr><th scope="row">Orientation</th><td>${field(1, 'categorical')}</td><td>${field(2, 'categorical')}</td></tr>
      <tr><th scope="row">Tensor</th><td>${field(0)}</td><td>${field(3)}</td></tr>
    </tbody>
  </table>
  <div class="mapping">${[1, 2].map((i) => `<div><strong>${charts.operational.axes[i].label}</strong>${field(i, 'operational')}</div>`).join('')}</div>`
}

const reduced = matchMedia('(prefers-reduced-motion: reduce)')

export function setupOperations(update, icon, highlight, openModal) {
  const drawing = $('drawing')
  const svg = $('skeleton')
  let point, projection, system, chart, controls, wires, turnAxis
  let angle = 0,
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
  svg.append(mask, ink)
  const lines = charts.operational.edges.map(() => {
    const line = element('line')
    ink.append(line)
    return line
  })

  const camera = setupCamera(drawing, paint, reduced)
  // Bind operation identities to persistent corner slots. A W change
  // relabels the existing cube in place before its geometry starts moving.
  let reversed = false
  const marks = new Map()
  const nodes = new Map()
  const slots = vertices.map((key) => {
    const leader = element('path')
    leader.classList.add('leader')
    ink.append(leader)
    const clearance = element('rect')
    mask.append(clearance)
    const dot = element('circle')
    dot.setAttribute('aria-hidden', 'true')
    const button = document.createElement('button')
    $('vertices').append(button)
    return { key, leader, dot, button, clearance }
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

  function bindSlots() {
    for (const slot of slots) {
      const { key, dot, button } = slot
      const op = reversed ? chart.flip(key, 3) : key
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
      button.onfocus = () => hover(op)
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
      dot.onmouseleave = button.onmouseleave = button.onblur = () => hover(null)
    }
  }

  const edgeView = setupEdges(svg, lines, marks, update, highlight)
  const lights = makeLights(ink, nodes, $('derived'))
  for (const { dot } of slots) svg.append(dot)
  let route,
    waveTime = 0,
    edgeBlend = 0
  const fading = Array.from({ length: 8 }, () => {
    const path = document.createElementNS(svg.namespaceURI, 'path')
    path.classList.add('previous')
    ink.prepend(path)
    return path
  })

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
    let change
    wires.forEach(({ a, b, axis }, i) => {
      const adjacent = a === target || b === target
      const connecting = hovered && adjacent && (a === point || b === point)
      lines[i].classList.toggle('adjacent', adjacent)
      lines[i].classList.toggle('connecting', !!connecting)
      if (connecting && target !== point) {
        const dim = chart.axes[axis]
        change = dim.label + ' → ' + dim.value(target)
      }
    })
    $('edgeHint').textContent = change || (hovered ? hovered.signature : 'Each edge changes one setting.')
  }

  const previousLabels = new Map()
  const glideFrames = 24
  let settleFrame = 0
  let size
  function paint() {
    const w = drawing.clientWidth,
      h = drawing.clientHeight
    if (!w || !h || !point) return
    const radius = viewportRadius(w, h, camera.zoom)
    const frame = projectSpace(angle, nested, camera.pose, turnAxis, layout.get(point)[3])
    for (const v of frame) {
      const button = nodes.get(v.op)
      button.hidden = !v.opacity
    }
    const projected = new Map()
    for (const v of frame) {
      const button = nodes.get(v.op)
      const px = w / 2 + v.x * radius,
        py = h / 2 + v.y * radius
      Object.assign(v, {
        button,
        selected: v.op === point,
        px,
        py,
        x: px,
        y: py,
        width: button.offsetWidth,
        height: button.offsetHeight,
      })
      projected.set(v.op, v)
    }
    const segments = []
    for (const { a, b } of wires) {
      const u = projected.get(a),
        v = projected.get(b)
      if (u.opacity && v.opacity) segments.push({ x1: u.px, y1: u.py, x2: v.px, y2: v.py })
    }
    const key = w + 'x' + h
    if (key !== size) previousLabels.clear()
    size = key
    const chosen = projected.get(point)
    pickable = []
    for (const { op, px, py, selected, opacity, depth } of frame) {
      const { dot } = marks.get(op)
      const covered = !selected && Math.hypot(px - chosen.px, py - chosen.py) < 3
      dot.setAttribute('cx', px)
      dot.setAttribute('cy', py)
      dot.setAttribute('r', selected ? 4.25 : 3)
      dot.style.opacity = covered ? 0 : opacity
      const interactive = !covered && opacity >= 0.5
      dot.style.pointerEvents = interactive ? 'all' : 'none'
      if (interactive) pickable.push(projected.get(op))
      dot.style.setProperty('--depth', depth)
      dot.classList.toggle('selected', selected)
      marks.get(op).button.style.zIndex = selected ? 100 : 1
    }
    function drawNames(remaining) {
      const pending = placeLabels(frame, w, h, previousLabels, segments, {
        settle: remaining < glideFrames,
        immediate: reduced.matches,
      })
      previousLabels.clear()
      for (const p of frame) {
        const { op, x, y, px, py, opacity, width, height } = p
        const { button, leader, clearance } = marks.get(op)
        previousLabels.set(button, { ...p })
        button.style.transform = 'translate(' + x + 'px,' + y + 'px) translate(-50%,-50%)'
        button.style.opacity = opacity
        clearance.setAttribute('x', x - width / 2 - 2)
        clearance.setAttribute('y', y - height / 2)
        clearance.setAttribute('width', width + 4)
        clearance.setAttribute('height', height)
        clearance.style.opacity = opacity
        const separation = Math.hypot(
          Math.max(0, Math.abs(x - px) - width / 2),
          Math.max(0, Math.abs(y - py) - height / 2),
        )
        leader.setAttribute('d', 'M' + px + ',' + py + 'L' + x + ',' + y)
        leader.style.opacity = opacity * Math.max(0, Math.min(0.65, (separation - 12) / 14))
      }
      drawing.classList.toggle('settling', !!pending && remaining > 0)
      if (pending && remaining > 0) {
        const next = () => {
          settleFrame = requestAnimationFrame(() => drawNames(remaining - 1))
        }
        // Give the next camera tick a chance to cancel the settling step.
        if (remaining === glideFrames) settleFrame = requestAnimationFrame(next)
        else next()
      }
    }
    // Comparing by slot keeps a chart switch, depth change or highlight
    // from restarting a finished glide. Selection only changes the ink.
    if (
      frame.some((p) => {
        const last = previousLabels.get(p.button)
        return (
          !last ||
          last.op !== p.op ||
          last.opacity !== p.opacity ||
          last.px !== p.px ||
          last.py !== p.py ||
          last.width !== p.width ||
          last.height !== p.height
        )
      })
    ) {
      cancelAnimationFrame(settleFrame)
      drawNames(glideFrames)
    }
    const oldOpacity = system === 'operational' ? edgeBlend : 1 - edgeBlend
    charts[otherChart(system)].edges
      .filter((e) => e.axis === 2)
      .forEach(({ a, b }, i) => {
        const u = projected.get(a),
          v = projected.get(b)
        fading[i].setAttribute('d', 'M' + u.px + ',' + u.py + 'L' + v.px + ',' + v.py)
        fading[i].style.opacity = oldOpacity * Math.min(u.opacity, v.opacity)
      })
    wires.forEach(({ a, b, axis }, i) => {
      const u = projected.get(a),
        v = projected.get(b),
        line = lines[i]
      // Keep all twelve strokes opaque. Near edges have stronger contrast.
      line.style.setProperty('--depth', (u.depth + v.depth) / 2)
      line.setAttribute('x1', u.px)
      line.setAttribute('y1', u.py)
      line.setAttribute('x2', v.px)
      line.setAttribute('y2', v.py)
      line.style.opacity = Math.min(u.opacity, v.opacity) * (axis === 2 ? 1 - oldOpacity : 1)
    })
    edgeView.paint(projected)
    lights.draw(projected, route, waveTime, chart)
  }

  function move(animate, previous) {
    lights.stop()
    route =
      animate && !reduced.matches && previous && previous !== point
        ? shortestWaves(chart, previous, point)
        : null
    if (route) lights.start(route)
    cancelAnimationFrame(animation)
    const endNested = projection === 'nested' ? 1 : 0
    const endAngle = point.codomain.tensor === 'Sum' ? Math.PI : 0
    // An eversion can interrupt a chart change. Commit the active wires
    // immediately so only twelve strokes participate in the turn.
    const endBlend = system === 'categorical' ? 1 : 0
    const startBlend = !endNested && angle !== endAngle ? endBlend : edgeBlend
    const startAngle = angle,
      startNested = nested
    if (angle === 0 || angle === Math.PI) turnAxis = viewingAxis(camera.pose)
    const start = performance.now()
    const count = route?.waves.length ?? 0
    const duration = Math.max(
      !endNested ? Math.max(300, (1100 * Math.abs(endAngle - startAngle)) / Math.PI) : 300,
      startBlend === endBlend ? 0 : 520,
      count ? 300 + count * 215 : 0,
    )
    function tick(time) {
      const t = Math.min(1, Math.max(0, (time - start) / duration))
      const progress = t * t * (3 - 2 * t)
      waveTime = t * (count + 0.44) - 0.09
      edgeBlend = t === 1 ? endBlend : startBlend + (endBlend - startBlend) * progress
      angle = t === 1 ? endAngle : startAngle + (endAngle - startAngle) * progress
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
      (angle !== endAngle || nested !== endNested || startBlend !== endBlend || route)
    ) {
      drawing.classList.add('moving')
      tick(start)
    } else tick(start + duration)
  }

  new ResizeObserver(paint).observe(drawing)
  reduced.addEventListener('change', () => {
    if (point) move(false)
  })
  $('notation').onclick = () =>
    openModal(
      'info',
      '<div class="modalTop">' +
        icon('cube') +
        '<h2>Reading the cubes</h2><button data-close class="iconBtn" aria-label="Close notation">' +
        icon('close') +
        '</button></div>' +
        '<div class="modalBody"><p>Each vertex represents a binary operation shape. An edge changes one choice. It says nothing about superclass constraints or laws.</p>' +
        '<h3>Comparing edges</h3><p>Choose a line or use Edges to reach any of the 32 comparisons, including codomain tensor changes in Single cube. Overlapping wires open a shorter list. Use Tab and Enter or Space. A comparison stays open even when its endpoints stop being neighbours.</p>' +
        '<h3>Camera</h3><p>Drag the cube or its orientation indicator to rotate both. Scroll or pinch over either to zoom. Choose an axis end to face it. Double-click or Reset to return home. With the cube or an endpoint focused use arrows to orbit, brackets to roll, + or − to zoom and 0 to reset. The six labels align the view with the corresponding choices.</p>' +
        '<h3>Reading the controls</h3><p>Read the domain and codomain down the two columns. Operational lets you select variance and direction below the table. Categorical lets you select the two orientations in the top row. The other pair is calculated for you. Both modes let you choose the two tensors. Domain chooses the tensor inside F. Codomain chooses the tensor between F a and F b. The symbols × and + stand for a pair and Either.</p>' +
        '<p>Matching orientations give a covariant F⁺. Opposite orientations give a contravariant F⁻. Choosing Dual in the codomain reverses the arrow, from lax to oplax.</p>' +
        '<h3>Reading the names</h3><p>Apply and Alt are covariant. Divise and Decide are contravariant. The second in each pair uses a sum inside F. Sum as a prefix selects a sum outside F. Un reverses the arrow and implies no inverse, section or retraction laws. Only the four unprefixed names refer to existing classes here.</p>' +
        '<h3>Two coordinate systems</h3><p>Operational keeps variance fixed when you reverse the arrow. Categorical keeps domain orientation fixed instead. Switching modes keeps each operation in place. In Categorical, the codomain orientation edges run diagonally because changing codomain orientation also changes variance. Read the domain orientation labels on the Codomain Id face. On the Dual face the domain values run the other way. Dashed edges switch the codomain tensor. In Single cube, change that tensor to turn the cube inside out.</p></div>',
    )

  return function show(next, animate) {
    if (next.system !== system) setChart(next.system)
    const previous = point
    point = next.point
    if (!previous || previous.codomain.tensor !== point.codomain.tensor) {
      if (previous && projection === 'cube' && next.projection === 'cube' && nested === 0)
        reversed = !reversed
      bindSlots()
    }
    wires = reversed ? chart.oppositeEdges : chart.edges
    wires.forEach(({ a, axis }, i) => {
      lines[i].dataset.layer = axis === 3 ? 'bridge' : a.codomain.tensor
      lines[i].dataset.axis = axis
      lines[i].dataset.dim = axis
    })
    camera.legend(chart.axes, charts[otherChart(system)].axes)
    projection = next.projection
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
}
