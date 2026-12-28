import guide from './guide.json' with { type: 'json' }
import { icon } from './icons.js'
import { classLabel, codeBlock, copyButton, esc, highlight } from './markup.js'
import { parallelReport, restatements, disagreements, neighbourhood } from './atlas.js'
import { entries } from './data.js'

export const studyFor = (op) => guide.studies[op.className]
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
          '&nbsp;' + icon('external') + '</a>'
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
export const unitLabel = (op) => op.direction === 'Lax' ? 'Unit' : 'Counit'
export const lawsFor = (op) => guide.conditions[op.direction]
export const snippet = key => codeBlock(guide.snippets[key], 'construction')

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

export function binaryProvider(op) {
  const [cls] = op.providers
  if (!cls) return 'open question'
  const label = cls === op.className ? 'Haskell class' : esc(cls)
  return `<button class="outline" data-go="${esc(cls)}" aria-label="Open Haskell class ${esc(cls)} in Orion">${icon('orion')}${label}</button>`
}

function classLink(id) {
  return `<button data-go="${esc(id)}" aria-label="Open ${esc(id)} in Orion"><span>${classLabel(id)}</span>${icon('orion')}</button>`
}

function canonicalProviders([base, ...others], methods) {
  const primary = '<div class="providers canonical"><h4>Canonical provider</h4>' + classLink(base) + '</div>'
  if (!others.length) return primary
  const rows = others.map((id) => {
    const prefix = entries[id].mod + '.'
    const names = methods[id].map((name) => esc(name.startsWith(prefix) ? name.slice(prefix.length) : name))
    return '<dt>' + classLink(id) + '</dt><dd><code>' + names.join(', ') + '</code></dd>'
  })
  return primary + '<h4>Coinciding by law</h4><dl class="providers">' + rows.join('') + '</dl>'
}

function classes(ids, canonical = false, methods) {
  if (!ids.length) return ''
  const links = canonical
    ? canonicalProviders(ids, methods)
    : '<h4>' + (ids.length === 1 ? 'Haskell class' : 'Haskell classes') + '</h4>' +
      '<div class="providers">' + ids.map(classLink).join('') + '</div>'
  const definitions = ids
    .map((id) => {
      const c = entries[id]
      return (
        '<h4>' + esc(id) + '</h4>' +
        codeBlock(c.def, id + ' definition') +
        c.instances
          .filter(([, desc]) => desc)
          .slice(0, 2)
          .map(([name, desc]) => '<p><code>' + esc(name) + '</code> · ' + esc(desc) + '</p>')
          .join('') +
        refs([id])
      )
    })
    .join('')
  return links + section('Definitions and examples', definitions)
}

// Keep the copy action outside the disclosure. It stays available
// with the signature and never toggles the explanation.
function signature(title, codeId, copyId, value, body) {
  return `<div class="signature">
    <details>
      <summary><span>${title}</span><code id="${codeId}">${highlight(value)}</code></summary>
      <div>${body}</div>
    </details>
    ${copyButton(value, title.toLowerCase() + ' signature', copyId)}
  </div>`
}

export function renderStudy(op, system = 'operational') {
  const s = studyFor(op)
  const [natural, associative, left, right] = lawsFor(op)
  const base = s.mappingClass
  const code = s.canonical ? snippet(op.operationName) : ''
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
        snippet(c.code) +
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
        classes(op.providers, s.canonical, s.coincidingMethods) +
        parallelReport(op.operation) + restatements(op.operation) + disagreements(op.operation) +
        code +
        '<h4>Boundary case</h4>' +
        paragraph(s.boundary) +
        refs([base]) +
        diagram(natural) +
        diagram(associative),
    ) +
    signature(
      unitLabel(op),
      'unitType',
      'copyUnit',
      op.unitName + ' :: ' + op.unitSignature,
      (op.unitFree ? '<p class="unitStatus">free</p>' :
        op.unitProviders.length ? '' : '<p class="unitStatus">open question</p>') +
        paragraph(s.unitNote) +
        classes(op.unitProviders) +
        restatements(op.unit) + disagreements(op.unit) +
        (s.unitCode ? snippet(s.unitCode) : '') +
        (op.unitProviders.length || s.unitCode ? '' : paragraph('No class in the catalogue provides this ' + unitLabel(op).toLowerCase() + '.')) +
        '<h4>Boundary case</h4>' +
        paragraph(s.unitBoundary) +
        refs([base]) +
        '<h4>Coherence</h4><p>Both diagrams must commute for the same mapping action and the chosen pair of operations. A separately available ' +
        unitLabel(op).toLowerCase() +
        ' may violate these laws.</p>' +
        diagram(left) +
        diagram(right),
    ) +
    section('Neighbours and strong pairs', '<div id="neighbourhood">' + neighbourhood(op, system) + '</div>') +
    section('Overview and notation', notation) +
    section(
      'Alternative presentations',
      '<p>Compiled Haskell with RankNTypes. Each correspondence has a proof sketch below. Tests cover representative values and do not constitute a formal proof.</p>' +
        alternatives,
    ) +
    references(s.refs)
  )
}
