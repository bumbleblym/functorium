import { charts, otherChart, pairs, interactions, roundTripCases, vertices, pairFor, byId } from './space.js'
import { studyFor, esc, refs, paragraph, section, snippet } from './study.js'
const $ = (id) => document.getElementById(id)
const title = (pair) => pair.a.className + ' ↔ ' + pair.b.className
const columns = (pair, render) =>
  '<div class="pairCols">' + [pair.a, pair.b].map((op) => '<div>' + render(op) + '</div>').join('') + '</div>'
const axisName = (system, i) => charts[system].axes[i].label

function changes(pair, system) {
  const label = system === 'operational' ? 'Operational' : 'Categorical'
  const delta = pair[system]
  return (
    '<h4>' +
    label +
    ' · ' +
    (delta.length === 1 ? 'Adjacent' : delta.length + ' coordinates differ') +
    '</h4>' +
    charts[system].axes
      .map((dim, i) => {
        const a = dim.value(pair.a),
          b = dim.value(pair.b)
        return (
          '<div class="changeRow ' +
          (a === b ? '' : 'changed') +
          '" data-dim="' +
          i +
          '"><span>' +
          axisName(system, i) +
          '</span><span>' +
          (a === b ? a : a + ' → ' + b) +
          '</span></div>'
        )
      })
      .join('')
  )
}

// Align lexical tokens by longest common subsequence so repeated f, a and b
// don't turn an inserted Either into a highlight of the whole remaining type.
export function difference(a, b) {
  if (a.includes(' -> ') && b.includes(' -> ')) {
    const [inputA, outputA] = a.split(' -> '),
      [inputB, outputB] = b.split(' -> ')
    const input = difference(inputA, inputB),
      output = difference(outputA, outputB)
    return [0, 1].map((i) => input[i] + ' -> ' + output[i])
  }
  const tokens = (s) => s.match(/->|\w+|[^\s]/g)
  const x = tokens(a),
    y = tokens(b)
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
  return [a, b].map((s, k) => {
    let pos = 0
    return s.replace(/->|\w+|[^\s]/g, (token) =>
      common[k].has(pos++) ? esc(token) : '<mark>' + esc(token) + '</mark>',
    )
  })
}

function signatures(pair, binary) {
  const key = binary ? 'signature' : 'unitSignature'
  const values = difference(pair.a[key], pair.b[key])
  return (
    '<h4>' +
    (binary ? 'Binary' : 'Nullary') +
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
    '<h4>Reversed signatures</h4>' +
    paragraph(
      'Take f = ' +
        f.operationName +
        ' and g = ' +
        g.operationName +
        '. For the nullary maps use f = ' +
        f.unitName +
        ' and g = ' +
        g.unitName +
        '. Check the two identities separately for each pair.',
    ) +
    (f.variance !== g.variance
      ? paragraph(
          'The variances differ. A common underlying constructor with both actions is needed to compose the chosen implementations.',
        )
      : '') +
    '<table><thead><tr><th>g . f = id</th><th>f . g = id</th><th>Requirement</th></tr></thead><tbody>' +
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
    '</tbody></table><p>For f ∷ A → B and g ∷ B → A, a dash leaves that identity unconstrained. Having two operations alone does not establish either identity.</p>' +
    refs(['Retract'])
  )
}
function interaction(i, highlight) {
  const evidence = (e) =>
    '<p><code>' + esc(e.claim) + '</code> · <strong>' + e.status + '</strong><br>' + esc(e.reason) + '</p>'
  const trips = (label, t) =>
    t ? '<h4>' + label + '</h4>' + evidence(t.section) + evidence(t.retraction) : ''
  return section(
    i.title,
    paragraph(i.assumptions) +
      i.laws.map(evidence).join('') +
      trips('Binary', i.binary) +
      trips('Nullary', i.unit) +
      i.implementations.map((id) => snippet(id, highlight)).join('') +
      refs(i.refs),
  )
}

export function describe(pair, system, highlight) {
  const other = otherChart(system)
  const docs = [pair.a, pair.b].map(studyFor)
  const examples = interactions.filter((i) => i.members.includes(pair.a.id) && i.members.includes(pair.b.id))
  const sameDirection = pair.a.direction === pair.b.direction
  const sameVariance = pair.a.variance === pair.b.variance
  const relationship =
    (sameDirection
      ? 'Both require the same direction of the associativity and unit diagrams. Substitute the indicated tensors and units separately.'
      : 'Lax requires associativity and two unit laws. Oplax requires coassociativity and two counit laws. Neither enforces a round trip.') +
    (sameVariance
      ? ' Both naturality squares use the same variance.'
      : ' The naturality squares use opposite mapping actions. Reverse the underlying maps on the contravariant side.')
  return (
    '<div class="opResult"><h1>Compare structures</h1><button class="outline" data-exit>Close</button></div>' +
    columns(
      pair,
      (op) =>
        '<button class="endpoint" data-endpoint="' +
        op.id +
        '">' +
        op.className +
        ' ↗</button><small>' +
        op.variance +
        ' · ' +
        op.direction +
        '</small>',
    ) +
    changes(pair, system) +
    section('Other coordinate system', changes(pair, other)) +
    signatures(pair, true) +
    signatures(pair, false) +
    '<p class="caveat">Adjacency records one changed setting. It establishes no implication, equivalence or inverse.</p>' +
    section(
      'Law comparison',
      paragraph(relationship) +
        columns(pair, (op) => '<b>' + op.className + '</b>' + paragraph(studyFor(op).interpretation)),
    ) +
    roundTrips(pair) +
    examples.map((i) => interaction(i, highlight)).join('') +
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
            refs(s.refs)
          )
        })
        .join(''),
    ) +
    section('References', refs(docs.flatMap((s) => s.refs).concat(examples.flatMap((i) => i.refs)))) +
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

