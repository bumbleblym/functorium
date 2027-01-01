import { lawEvidence } from './atlas.js'
import { prose, esc, list } from './markup.js'
import { edgeDepth } from './surfaces.js'
import { charts, otherChart, interactions, roundTripCases, vertices, pairFor, byId } from './space.js'
import { studyFor, lawsFor, unitLabel, classSources, refs, references, paragraph, section, snippet } from './study.js'
const $ = (id) => document.getElementById(id)
const title = (pair) => pair.a.className + ' ↔ ' + pair.b.className
const columns = (pair, render) =>
  '<div class="pairCols">' + [pair.a, pair.b].map((op) => '<div>' + render(op) + '</div>').join('') + '</div>'
const axisName = (system, i) => charts[system].axes[i].label

function changes(pair, system) {
  const label = system === 'operational' ? 'Operational' : 'Categorical'
  const delta = pair[system]
  const rows = charts[system].axes.map((dim,i)=>{
    const a=dim.value(pair.a), b=dim.value(pair.b)
    return `<tr class="changeRow${a===b?'':' changed'}" data-dim="${i}">
      <th scope="row">${esc(dim.label)}</th><td>${a}</td><td>${b}</td></tr>`
  })
  return `<h4>${label} view</h4>
    <p>${delta.length===1 ? 'Exactly 1 coordinate differs' : prose.count(delta.length,'coordinate','differ')}.</p>
    <table><thead><tr><th>Setting</th><th>${esc(pair.a.className)}</th><th>${esc(pair.b.className)}</th></tr></thead>
    <tbody>${rows.join('')}</tbody></table>`
}

// Preserve application and arrow grouping from the type tree. Token
// alignment compares names and punctuation, never a parsed label.
const arrow = t => t.head.former === 'Fun' && t.args.length === 2
function tokens(t, precedence) {
  const {head, args} = t
  const group = (p, parts) => precedence > p ? ['(',...parts,')'] : parts
  if (arrow(t))
    return group(0,[...tokens(args[0],1),' ','->',' ',...tokens(args[1],0)])
  if (head.former === 'Tensor Product' && args.length === 2)
    return ['(',...tokens(args[0],0),',',' ',...tokens(args[1],0),')']
  const name = head.variable ?? head.parameter ?? ({
    'Unit Product':'()', 'Unit Sum':'Void', 'Tensor Sum':'Either', 'Tensor Product':'(,)', Fun:'(->)',
  })[head.former] ?? head.constructor
  if (typeof name !== 'string') throw Error('Missing signature head')
  return args.length ? group(1,[name,...args.flatMap(arg => [' ',...tokens(arg,2)])]) : [name]
}

// Compare corresponding inputs and results before aligning repeated
// occurrences within each side by longest common subsequence.
export function difference(a, b, precedence=0) {
  if (!precedence && arrow(a) && arrow(b)) {
    const input = difference(a.args[0], b.args[0], 1)
    const output = difference(a.args[1], b.args[1])
    return [0, 1].map(i => input[i] + ' -> ' + output[i])
  }
  const rows = [a,b].map(t => tokens(t,precedence))
  const [x,y] = rows.map(parts => parts.filter(token => token !== ' '))
  const m = Array.from({ length: x.length + 1 }, () => Array(y.length + 1).fill(0))
  for (let i = x.length - 1; i >= 0; i--)
    for (let j = y.length - 1; j >= 0; j--)
      m[i][j] = x[i] === y[j] ? 1 + m[i + 1][j + 1] : Math.max(m[i + 1][j], m[i][j + 1])
  const common = [new Set(), new Set()]
  let i = 0,
    j = 0
  while (i < x.length && j < y.length) {
    if (x[i] === y[j]) {
      common[0].add(i++)
      common[1].add(j++)
    } else if (m[i + 1][j] >= m[i][j + 1]) i++
    else j++
  }
  return rows.map((parts, k) => {
    let pos = 0
    return parts.map(token => token === ' ' || common[k].has(pos++) ? esc(token) : '<mark>'+esc(token)+'</mark>').join('')
  })
}

