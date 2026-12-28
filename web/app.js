import { findingViews } from './model.js'
import { showFindings } from './elevator.js'
import { icon } from './icons.js'
import { counted, classLabel, codeBlock, esc, fmt, lawMarkup, domainDetails, referenceText } from './markup.js'
import { bindSheetGestures } from './sheet.js'
import { setupOperations } from './operations.js'
import { compareMethods, updateParallel, operationDetails, provisionGraph, tableView } from './atlas.js'
import { byId, pairFor, vertices } from './space.js'
import { catalogue, separators, operations, providersOf, slices, entries, pairings, structuralLinks, contrasts, sourceRoots, papers, lawCredits, lawAddress, citationTitle, edition, targetLink, pinLink, quotesFor } from './data.js'
import { compactLayout, nodeW, nodeH, branchesFor, branchFrame, nearbyFrame } from './branches.js'
import { candidates, hasLayers, retired, supportLabels, proposalDetails, adjunctionDetails } from './hierarchy.js'
import layouts from './orion.json' with { type: 'json' }
import { pages, pageById, libraries, slotOf, locate, unionOf, graphLayer, readRoute, writeRoute } from './model.js'
const $=s=>document.querySelector(s), $$=s=>[...document.querySelectorAll(s)];
for (const el of $$('[data-icon]')) el.insertAdjacentHTML('afterbegin', icon(el.dataset.icon))
const ids=Object.keys(entries), small=matchMedia('(max-width: 780px)');
const panel=$('#details'),modal=$('#modal'),canvas=$('#canvas'),plane=$('#plane');
let state, lastOperation, drawer=false, toastTimer
document.addEventListener("toggle",updateParallel,true)
document.addEventListener("change",updateParallel)
function update(change,replace=false) {
  const old=state
  if (change.point && !('operation' in change)) {
    // Moving the cursor within a class keeps its provision highlights.
    // Explicit operation selection (a table row or search) changes focus.
    change = {...change, operation:null}
  }
  state={...state,...change}
  history[replace?'replaceState':'pushState'](null,'',writeRoute(state))
  render(old)
}
function choose(id) {
  if (!entries[id] && !candidates.has(id)) return
  drawer=small.matches
  const layer = candidates.has(id) ? 'proposed' : state.layer
  const page = layer==='proposed' && unionOf(state.page).slots.includes(slotOf(id)) ? state.page : locate(id,state.page)
  update({selected:id, layer, operation:null, page, focused:true, mode:'orion'})
  if(drawer)peek.focus({preventScroll:true})
}
function clearFocus() {
  if (!state.focused && !state.operation) return
  drawer=false
  update({focused:false,operation:null})
}
function inspectOperation(operation) {
  const providers = providersOf(operation)
  // A camera anchor is not a class selection. Stay on the current page
  // whenever a provider is already here.
  const selected = providers.find(id => state.page.slots.includes(id)) ?? providers[0] ?? state.page.start
  drawer = small.matches
  update({mode:'orion',operation,selected,page:locate(selected,state.page),focused:false})
  if (drawer) peek.focus({preventScroll:true})
}
function openSlice(slice, operation = state.operation) {
  const mode = slice === 'cube' ? 'operations' : 'table'
  const at = op => op.operation === operation || op.unit === operation
  const point = mode === 'operations' && !at(state.point) ? vertices.find(at) ?? state.point : state.point
  update({mode,slice,point,edge:null,operation,focused:!operation && state.focused})
}
function selectOperation(id) {
  const op = operations.get(id)
  if (state.mode === 'table' && op.slices.includes(state.slice)) {
    update({operation:id,focused:false})
    const panel = $('#tableView .operationFocus')
    panel.focus({preventScroll:true})
    panel.scrollIntoView({block:'nearest'})
  } else if (op.slices.length) {
    const table = op.slices.find(s => slices.get(s).rows?.some(r => r.operation === id && r.name === op.name))
    openSlice(table ?? op.slices[0],id)
  }
  else inspectOperation(id)
}
function toast(msg){
 clearTimeout(toastTimer);$('#toast').textContent=msg;$('#toast').classList.add('show');
 toastTimer=setTimeout(()=>$('#toast').classList.remove('show'),2400);
}
const childrenOf=id=>ids.filter(x=>entries[x].parents.includes(id));
function relations(d) {
  const links=structuralLinks.filter(r=>r.from===d.id||r.to===d.id)
  const rows=[]
  const add=(name,ids)=>rows.push([name,ids])
  if(d.kind === 'class') {
    add(state.mode==='orion'&&state.layer==='proposed'?'Current superclasses':'Superclasses',d.parents)
    add(state.mode==='orion'&&state.layer==='proposed'?'Current subclasses':'Subclasses',childrenOf(d.id))
  }
  for(const [kind,label] of [
    ['equivalence', d.kind === 'presentation'?'Equivalent class':'Equivalent presentation'],
    ['from','Extended by'], ['to','Extends'], ['analogy','Analogies'],
  ]) {
    const matches=links.filter(r=>{
      if(kind==='from'||kind==='to') return r.basis==='extension'&&r[kind]===d.id
      return (r.basis??r.kind)===kind
    })
    if(matches.length) add(label,matches.map(r=>r.from===d.id?r.to:r.from))
  }
  return rows.map(([label,list])=>'<div class="rel"><span>'+label+'</span><div class="tags">'+
    (list.length?list.map(id=>tag(id,links.find(r=>r.from===id||r.to===id)?.reason)).join(''):'None in this guide')+'</div></div>').join('')
}
function presentationSwitch(id) {
  const slot=slotOf(id), form=pairings[slot]
  if(!form)return ''
  const link=structuralLinks.find(r=>r.kind==='equivalence' && r.from===slot)
  return '<div class="forms segment" role="group" aria-label="Presentation">'+[slot,form].map(name=>
    '<button data-go="'+esc(name)+'" aria-pressed="'+(id===name)+'">'+esc(name)+'</button>'
  ).join('')+'</div>'+(id===form?'<p class="note">'+esc(link.reason)+'</p>':'')
}
function tag(id,reason=''){return '<button title="'+esc(reason)+'" class="tag" data-go="'+esc(id)+'"><span>'+classLabel(id)+'</span></button>'}
function crumb(d){
 const label=d.paper?'Read the paper':d.kind === 'presentation'?'Based on '+d.mod:d.mod
 const credit=d.paper?' title="'+esc(d.mod)+'" aria-label="Read the paper, '+esc(d.mod)+'"':''
 return '<div class="crumb"><span class="pkg">'+(d.pkg ?? d.kind)+'</span>'+
   '<a target="_blank" rel="noopener noreferrer" href="'+esc(d.url)+'"'+credit+'><span>'+classLabel(label)+'</span>'+icon('external')+'</a></div>'
}
function defText(d){
 const notes=[d.alt,d.detail,d.paper&&d.mod].filter(Boolean)
 return codeBlock(d.def, 'definition')+notes.map(note=>'<p class="note">'+fmt(note)+'</p>').join('')
}
// A presentation can share a graph slot with a class, but it has no
// declaration or instances of its own. Keep that distinction in Compare.
const sections = [
  { key: 'def', title: 'Minimal definition', presentation: 'Presentation',
    mixed: 'Definition and presentation', icon: 'code', render: defText },
  { key: 'rel', title: 'Relationships', icon: 'orion', render: relations },
  { key: 'laws', title: 'Laws', icon: 'laws', render: lawList },
  { key: 'instances', title: 'Instances', presentation: 'Concrete types',
    mixed: 'Instances and concrete types', icon: 'cube', render: d => instanceList(d) },
  { key: 'example', title: 'Example', icon: 'terminal', render: d => codeBlock(d.example, 'example', d.imp) },
]
// One disclosure per term, even if it has several independent sources.
// Keep the popover in the term's focus order and above scroll containers.
function reasonsMarkup(reasons) {
  const labels = {restated:'Context',notation:'Notation',formalised:'Formalisation',
    erratum:'Erratum',interpretation:'Interpretation'}
  return reasons.map(r => '<p>'+labels[r.kind]+' · '+esc(r.contents)+'</p>').join('')
}

function lawText(owner,law) {
  const quotes = quotesFor(owner,law.name)
  const term = '<pre>'+lawMarkup(law)+'</pre>'
  if (!quotes.length) return term
  const label = quotes.length === 1 ? 'Source' : counted(quotes.length,'source')
  return '<div class="lawText" data-owner="'+esc(owner)+'" data-law="'+esc(law.name)+'">'+term+
    '<button class="seeQuote" aria-expanded="false" aria-label="Show sources for '+esc(law.name)+'">'+
    label+'</button></div>'
}

