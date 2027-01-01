import cataloguedGuide from './guide.json' with { type: 'json' }
import { anchoredGuide } from './identities.js'
const guide = anchoredGuide(cataloguedGuide)
import { icon } from './icons.js'
import { classLabel, codeBlock, copyButton, esc, highlight, prose } from './markup.js'
import { parallelReport, restatements, disagreements, neighbourhood, classSource } from './atlas.js'
import { entries } from './data.js'

export const studyFor = (op) => guide.studies[op.className]
// A study and its side of a comparison use the same explanation.
// Keep the equation next to its reading, distinct from compiled examples.
export function paragraph(value) {
  const { sentence, equation } = typeof value === 'string' ? { sentence: value } : value
  const body = '<p>' + esc(sentence) + '</p>'
  return equation
    ? '<div class="guideEquation">' + body + codeBlock(equation, 'guide equation') + '</div>'
    : body
}
export const section = (title, body) =>
  '<details><summary>' + esc(title) + '</summary><div>' + body + '</div></details>'
export function refs(ids) {
  return (
    '<div class="studyRefs">' +
    [...new Set(ids)]
      .map((id) => {
        const r = guide.references[id]
        const entry = entries[r.class ?? r.paper]
        const name = r.class ? classSource(r.class) : r.paper ? entry.mod.replaceAll(' · ', ', ') : r.title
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
  return '<h4>' + law.label + '</h4><div class="routes">' + columns.join('') + '</div>'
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
  const primary = '<div class="providers canonical"><h4>Mapping alone suffices</h4>' + classLink(base) + '</div>'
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
        codeBlock(c.example, id + ' example', c.imp) +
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
  const notation =
    '<p>Both routes in each diagram must give the same answer. Read the arrows from top to bottom. For example, naturality means that mapping before the operation agrees with mapping afterwards.</p>' +
    '<p>F stands for the type constructor, such as a list. A pair (×) has a single unit value. A choice (+) uses Either and has Void as its unit. The symbol ⋆ combines types inside F and ⊗ combines them outside F. Their units are I and J respectively.</p>' +
    paragraph(op.direction === 'Lax'
      ? 'The operation μ combines both inputs and η introduces the unit.'
      : 'The operation δ splits the input and the counit ε removes a unit.') +
    '<p>The associator α regroups ' + prose.count(3, 'input') + ' to the right. The arrows λ and ρ remove a left and a right unit respectively. The identity arrow leaves its input unchanged.</p>' +
    paragraph(base === 'Functor'
      ? 'Use fmap to apply functions u and v or to change the grouping inside F.'
      : 'Use contramap with u and v running backwards. For Fα, Fλ and Fρ, use contramap with the inverse regrouping or unit map.') +
    '<p>These laws assume total parametric functions and lawful mapping. Parametricity means treating type parameters uniformly. Extensional equality means that functions agree on every input. Nontermination, seq or exceptions can change the results.</p>'
  const key = section('How to read the laws', notation)
  const alternatives = s.conversions
    .map(
      (c) =>
        '<h4>' +
        esc(c.title) +
        '</h4>' +
        paragraph(c.assumptions) +
        snippet(c.code) +
        section('Proof sketch', paragraph(c.proof)),
    )
    .join('')
  return (
    signature(
      'Operation',
      'opType',
      'copyType',
      op.operationName + ' :: ' + op.signature,
      paragraph(s.construction) +
        (op.providers.length ? '' : paragraph('No single class in the catalogue supplies this operation.')) +
        disagreements(op.operation) +
        classes(op.providers, s.canonical, s.coincidingMethods) +
        code +
        restatements(op.operation) + parallelReport(op.operation) +
        '<h4>Boundary case</h4>' +
        paragraph(s.boundary) +
        key + diagram(natural) + diagram(associative) +
        refs([base]),
    ) +
    signature(
      unitLabel(op),
      'unitType',
      'copyUnit',
      op.unitName + ' :: ' + op.unitSignature,
      (op.unitFree ? '<span class="unitStatus">free</span>' :
        op.unitProviders.length ? '' : '<span class="unitStatus">open question</span>') +
        (op.unitFree ? paragraph('Free means that no extra class is needed for this function.') : '') +
        paragraph(s.unitNote) +
        classes(op.unitProviders) +
        restatements(op.unit) + disagreements(op.unit) +
        (s.unitCode ? snippet(s.unitCode) : '') +
        (op.unitProviders.length || s.unitCode ? '' : paragraph('No class in the catalogue provides this ' + unitLabel(op).toLowerCase() + '.')) +
        '<h4>Boundary case</h4>' +
        paragraph(s.unitBoundary) +
        '<h4>Both operations must agree</h4><p>Use the same mapping function in both diagrams. An independently chosen ' +
        unitLabel(op).toLowerCase() +
        ' may violate these laws.</p>' +
        key + diagram(left) + diagram(right) +
        refs([base]),
    ) +
    section('Neighbours and strong pairs', '<div id="neighbourhood">' + neighbourhood(op, system) + '</div>') +
    section(
      'Alternative presentations',
      '<p>Call the conversions forth and back. Under the stated assumptions, applying them in either order returns the original input.</p>' +
        '<pre>back . forth = id\nforth . back = id</pre>' +
        '<p>The examples use RankNTypes and have been tested on representative inputs.</p>' +
        alternatives,
    ) +
    references(s.refs)
  )
}