function signatures(pair, binary) {
  const key = binary ? 'term' : 'unitTerm'
  const values = difference(pair.a[key].body, pair.b[key].body)
  return (
    '<h4>' +
    (binary ? 'Operation' : pair.a.direction === pair.b.direction ? unitLabel(pair.a) : 'Unit and counit') +
    '</h4>' +
    columns(
      pair,
      (op) =>
        '<pre><b>' +
        (binary ? op.operationName : op.unitName) +
        '</b> ::\n' +
        values[op === pair.a ? 0 : 1] +
        '</pre>',
    )
  )
}
function roundTrips(pair) {
  if (!pair.reversed) return ''
  const [f, g] = pair.a.direction === 'Lax' ? [pair.a, pair.b] : [pair.b, pair.a]
  return (
    '<h4>Reversing the type leaves 2 laws to check</h4>' +
    paragraph('A round trip applies one operation and then the other. To be inverses, they must restore every input in either order. Check each law for the main operations and again for the unit and counit.') +
    '<pre>f = '+esc(f.operationName)+'\ng = '+esc(g.operationName)+'</pre>' +
    '<pre>f = '+esc(f.unitName)+'\ng = '+esc(g.unitName)+'</pre>' +
    (f.variance !== g.variance
      ? paragraph(
          'The variances differ. A common underlying constructor with both actions is needed to compose the chosen implementations.',
        )
      : '') +
    '<table><thead><tr><th><pre>g . f = id</pre></th><th><pre>f . g = id</pre></th><th>Requirement</th></tr></thead><tbody>' +
    roundTripCases
      .map(
        ([s, r, label]) =>
          '<tr><td>' +
          (s ? 'Yes' : '—') +
          '</td><td>' +
          (r ? 'Yes' : '—') +
          '</td><td>' +
          label +
          '</td></tr>',
      )
      .join('') +
    '</tbody></table><p>A dash means the corresponding law is optional for that row.</p>'
  )
}
function interaction(i) {
  const trips = (label, t) =>
    t ? '<h4>' + label + '</h4>' + lawEvidence(t.section) + lawEvidence(t.retraction) : ''
  const results = [...i.laws, ...[i.binary,i.unit].flatMap(t=>t ? [t.section,t.retraction] : [])]
  const failures = results.filter(e=>e.status==='Counterexample')
  const title = failures.length ? 'At '+i.title+', '+prose.count(failures.length,'law','fail')
    : results.some(e=>e.status==='Checked') ? 'The tested cases agree for '+i.title
    : 'The laws for '+i.title+' remain open here'
  return section(
    title,
    paragraph(i.assumptions) +
      i.laws.map(lawEvidence).join('') +
      trips('Operation', i.binary) +
      trips('Unit and counit', i.unit) +
      i.implementations.map(snippet).join('') +
      refs(classSources(i)),
  )
}