let preview
function hideQuote() {
  if (!preview) return
  preview.parentElement?.querySelector('button')?.setAttribute('aria-expanded','false')
  preview.remove()
  preview = undefined
}
function showQuote(el) {
  if (preview?.parentElement === el) return
  hideQuote()
  const quotes = quotesFor(el.dataset.owner,el.dataset.law)
  const panel = document.createElement('div')
  panel.className = 'lawQuote'
  panel.popover = 'manual'
  panel.innerHTML = quotes.map(({pin,firstLine,passage,reasons,wording}) => {
    const [title,href] = pinLink(pin,undefined,firstLine,passage)
    return '<section><a target="_blank" rel="noopener noreferrer" href="'+esc(href)+'">'+esc(title)+icon('external')+
      '</a><blockquote>'+esc(passage)+'</blockquote>'+qualification(wording)+reasonsMarkup(reasons)+'</section>'
  }).join('')
  el.append(panel)
  el.querySelector('button').setAttribute('aria-expanded','true')
  panel.showPopover()
  const bounds = el.getBoundingClientRect()
  panel.anchorTop = bounds.top
  const below = innerHeight - bounds.bottom
  const above = bounds.top
  const down = below >= Math.min(panel.offsetHeight+12,above)
  panel.style.maxHeight = Math.max(90,Math.min(innerHeight*.52,(down ? below : above)-12))+'px'
  panel.style.top = (down ? bounds.bottom : bounds.top-panel.offsetHeight)+'px'
  panel.style.left = Math.max(10,Math.min(bounds.left,innerWidth-panel.offsetWidth-10))+'px'
  preview = panel
}

function qualification(wording) {
  const label = {reported:'Reported failure at',failsAt:'Fails at',upToLaziness:'Holds up to laziness at'}[wording?.kind]
  if (!label) return ''
  return '<p>'+label+' '+wording.contents.map(([n,args]) => '<code>'+esc([n,...args].join(' '))+'</code>').join(', ')+'</p>'
}

document.addEventListener('pointerover', e => {
  const el = e.target.closest('.lawText')
  if (el && !preview?.pinned && e.pointerType === 'mouse' && !el.contains(e.relatedTarget)) showQuote(el)
})
document.addEventListener('pointerout', e => {
  const el = e.target.closest('.lawText')
  if (el && !preview?.pinned && e.pointerType === 'mouse' && !el.contains(e.relatedTarget) && !el.contains(document.activeElement)) hideQuote()
})
document.addEventListener('focusout', e => {
  const el = e.target.closest('.lawText')
  if (el && !el.contains(e.relatedTarget)) hideQuote()
})
document.addEventListener('click', e => {
  const el = e.target.closest('.lawText')
  if (!el || e.target.closest('.lawQuote')) return
  if (preview?.parentElement === el && preview.pinned && e.target.closest('button')) hideQuote()
  else {
    showQuote(el)
    preview.pinned = true
  }
})
document.addEventListener('pointerdown', e => {
  if (preview && !preview.parentElement?.contains(e.target)) hideQuote()
}, true)
document.addEventListener('scroll', e => {
  if (preview && e.target !== preview && !preview.contains(e.target) && preview.parentElement?.getBoundingClientRect().top !== preview.anchorTop) hideQuote()
},true)
window.addEventListener('resize',hideQuote)

function readingList(id, readings) {
  if (!readings?.length) return ''
  return `<details class="lawSource readings" data-readings="${esc(id)}"><summary>Source readings (${readings.length})</summary></details>`
}

// Graph changes and comparisons rebuild many collapsed panels. Materialise
// the quotations once per panel, including on keyboard and scripted opens.
document.addEventListener('toggle', ({ target }) => {
  const id = target.dataset.readings
  if (!id || !target.open) return
  target.insertAdjacentHTML('beforeend', readingBody(entries[id].readings))
  delete target.dataset.readings
}, true)

function readingBody(readings) {
  function address({ kind, contents }) {
    if (kind === 'otherClassDoc') return contents.join('.') + ' · Class'
    if (kind === 'otherMethodDoc') return contents.join('.') + ' · Method'
    if (kind === 'instanceDoc') return contents.join(' · ') + ' · Instance'
    if (kind === 'functionDoc') return contents.join('.') + ' · Function'
    if (kind === 'moduleHeader') return contents + ' · Module header'
    if (kind === 'moduleSection' && contents[1] === 'also') return contents[0] + ' · See also'
    if (kind === 'documentTarget') return citationTitle(contents)
    if (['classTarget','moduleTarget','classDoc'].includes(kind)) return contents
    return contents.join(kind === 'methodDoc' ? '.' : ' · ')
  }
  function label({ kind, contents }) {
    if (kind === 'document') return citationTitle(...contents)
    if (kind === 'citation') return [contents[1], contents[3]].filter(Boolean).join(' · ')
    const [pkg, version, location] = contents
    return address(location) + ' · ' + pkg + ' ' + version
  }
  function detail({ kind, contents }) {
    if (kind === 'written') return lawAddress(contents).join(' · ')
    if (kind === 'proposes') return 'Hierarchy proposal'
    const [who, why] = contents
    if (kind === 'refers') return 'See ' + address(who) + '. ' + why
    return (kind === 'outside' ? 'Outside the logic' : 'Omitted') + ' · ' +
      (who === 'InstanceSpecific' ? 'Instance specific' : who) + '. ' + why
  }
  function note(correction) {
    if (!correction || correction.kind === 'equivalenceSign') return ''
    const label = { restated: 'Context', notation: 'Notation', transcription: 'Transcription', formalised: 'Formalisation' }
    const why = Array.isArray(correction.contents) ? correction.contents[0] : correction.contents
    return `<p>${label[correction.kind] ?? 'Correction'} · ${esc(why ?? correction)}</p>`
  }
  function item({ disposition, correction, reasons, wording, printed }) {
    const [target,why] = disposition.kind === 'refers' ? disposition.contents : []
    const link = target?.kind === 'documentTarget' ? [address(target),edition(target.contents)?.[1] ?? target.contents.url] : target && targetLink(target)
    const at = target?.at ? ' · ' + target.at.kind + ' ' + target.at.contents : ''
    const reference = link
      ? `<cite><a href="${esc(link[1])}" target="_blank" rel="noopener noreferrer">${esc(link[0]+at)}${icon('external')}</a></cite> · ${esc(why)}`
      : esc(detail(disposition)+at)
    return `<p>${reference}</p>` + (printed ? '<pre>'+esc(printed)+'</pre>' : '') +
      qualification(wording) + (reasons ? reasonsMarkup(reasons) : note(correction))
  }
  function quotation(entry,previous) {
    const {pin,firstLine,passage} = entry
    if (passage === previous?.passage && firstLine === previous.firstLine && pin === previous.pin) return ''
    const link = pin && pinLink(pin,undefined,firstLine,passage)
    return (link ? '<cite><a href="'+esc(link[1])+'" target="_blank" rel="noopener noreferrer">'+esc(link[0])+icon('external')+'</a></cite>' : '') +
      '<blockquote>'+esc(passage)+'</blockquote>'
  }
  function locator(source) {
    const key = source.kind === 'document' && edition(source.contents[0])
    if (!key) return ''
    const [name,url] = key
    return '<p><a href="' + esc(url) + '" target="_blank" rel="noopener noreferrer">' +
      esc(name) + icon('external') + '</a></p>'
  }
  return readings.map(({source,entries}) => '<details><summary>' + esc(label(source)) + '</summary>' +
    (entries.some(e => e.pin) ? '' : locator(source)) +
    (entries.length ? entries.map((entry,i) =>
      quotation(entry,entries[i-1]) + item(entry)).join('') : '<p>No law stated here.</p>') +
    '</details>').join('')
}

