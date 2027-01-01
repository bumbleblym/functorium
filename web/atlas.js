import { catalogue, entries, lawAddress, atlas, operations, operationsOf, providersOf, slices } from './data.js'
import { byId, charts } from './space.js'
import { prose, judgementLinks, testDomain, classLabel, esc, highlight, lawMarkup, list } from './markup.js'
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
      ? '<p>Sharing a type does not force these methods to agree.</p>' : ''}`
}

// Keep the tested input and both results separate all the way from the
// observation. A counterexample has no bearing on an unrelated instance.
export function lawEvidence({law, claim, witness, status, instance, sourceRefs}) {
  const assessment = {
    Checked: 'holds on all tested inputs',
    Counterexample: 'fails in the following example',
    Vacuous: 'has a single tested input, so the check cannot distinguish alternatives',
    Open: 'has no recorded result here',
    Sampled: 'agrees on the sample',
    Proved: 'has a proof',
    'Up to laziness': 'agrees only under the stated assumptions about evaluation',
    'Generic agreement': 'agrees on the tested shapes',
  }[status]
  const inputs = witness?.code?.replaceAll(' · ', '\n')
  const difference = witness && status==='Counterexample' ? witness.left+' ≠ '+witness.right : ''
  const code = [inputs,difference].filter(Boolean).join('\n')
  const result = (witness?.domain ? '<p>'+esc(witness.domain)+'</p>' : '') +
    (code ? '<pre>'+esc(code)+'</pre>' : '')
  return `<div class="opEvidence"><p>For <b class="typ">${esc(instance)}</b>, the law “${esc(law.lawName.replaceAll(' · ',' — '))}” ${assessment}.</p>
    <pre class="law">${esc(claim)}</pre>${result}
    ${witness?.support?.contents ? '<blockquote>'+esc(witness.support.contents)+'</blockquote>' : ''}${judgementLinks(sourceRefs)}</div>`
}

const failures = operation => atlas.disagreements.filter(d => d.operation === operation)
const typeName = name => name==='[]' ? 'lists' : name
export function disagreements(operation) {
  return failures(operation).map(({left,right,instance,evidence}) =>
    `<h4>${esc(left.class)} and ${esc(right.class)} disagree on ${esc(typeName(instance))}</h4>${lawEvidence(evidence)}`).join('')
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
    '<div>' + esc(list(names)) + cellLink(id) + '</div>')
  return `<p>A neighbour changes a single setting. A polarity mirror reverses the direction of mapping, as when a producer becomes a consumer. A converse reverses the operation’s arrow.</p>
    <div class="neighbours">${rows.join('')}</div>
    <h4>Reversing the arrow does not guarantee an inverse</h4>
    <p>A round trip runs both operations in succession. A strong pair restores the input in either order, both for the main operation and for its unit and counit.</p>
    <p>${strong.length ? 'Both round trips hold for '+esc(list(strong.map(i=>i.title)))+' at both types.'
      : partial.length ? 'Both pairing checks passed on the tested inputs for '+esc(list(partial.map(i=>i.title)))+'. The unit checks include a single possible value, which cannot distinguish alternatives.'
      : 'The catalogue records no example where all 4 round trips hold.'}</p>
    <pre>${esc(op.unitName)} ↔ ${esc(other.unitName)}</pre>
    <button data-trips="${other.id}">Compare ${op.className} and ${other.className} ${icon('compare')}</button>`
}

function operationLink(id, name, attribute = 'operation') {
  return `<button data-${attribute}="${esc(id)}">${esc(name)}</button>`
}

// The operation title also heads an Orion inspection. Keep the operation
// name stable for navigation even when its available evidence changes.
export function operationTitle(id) {
  const {name,providers,slices:charts} = operations.get(id)
  const [failure] = failures(id)
  if (failure) return name+' can give different results on '+typeName(failure.instance)
  if (providers.length === 1) return name+' comes from '+providers[0]
  if (providers.length) return name+' is available from '+prose.count(providers.length,'class')
  const requires = charts.flatMap(s=>slices.get(s).rows?.find(r=>r.operation===id)?.requires ?? [])
  return requires.length ? name+' follows from '+list(requires) : name+' has no single class provider in this catalogue'
}

export function classSource(id) {
  const {pkg,version} = entries[id]
  return id+' · '+pkg+' '+version
}

export function operationDetails(id, inOrion = false) {
  const op = operations.get(id)
  const places = op.slices.map(s => `<button data-slice="${s}">${slices.get(s).name}</button>`)
  const sources = op.providers.map(c=>`<a href="${esc(entries[c].url)}" target="_blank" rel="noopener noreferrer">${esc(classSource(c))}${icon('external')}</a>`)
  return `<section tabindex="-1" class="operationFocus">${inOrion ? '' : `<h2>${esc(operationTitle(id))}</h2>`}
    ${disagreements(id)}
    <pre>${highlight(op.signature)}</pre>
    <p class="shapeNote">A type isomorphism converts values in either direction without loss. Atlas groups signatures linked by these conversions. For example, a function taking a pair can instead take its arguments one at a time. Implementations can still give different answers.</p>
    ${op.providers.length ? `<h4>These classes supply the operation</h4><div class="providerLinks">${links(op.providers)}</div>` : ''}
    <div class="places">${places.join('')}
    ${inOrion ? '' : operationLink(id,'View providers in Orion','inspect')}</div>
    ${restatements(id)}${parallelReport(id)}
    ${sources.length ? '<div class="studyRefs">'+sources.join('')+'</div>' : ''}</section>`
}

// One-hop provision graph beside the stable superclass plane. Group parallel
// edges by target, retaining the individual method and derivation labels.
export function provisionGraph(cls) {
  const edges = [...operationsOf(cls)].map(id => {
    const op = operations.get(id)
    const witnesses = op.edges.filter(e => e.class === cls).map(e =>
      esc(e.witness) + (e.basis === 'derived' ? ' (derived)' : ''))
    return `<li class="provision lit">
      ${operationLink(id,op.name)}<code>${witnesses.join(', ')}</code></li>`
  })
  return (edges.length ?
    `<div class="provisions"><h3>${esc(cls)} supplies these operations</h3><ul>${edges.join('')}</ul></div>` : '')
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
  const [title,example] = {
    closed: ['Application takes both its function and its argument from a context',
      'For example, the Lax operation applies each function in a list to each argument in a second list.'],
    strengths: ['Strength moves a fixed input inside a functor',
      'For example, product strength pairs a fixed value with each element of a list.'],
    distributive: ['Exchanging 2 functors depends on the constraints on each',
      'For example, traverse can turn a list of optional values into an optional list using Applicative.'],
    fixed: ['A functor can exchange data with a fixed type, a list or a function',
      'For example, tabulate builds a structure from a lookup function. Indexing the structure recovers the function.'],
    composition: ['Joining removes a layer and duplication adds one',
      'For example, join flattens a list of lists. Duplicate can turn a nonempty list into its nonempty suffixes.'],
    base: ['Mapping can follow a function, reverse it or use both directions',
      'For example, fmap changes list elements, while contramap adapts the input of a predicate.'],
  }[slice.id] ?? [slice.name+' groups operations by direction', 'Select a row to inspect its methods.']
  return `<h1>${esc(title)}</h1>
    <p>${esc(example)}</p>
    <pre class="shape">${esc(slice.shape)}</pre>
    ${slice.boundary ? `<p>${esc(slice.boundary)}</p>` : ''}
    ${cls ? `<p>Highlighted rows show operations of ${link(cls)}.</p>` : ''}
    <table><thead><tr><th>Operation</th><th>Lax</th><th>Oplax</th><th>Strong</th></tr></thead>
    <tbody>${body.join('')}</tbody></table>
    <p class="key">Lax and Oplax label opposite directions. A dash means no class is recorded for that direction. ${slice.id === 'base'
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
const lawTitle = r => {
  const [id,name]=lawAddress(r)
  return `the ${esc(id)} law “${esc(name.replaceAll(' · ',' — '))}”`
}
const lengthsByMethod = {'+':'sum', '×':'product', min:'minimum', max:'maximum'}

export function answer(a,b,bag) {
  if (!a || !b) return ''
  const p=parallelPair(a,b)
  const claims=p.laws.map(r=>{
    const [id,name]=lawAddress(r)
    const ls=catalogue.concepts[id]?.laws ?? catalogue.lawSets.find(s=>s.id===id)?.conditions
    const law=ls?.find(l=>l.name===name)
    return `<p>Both methods occur in ${lawTitle(r)}.</p><pre class="law">${lawMarkup(law)}</pre>`
  })
  const checks=(p.runs??[]).map(k=>{
    const rows=[...catalogue.slots.get(k).results].map(([name,t])=>
      `<tr><th scope="row">${esc(name.replace(' · ', ', '))}</th><td>${t.result==='Counterexample'
        ? 'A counterexample was found.' : 'The check passed.'}</td><td>${testDomain(t.domain)}</td></tr>`)
    return `<table><caption>Checks for ${esc(k)}</caption><thead><tr><th>Instance</th><th>Result</th><th>Inputs</th></tr></thead><tbody>${rows.join('')}</tbody></table>`
  })
  const questions=[...(p.instances??[]),...(bag?.parameters??[]).filter(t=>t.to===a || t.to===b)]
  const changes=questions.map(({law,from,binder,to,printed})=>
    `<p>In ${lawTitle(law)}, replace <code>${esc(from??binder)}</code> with <code>${esc(to)}</code>.</p><pre class="law">${esc(printed)}</pre>`)
  const counts=[...new Set([a,b])].map(k=>{
    const how=bag?.adapters[k]
    const count=members[k].count
    return (how ? `<p>For <code>${esc(k)}</code>, use this adaptation.</p><pre>${esc(how)}</pre>` : '') +
      (count ? `<p>For the lists tested, <code>${esc(k)}</code> gives the ${lengthsByMethod[count]} of the input lengths.</p>` : '')
  })
  return `<div class="slotAnswers">
    ${claims.join('') || (checks.length?'':'<p>No law ties these methods together in the catalogue.</p>')}${checks.join('')}
    ${counts.join('')}
    ${changes.length?`<details><summary>Try ${prose.count(changes.length,'substitution')}</summary>
      <p>These substitutions preserve the type. Each resulting equation still needs its own check.</p>${changes.join('')}</details>`:''}</div>`
}

function pairControls(xs,ys,bag,a,b) {
  if (!xs.length) return ''
  if (!xs.includes(a)) a=xs[0]
  const others=ys.filter(k=>k!==a)
  if (!others.includes(b)) b=others[0]
  return `<div class="slotPicks">${methodPicker('First',xs,a)}${others.length?methodPicker('Second',others,b):''}</div>
    <div aria-live="polite">${b?answer(a,b,bag):'A single method matches the selection.'}</div>`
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
    `<tr><th scope="row">${lengthsByMethod[f]} (${f})</th><td>${esc(list([...cs]))}</td></tr>`).join('')
  const limits=effects.filter(e=>visible(e.method)&&e.missingIdentities.length).map(e=>
    `<p>${esc(e.method)} has the same type as ${esc(e.family)} with ${esc(e.effect)} as the constraint.
    We cannot test its identity law this way. There is no ${esc(e.effect)} instance for ${esc(e.missingIdentities.join(', '))}.</p>`).join('')
  if (!rows.length || (!split && !limits && !rows.some(b=>b.pairs.length))) return ''
  return `<section class="parallelReport"><h4>${counts.size>1 ? 'Methods of the same type can produce different lengths' : 'These methods share a type after conversion'}</h4>
    ${split?`<table><thead><tr><th>Output length</th><th>Classes</th></tr></thead><tbody>${split}</tbody></table>
      <p>Each input list had length ${lengths[0]}–${lengths.at(-1)}. The table shows how the measured methods combine those lengths.</p>`:''}
    ${limits}${rows.map(b=>{
      const sides=[['all','All methods'],...['arithmetic','logical'].filter(k=>b[k].length)
        .map(k=>[k,k==='logical'?'Minimum or maximum':'Sum or product'])]
      return `<details data-bag="${bags.indexOf(b)}"><summary><code>${esc(b.display[b.members.find(visible)])}</code> (${prose.count(b.members.length,'method')})</summary>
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