export function describe(pair, system) {
  const other = otherChart(system)
  const laws = [pair.a, pair.b].flatMap(lawsFor)
  const examples = interactions.filter((i) => i.members.includes(pair.a.id) && i.members.includes(pair.b.id))
  const sameDirection = pair.a.direction === pair.b.direction
  const sameVariance = pair.a.variance === pair.b.variance
  const relationship =
    (sameDirection
      ? 'Both operations regroup 3 inputs or outputs in the same direction. Check the unit laws with the combination of types chosen for each operation.'
      : 'A lax operation combines and an oplax operation separates. Each has a law for regrouping 3 values and 2 laws for removing a unit.') +
    (sameVariance
      ? ' Both use the same direction of mapping.'
      : ' One maps results forward with fmap. The other adapts inputs by precomposition with contramap.')
  const settings = pair[system].map(i=>charts[system].axes[i].meaning)
  const claim = pair.a.className+' and '+pair.b.className+(pair.reversed
    ? ' have opposite arrows'
    : ' differ in '+list(settings))
  return (
    '<div class="opResult"><h1>'+esc(claim)+'</h1><button class="outline" data-exit>Close</button></div>' +
    paragraph(studyFor(pair.a).interpretation+' '+studyFor(pair.b).interpretation) +
    columns(
      pair,
      (op) =>
        '<button class="endpoint" data-endpoint="' +
        op.id +
        '">' +
        op.className +
        ' ↗</button><small>' +
        (op.variance === 'Covariant' ? 'Maps results' : 'Adapts inputs') +
        (op.direction === 'Lax' ? ' and combines' : ' and splits') +
        '</small>',
    ) +
    changes(pair, system) +
    section('Other coordinate system', changes(pair, other)) +
    signatures(pair, true) +
    signatures(pair, false) +
    '<p class="caveat">An edge marks a change in a single setting. It implies no class relationship or guarantee that the operations undo one another.</p>' +
    section('Law comparison', paragraph(relationship)) +
    roundTrips(pair) +
    examples.map(interaction).join('') +
    section(
      'Constructions and limits',
      [pair.a, pair.b]
        .map((op) => {
          const s = studyFor(op)
          return (
            '<h4>' +
            op.className +
            '</h4>' +
            [s.construction, s.boundary, s.unitNote, s.unitBoundary].map(paragraph).join('') +
            refs(classSources(s))
          )
        })
        .join(''),
    ) +
    references([...laws, ...examples].flatMap((item) => item.refs).concat(pair.reversed ? ['Retract'] : [])) +
    '<label class="another">Compare ' +
    pair.a.className +
    ' with <select id="compareWith">' +
    vertices
      .filter((op) => op !== pair.a)
      .map(
        (op) =>
          '<option value="' +
          op.id +
          '" ' +
          (op === pair.b ? 'selected' : '') +
          '>' +
          op.className +
          '</option>',
      )
      .join('') +
    '</select></label>'
  )
}

// Hit paths overlap. Preview and select the closest visible segment,
// breaking ties by interpolated depth at the pointer, not SVG paint order.
export function wireAt(x, y, geometry) {
  let best,
    distance = Infinity,
    depth = -Infinity
  for (const { u, v, pair, visible } of geometry) {
    if (!visible) continue
    const dx = v.px - u.px,
      dy = v.py - u.py
    const t = Math.max(0, Math.min(1, ((x - u.px) * dx + (y - u.py) * dy) / (dx * dx + dy * dy || 1)))
    const d = Math.hypot(x - u.px - dx * t, y - u.py - dy * t)
    const z = edgeDepth(u, v, t)
    if (d < distance - 1e-6 || (Math.abs(d - distance) < 1e-6 && z > depth)) {
      best = pair
      distance = d
      depth = z
    }
  }
  return best
}