function lawList({ id, laws, cases, lawSource: source, credits, readings, pkg, version, section, url }) {
  const coverage = {
    Documented: 'Explicit laws',
    Descriptive: 'Laws from the description',
    Unspecified: 'No explicit laws in the class documentation',
  }
  function citation(s) {
    const target = section ? url.split('#')[0] + '#' + section : url
    const label = (section ? 'Haddock · '+esc(section) : 'Haddock') + ' · ' + esc(pkg) + ' ' + esc(version)
    const excerpt = s.excerpts?.length ? s.excerpts.map(({pin,firstLine,quotationText}) => {
      const [title,href] = pinLink(pin,undefined,firstLine,quotationText)
      return '<a class="excerpt" title="'+esc(title)+'" href="'+esc(href)+'" target="_blank" rel="noopener noreferrer">'+
        esc(quotationText)+'</a><small class="excerptCredit">'+esc(title)+'</small>'
    }).join('\n') : esc(s.passage)
    const exceptions = Object.entries(s.lawless ?? {})
    return `<aside class="lawSource"><b>${coverage[s.coverage]}</b>` +
      `<blockquote>${excerpt}</blockquote>` +
      `<cite>${section ? `<a href="${esc(target)}" target="_blank" rel="noopener">${label}</a>` : label}</cite>` +
      s.notes.map(n => `<p>${esc(n)}</p>`).join('') +
      (exceptions.length ? '<details><summary>Methods without equations</summary>' +
        exceptions.map(([name,reason]) => `<p><code>${esc(name)}</code> ${esc(reason)}</p>`).join('') +
        '</details>' : '') + '</aside>'
  }
  function badge(info) {
    if (!info) return ''
    if (typeof info === 'string') return `<small>${esc(info)}</small>`
    if (info.readings || (info.verdict && !info.source)) return '<small>Documented</small>'
    return `<small>${esc(info.source)} · ${esc(info.kind)}</small>`
  }
  function verdict({name}, set) {
    const scope = (set ? lawCredits?.[set] : credits)?.[name]?.verdict
    if (!scope) return ''
    const rows = set ? catalogue.lawCases.filter(row=>row.law.lawOwner.set===set && row.law.lawName===name)
      : cases.filter(row => lawAddress(row.law)[1] === name)
    const labels = { Required:'Required under the stated assumptions', Convention:'Instance-dependent convention',
      Qualified:'Instance-specific claim', Ideal:'Ideal law', Named:'Stated for named instances', Refuted:'Refuted equality', Conjecture:'Proposed law' }
    const {named,statement,tested,shapes=[],carriers=[],reports=[]} = (set ? lawCredits[set] : credits)[name]
    const example = ({instance,input,left,right,outcome,support,binds,judgement,scope:trial,result:scopeResult}) => {
      const result = outcome === 'Agrees' ? 'Example agrees' + (scopeResult ? ' · '+scopeResult : '') : (binds ?? scope === 'Required') ? 'Law violation' : 'Counterexample'
      const verdict = judgement?.label
      return `<li><b>${result}${verdict?' · Generic · '+verdict:''}</b> · <code>${esc(instance)}</code><br><code>${esc(input)}</code>` +
        (trial?.evaluatedInputs ? '<br>'+esc(left)+' of '+counted(esc(right),'comparison','agree')+domainDetails(trial.axes) :
          `<br><code>${esc(left)} ${outcome === 'Agrees' ? '=' : '≠'} ${esc(right)}</code>`) +
        (judgement ? '<br>'+esc(judgement.reason) : '') +
        (support ? '<br>' + (support.kind === 'byQuotation' ? 'Evaluated the witness cited by the source.' : referenceText(support.contents)) : '') + '</li>'
    }
    const results = carriers.map(({instance,level,finding}) => {
      const label = {Falsified:'Fails',LazyOnly:'Up to laziness',SampleOnly:'Sample agrees',GenericAgreement:'Agrees on tested shapes',
        Vacuous:'Vacuous',Untested:'Untested',Passed:supportLabels[level]}[finding]
      const detail = rows.find(t=>t.instance===instance && t.result===level)
      return `<li data-finding="${esc(finding)}"><b>${esc(label)}</b> · <code>${esc(instance)}</code>` +
        (detail ? '<br>'+esc(detail.input) : finding==='Falsified' ? '' : ' · '+esc(supportLabels[level])) + '</li>'
    })
    const failures = rows.filter(r => r.outcome === 'Differs')
    const matches = rows.filter(r => r.outcome === 'Agrees')
    return `<div class="verdict" data-verdict="${scope}" data-assessment="${esc(name)}">${labels[scope]}` +
      (reports.length ? '<ul class="reports">'+reports.map(({instance,status}) =>
        '<li><b>'+esc(status)+'</b> · <code>'+esc(instance)+'</code>'+(pkg?' · '+esc(pkg)+' '+esc(version):'')+'</li>').join('')+'</ul>' : '') +
      (results.length ? '<ul class="carrierResults">'+results.join('')+'</ul>' : '') +
      (statement ? '<p>' + esc(statement) + '</p>' : '') +
      (shapes.length ? '<details><summary>Counts, shapes and position maps · '+counted(shapes.length,'domain')+'</summary>'+
        '<p>Each input position has its own label. A bind continuation chooses a separate inner shape for each label. Bounds apply to the whole input tree.</p><ul>'+
        shapes.map(t=>'<li>'+esc(t.domain)+' · '+counted(t.cases,'case')+
          (t.samples?' · sampled inputs '+t.samples:'')+(t.failure?' · difference in '+esc(t.difference):' · agreement')+(t.prefixes?' · '+t.prefixes+' truncated':'')+'</li>').join('')+'</ul></details>' : '') +
      (tested == null ? ''  : '<p class="tested">Bounded search · ' +
        (entries[id]?tested+' of '+counted(entries[id].instances.length,'instance declaration'):counted(tested,'carrier head'))+' tested.</p>') +
      (named ? '<p>Documented for ' + named.map(n => '<code>'+esc(n)+'</code>').join(', ') + '.</p>' : '') +
      (failures.length ? '<ul>' + failures.map(example).join('') + '</ul>' : '') +
      (matches.length ? '<details><summary>Matching examples · ' + matches.length +
        '</summary><ul>' + matches.map(example).join('') + '</ul></details>' : '') + '</div>'
  }
  return (source ? citation(source) : '') + readingList(id, readings) + laws.map(([law, sets]) =>
    `<div class="law"><h4>${esc(law.name)}${badge(credits?.[law.name])}</h4>${lawText(id,law)}` + verdict(law) +
    sets.map(([id,conditions]) => `<details><summary>${esc(id)}</summary>` +
      conditions.map(l => `${lawText(id,l)}` + verdict(l,id)).join('') + '</details>').join('') + '</div>').join('')
}
function instanceList({instances,cases,credits}) {
 const rows = instances.map(([name,description]) => {
   const broken = cases.filter(row => row.outcome === 'Differs' && (row.instance === name || (!row.supportId && name.endsWith(' => '+row.instance))))
   return [name, [description,...new Set(broken.map(row => {
     const law = lawAddress(row.law)[1]
     return ((row.binds ?? credits[law].verdict === 'Required') ? 'Law violation · ' : 'Counterexample · ') + law
   }))].filter(Boolean).join(' ')]
 })
 const annotated = rows.filter(([, description]) => description)
 const remaining = rows.filter(([, description]) => !description)
 const examples = annotated.map(([name, description]) =>
   `<div class="instance"><b>${esc(name)}</b><span>${esc(description)}</span></div>`).join('')
 if (!remaining.length) return examples
 const rest = remaining.map(([name]) => `<li><code>${esc(name)}</code></li>`).join('')
 return examples + `<details class="otherInstances"><summary>${counted(remaining.length,examples?'more instance':'instance')}</summary><ul>${rest}</ul></details>`
}
function sectionTitle(section, first, second = first) {
  if (!section.presentation) return section.title
  if (first.kind !== second.kind) return section.mixed
  return first.kind === 'presentation' ? section.presentation : section.title
}
function orionTitle() {
  return state.operation ? operations.get(state.operation).name : state.focused ? state.selected : 'Class hierarchy'
}
function showDetails() {
  if (!state.focused) {
    const heading = esc(orionTitle())
    const details = state.operation ? operationDetails(state.operation,true) :
      `<div class="hero"><p class="lead">${state.layer==='proposed' ? 'Select a class to inspect its proposals, sources and evidence.' : 'Select a class to trace its prerequisites and explore its operations.'}</p>
       <p>Arrows lead from a superclass to a class that requires it.</p>
       ${state.layer==='proposed' ? '<details><summary>How proposed classes are named</summary><p>Names describe a capability without a Functor suffix. Zip starts each name in the pairing family. Shape ends each position bound. TotalLookup promises a value at every key. Indexable keeps its meaning from keys, where a missing key can fail.</p></details>' : ''}</div>
       <h2>Atlas operation</h2>
       <button class="tag" data-inspect="${esc(lastOperation)}">View providers of ${esc(operations.get(lastOperation).name)}</button>`
    panel.innerHTML = `<header class="classHead"><div class="nameRow"><h1>${heading}</h1></div></header>
      <div class="detailBody" tabindex="0" role="region" aria-label="${heading}">${details}</div>`
    return
  }
  const d = entries[state.selected]
  if (!d) {
    const id=state.selected
    const slot=catalogue.atlas.parallel.slots[id]
    const article=slot && {id,credits:lawCredits[id],
      cases:catalogue.lawCases.filter(t=>lawAddress(t.law)[0]===id),
      laws:catalogue.lawSets.find(s=>s.id===id).conditions.map(l=>[l,[]])}
    const terms=slot && '<details open data-section="laws"><summary><h2>Laws</h2></summary>'+
      '<div class="secBody" id="sec-laws">'+lawList(article)+'</div></details>'
    panel.innerHTML = `<header class="classHead"><div class="nameRow"><h1>${esc(state.selected)}</h1></div></header>
      <div class="detailBody" tabindex="0" role="region" aria-label="Proposal for ${esc(state.selected)}">
      ${state.layer==='current' ? '<p>Only in the proposed hierarchy.</p><button class="tag" data-layer="proposed">Show proposal</button>' : ''}
      ${proposalDetails(state.selected,terms)}</div>`
    return
  }
  // Preserve the reader's open sections across classes and presentations.
  const previous = new Map([...panel.querySelectorAll('details[data-section]')]
    .map(el => [el.dataset.section, el.open]))
  const rows = sections.map(section => {
    const { key, render } = section
    const open = previous.get(key) ?? ['def', 'rel', 'example'].includes(key)
    const count = Array.isArray(d[key]) ? `<b>${d[key].length}</b>` : ''
    return `<details data-section="${key}"${open ? ' open' : ''}>
      <summary><h2>${sectionTitle(section, d)}${count}</h2></summary>
      <div id="sec-${key}" class="secBody">${render(d)}</div>
    </details>`
  })
  panel.innerHTML = `<header class="classHead">
    <div class="nameRow">
      <h1>${classLabel(d.id)}</h1>
      <button class="outline" id="pairNow" aria-label="Compare ${esc(d.id)}">${icon('compare')}<span>Compare</span></button>
    </div>
    ${crumb(d)}
  </header>
  <div class="detailBody" tabindex="0" role="region" aria-label="Details for ${esc(d.id)}">
    <div class="hero"><p class="lead">${esc(d.description)}</p>${presentationSwitch(d.id)}</div>
    ${state.layer==='proposed' ? proposalDetails(slotOf(d.id)) : adjunctionDetails(d.id)}
    ${d.kind === 'class' ? provisionGraph(d.id) : ''}
    ${rows.join('')}
  </div>`
  $('#pairNow').onclick = () => compare(d.id, nearest(d.id))
}
const classSheet=$('#classSheet'),peek=$('#mobilePeek')
function setDrawer(){
 const open=small.matches&&drawer
 orionGesture.reset()
 classSheet.style.removeProperty('--reveal-class')
 panel.inert=small.matches&&!open
 $('#workspace').inert=open
 peek.setAttribute('aria-expanded',open)
 peek.setAttribute('aria-label',orionTitle()+(open?', collapse details':', expand details'))
 $('.closePane').hidden=!open
 $('#explore').classList.toggle('drawer',open)
}
function toggleDrawer(open){
 drawer=open
 setDrawer()
 peek.focus({preventScroll:true})
}
function hideDrawer(){toggleDrawer(false)}
const orionGesture=bindSheetGestures({
 root:$('#explore'),sheet:classSheet,handle:peek,
 scroller:()=>drawer&&$('.detailBody'),
 level:()=>Number(drawer),
 stops:height=>[height-peek.offsetHeight,0],
 step:(delta=drawer?-1:1)=>toggleDrawer(delta>0),
 move:(opening,travel)=>classSheet.style.setProperty('--reveal-class',opening/travel),
 release(next,cancelled){
   if(cancelled) setDrawer()
   else toggleDrawer(next===1)
 },
})
$('.closePane').onclick=hideDrawer
small.addEventListener('change',()=>{
 const active=classSheet.contains(document.activeElement)
 drawer=false
 setDrawer()
 if(active)(small.matches?peek:panel).focus({preventScroll:true})
})
// Reveal the newly opened section after the native disclosure has changed
// size. Restoring open sections during navigation must not scroll the panel.
panel.addEventListener('click', event => {
  const section = event.target.closest('summary')?.parentElement
  if (!section || section.open) return
  requestAnimationFrame(() => {
    if (!section.open || !section.isConnected) return
    const body = section.closest('.detailBody')
    const bounds = body.getBoundingClientRect()
    const rect = section.getBoundingClientRect()
    if (rect.bottom > bounds.bottom) body.scrollBy({
      top: Math.min(rect.top - bounds.top - 12, rect.bottom - bounds.bottom + 18),
      behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'instant' : 'smooth',
    })
  })
})
async function copyText(text) {
  try {
    await navigator.clipboard.writeText(text)
    return true
  } catch {
    // A local or embedded page can lack the async clipboard API.
    const buffer = document.createElement('textarea')
    const previous = document.activeElement
    buffer.value = text
    buffer.style.position = 'fixed'
    document.body.append(buffer)
    try {
      buffer.select()
      return document.execCommand('copy')
    } catch {
      return false
    } finally {
      buffer.remove()
      previous?.focus({ preventScroll: true })
    }
  }
}
document.addEventListener('click', async event => {
  const action = event.target.closest('button')?.dataset
  if (action?.slice) return openSlice(action.slice)
  if (action?.operation) return selectOperation(action.operation)
  if (action?.inspect) return inspectOperation(action.inspect)
  if (action?.cell) return update({point:byId.get(action.cell),edge:null})
  if (action?.trips) return update({edge:pairFor(state.point,byId.get(action.trips))})
  const go = event.target.closest('[data-go]')
  if (go) {
    const formSwitch = go.closest('.forms')
    choose(go.dataset.go)
    if (formSwitch) panel.querySelector('.forms [aria-pressed=true]')?.focus({ preventScroll: true })
    return
  }
  const copy = event.target.closest('[data-copy]')
  if (!copy) return
  if (!await copyText(copy.dataset.copy)) {
    toast('Select the text to copy it')
    return
  }
  copy.innerHTML = icon('check')
  toast('Copied to clipboard')
  setTimeout(() => { copy.innerHTML = icon('copy') }, 1500)
})
let scale=1,fitScale=1,tx=0,ty=0,graph=null,coords={},zoom=1;
const maxZoom = () => Math.max(2.5, 1.5 / fitScale)
function transform(){
 plane.style.transform='translate('+tx+'px,'+ty+'px) scale('+scale+')'
 // CSS clips labels, hit targets and wires at the same frame. Only cull
 // a label after its trailing edge leaves the frame.
 const {top,bottom}=insets
 for(const {el,x,y,half} of graph.labels) {
   const px=x*scale+tx,py=y*scale+ty
   const outside = Math.min(px,width-px) <= -half*scale ||
     Math.min(py-top,height-bottom-py) <= -nodeH*scale/2
   el.classList.toggle('offstage',outside)
 }
 // The viewport clips paths continuously, including through-wires.
 canvas.style.backgroundPosition=tx+'px '+ty+'px';$('#percent').textContent=Math.round(scale*100)+'%'
 $('#out').disabled=zoom<=.4;$('#in').disabled=zoom>=maxZoom()
}
let width, height, insets
function changedSize(){return width!==canvas.clientWidth || height!==canvas.clientHeight}
// Framing a branch is a camera action. It never replaces the graph or changes the URL.
function frameGraph(slots, initial=false) {
 if(!graph||!canvas.clientWidth)return
 width=canvas.clientWidth
 height=canvas.clientHeight
 insets=graphInsets()
 const {top,bottom}=insets
 canvas.style.setProperty('--frame-top', top+'px')
 canvas.style.setProperty('--frame-bottom',bottom+'px')
 const usable=Math.max(90,height-top-bottom), span=width-(small.matches?20:42)
 fitScale=Math.min(span/graph.w,usable/graph.h,1.33)
 const fit={x:graph.w/2,y:graph.h/2,scale:fitScale}
 let view=fit
 if (initial && graph.outline && !state.focused) {
   const {axis,radius}=graph.outline
   const preferred=Math.min(1.1,span/(2*radius+24))
   // In a shallow window show the entry row at a readable scale.
   view={x:axis,y:graph.h/2,scale:Math.min(preferred,Math.max(.66,usable/graph.h))}
   const room=usable/view.scale
   if (room<graph.h) {
     // Reclaim the canvas padding before cropping an outer rank. Allow
     // a small scale adjustment when both end labels nearly fit.
     const ys=Object.values(graph.coords).map(([,y])=>y)
     const lo=Math.min(...ys), hi=Math.max(...ys)
     const tight=usable/(hi-lo+nodeH+16)
     if (tight>=view.scale*.95) {
       view.scale=Math.min(view.scale,tight)
       view.y=(lo+hi)/2
     } else view.y=Math.max(room/2,graph.coords[graph.page.start][1]+30-room/2)
   }
 } else if (slots && fitScale<.78) {
   view=branchFrame(graph,slots,span,usable)
   if(initial && view.scale<.67) view=nearbyFrame(graph,slotOf(state.selected),span,usable)
 }
 scale=view.scale
 zoom=scale/fitScale
 tx=width/2-view.x*scale
 ty=top+usable/2-view.y*scale
 transform()
}
function graphInsets() {
 const short=height<600
 const top=Math.ceil($('#layerPicker').getBoundingClientRect().bottom-canvas.getBoundingClientRect().top)+5
 if (small.matches) return {top:Math.max(top,short?52:64),bottom:Math.ceil(canvas.getBoundingClientRect().bottom-$('.bottomBar').getBoundingClientRect().top)+6}
 return {top:Math.max(top,short?56:72),bottom:short?60:72}
}
function fitGraph(){branchName=null;drawBranch(state.page,false);frameGraph(null)}
function frameSelection() {
 const selected=slotOf(state.selected)
 const slots=graph.page.id==='functor' && [selected,...new Set(unionOf(graph.page).edges.flatMap(e =>
    e.to===selected?[e.from]:e.from===selected?[e.to]:[]))]
 frameGraph(slots,true)
}
function zoomAt(target,x=canvas.clientWidth/2,y=canvas.clientHeight/2){
 zoom=Math.max(.4,Math.min(maxZoom(),target));let sc=fitScale*zoom;
 tx=x-(x-tx)*sc/scale;ty=y-(y-ty)*sc/scale;scale=sc;clampPan();transform();
}
function clampPan(){
 const w=width,h=height;
 tx=Math.max(65-scale*graph.w,Math.min(w-65,tx));ty=Math.max(100-scale*graph.h,Math.min(h-100,ty));
}
function revealNode(id){
 if(!coords[id])return;
 let [x,y]=coords[id],px=x*scale+tx,py=y*scale+ty;
 const {top,bottom}=insets
 const mx=Math.min(width/2,(nodeW(id)/2+10)*scale),my=Math.min((height-top-bottom)/2,40*scale)
 tx+=Math.max(mx,Math.min(canvas.clientWidth-mx,px))-px;
 ty+=Math.max(top+my,Math.min(height-bottom-my,py))-py;
 transform();
}
// Page membership and layout determine the paths. Selection and filters
// only change emphasis, so keep the same SVG and accessible titles.
function drawWires(edges) {
  const markers = ['line','accent'].map(k =>
    '<marker id="'+k+'" viewBox="0 0 10 9" refX="9" refY="4.5" markerWidth="9" markerHeight="8" markerUnits="userSpaceOnUse" orient="auto"><path d="M0 0 L10 4.5 0 9Z" fill="var(--'+k+')"/></marker>'
  )
  const paths = edges.map((edge,i) => {
    const {from, to, kind, reason} = edge
    const evidence = edge.evidence?.map(id => operations.get(id).name).join(', ')
    const type = kind==='slot'?'Slot incidence · '+edge.change:edge.change ?? (kind === 'superclass' ? 'Superclass' : 'Extension')
    const title = from+' → '+to+' · '+type+' · '+reason+(evidence?' Shared operations · '+evidence:'')
    return `<path data-level="${edge.level ?? ''}" data-kind="${kind}" data-a="${esc(from)}" data-b="${esc(to)}" class="wire"
      d="${graph.wires[i]}"><title>${esc(title)}</title></path>`
  })
  $('#wires').innerHTML = '<defs>'+markers.join('')+'</defs>'+paths.join('')
  return $$('#wires .wire')
}

