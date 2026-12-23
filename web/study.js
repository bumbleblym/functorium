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
          '&nbsp;<span aria-hidden="true">↗</span></a>'
        )
      })
      .join('') +
    '</div>'
  )
}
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
    `<button data-go="${id}" aria-label="Open ${id} in the class graph">${esc(id)}<span aria-hidden="true">↗</span></button>`,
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
  const [natural, associative, left, right] = guide.conditions[op.direction]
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
    section(
      'References',
      refs(s.refs) +
        '<h4>Further reading</h4>' +
        refs(['AFormulationOfTheSimpleTheoryOfTypes']) +
        '<p>On pp. 56–57, Church writes <code>(αβ)</code> for <code>β → α</code>. Either side of the arrow can itself be a function type.</p>' +
        refs(['TheSystemFOfVariableTypesFifteenYearsLater']) +
        '<p>Definition 3.1 introduces universal types in System F. The polymorphic identity function has type <code>∀a. a → a</code>.</p>' +
        refs(['TowardsATheoryOfTypeStructure']) +
        '<p>On p. 410, Reynolds applies the polymorphic identity to a function type. The resulting identity takes a function and returns it unchanged.</p>' +
        refs(['TheLambdaCalculus']) +
        '<p>Definition 2.1.11 explains α-conversion. In <code>∀a. a → b</code>, renaming <code>a</code> to <code>b</code> would capture the free <code>b</code>.</p>' +
        refs(['UsingTypesAsSearchKeysInFunctionLibraries']) +
        '<p>Section 4.1 shows how to give <code>(a, b) → c</code> and <code>a → b → c</code> the same search key.</p>' +
        refs(['ProvableIsomorphismsOfTypes']) +
        '<p>Section 2 gives inverse maps for currying, splitting a pair of results and removing the unit type.</p>' +
        refs(['IsomorphismsOfTypes']) +
        '<p>Chapter 5 studies isomorphisms of polymorphic types. Pairing with <code>()</code> and projecting back work for every <code>a</code>, so <code>∀a. (a, ()) → a</code> and <code>∀a. a → a</code> are isomorphic.</p>' +
        refs(['ASystemOfConstructorClasses']) +
        '<p>On pp. 6–7, Jones explains why <code>f</code> in <code>Functor f</code> has kind <code>* → *</code> and <code>f a</code> has kind <code>*</code>.</p>' +
        refs(['PolarizedHigherOrderSubtyping']) +
        '<p>Fix the shape of a kind and vary the polarities on its arrows. Lemma 5.12 shows that the resulting kinds form a lattice.</p>' +
        refs(['PolarizedSubtypingForSizedTypes']) +
        '<p>On p. 381, Abel shows why covariance is safe for a read-only list and unsafe for an array that also allows writes.</p>' +
        refs(['TemplateMetaProgrammingForHaskell']) +
        '<p>Section 8.1 describes reification. Functorium asks GHC for each witness’s type to check its class constraint and compare its signature with the operation or unit.</p>',
    )
  )
}