export function setupEdges(svg, lines, marks, update, updateNames, viewport, cameraMoving) {
  const panel = $('comparison')
  let state,
    edges,
    preview,
    geometry = []
  function choose(pair, source) {
    if (!pair) {
      const previous = state.edge
      update({ edge: null })
      const index = edges.findIndex((e) => e.pair === previous)
      const target = hits[index]
      if (target?.getAttribute('tabindex') === '0') target.focus({ preventScroll: true })
      else marks.get(state.point).button.focus({ preventScroll: true })
      return
    }
    const point = [pair.a, pair.b].includes(state.point) ? state.point : pair.a
    update({ edge: pair, point }, source)
    if (!$('operations').classList.contains('compact'))
      panel.querySelector('[data-exit]').focus({ preventScroll: true })
  }
  function emphasize(pair) {
    if (!state) return
    // Inspection owns the wire, both endpoints and the changed coordinate
    // until a new choice is committed. Never queue a hover behind it.
    preview = state.edge ? null : pair
    pair = state.edge ?? preview
    for (const [op, { dot, button }] of marks) {
      const paired = !!pair && (pair.a === op || pair.b === op)
      button.classList.toggle('paired', paired)
      dot.classList.toggle('paired', paired)
    }
    edges.forEach(({ pair: p }, i) => lines[i].toggle('inspected', p === pair))
    for (const el of $('selectors').querySelectorAll('.current [data-dim],.tensors [data-dim]'))
      el.classList.toggle('inspected', !!pair?.[state.system].includes(+el.dataset.dim))
    updateNames()
  }
  function underPointer(e, i) {
    const rect = viewport()
    return wireAt(e.clientX - rect.left, e.clientY - rect.top, geometry) ?? edges[i].pair
  }
  const hits = lines.map((_, i) => {
    const hit = document.createElementNS(svg.namespaceURI, 'path')
    hit.classList.add('hit')
    hit.setAttribute('role', 'button')
    // Reprojection can generate enter events under a stationary pointer.
    // Only actual movement can start a preview, never a captured drag.
    hit.onpointermove = (e) => {
      if (state.edge || e.buttons || e.pointerType === 'touch' || cameraMoving()) return
      const pair = underPointer(e, i)
      if (pair !== preview) emphasize(pair)
    }
    hit.onfocus = () => emphasize(edges[i].pair)
    hit.onpointerleave = hit.onblur = clearPreview
    hit.onclick = (e) => choose(e.detail ? underPointer(e, i) : edges[i].pair, hit)
    hit.onkeydown = (e) => {
      if (e.key === 'Enter' || e.key === ' ') {
        e.preventDefault()
        choose(edges[i].pair, hit)
      }
    }
    svg.append(hit)
    return hit
  })
  panel.onclick = (e) => {
    const button = e.target.closest('button')
    if (button?.hasAttribute('data-exit')) choose(null)
    if (button?.dataset.endpoint) update({ point: byId.get(button.dataset.endpoint), edge: null })
  }
  panel.onchange = (e) => {
    if (e.target.id === 'compareWith') choose(pairFor(state.edge.a, byId.get(e.target.value)))
  }
  function bind(wires) {
    const changed = edges !== wires
    edges = wires
    emphasize(null)
    edges.forEach(({ pair, axis }, i) => {
      const selected = String(pair === state.edge)
      if (hits[i].getAttribute('aria-pressed') !== selected) hits[i].setAttribute('aria-pressed', selected)
      if (!changed) return
      hits[i].dataset.edge = pair.id
      hits[i].setAttribute('aria-label', 'Compare ' + title(pair) + ' · ' + axisName(state.system, axis))
    })
  }
  function show(next, wires) {
    const panelChanged = state?.edge !== next.edge || (next.edge && state.system !== next.system)
    state = next
    bind(wires)
    if (!panelChanged) return
    for (const id of ['derived', 'study']) $(id).hidden = !!state.edge
    panel.hidden = !state.edge
    panel.innerHTML = state.edge ? describe(state.edge, state.system) : ''
  }
  function paint(projected) {
    geometry = edges.map(({ a, b, axis, pair }, i) => {
      const u = projected.get(a),
        v = projected.get(b),
        hit = hits[i]
      // Omitted strokes cannot steal pointer events. Retain comparisons
      // in the tab order and temporarily reveal the focused wire.
      const reachable = u.opacity > 0.5 && v.opacity > 0.5
      const visible =
        reachable &&
        !lines[i].classes.has('omitted') &&
        (Math.abs(u.px - v.px) > 1e-6 || Math.abs(u.py - v.py) > 1e-6)
      hit.style.display = reachable ? '' : 'none'
      hit.style.pointerEvents = visible ? '' : 'none'
      if (hit.tabIndex !== (reachable ? 0 : -1) || !hit.hasAttribute('tabindex'))
        hit.setAttribute('tabindex', reachable ? '0' : '-1')
      if (!reachable) return { u, v, axis, pair, visible }
      const path = 'M' + u.px + ',' + u.py + 'L' + v.px + ',' + v.py
      if (hit.getAttribute('d') !== path) hit.setAttribute('d', path)
      return { u, v, axis, pair, visible }
    })
  }
  function clearPreview() {
    if (preview) emphasize(null)
  }
  return { show, paint, bind, clearPreview }
}