function drawGraph() {
  const { page, selected, focused, hidden } = state
  const slot = slotOf(selected)
  const alternate = state.layer==='proposed'
  const union = unionOf(page)
  for (const btn of $$('#layerPicker button')) btn.setAttribute('aria-pressed',btn.dataset.layer===state.layer)
  const compact = compactLayout(page, canvas.clientWidth, canvas.clientHeight)
  const reset = graph?.page !== page || graph.compact !== compact
  if (reset) {
    graph = { page, ...layouts[page.id][Number(compact)] }
    coords = graph.coords
    plane.style.width = graph.w + 'px'
    plane.style.height = graph.h + 'px'
    $('#nodes').innerHTML = union.slots.map(key => {
      const [x,y] = coords[key]
      return '<button data-slot="'+esc(key)+'" style="left:'+x+'px;top:'+y+'px;width:'+nodeW(key)+'px;height:'+nodeH+'px"></button>'
    }).join('')
    graph.labels = [...$('#nodes').children].map(el=>{
      const id=el.dataset.slot, [x,y]=coords[id]
      return {el,x,y,half:nodeW(id)/2}
    })
  }
  // Presentation changes the badge on one slot, never its incident constraints.
  const {nodes,edges} = graphLayer(page,state)
  graph.edges=edges.filter(e=>e.active)
  if (reset) graph.paths = drawWires(edges)
  edges.forEach(({lit, filtered, active}, i) => {
    const path = graph.paths[i]
    path.classList.toggle('wire',active)
    path.classList.toggle('dormant',!active)
    path.setAttribute('aria-hidden',!active)
    path.classList.toggle('dep', lit)
    path.classList.toggle('dim', focused && !lit)
    path.classList.toggle('filtered', filtered && !lit)
    path.setAttribute('marker-end', lit ? 'url(#accent)' : 'url(#line)')
  })
  const providers = providersOf(state.operation)
  const nodeLayer=$('#nodes')
  nodes.forEach(({slot:key,id,filtered,dim,active},i)=>{
    const el=nodeLayer.children[i]
    const entry=entries[key] ?? {op:candidates.get(key).kind,pkg:'Functorium'}
    const provider=providers.includes(key)
    const context=provider || (focused&&!dim)
    const retiring=alternate && retired.has(key)
    el.className=[candidates.get(key)?.kind==='Operation slot'?'operationSlot':'',active?'node':'dormant',retiring?'retiring':'',candidates.has(key)?'candidate':'',provider?'provider':'',dim?'dim':'',filtered?'filtered':'',context?'path':''].join(' ')
    el.disabled=!active || (filtered&&!context)
    el.setAttribute('aria-hidden',!active)
    if (el.dataset.node !== id) {
      el.dataset.node = id
      el.innerHTML='<span>'+esc(key)+'</span>'+(id===key?'':'<small class="equivalent" aria-hidden="true">≃</small>')
    }
    el.setAttribute('aria-pressed',focused && key===slot)
    const name=(id===key ? key : key+' ≃ '+id)+(retiring?' · proposed removal':candidates.has(key)?' · '+candidates.get(key).kind:'')
    el.setAttribute('aria-label',provider ? name + ', provides ' + operations.get(state.operation).name : name)
    el.title=[name,entry.op,entry.pkg].join(' · ')+(filtered?' (filtered)':'')
  })
  $('#clear').hidden=!focused&&!state.operation
  const resume = $('#resumeOperation')
  resume.hidden = !$('#clear').hidden
  resume.dataset.inspect = lastOperation
  resume.textContent = 'Inspect ' + operations.get(lastOperation).name
  resume.title = resume.textContent + ' and highlight its providers'
  drawBranch(page, reset)
  $('#page').innerHTML=icon('layers')+page.title+icon('down')
  for (const el of $$('[data-page]')) {
    if (el.dataset.page===page.id) el.setAttribute('aria-current','page')
    else el.removeAttribute('aria-current')
  }
  $('#libraries').innerHTML=icon('filter')+'Libraries'+(hidden.size?' <b>'+(libraries.length-hidden.size)+'/'+libraries.length+'</b>':'')+icon('down')
  for (const el of $$('[data-package]')) el.checked=!hidden.has(el.dataset.package)
  $('#allLibraries').disabled=!hidden.size
  const line=(dash,txt)=>'<span><svg width="28" height="10" viewBox="0 0 30 10" aria-hidden="true"><path d="M1 5h25" stroke="currentColor" stroke-width="1.5" '+(dash?'stroke-dasharray="4 4"':'')+'/><path d="M24 1l6 4-6 4" fill="currentColor"/></svg>'+txt+'</span>'

  $('#wires').setAttribute('aria-label',alternate?'Proposed hierarchy. Select a class for the source and evidence of each arrow.':'Declared superclasses and conceptual extensions')
  $('#key').innerHTML=line(false,'Superclass')+(alternate ? line(true,'Proposal') : edges.some(e=>e.basis==='extension')?line(true,'Extension'):'')
  if(reset || changedSize())frameSelection()
  else transform()
}