// Inclusive distance to a segment in screen space, including edge-on points.
function distance(x, y, { u, v }) {
  const dx = v.px - u.px,
    dy = v.py - u.py
  const t = Math.max(0, Math.min(1, ((x - u.px) * dx + (y - u.py) * dy) / (dx * dx + dy * dy || 1)))
  return Math.hypot(x - u.px - dx * t, y - u.py - dy * t)
}

export function setupEdges(svg, lines, marks, update, highlight) {
  const list = $('edgeList'),
    panel = $('comparison'),
    toggle = $('edgeToggle')
  let state,
    edges,
    geometry = []
  function closeMenu() {
    list.hidden = true
    toggle.setAttribute('aria-expanded', 'false')
    emphasize(null)
  }
  function choose(pair) {
    closeMenu()
    if (!pair) {
      update({ edge: null })
      return
    }
    const point = [pair.a, pair.b].includes(state.point) ? state.point : pair.a
    update({ edge: pair, point })
    $('square').scrollTop = 0
    if (matchMedia('(max-width:780px)').matches) panel.scrollIntoView({ block: 'start' })
    panel.querySelector('[data-exit]').focus({ preventScroll: true })
  }
  function emphasize(pair) {
    pair = pair ?? state?.edge
    if (!state) return
    for (const [op, { button, dot, clearance }] of marks) {
      const paired = !!pair && (pair.a === op || pair.b === op)
      button.classList.toggle('paired', paired)
      dot.classList.toggle('paired', paired)
      clearance.classList.toggle('paired', paired)
    }
    edges.forEach(({ pair: p }, i) => lines[i].classList.toggle('inspected', p === pair))
    for (const el of $('selectors').querySelectorAll('[data-dim]'))
      el.classList.toggle('inspected', !!pair?.[state.system].includes(+el.dataset.dim))
    $('edgeHint').textContent = pair
      ? title(pair) + ' · ' + pair[state.system].map((i) => axisName(state.system, i)).join(', ')
      : 'Each edge changes one setting.'
  }
  function events(el) {
    el.onmouseenter = el.onfocus = () => emphasize(pairs.get(el.dataset.edge))
    el.onmouseleave = el.onblur = () => emphasize(null)
  }
  function menu(options) {
    list.innerHTML = options
      .map(
        ({ axis, pair }) =>
          '<button data-edge="' +
          pair.id +
          '" data-dim="' +
          axis +
          '"><b>' +
          axisName(state.system, axis) +
          '</b> ' +
          title(pair) +
          '</button>',
      )
      .join('')
    list.hidden = false
    toggle.setAttribute('aria-expanded', 'true')
    for (const el of list.children) {
      events(el)
      el.onclick = () => choose(pairs.get(el.dataset.edge))
    }
    list.firstElementChild?.focus({ preventScroll: true })
  }
  toggle.onclick = () => (list.hidden ? menu([...edges].sort((a, b) => a.axis - b.axis)) : closeMenu())
  list.onkeydown = (e) => {
    if (e.key === 'Escape') {
      closeMenu()
      toggle.focus()
    }
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault()
      const next = e.key === 'ArrowDown' ? e.target.nextElementSibling : e.target.previousElementSibling
      next?.focus()
    }
  }
  document.addEventListener('pointerdown', (e) => {
    if (!list.hidden && !e.target.closest('#edgePicker')) closeMenu()
  })
  const hits = lines.map((_, i) => {
    const hit = document.createElementNS(svg.namespaceURI, 'path')
    hit.classList.add('hit')
    hit.setAttribute('role', 'button')
    events(hit)
    hit.onclick = (e) => {
      const rect = svg.getBoundingClientRect()
      const options = geometry.filter(
        (g) => g.visible && distance(e.clientX - rect.left, e.clientY - rect.top, g) < 10,
      )
      if (options.length > 1) menu(options)
      else choose(edges[i].pair)
    }
    hit.onkeydown = (e) => {
      if (e.key === 'Enter' || e.key === ' ') {
        e.preventDefault()
        choose(edges[i].pair)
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
  function show(next, wires) {
    state = next
    edges = wires
    closeMenu()
    edges.forEach(({ pair, axis }, i) => {
      hits[i].dataset.edge = pair.id
      hits[i].setAttribute('aria-label', 'Compare ' + title(pair) + ' · ' + axisName(state.system, axis))
    })
    for (const id of ['selectors', 'derived', 'study']) $(id).hidden = !!state.edge
    panel.hidden = !state.edge
    panel.innerHTML = state.edge ? describe(state.edge, state.system, highlight) : ''
  }
  function paint(projected) {
    geometry = edges.map(({ a, b, axis, pair }, i) => {
      const u = projected.get(a),
        v = projected.get(b),
        hit = hits[i]
      const visible = u.opacity > 0.5 && v.opacity > 0.5
      hit.style.display = visible ? '' : 'none'
      hit.setAttribute('tabindex', visible ? '0' : '-1')
      hit.setAttribute('d', 'M' + u.px + ',' + u.py + 'L' + v.px + ',' + v.py)
      hit.setAttribute('aria-pressed', pair === state.edge)
      return { u, v, axis, pair, visible }
    })
  }
  return { show, paint }
}
