import { catalogue, lawAddress, atlas, operations, operationsOf, providersOf, slices } from './data.js'
import { byId, charts } from './space.js'
import { prose, classLabel, esc, highlight } from './markup.js'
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
  const signature = e => `<code>${esc(e.class)}.${esc(e.witness)} <span>∷ ${esc(e.display)}</span></code>`
  const rows = [...groups].map(([cls,group]) => {
    // Put the operation’s namesake first, then the shortest signature.
    const [first,...more] = group.sort((a,b) =>
      Number(b.witness === op.name) - Number(a.witness === op.name) ||
      a.signature.length - b.signature.length || (a.witness < b.witness ? -1 : a.witness > b.witness ? 1 : 0))
    const count = more.length && prose.count(more.length,'more method')
    const extra = count ? `<details class="moreMethods"><summary aria-label="${count} for ${esc(cls)}">+${count}</summary>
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
    ${restatements(id)}${parallelReport(id)}${disagreements(id)}</section>`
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
      <th scope="row">${operationLink(id,row.name)}<code>${highlight(row.display)}</code></th>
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

// A slot is finer than an operation component. Adapted members retain
// their original method identity, so labels, counts and trials agree.
const {bags, members, effects, mixed, lengths} = atlas.parallel
const parallel = new Map()
for (const pair of [...bags.flatMap(b=>b.pairs),...mixed]) {
  for (const [a,b] of [[pair.left,pair.right],[pair.right,pair.left]]) {
    if (!parallel.has(a)) parallel.set(a,new Map())
    const row=parallel.get(a).get(b)
    if (!row || pair.instances?.length || pair.runs?.length) parallel.get(a).set(b,pair)
  }
}
export function parallelPair(a,b) {
  return parallel.get(a)?.get(b) ?? {left:a,right:b,laws:[],instances:[],runs:[]}
}

const picker = (title,key,choices,selected)=>`<select aria-label="${title}" data-parallel="${key}">${choices.map(([id,label])=>
  `<option value="${esc(id)}"${id===selected?' selected':''}>${esc(label)}</option>`).join('')}</select>`
const methodPicker = (side,ids,value)=>picker(side+' method',side,ids.map(id=>
  [id,id+(members[id].count?' · '+members[id].count:'')]),value)
const lawTitle = r=>esc(lawAddress(r).join(' · '))

export function answer(a,b,bag) {
  if (!a || !b) return ''
  const p=parallelPair(a,b)
  const claims=p.laws.map(r=>{
    const [id,name]=lawAddress(r)
    const ls=catalogue.concepts[id]?.laws ?? catalogue.lawSets.find(s=>s.id===id)?.conditions
    const law=ls?.find(l=>l.name===name)
    return `<p>${lawTitle(r)}</p><code>${esc(law.equation)}</code>`
  })
  const checks=(p.runs??[]).map(k=>{
    const slot=catalogue.slots.get(k)
    return `<p>${esc(k)} · ${[...slot.results].map(([name,t])=>esc(name)+' '+esc(t.result)).join(', ')}</p>`
  })
  const questions=[...(p.instances??[]),...(bag?.parameters??[]).filter(t=>t.to===a || t.to===b)]
  const changes=questions.map(({law,from,binder,to,printed})=>
    `<p>${lawTitle(law)} · ${esc(from??binder)} → ${esc(to)}</p><code>${esc(printed)}</code>`)
  const counts=[...new Set([a,b])].map(k=>{
    const how=bag?.adapters[k]
    return `<span>${esc(k)}${how?' · '+esc(how):''}${members[k].count?' · '+members[k].count+' on []':''}</span>`
  })
  return `<div class="slotAnswers">${counts.join('')}
    ${claims.join('') || (checks.length?'':'<p>No law ties these methods.</p>')}${checks.join('')}
    ${changes.length?`<details><summary>Typed substitutions (${changes.length})</summary>
      <p>These equations still need evidence at the new slot.</p>${changes.join('')}</details>`:''}</div>`
}

function pairControls(xs,ys,bag,a,b) {
  if (!xs.length) return ''
  if (!xs.includes(a)) a=xs[0]
  const others=ys.filter(k=>k!==a)
  if (!others.includes(b)) b=others[0]
  return `<div class="slotPicks">${methodPicker('First',xs,a)}${others.length?methodPicker('Second',others,b):''}</div>
    <div aria-live="polite">${b?answer(a,b,bag):'One method in this selection.'}</div>`
}

export function parallelReport(id) {
  const visible=k=>members[k].operation===id
  const rows=bags.filter(b=>b.members.some(visible)).sort((a,b)=>b.members.length-a.members.length)
  const counts=new Map()
  for (const bag of rows) for (const k of [...bag.arithmetic,...bag.logical]) {
    if (!visible(k)) continue
    const f=members[k].count
    if (!counts.has(f)) counts.set(f,new Set())
    counts.get(f).add(members[k].class)
  }
  const split=[...counts].map(([f,cs])=>
    `<div><b>${f}</b> ${esc([...cs].join(', '))}</div>`).join('')
  const limits=effects.filter(e=>visible(e.method)&&e.missingIdentities.length).map(e=>
    `<p>${esc(e.method)} has the shape of ${esc(e.family)} at ${esc(e.effect)}.
    Its identity law cannot be instantiated. There is no ${esc(e.effect)} instance for ${esc(e.missingIdentities.join(', '))}.</p>`).join('')
  if (!rows.length || (!split && !limits && !rows.some(b=>b.pairs.length))) return ''
  return `<section class="parallelReport"><h4>Parallel slots</h4>
    ${split?`<div class="countSplit">${split}</div><p>List positions for both input lengths ${lengths[0]}–${lengths.at(-1)}. Only measured methods are classified.</p>`:''}
    ${limits}${rows.map(b=>{
      const sides=[['all','All methods'],...['arithmetic','logical'].filter(k=>b[k].length)
        .map(k=>[k,k==='logical'?'Logical · idempotent':'Arithmetic · sum or product'])]
      return `<details data-bag="${bags.indexOf(b)}"><summary><code>${esc(b.display[b.members.find(visible)])}</code> · ${b.members.length}</summary>
        ${sides.length>1?picker('Count family','family',sides,'all'):''}
        <div class="slotControls"></div></details>`
    }).join('')}</section>`
}

export function compareMethods(a,b) {
  const has=c=>Object.values(members).some(m=>m.class===c)
  if (!has(a)||!has(b)||a===b) return ''
  return `<details class="parallelReport" data-left-class="${esc(a)}" data-right-class="${esc(b)}">
    <summary>Compare methods and laws</summary><div class="slotControls"></div></details>`
}

// Only the open disclosure needs method lists and formatted equations.
export function updateParallel(event) {
  const el=event.target
  const panel=el.closest('details[data-bag],details[data-left-class]')
  if (!panel || !panel.open || (event.type==='toggle'?panel!==el:!el.dataset.parallel)) return
  const {bag:i,leftClass,rightClass}=panel.dataset
  const bag=bags[i]
  const value=k=>panel.querySelector(`[data-parallel="${k}"]`)?.value
  const ids=c=>bag?(bag[value('family')]??bag.members):Object.keys(members).filter(k=>members[k].class===c)
  const xs=ids(leftClass),ys=ids(rightClass)
  const controls=panel.querySelector('.slotControls')
  if (el.dataset.parallel==='Second') {
    controls.querySelector('[aria-live]').innerHTML=answer(value('First'),value('Second'),bag)
    return
  }
  controls.innerHTML=pairControls(xs,ys,bag,value('First'),value('Second'))
  if (el.dataset.parallel==='First') controls.querySelector('select').focus({preventScroll:true})
}