$('#nodes').addEventListener('focusin',e=>{
  const b=e.target.closest('.node')
  if(b?.matches(':focus-visible'))revealNode(b.dataset.slot)
})
$('#nodes').onclick=e=>{
  const b=e.target.closest('.node')
  if(b&&(!dragged||!e.detail))choose(b.dataset.node)
}
$('#clear').onclick=()=>{clearFocus(); canvas.focus()}
canvas.addEventListener('click',e=>{if(!dragged&&!e.composedPath().includes($('#nodes')))clearFocus()})

$('#pages').innerHTML=pages.map(p=>'<button data-page="'+p.id+'">'+p.title+'</button>').join('')
$('#pageMenu').innerHTML=pages.map(p=>'<button data-page="'+p.id+'"><span>'+p.title+'<small>'+p.hint+'</small></span>'+icon('check')+'</button>').join('')
$('#layerPicker').hidden=!hasLayers
// Cube vertices use data-layer for their tensor. Handling them here
// would push a second route and interrupt the live formula animation.
$('#explore').addEventListener('click',e=>{
  const control=e.target.closest('button[data-layer]')
  if (!control || control.dataset.layer===state.layer) return
  drawer=false
  update({layer:control.dataset.layer})
  if (!control.isConnected) $('#layerPicker [aria-pressed=true]').focus()
})
$('#branch').innerHTML='Branches'+icon('down')
let branchName
function drawBranch(page,reset) {
  const groups=branchesFor(page,state.layer)
  if(reset || !groups.has(branchName))branchName=null
  const selected=groups.get(branchName)
  $('#branchPicker').hidden=!groups.size
  const menu=$('#branchMenu')
  if(menu.groups!==groups) {
    menu.groups=groups
    menu.innerHTML='<button data-branch="">Fit all</button>'+[...groups].map(([name,{signatures}])=>
      '<div><button data-branch="'+esc(name)+'">'+esc(name)+'</button>'+
      '<details><summary aria-label="Signatures in '+esc(name)+'">'+counted(signatures.length,'type')+'</summary>'+
      signatures.map(b=>'<p><code>'+esc(b.signature)+'</code><br>'+b.methods.map(esc).join(' · ')+'</p>').join('')+
      '</details></div>').join('')
  }
  for(const btn of menu.querySelectorAll("[data-branch]"))btn.setAttribute('aria-pressed',String(btn.dataset.branch===(branchName??'')))
  for(const {el} of graph.labels) {
    const k=el.dataset.slot
    el.dataset.family=!selected?'':selected.family.has(k)?'member':selected.support.has(k)?'prerequisite':'other'
  }
  canvas.classList.toggle('branchActive',!!selected)
  if(selected)$('#branch').title=branchName+' · Highlighted members, outlined prerequisites'
  else $('#branch').removeAttribute('title')
}
$('#branchMenu').onclick=e=>{
  const option=e.target.closest('[data-branch]')
  if(!option)return
  closeMenus()
  branchName=option.dataset.branch
  drawBranch(state.page,false)
  frameGraph(branchesFor(state.page,state.layer).get(branchName)?.slots)
  $('#branch').focus()
}
$('#libraryMenu').innerHTML='<div class="menuTitle">Libraries<button id="allLibraries">Show all</button></div>'+
  libraries.map(pkg=>'<label><input type="checkbox" data-package="'+pkg+'">'+pkg+'</label>').join('')
