import { atlas, operations, operationsOf, providersOf, slices } from './data.js'
import { byId, charts } from './space.js'
import { classLabel, esc, highlight } from './markup.js'
import { icon } from './icons.js'

const link = id => `<button class="tag" data-go="${esc(id)}">${classLabel(id)}</button>`
const links = ids => ids.map(link).join(' ')
const cellLink = id => `<button data-cell="${id}">${esc(byId.get(id).className)}</button>`

export function restatements(id) {
  const op = operations.get(id)
  const methods = op.edges.filter(e => e.basis === 'declared')
  if (!methods.length) return ''
  const groups = new Map()
  for (const method of methods) {
    if (!groups.has(method.class)) groups.set(method.class, [])
    groups.get(method.class).push(method)
  }
  const signature = e => `<code>${esc(e.class)}.${esc(e.witness)} <span>∷ ${esc(e.signature)}</span></code>`
  const rows = [...groups].map(([cls,group]) => {
    // Put the operation’s namesake first, then the shortest signature.
    const [first,...more] = group.sort((a,b) =>
      Number(b.witness === op.name) - Number(a.witness === op.name) ||
      a.signature.length - b.signature.length || (a.witness < b.witness ? -1 : a.witness > b.witness ? 1 : 0))
    const count = more.length
    const extra = count ? `<details class="moreMethods"><summary aria-label="${count} more for ${esc(cls)}">+${count} more</summary>
      ${more.map(e => `<div>${signature(e)}</div>`).join('')}</details>` : ''
    return `<li>${signature(first)}${extra}</li>`
  })
  return `<h4>${methods.length === 1 ? 'Declaration' : 'Restatements'}</h4>
    <ul class="methodList">${rows.join('')}</ul>${methods.length > 1
      ? '<p>A common signature alone cannot establish agreement.</p>' : ''}`
}

// Evidence is specific to the instance and both method identities.
// A missing entry leaves the comparison open in either order.
export function comparisonStatus(operation, instance, left, right) {
  const same = (a,b) => a.class === b.class && a.name === b.name
  const row = atlas.disagreements.find(d => d.operation === operation && d.instance === instance &&
    ((same(d.left,left) && same(d.right,right)) || (same(d.left,right) && same(d.right,left))))
  return row?.evidence.status ?? atlas.missingComparison ?? 'Open'
}

export function disagreements(operation) {
  return atlas.disagreements.filter(d => d.operation === operation).map(({ evidence }) =>
    `<h4>Disagreement</h4><p>${esc(evidence.claim)}.</p><p>${esc(evidence.reason)}</p>`).join('')
}

export function neighbourhood(op, system) {
  const chart = charts[system]
  const other = byId.get(op.converse)
  const proven = t => t && [t.section,t.retraction].every(e => ['Extensional','Proved'].includes(e.status))
  const includes = (i,c) => i.keys[c.id]?.operation === c.operation && i.keys[c.id].unit === c.unit
  const strong = atlas.interactions.filter(i => includes(i,op) && includes(i,other) &&
    proven(i.binary) && proven(i.unit))
  const partial = atlas.interactions.filter(i => includes(i,op) && includes(i,other) &&
    i.binary && i.unit && [i.binary.section,i.binary.retraction].every(e => e.status === 'Checked') &&
    [i.unit.section,i.unit.retraction].every(e => ['Checked','Vacuous'].includes(e.status)))
  const labels = new Map()
  function add(id,label) {
    if (!labels.has(id)) labels.set(id,[])
    labels.get(id).push(label)
  }
  chart.axes.forEach((axis,i) => add(chart.flip(op,i).id,axis.label))
  add(op.mirror,'Polarity mirror')
  add(other.id,'Converse')
  const rows = [...labels].map(([id,names]) =>
    '<div>' + esc(names.join(' · ')) + cellLink(id) + '</div>')
  return `<div class="neighbours">${rows.join('')}</div>
    <h4>Strong pairs</h4>
    <p>${strong.length ? strong.map(i => esc(i.title)).join(', ') + ' has both round trips at both arities.'
      : partial.length ? partial.map(i => esc(i.title)).join(', ') + ' passed the finite pairing checks. Unit checks on a single value give no support for an isomorphism.'
      : 'No example with both round trips at both arities is recorded.'}</p>
    <p><code>${op.unitName} ↔ ${other.unitName}</code></p>
    <button data-trips="${other.id}">Compare ${op.className} and ${other.className} ${icon('compare')}</button>`
}

function operationLink(id, name, attribute = 'operation') {
  return `<button data-${attribute}="${esc(id)}">${esc(name)}</button>`
}

export function operationDetails(id, inOrion = false) {
  const op = operations.get(id)
  const places = op.slices.map(s => `<button data-slice="${s}">${slices.get(s).name}</button>`)
  return `<section tabindex="-1" class="operationFocus">${inOrion ? '' : `<h2>${esc(op.name)}</h2>`}
    <p class="shapeNote">One operation up to type isomorphism. Its signatures can be converted into one another, even when their implementations disagree.</p>
    <code>${highlight(op.signature)}</code>
    <h4>Providers</h4><div class="providerLinks">${links(op.providers) || 'No single class provider recorded'}</div>
    <div class="places">${places.join('') || 'Outside the named slices'}
    ${inOrion ? '' : operationLink(id,'View providers in Orion','inspect')}</div>
    ${restatements(id)}${disagreements(id)}</section>`
}

// One-hop provision graph beside the stable superclass plane. Group parallel
// edges by target, retaining the individual method and derivation labels.
export function provisionGraph(cls) {
  const edges = [...operationsOf(cls)].map(id => {
    const op = operations.get(id)
    const witnesses = op.edges.filter(e => e.class === cls).map(e =>
      esc(e.witness) + (e.basis === 'derived' ? ' (derived)' : ''))
    return `<li class="provision lit">
      ${operationLink(id,op.name)}<code>${witnesses.join(' · ')}</code></li>`
  })
  return (edges.length ?
    `<div class="provisions"><h3>${esc(cls)} provides</h3><ul>${edges.join('')}</ul></div>` : '')
}

export function tableView(slice, cls, selected) {
  const body = slice.rows.map(row => {
    const id = row.operation
    const providers = providersOf(id)
    const active = selected === id || operationsOf(cls)?.has(id)
    const cells = ['lax','oplax','strong'].map(column => {
      const ids = column === row.direction ? providers : column === 'strong' ? row.strong : []
      const value = links(ids) || (column === row.direction && row.requires.length
        ? row.requires.map(link).join(' + ') : '—')
      return `<td>${value}</td>`
    })
    return `<tr data-row="${esc(id)}" aria-selected="${!!active}">
      <th scope="row">${operationLink(id,row.name)}<code>${highlight(row.signature)}</code></th>
      ${cells.join('')}</tr>`
  })
  return `<code class="shape">${esc(slice.shape)}</code>
    ${slice.boundary ? `<p>${esc(slice.boundary)}</p>` : ''}
    ${cls ? `<p>Highlighting operations of ${link(cls)}</p>` : ''}
    <table><thead><tr><th>Operation</th><th>Lax</th><th>Oplax</th><th>Strong</th></tr></thead>
    <tbody>${body.join('')}</tbody></table>
    <p class="key">— No provision recorded here. ${slice.id === 'base'
      ? 'Strong marks actions using both directions. A + joins requirements on the same constructor.'
      : 'Strong requires inverse maps in both directions.'}</p>
    ${slice.rows.some(r => r.operation === selected) ? operationDetails(selected) : ''}`
}
