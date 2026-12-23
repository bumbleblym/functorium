import guide from './guide.json' with { type: 'json' }
import { entries } from './data.js'

export const studyFor = (op) => guide.studies[op.className]
export const esc = (value) =>
  String(value)
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
export const paragraph = (text) => '<p>' + esc(text) + '</p>'
export const section = (title, body) =>
  '<details><summary>' + esc(title) + '</summary><div>' + body + '</div></details>'
export function refs(ids) {
  return (
    '<div class="studyRefs">' +
    [...new Set(ids)]
      .map((id) => {
        const r = guide.references[id]
        const entry = entries[r.class ?? r.paper]
        const name = r.class ? r.class + ' · Haddock' : r.paper ? entry.mod : r.title
        return (
          '<a target="_blank" rel="noopener noreferrer" href="' +
          esc(r.url ?? entry.url) +
          '">' +
          esc(name) +
          '&nbsp;<span aria-hidden="true">↗&#xfe0e;</span></a>'
        )
      })
      .join('') +
    '</div>'
  )
}
// Haddock links accompany the classes they document.
export const classSources = (study) => study.refs.filter((id) => guide.references[id].class)
export const references = (ids) =>
  section('References', refs(ids.filter((id) => !guide.references[id].class)))
export const lawsFor = (op) => guide.conditions[op.direction]
export const snippet = (key, highlight) => '<pre>' + highlight(guide.snippets[key]) + '</pre>'

function diagram(law) {
  const columns = law.paths.map((text) => {
    const parts = text.split(/ →\[(.*?)\] /)
    return (
      '<div>' +
      parts
        .map((part, i) => (i % 2 ? '<small>↓ ' + esc(part) + '</small>' : '<span>' + esc(part) + '</span>'))
        .join('') +
      '</div>'
    )
  })
  return '<h4>' + law.label + '</h4><div class="routes">' + columns.join('') + '</div>' + refs(law.refs)
}

function classes(ids, highlight) {
  if (!ids.length) return ''
  const links = ids.map((id) =>
    `<button data-go="${id}" aria-label="Open ${id} in the class graph">${esc(id)}<span aria-hidden="true">↗&#xfe0e;</span></button>`,
  )
  const definitions = ids
    .map((id) => {
      const c = entries[id]
      return (
        '<h4>' + esc(id) + '</h4><pre>' +
        highlight(c.def) +
        '</pre>' +
        c.instances
          .slice(0, 2)
          .map(([name, desc]) => '<p><code>' + esc(name) + '</code> · ' + esc(desc) + '</p>')
          .join('') +
        refs([id])
      )
    })
    .join('')
  return (
    '<h4>' + (ids.length === 1 ? 'Haskell class' : 'Haskell classes') + '</h4>' +
    '<div class="providers">' + links.join('') + '</div>' +
    section('Definitions and examples', definitions)
  )
}

// Keep the copy action outside the disclosure. It stays available
// with the signature and never toggles the explanation.
function signature(title, codeId, copyId, value, body, highlight, icon) {
  const label = 'Copy ' + title.toLowerCase() + ' signature'
  return `<div class="signature">
    <details>
      <summary><span>${title}</span><code id="${codeId}">${highlight(value)}</code></summary>
      <div>${body}</div>
    </details>
    <button id="${copyId}" class="iconBtn copy" data-copy="${esc(value)}" aria-label="${label}" title="${label}">${icon('copy')}</button>
  </div>`
}

export function renderStudy(op, highlight, icon) {
  const s = studyFor(op)
  const [natural, associative, left, right] = lawsFor(op)
  const base = op.variance === 'Covariant' ? 'Functor' : 'Contravariant'
  const code = s.canonicalCode ? snippet(s.canonicalCode, highlight) : ''
  const trivial = op.direction === 'Lax' ? op.codomain.tensor === 'Sum' : op.codomain.tensor === 'Product'
  const titles =
    op.direction === 'Lax'
      ? 'μ combines two contexts and η introduces the unit.'
      : 'δ separates a context and ε gives the counit.'
  const notation =
    '<p>× is a pair and + is Either. The diagrams use ⋆ inside F and ⊗ outside. I and J are their respective units. Product has unit () and Sum has unit Void.</p>' +
    paragraph(titles) +
    '<p>α reassociates to the right. λ and ρ remove a left and right unit. Both routes in each diagram must agree. Read u and v in the oriented domain.</p>' +
    paragraph(
      base === 'Functor'
        ? 'F acts by fmap on maps and structural isomorphisms.'
        : 'For contravariance, u and v run backwards in Haskell. F acts by contramap. Use the inverse underlying associator or unitor inside contramap for Fα, Fλ and Fρ.',
    ) +
    '<p>Assume total parametric functions, lawful mapping and extensional equality. Bottom, seq and exceptions can invalidate these equations.</p>'
  const alternatives = s.conversions
    .map(
      (c) =>
        '<h4>' +
        esc(c.title) +
        '</h4>' +
        paragraph(c.assumptions) +
        snippet(c.code, highlight) +
        '<p><code>back . forth = id</code> and <code>forth . back = id</code> under these assumptions.</p>' +
        paragraph(c.proof) +
        refs(c.refs),
    )
    .join('')
  return (
    signature(
      'Operation',
      'opType',
      'copyType',
      op.operationName + ' :: ' + op.signature,
      paragraph(s.construction) +
        classes(s.operationClasses, highlight) +
        code +
        '<h4>Boundary case</h4>' +
        paragraph(s.boundary) +
        refs([base]) +
        diagram(natural) +
        diagram(associative),
      highlight,
      icon,
    ) +
    signature(
      op.direction === 'Lax' ? 'Unit' : 'Counit',
      'unitType',
      'copyUnit',
      op.unitName + ' :: ' + op.unitSignature,
      paragraph(s.unitNote) +
        classes(s.extensions, highlight) +
        (trivial ? snippet('trivial', highlight) : '') +
        (s.extensions.length || trivial ? '' : '<p>The catalogue has no class for this counit.</p>') +
        '<h4>Boundary case</h4>' +
        paragraph(s.unitBoundary) +
        refs([base]) +
        '<h4>Coherence</h4><p>Both diagrams must commute for the same mapping action and the chosen pair of operations. A separately available ' +
        (op.direction === 'Lax' ? 'unit' : 'counit') +
        ' may violate these laws.</p>' +
        diagram(left) +
        diagram(right),
      highlight,
      icon,
    ) +
    section('Overview and notation', notation) +
    section(
      'Alternative presentations',
      '<p>Compiled Haskell with RankNTypes. Each correspondence has a proof sketch below. Tests cover representative values and do not constitute a formal proof.</p>' +
        alternatives,
    ) +
    references(s.refs)
  )
}