const pickers=$$('.picker')
function closeMenus() {
  for(const picker of pickers) {
    picker.firstElementChild.setAttribute('aria-expanded','false')
    picker.lastElementChild.hidden=true
  }
}
for (const picker of pickers) {
  const button=picker.firstElementChild, menu=picker.lastElementChild
  button.onclick=()=>{
    const show=menu.hidden
    closeMenus()
    button.setAttribute('aria-expanded',show)
    menu.hidden=!show
  }
  picker.onfocusout=e=>{if(e.relatedTarget&&!picker.contains(e.relatedTarget))closeMenus()}
}
document.addEventListener('click',e=>{
  if(!e.target.closest('.picker'))closeMenus()
  const button=e.target.closest('[data-page]')
  if(!button)return
  const page=pageById(button.dataset.page)
  closeMenus()
  drawer=false
  if (page!==state.page) {
    const provider = providersOf(state.operation).find(id => page.slots.includes(id))
    update({page,selected:provider ?? page.start,focused:false})
  }
  else setDrawer()
  if(button.closest('#pageMenu'))$('#page').focus()
})
$('#libraryMenu').onchange=e=>{
  const hidden=new Set(state.hidden)
  const pkg=e.target.dataset.package
  if(e.target.checked)hidden.delete(pkg)
  else hidden.add(pkg)
  update({hidden})
}
$('#allLibraries').onclick=()=>update({hidden:new Set()})
$('#in').onclick=()=>zoomAt(zoom*1.25);$('#out').onclick=()=>zoomAt(zoom/1.25);
$('#fit').onclick=fitGraph
$('#percent').onclick=frameSelection
canvas.addEventListener('wheel',e=>{
 e.preventDefault();const r=canvas.getBoundingClientRect();
 zoomAt(zoom*Math.exp(-e.deltaY*.001),e.clientX-r.left,e.clientY-r.top);
},{passive:false});
let dragged=false,pointers=new Map(),pinch=0;
function spread(){const [p,q]=pointers.values();return Math.hypot(p.x-q.x,p.y-q.y)}
// WebKit can start a native SVG drag after successive pans. It swallows
// pointerup, leaving the next click attached to the old pan.
canvas.ondragstart=e=>e.preventDefault()
canvas.onpointerdown=e=>{
 if(e.button!==0)return;
 pointers.set(e.pointerId,{x:e.clientX,y:e.clientY});
 if(pointers.size===1)dragged=false;
 if(pointers.size===2)pinch=spread();
};
canvas.onpointermove=e=>{
 const p=pointers.get(e.pointerId);if(!p)return;
 let dx=e.clientX-p.x,dy=e.clientY-p.y;
 if(!dragged&&Math.hypot(dx,dy)<4)return;
 dragged=true;canvas.classList.add('dragging');canvas.setPointerCapture(e.pointerId);
 pointers.set(e.pointerId,{x:e.clientX,y:e.clientY});
 if(pointers.size===2){
   let next=spread(),[a,b]=pointers.values(),r=canvas.getBoundingClientRect();
   if(pinch>0)zoomAt(zoom*next/pinch,(a.x+b.x)/2-r.left,(a.y+b.y)/2-r.top);pinch=next;
 }else{tx+=dx;ty+=dy;clampPan();transform()}
};
function release(e){pointers.delete(e.pointerId);if(!pointers.size)canvas.classList.remove('dragging')}
window.addEventListener('pointerup',release);window.addEventListener('pointercancel',release);
new ResizeObserver(()=>{
 if(state?.mode==='orion'&&changedSize())drawGraph()
}).observe(canvas)
function nearest(id){
 if(slotOf(id)!==id)return slotOf(id);
 const pref={Applicative:'Monad',Monad:'Bind',Functor:'Apply',Plus:'Alt',Bind:'Monad',Alternative:'Plus',Traversable:'Traversable1',Foldable:'Foldable1',Profunctor:'Bifunctor'};
 if(pref[id])return pref[id];
 let row=contrasts.find(([x,y])=>x===id||y===id);
 return row?row[0]===id?row[1]:row[0]:entries[id].parents[0]||childrenOf(id)[0]||'Functor';
}
function compare(a,b){drawer=false;update({a,b,mode:'compare'})}
function overview(a,b){
 const match=contrasts.find(([x,y])=>x===a&&y===b||x===b&&y===a);
 if(match)return fmt(match[2]);
 for(let [x,y] of [[a,b],[b,a]]){
  if(entries[y].parents.includes(x))return '<strong>'+esc(x)+'</strong> is a direct superclass of <strong>'+esc(y)+'</strong>. '+esc(entries[y].description);
 }
 const common=entries[a].parents.filter(id=>entries[b].parents.includes(id));
 if(common.length)return 'Both require '+common.join(' and ')+'. Compare the operations each adds below.';
 return esc(a)+' and '+esc(b)+' have no direct superclass relationship. Compare their operations and constraints below.';
}
function pick(id,slot){
 return '<div class="pickWrap"><button class="pick" data-pick="'+slot+'" aria-label="Change '+(slot==='a'?'left':'right')+' '+entries[id].kind+', '+esc(id)+'"><span>'+classLabel(id)+'</span>'+icon('down')+'</button><button class="iconBtn" title="Locate '+esc(id)+' in Orion" aria-label="Locate '+esc(id)+' in Orion" data-go="'+esc(id)+'">'+icon('orion')+'</button></div>';
}
function showGap({from,to,head,missing,models,notCompared}) {
   return '<div class="contextGap">'+(models.length?'<strong>Confirmed separator</strong>':'')+
     '<pre>'+esc(from)+'\n'+esc(to)+'</pre><p>For <code>'+esc(head.join(' '))+
     '</code>'+(notCompared?' · Not compared ('+esc(notCompared)+')':
       ', the first context does not supply <code>'+esc(missing.join(', '))+'</code>.')+'</p>'+
     models.map(m=>'<p>'+esc(m.model)+' · '+esc(m.level)+' · '+esc(m.reason)+
       '</p><code>'+esc(m.id)+'</code>').join('')+'</div>'
 }
// Many heads can have the same gap. Build the candidate lists only on demand.
document.addEventListener('toggle', ({target})=>{
 const {gapFrom,gapTo,skipped}=target.dataset
 if (!target.open || !gapFrom) return
 const rows=separators(gapFrom,gapTo).filter(r=>!r.models.length && !!r.notCompared===!!skipped)
 target.insertAdjacentHTML('beforeend',rows.map(showGap).join(''))
 delete target.dataset.gapFrom
},true)

