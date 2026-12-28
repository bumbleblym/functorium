// The page renderers are independent of the browser's interaction state.
import { icon } from './icons.js'
import { prose, shapeRow, classLabel, codeBlock, esc, fmt, lawMarkup, domainDetails, referenceText } from './markup.js'
import { compareMethods, operationDetails, provisionGraph } from './atlas.js'
import { catalogue, separators, operations, entries, pairings, structuralLinks, contrasts, sourceRoots, papers, lawCredits, lawAddress, citationTitle, edition, targetLink, pinLink, quotesFor } from './data.js'
import { supportLabels, proposalDetails, adjunctionDetails } from './hierarchy.js'
import { slotOf } from './model.js'

const ids=Object.keys(entries)
export const childrenOf=id=>ids.filter(x=>entries[x].parents.includes(id));
function relations(d,proposed) {
  const links=structuralLinks.filter(r=>r.from===d.id||r.to===d.id)
  const rows=[]
  const add=(name,ids)=>rows.push([name,ids])
  if(d.kind === 'class') {
    add(proposed?'Current superclasses':'Superclasses',d.parents)
    add(proposed?'Current subclasses':'Subclasses',childrenOf(d.id))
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
// declaration or instances of its own. Keep that distinction in Gemini.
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
export function reasonsMarkup(reasons) {
  const labels = {restated:'Context',notation:'Notation',formalised:'Formalisation',
    erratum:'Erratum',interpretation:'Interpretation'}
  return reasons.map(r => '<p>'+labels[r.kind]+' · '+esc(r.contents)+'</p>').join('')
}

function lawText(owner,law) {
  const quotes = quotesFor(owner,law.name)
  const term = '<pre>'+lawMarkup(law)+'</pre>'
  if (!quotes.length) return term
  const label = quotes.length === 1 ? 'Source' : prose.count(quotes.length,'source')
  return '<div class="lawText" data-owner="'+esc(owner)+'" data-law="'+esc(law.name)+'">'+term+
    '<button class="seeQuote" aria-expanded="false" aria-label="Show sources for '+esc(law.name)+'">'+
    label+'</button></div>'
}

export function qualification(wording) {
  const label = {reported:'Reported failure at',failsAt:'Fails at',upToLaziness:'Holds up to laziness at'}[wording?.kind]
  if (!label) return ''
  return '<p>'+label+' '+wording.contents.map(([n,args]) => '<code>'+esc([n,...args].join(' '))+'</code>').join(', ')+'</p>'
}

function readingList(id, readings) {
  if (!readings?.length) return ''
  return `<details class="lawSource readings" data-readings="${esc(id)}"><summary>Source readings (${readings.length})</summary></details>`
}

export function readingBody(readings) {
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
    const example = ({instance,input,left,right,outcome,support,supportId,binds,judgement,scope:trial,result:scopeResult}) => {
      const result = outcome === 'Agrees' ? 'Example agrees' + (scopeResult ? ' · '+scopeResult : '') : (binds ?? scope === 'Required') ? 'Law violation' : 'Counterexample'
      const verdict = judgement?.label
      return `<li data-support="${esc(supportId)}"><b>${result}${verdict?' · Generic · '+verdict:''}</b> · <code>${esc(instance)}</code><br><code>${esc(input)}</code>` +
        (trial?.evaluatedInputs ? '<br>'+prose.count(esc(right),'comparison','agree',esc(left))+domainDetails(trial.axes) :
          `<br><code>${esc(left)} ${outcome === 'Agrees' ? '=' : '≠'} ${esc(right)}</code>`) +
        (judgement ? '<br>'+esc(judgement.reason) : '') +
        (support ? '<br>' + (support.kind === 'byQuotation' ? 'Evaluated the witness cited by the source.' : '<q>'+referenceText(support.contents)+'</q>') : '') + '</li>'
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
      (shapes.length ? '<details><summary>Counts, shapes and position maps · '+prose.count(shapes.length,'domain')+'</summary>'+
        '<p>Each input position has its own label. A bind continuation chooses a separate inner shape for each label. Bounds apply to the whole input tree.</p><ul>'+
        shapes.map(shapeRow).join('')+'</ul></details>' : '') +
      (tested == null ? ''  : '<p class="tested">Bounded search · ' +
        (entries[id]?prose.count(entries[id].instances.length,'instance declaration','',tested):prose.count(tested,'carrier head'))+' tested.</p>') +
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
 return examples + `<details class="otherInstances"><summary>${prose.count(remaining.length,examples?'more instance':'instance')}</summary><ul>${rest}</ul></details>`
}
function sectionTitle(section, first, second = first) {
  if (!section.presentation) return section.title
  if (first.kind !== second.kind) return section.mixed
  return first.kind === 'presentation' ? section.presentation : section.title
}
export function orionTitle(state) {
  return state.operation ? operations.get(state.operation).name : state.focused ? state.selected : 'Class hierarchy'
}
export function orionArticle(state,lastOperation,previous=new Map()) {
  if (!state.focused) {
    const heading = esc(orionTitle(state))
    const details = state.operation ? operationDetails(state.operation,true) :
      `<div class="hero"><p class="lead">${state.layer==='proposed' ? 'Select a class to inspect its proposals, sources and evidence.' : 'Select a class to trace its prerequisites and explore its operations.'}</p>
       <p>Arrows lead from a superclass to a class that requires it.</p>
       ${state.layer==='proposed' ? '<details><summary>How proposed classes are named</summary><p>Names describe a capability without a Functor suffix. Zip starts each name in the pairing family. Shape ends each position bound. TotalLookup promises a value at every key. Indexable keeps its meaning from keys, where a missing key can fail.</p></details>' : ''}</div>
       <h2>Atlas operation</h2>
       <button class="tag" data-inspect="${esc(lastOperation)}">View providers of ${esc(operations.get(lastOperation).name)}</button>`
    return `<header class="classHead"><div class="nameRow"><h1>${heading}</h1></div></header>
      <div class="detailBody" tabindex="0" role="region" aria-label="${heading}">${details}</div>`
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
    return `<header class="classHead"><div class="nameRow"><h1>${esc(state.selected)}</h1></div></header>
      <div class="detailBody" tabindex="0" role="region" aria-label="Proposal for ${esc(state.selected)}">
      ${state.layer==='current' ? '<p>Only in the proposed hierarchy.</p><button class="tag" data-layer="proposed">Show proposal</button>' : ''}
      ${proposalDetails(state.selected,terms)}</div>`
  }
  const rows = sections.map(section => {
    const { key, render } = section
    const open = previous.get(key) ?? ['def', 'rel', 'example'].includes(key)
    const count = Array.isArray(d[key]) ? `<b>${d[key].length}</b>` : ''
    return `<details data-section="${key}"${open ? ' open' : ''}>
      <summary><h2>${sectionTitle(section, d)}${count}</h2></summary>
      <div id="sec-${key}" class="secBody">${render(d,state.layer==='proposed')}</div>
    </details>`
  })
  return `<header class="classHead">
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
}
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
export function showGap({from,to,head,missing,models,notCompared}) {
   return '<div class="contextGap">'+(models.length?'<strong>Confirmed separator</strong>':'')+
     '<pre>'+esc(from)+'\n'+esc(to)+'</pre><p>For <code>'+esc(head.join(' '))+
     '</code>'+(notCompared?' · Not compared ('+esc(notCompared)+')':
       ', the first context does not supply <code>'+esc(missing.join(', '))+'</code>.')+'</p>'+
     models.map(m=>'<p>'+esc(m.model)+' · '+esc(m.level)+' · '+esc(m.reason)+
       '</p><code>'+esc(m.id)+'</code>').join('')+'</div>'
 }

export function compareContexts(a,b) {
 const groups = [[a,b],[b,a]].map(([from,to])=>({from,to,rows:separators(from,to)}))
 const confirmed = groups.flatMap(g=>g.rows.filter(r=>r.models.length))
 const details = groups.flatMap(({from,to,rows})=>[false,true].map(skipped=>{
   const candidates = rows.filter(r=>!r.models.length && !!r.notCompared===skipped)
   if (!candidates.length) return ''
   return '<details '+(skipped?'data-skipped="1" ':'')+'data-gap-from="'+esc(from)+'" data-gap-to="'+esc(to)+'"><summary>'+esc(from)+(skipped?' / ':' without ')+esc(to)+' · '+
     (skipped?prose.count(candidates.length,'head')+' not compared':prose.count(candidates.length,'candidate'))+'</summary></details>'
 })).join('')
 if (!confirmed.length && !details) return ''
 return '<section class="contextGaps"><h2>Instance contexts</h2>'+confirmed.map(showGap).join('')+
   '<p>Names are aligned across each shared head. Only declared superclasses are followed. '+
   'Instance resolution and quantified constraints are out of scope. A gap needs a model to confirm it.</p>'+
   details+'</section>'
}

export function geminiArticle(a,b){
 const data=[entries[a],entries[b]]
 return '<div class="geminiInner"><div class="geminiTitle"><h1>Gemini</h1><button class="outline" id="goBack">'+icon('orion')+'Orion</button></div>'+
 '<div class="suggestions">'+contrasts.slice(1,6).map(([l,r])=>'<button data-pair="'+l+','+r+'" class="'+(a===l&&b===r?'on':'')+'">'+l+' <span>/</span> '+r+'</button>').join('')+'</div>'+
 '<div class="pickRow">'+pick(a,'a')+'<button class="iconBtn" id="swap" title="Swap sides" aria-label="Swap sides">'+icon('swap')+'</button>'+pick(b,'b')+'</div>'+
 '<div class="contrast">'+overview(a,b)+'</div>'+compareMethods(a,b)+compareContexts(a,b)+'<div class="cRow intro">'+data.map(d=>'<div class="col">'+crumb(d)+'<p class="lead">'+esc(d.description)+'</p></div>').join('')+'</div>'+
 sections.map(section => `<section class="cSection">
   <h2>${icon(section.icon)}${sectionTitle(section, ...data)}</h2>
   <div class="cRow">${data.map(d => `<div class="col">${section.render(d)}</div>`).join('')}</div>
 </section>`).join('')+
 '</div>';
}

export function branchMenu(groups) {
    return '<button data-branch="">Fit all</button>'+[...groups].map(([name,{signatures}])=>
      '<div><button data-branch="'+esc(name)+'">'+esc(name)+'</button>'+
      '<details><summary aria-label="Signatures in '+esc(name)+'">'+prose.count(signatures.length,'type')+'</summary>'+
      signatures.map(b=>'<p><code>'+esc(b.signature)+'</code><br>'+b.methods.map(esc).join(' · ')+'</p>').join('')+
      '</details></div>').join('')
}

export function guideArticle(){
 return '<div class="modalTop">'+icon('book')+'<h2>Reading Orion</h2><button data-close class="iconBtn" aria-label="Close guide">'+icon('close')+'</button></div>'+
 '<div class="modalBody"><p><b>Solid arrows</b> point from a declared Haskell superclass to the class that requires it. Select a node to trace every prerequisite. Choose Clear focus, click the background or press Esc to see the whole page. Inspect reopens the last operation and highlights its providers.</p>'+
 '<p><b>Dashed arrows</b> show conceptual extensions. For example, compatible bind can be extended with pure, but Bind is not a superclass of Monad. Analogies appear in Relationships. The atlas lists the classes that provide each operation and unit.</p>'+
 '<h3>Proposed hierarchy</h3><p>Switch layers without moving the classes. Choose a class to inspect each arrow and its previous level. Dimmed, struck-through names are proposed removals. Optics arrows mean “works as”.</p>'+
 '<p>Short dashes mark proposals. Longer dashes mark shared operation types, alternating dashes mark mapped laws, and heavy lines mark support for a named interpretation. An example can disprove agreement in another model.</p>'+
 '<h3>Frontier</h3><p>Travel upwards from carriers to parallels. Select the lift or the star path to jump. A Reproduces badge links to a source that already states the result. Related work covers part of it. A checked result applies to the displayed inputs. Open a finding’s level number to share it. Errata pairs the readings with their corrections, and Bifrost places open questions beside the milestones they await.</p>'+
 '<h3>Operation slices</h3><p>Open the dropdown showing the current slice to switch slices. A solid underline on the cube marks a supplied operation. A dotted underline marks a unit alone. Select an operation to highlight its providers in Orion. Matching types can have different implementations.</p>'+
 '<h3>Pages and libraries</h3><p>Pages group classes by the kind of their parameter. Branches frame operation families, including inherited methods. Highlighted labels are members. Outlines mark their prerequisites. Use Libraries to filter the Haskell hierarchy by package. Faint dashed outlines mark filtered classes. A selected path keeps its prerequisites visible across packages.</p>'+
 '<h3>Equivalent presentations</h3><p>Switch presentations in the details panel. A ≃ label marks a presentation sharing its class’s position. The arrows always refer to the named class. Search and Gemini include both forms and classes.</p>'+
 '<h3>Controls</h3><p>Drag to pan, scroll or pinch to zoom. Select the zoom percentage to return to the selected class. Press <kbd>0</kbd> to fit, <kbd>/</kbd> to search or <kbd>Esc</kbd> to close a panel. Share the URL to include your selection and filters.</p>'+
 '<h3>Sources and notation</h3><p>Each module name opens its own Haddock documentation. Definitions show one minimal implementation path with alternatives below it. Presentations are derived interfaces. Laws include defining equations and coherence checks, with equality understood extensionally. Examples show expected results in GHCi.</p>'+
 '<div class="sources">'+Object.values(sourceRoots).map(v=>'<a target="_blank" rel="noopener noreferrer" href="https://hackage-content.haskell.org/package/'+v+'">'+v+icon('external')+'</a>').join('')+papers.map(p=>'<a target="_blank" rel="noopener noreferrer" href="'+esc(p.url)+'">'+esc(p.title)+icon('external')+'</a>').join('')+'</div></div>';
}
