import { atlas, operations, operationsOf, providersOf, slices } from './data.js'
import { byId, charts } from './space.js'
import { classLabel, esc, highlight } from './markup.js'
import { icon } from './icons.js'

const link = id => `<button class="tag" data-go="${esc(id)}">${classLabel(id)}</button>`
const links = ids => ids.map(link).join(' ')
const cellLink = id => `<button data-cell="${id}">${esc(byId.get(id).className)}</button>`

export function restatements(id) {
  const methods = operations.get(id).edges.filter(e => e.basis === 'declared')
  if (!methods.length) return ''
  const rows = methods.map(e =>
    `<li><code>${esc(e.class)}.${esc(e.witness)} <span>∷ ${esc(e.signature)}</span></code></li>`)
  return `<h4>${methods.length === 1 ? 'Declaration' : 'Restatements'}</h4>
    <ul class="methodList">${rows.join('')}</ul>${rows.length > 1
      ? '<p>A common signature alone cannot establish agreement.</p>' : ''}`
}

// Evidence is specific to the instance and both method identities.
// A missing entry leaves the comparison open in either order.
export function comparisonStatus(operation, instance, left, right) {
  const same = (a,b) => a.class === b.class && a.name === b.name
  const row = atlas.disagreements.find(d => d.operation === operation && d.instance === instance &&
    ((same(d.left,left) && same(d.right,right)) || (same(d.left,right) && same(d.right,left))))
  return row?.evidence.status ?? atlas.missingComparison
}

export function disagreements(operation) {
  return atlas.disagreements.filter(d => d.operation === operation).map(({ evidence }) =>
    `<h4>Disagreement</h4><p>${esc(evidence.claim)}.</p><p>${esc(evidence.reason)}</p>`).join('')
}

export function neighbourhood(op, system) {
  const chart = charts[system]
  const other = byId.get(op.converse)
  const proven = t => t && [t.section,t.retraction].every(e => e.status === 'Extensional')
  const includes = (i,c) => i.keys[c.id]?.operation === c.operation && i.keys[c.id].unit === c.unit
  const strong = atlas.interactions.filter(i => includes(i,op) && includes(i,other) &&
    proven(i.binary) && proven(i.unit))
  const flips = chart.axes.map((axis,i) =>
    `<div>${esc(axis.label)}${cellLink(chart.flip(op,i).id)}</div>`)
  return `<div class="neighbours">${flips.join('')}
    <div>Polarity mirror${cellLink(op.mirror)}</div>
    <div>Converse${cellLink(other.id)}</div></div>
    <h4>Strong pairs</h4>
    <p>${strong.length ? strong.map(i => esc(i.title)).join(', ') + ' has both round trips at both arities.'
      : 'No example with both round trips at both arities is recorded.'}</p>
    <p><code>${op.unitName} ↔ ${other.unitName}</code></p>
    <button data-trips="${other.id}">Compare ${op.className} and ${other.className} ${icon('compare')}</button>`
}

function operationLink(id, name, attribute = 'operation') {
  return `<button data-${attribute}="${esc(id)}">${esc(name)}</button>`
}

function operationDetails(id, inGraph = false) {
  const op = operations.get(id)
  const places = op.slices.map(s => `<button data-slice="${s}">${slices.get(s).name}</button>`)
  return `<section tabindex="-1" class="operationFocus"><h2>${esc(op.name)}</h2><code>${highlight(op.signature)}</code>
    <div class="providerLinks">${links(op.providers) || 'No single class provider recorded'}</div>
    <div class="places">${places.join('') || 'Outside the named slices'}
    ${inGraph ? '' : operationLink(id,'View providers in graph','inspect')}</div>
    ${restatements(id)}${disagreements(id)}</section>`
}

// One-hop provision graph beside the stable superclass plane. Group parallel
// edges by target, retaining the individual method and derivation labels.
export function provisionGraph(cls, selected) {
  const edges = [...operationsOf(cls)].map(id => {
    const op = operations.get(id)
    const witnesses = op.edges.filter(e => e.class === cls).map(e =>
      esc(e.witness) + (e.basis === 'derived' ? ' (derived)' : ''))
    return `<li class="provision${!selected || selected === id ? ' lit' : ''}">
      ${operationLink(id,op.name)}<code>${witnesses.join(' · ')}</code></li>`
  })
  return (selected ? operationDetails(selected,true) : '') + (edges.length ?
    `<div class="provisions"><h3>${esc(cls)} provides</h3><ul>${edges.join('')}</ul></div>` : '')
}

export function tableView(slice, cls, selected) {
  const nav = [...slices.values()].map(s =>
    `<button data-slice="${s.id}" aria-pressed="${slice === s}">${esc(s.name)}</button>`).join('')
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
  return `<div class="atlasPage">
    <div class="sliceList" role="group" aria-label="Slices">${nav}</div>
    <h1>${esc(slice.name)}</h1><code class="shape">${esc(slice.shape)}</code>
    ${slice.boundary ? `<p>${esc(slice.boundary)}</p>` : ''}
    ${cls ? `<p>Highlighting operations of ${link(cls)}</p>` : ''}
    <table><thead><tr><th>Operation</th><th>Lax</th><th>Oplax</th><th>Strong</th></tr></thead>
    <tbody>${body.join('')}</tbody></table>
    <p class="key">— No provision recorded here. ${slice.id === 'base'
      ? 'Strong marks actions using both directions. A + joins requirements on the same constructor.'
      : 'Strong requires inverse maps in both directions.'}</p>
    ${slice.rows.some(r => r.operation === selected) ? operationDetails(selected) : ''}</div>`
}