function compareContexts(a,b) {
 const groups = [[a,b],[b,a]].map(([from,to])=>({from,to,rows:separators(from,to)}))
 const confirmed = groups.flatMap(g=>g.rows.filter(r=>r.models.length))
 const details = groups.flatMap(({from,to,rows})=>[false,true].map(skipped=>{
   const candidates = rows.filter(r=>!r.models.length && !!r.notCompared===skipped)
   if (!candidates.length) return ''
   return '<details '+(skipped?'data-skipped="1" ':'')+'data-gap-from="'+esc(from)+'" data-gap-to="'+esc(to)+'"><summary>'+esc(from)+(skipped?' / ':' without ')+esc(to)+' · '+
     (skipped?candidates.length+' not compared':counted(candidates.length,'candidate'))+'</summary></details>'
 })).join('')
 if (!confirmed.length && !details) return ''
 return '<section class="contextGaps"><h2>Instance contexts</h2>'+confirmed.map(showGap).join('')+
   '<p>Names are aligned across each shared head. Only declared superclasses are followed. '+
   'Instance resolution and quantified constraints are out of scope. A gap needs a model to confirm it.</p>'+
   details+'</section>'
}
let comparison
function renderCompare(){
 const {a,b}=state, data=[entries[a],entries[b]];
 // The two articles depend only on their identities. Returning to the
 // same comparison preserves open disclosures and materialised sources.
 if(comparison?.a===a && comparison.b===b)return
 comparison={a,b}
 $('#compare').innerHTML='<div class="compareInner"><div class="compareTitle"><h1>Compare typeclasses</h1><button class="outline" id="goBack">'+icon('orion')+'Orion</button></div>'+
 '<div class="suggestions">'+contrasts.slice(1,6).map(([l,r])=>'<button data-pair="'+l+','+r+'" class="'+(a===l&&b===r?'on':'')+'">'+l+' <span>/</span> '+r+'</button>').join('')+'</div>'+
 '<div class="pickRow">'+pick(a,'a')+'<button class="iconBtn" id="swap" title="Swap sides" aria-label="Swap sides">'+icon('swap')+'</button>'+pick(b,'b')+'</div>'+
 '<div class="contrast">'+overview(a,b)+'</div>'+compareMethods(a,b)+compareContexts(a,b)+'<div class="cRow intro">'+data.map(d=>'<div class="col">'+crumb(d)+'<p class="lead">'+esc(d.description)+'</p></div>').join('')+'</div>'+
 sections.map(section => `<section class="cSection">
   <h2>${icon(section.icon)}${sectionTitle(section, ...data)}</h2>
   <div class="cRow">${data.map(d => `<div class="col">${section.render(d)}</div>`).join('')}</div>
 </section>`).join('')+
 '</div>';
 $('#compare').scrollTop=0;
 $('#swap').onclick=()=>compare(b,a);$('#goBack').onclick=()=>update({mode:'orion'});
 for(let el of $$('[data-pair]'))el.onclick=()=>compare(...el.dataset.pair.split(','));
 for(let el of $$('[data-pick]'))el.onclick=()=>search(el.dataset.pick);
}
function openModal(css,body){
 closeMenus()
 modal.className=css;modal.innerHTML=body;
 if(css==='info'||css==='notation'){
   const link=document.createElement('a')
   link.className='licences'
   link.href='licences.html'
   link.target='_blank'
   link.rel='noopener'
   link.innerHTML='Licences'+icon('external')
   modal.querySelector('.modalBody').append(link)
 }
 modal.showModal();
}
function search(slot){
 let cursor=0,results=[];
 openModal('searchModal','<div class="modalTop">'+icon('search')+'<input id="q" role="combobox" aria-expanded="true" aria-autocomplete="list" aria-controls="matches" placeholder="'+(slot?'Choose a class…':'Find a class, operator or instance…')+'" aria-label="Search classes" autocomplete="off" spellcheck="false"><button class="iconBtn" data-close aria-label="Close search">'+icon('close')+'</button></div><div id="matches" class="results" role="listbox" aria-label="Results"></div><div class="modalFoot"><span>↑ ↓ Navigate</span><span>Enter to select</span><span>Esc to close</span></div>');
 const input=$('#q'),list=$('.results');input.focus();
 function select(i){
   let id=results[i];if(!id)return;
   modal.close();
   if(slot)compare(slot==='a'?id:state.a,slot==='b'?id:state.b);
   else if(operations.has(id))selectOperation(id);
   else choose(id);
 }
 function draw(){
   let q=input.value.trim().toLowerCase();
   function score(id){
     if (candidates.has(id)) {
       const names=[id,candidates.get(id).alias].map(n=>n.toLowerCase())
       return names.includes(q) ? -1 : names.some(n=>n.startsWith(q)) ? 1 : names.some(n=>n.includes(q)) ? 2 : 6
     }
     const component = operations.get(id)
     if (component) {
       if (!q) return 1
       const name = component.name.toLowerCase()
       const aliases = component.edges.map(e=>e.witness.toLowerCase())
       if (name===q || aliases.includes(q)) return -0.5
       if (name.startsWith(q)) return 1
       if (aliases.some(a=>a.includes(q)) || name.includes(q)) return 2
       if (component.edges.some(e=>(e.class+'.'+e.witness).toLowerCase().includes(q)) ||
           component.signature.toLowerCase().includes(q)) return 3
       return 6
     }
     const d=entries[id],key=id.toLowerCase(),op=d.op.toLowerCase();
     if(!q)return 0;
     if(key===q)return -1;
     if(op===q||op.split(' · ').includes(q))return 0;
     if(q==='<$>'&&key==='functor')return 0;
     if(key.startsWith(q))return 1;
     if(op.includes(q)||key.includes(q))return 2;
     if((d.def+' '+(d.alt.match(/`[^`]+`/g)||[]).join(' ')+' '+d.mod+' '+(d.pkg ?? d.kind)).toLowerCase().includes(q))return 3;
     if(d.instances.some(([s])=>s.toLowerCase().includes(q)))return 4;
     if(d.example.toLowerCase().includes(q))return 5;
     return 6;
   }
   const choices=slot ? ids.filter(id=>id!==state[slot==='a'?'b':'a']) : [...ids,...operations.keys(),...candidates.keys()]
   results=choices.map(id=>({id,rank:score(id)})).filter(r=>r.rank<6)
     .sort((a,b)=>a.rank-b.rank||a.id.localeCompare(b.id)).map(r=>r.id)
   cursor=0; list.scrollTop=0;
   if(results.length)input.setAttribute('aria-activedescendant','opt0')
   else input.removeAttribute('aria-activedescendant')
   list.innerHTML=results.length?results.map((id,i)=>{
     const op=operations.get(id)
     if(op)return `<button role="option" aria-selected="${i===cursor}" id="opt${i}" class="result" data-i="${i}"><span>${esc(op.name)}<small>Operation · ${esc(op.slices.map(s=>slices.get(s).name).join(', ') || 'Orion')}</small></span><code>${esc(op.signature)}</code></button>`
     if(candidates.has(id))return `<button role="option" aria-selected="${i===cursor}" id="opt${i}" class="result" data-i="${i}"><span>${esc(id)}<small>${candidates.get(id).kind} · Proposed hierarchy</small></span><code>${esc(candidates.get(id).alias)}</code></button>`
     let d=entries[id];return '<button role="option" aria-selected="'+(i===cursor)+'" id="opt'+i+'" class="result" data-i="'+i+'"><span>'+esc(id)+'<small>'+esc(d.kind === 'presentation'?'Presentation of '+slotOf(id):d.mod)+'</small></span><code>'+esc(d.op)+'</code></button>';
   }).join(''):'<p class="empty">No matches. Try a name like Apply or an operator like &lt;*&gt;.</p>';
 }
 function move(i){
   if(!results.length)return;
   $('#opt'+cursor).setAttribute('aria-selected','false');cursor=(i+results.length)%results.length;
   input.setAttribute('aria-activedescendant','opt'+cursor)
   let target=$('#opt'+cursor);target.setAttribute('aria-selected','true');target.scrollIntoView({block:'nearest'});
 }
 input.oninput=draw;input.onkeydown=e=>{
   if(e.key==='ArrowDown'||e.key==='ArrowUp'){e.preventDefault();move(cursor+(e.key==='ArrowDown'?1:-1))}
   if(e.key==='Enter'){e.preventDefault();select(cursor)}
 };
 list.onclick=e=>{let row=e.target.closest('[data-i]');if(row)select(+row.dataset.i)};draw();
}
function guide(){
 openModal('info','<div class="modalTop">'+icon('book')+'<h2>Reading Orion</h2><button data-close class="iconBtn" aria-label="Close guide">'+icon('close')+'</button></div>'+
 '<div class="modalBody"><p><b>Solid arrows</b> point from a declared Haskell superclass to the class that requires it. Select a node to trace every prerequisite. Choose Clear focus, click the background or press Esc to see the whole page. Inspect reopens the last operation and highlights its providers.</p>'+
 '<p><b>Dashed arrows</b> show conceptual extensions. For example, compatible bind can be extended with pure, but Bind is not a superclass of Monad. Analogies appear in Relationships. The atlas lists the classes that provide each operation and unit.</p>'+
 '<h3>Proposed hierarchy</h3><p>Switch layers without moving the classes. Choose a class to inspect each arrow and its previous level. Dimmed, struck-through names are proposed removals. Optics arrows mean “works as”.</p>'+
 '<p>Short dashes mark proposals. Longer dashes mark shared operation types, alternating dashes mark mapped laws, and heavy lines mark support for a named interpretation. An example can disprove agreement in another model.</p>'+
 '<h3>Findings</h3><p>Travel upwards from carriers to parallels. Select the lift or the star path to jump. A Reproduces badge links to a source that already states the result. Related work covers part of it. A checked result applies to the displayed inputs. Open a finding’s level number to share it. Errata pairs the readings with their corrections, and Bifrost places open questions beside the milestones they await.</p>'+
 '<h3>Operation slices</h3><p>Open the dropdown showing the current slice to switch slices. A solid underline on the cube marks a supplied operation. A dotted underline marks a unit alone. Select an operation to highlight its providers in Orion. Matching types can have different implementations.</p>'+
 '<h3>Pages and libraries</h3><p>Pages group classes by the kind of their parameter. Branches frame operation families, including inherited methods. Highlighted labels are members. Outlines mark their prerequisites. Use Libraries to filter the Haskell hierarchy by package. Faint dashed outlines mark filtered classes. A selected path keeps its prerequisites visible across packages.</p>'+
 '<h3>Equivalent presentations</h3><p>Switch presentations in the details panel. A ≃ label marks a presentation sharing its class’s position. The arrows always refer to the named class. Search and Compare include both forms and classes.</p>'+
 '<h3>Controls</h3><p>Drag to pan, scroll or pinch to zoom. Select the zoom percentage to return to the selected class. Press <kbd>0</kbd> to fit, <kbd>/</kbd> to search or <kbd>Esc</kbd> to close a panel. Share the URL to include your selection and filters.</p>'+
 '<h3>Sources and notation</h3><p>Each module name opens its own Haddock documentation. Definitions show one minimal implementation path with alternatives below it. Presentations are derived interfaces. Laws include defining equations and coherence checks, with equality understood extensionally. Examples show expected results in GHCi.</p>'+
 '<div class="sources">'+Object.values(sourceRoots).map(v=>'<a target="_blank" rel="noopener noreferrer" href="https://hackage-content.haskell.org/package/'+v+'">'+v+icon('external')+'</a>').join('')+papers.map(p=>'<a target="_blank" rel="noopener noreferrer" href="'+esc(p.url)+'">'+esc(p.title)+icon('external')+'</a>').join('')+'</div></div>');
}
modal.onclick=e=>{if(e.target.closest('[data-close]'))modal.close();else if(e.target===modal){let r=modal.getBoundingClientRect();if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)modal.close()}};
const operationsView = setupOperations(update, openModal)
// Keep a single native control and its keyboard focus across atlas layouts.
const dock=$('.chartDock'), pill=$('.chartPill')
let movingPill, fadingTitle
function showSlice(id, before){
 const picker = $('#slice')
 const projections = !!slices.get(id).charts
 const host = $(projections ? '.spaceToolbar' : '.chartHeading')
 if(dock.parentNode!==host){
   const focused = document.activeElement===picker
   host.prepend(dock)
   if(focused) picker.focus({preventScroll:true})
 }
 $('#projectionPicker').hidden=!projections
 picker.value=id
 const name=picker.selectedOptions[0].textContent
 picker.parentNode.title='Atlas chart · '+name
 $('#sliceName').textContent=name
 movingPill?.cancel()
 fadingTitle?.cancel()
 const duration=operationsView.pickerDuration()
 if(!before?.width || !duration) return
 const after=dock.getBoundingClientRect()
 const dx=before.x-after.x, dy=before.y-after.y
 const timing={duration,easing:'cubic-bezier(.2,.7,.25,1)'}
 movingPill=pill.animate([{transform:`translate(${dx}px,${dy}px)`,width:before.width+'px'},
               {transform:'none',width:after.width+'px'}],timing)
 if(!projections) fadingTitle=$('#sliceName').animate([{opacity:0},{opacity:1}],timing)
}
// Keep the last mounted hierarchy across tab switches. A new operation,
// presentation, layer, library filter or viewport invalidates this view.
let mounted
function render(old){
 const g=state.mode==='orion', ops=state.mode==='operations', table=state.mode==='table'
 // During a gesture only the cube changes. Keep the shell and dropdown still.
 if(ops && old?.mode==='operations') return operationsView.show(state,true)
 if(!ops&&old?.mode==='operations')operationsView.leave()
 if(!g&&drawer){drawer=false;setDrawer()}
 const movePicker=(ops && old?.mode==='table') || (table && old?.mode==='operations')
 const before=movePicker && pill.getBoundingClientRect()
 if(table && old?.mode!=='table') $('#tableView').scrollTop=0
 $('#operations').hidden=!ops
 $('#tableView').hidden=!table
 if(ops || (table && (old?.mode!=='table'||old.slice!==state.slice)))
   showSlice(ops?'cube':state.slice,before)
 $('#explore').hidden=!g
 const reading=findingViews[state.mode]
 $('#findings').hidden=!reading
 $('#toFindings').setAttribute('aria-current',!!reading)
 $('#compare').hidden=state.mode!=='compare'
 $('#toOperations').setAttribute('aria-current',ops||table)
 const helpLabel = ops ? 'Reading the cubes' : 'Orion guide and sources'
 $('#guide').title=helpLabel
 $('#guide').setAttribute('aria-label',helpLabel)
 $('#toOrion').setAttribute('aria-current',g)
 $('#toCompare').setAttribute('aria-current',state.mode==='compare')
 if (state.operation) lastOperation=state.operation
 else if (!lastOperation || ops || old?.mode==='operations') lastOperation=state.point.operation
 document.title=reading?reading+' · Functorium':(table?slices.get(state.slice).name:ops?'Atlas':g?'Orion · '+orionTitle():state.a+' vs '+state.b)+' · Functorium'
 if(ops)operationsView.show(state,false)
 else if(table){
   $('#sliceContent').innerHTML=tableView(slices.get(state.slice),state.focused?slotOf(state.selected):null,state.operation)
   if(old?.slice!==state.slice || old?.mode!=='table') {
     $('#tableView').scrollTop=0
     if (old && document.activeElement === document.body)
       $('#slice').focus({preventScroll:true})
   }
 } else if(g){
   const same = mounted && mounted.lastOperation===lastOperation &&
     ['selected','page','focused','operation','layer','hidden'].every(k=>mounted.state[k]===state[k])
   if(!same)drawGraph() // ResizeObserver handles a resize while Orion was hidden.
   if(old?.selected!==state.selected && (state.focused||state.operation) && $('.node.offstage[aria-pressed=true]'))
     revealNode(slotOf(state.selected))
   if(!same)showDetails()
   mounted={state,lastOperation}
   setDrawer()
 }else if(reading)showFindings($('#findings'),state)
 else renderCompare()
}
$('#slice').innerHTML=[...slices.values()].map(s=>
  `<option value="${s.id}">${esc(s.name)}</option>`).join('')
$('#slice').onchange=e=>openSlice(e.target.value)
$('#toOperations').onclick=()=>{if(state.mode!=='operations')openSlice('cube')}
$('#toOrion').onclick=()=>{
 if(state.mode==='orion')return
 drawer=false
 update({mode:'orion'})
}
$('#toFindings').onclick=()=>{if(!findingViews[state.mode])update({mode:'mondrian',finding:null})}
$('#toCompare').onclick=()=>{if(state.mode!=='compare'){if(candidates.has(state.selected)||state.a===state.selected||state.b===state.selected)compare(state.a,state.b);else compare(state.selected,nearest(state.selected))}};
function help(){
 if(state.mode==='operations')operationsView.notation()
 else guide()
}
$('#key').onclick=$('#guide').onclick=help;
$('#searchBtn').onclick=()=>search();
bindAppearance($('#theme'), icon)
document.addEventListener('keydown',e=>{
 if(modal.open)return;
 if (e.target.matches('input,textarea,select,[contenteditable]') && e.key !== 'Escape') return
 if(e.key==='/'||((e.metaKey||e.ctrlKey)&&e.key.toLowerCase()==='k')){e.preventDefault();search();return}
 if(e.key==='Escape'){
  if(preview?.isConnected){preview.parentElement.querySelector('button').focus({preventScroll:true});hideQuote();return}
  const open=pickers.find(p=>!p.lastElementChild.hidden)
  if(open){closeMenus();open.firstElementChild.focus()}
  else if(drawer)hideDrawer()
  else if(state.mode==='orion')clearFocus()
  return
 }
 if(e.key==='?'){help();return}
 if(e.metaKey||e.ctrlKey||e.altKey||state.mode!=='orion')return;
 if(drawer)return
 if(e.key==='0')fitGraph();
 if(e.key==='+'||e.key==='=')zoomAt(zoom*1.25);
 if(e.key==='-')zoomAt(zoom/1.25);
});
function navigate(){
  const old=state
  state=readRoute(location.hash,nearest)
  closeMenus()
  if(modal.open)modal.close()
  drawer=small.matches && state.mode==='orion' && (state.focused||!!state.operation)
  render(old)
}
window.addEventListener('hashchange',navigate)
navigate()
