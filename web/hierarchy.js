import { catalogue, classParents, operations, pinLink } from './data.js'
import { prose, trialDomain, codeBlock, esc, domainDetails, referenceText } from './markup.js'
import guide from './guide.json' with { type: 'json' }

const { hierarchy, lawBook } = catalogue
export const hasLayers = !!hierarchy
export const renames = new Map(hierarchy.evidence.renames)
export const bases = hierarchy.projection.operationSlots
export const candidates = new Map()
export const retired = new Set()
const adjunctions = new Map(), familySources = new Map()
const claims = new Map(), rationales = new Map(), optics = []
export const proposalClaims = () => claims.values()
const edgeKey = (a,b) => 'edge/' + a + '/' + b
export const supportLabels = {Stated:'Stated', Proposed:'Proposed', ByType:'By type', ByLaws:'By laws', Supported:'Supported', Checked:'Checked', Proved:'Proved'}
export const levelChange = ([now,old]) =>
  old === null ? 'New · '+supportLabels[now] : old === now ? supportLabels[now] : supportLabels[old]+' → '+supportLabels[now]

const hasFailure = assessment => assessment[3]?.some(([,,finding])=>finding==='Falsified')
const rules = {
  ModelScope:'Previously a passing model raised the whole proposal. Checks now apply only to their named models.',
  BindingViolation:'The previous release already recorded this law violation. A mapping now loses support when a required law fails.'
}
const changedRule = key => rules[hierarchy.projection.ruleChanges?.[key]]
const proposalLabel = (key,assessment) => levelChange(assessment) +
  (changedRule(key) ? ' · Rule change' : '') +
  (hasFailure(assessment) ? (' · Refuted') : '')

const proposedOn = new Map()
function read(passages, publication) {
  for (const row of passages) {
    const [q,ids,site] = Array.isArray(row) ? row : []
    const statements = row.conclusions ?? ids.map(i => lawBook.claims[i])
    for (const disposition of statements) {
      if (disposition.kind !== 'proposes') continue
      const {kind,contents:[a,b,c,d]} = disposition.contents
      const text = row.rationale ?? lawBook.quotations[q]
      function link(key,ids,title,extra={}) {
        const assessment = hierarchy.projection.assessments[key]
        if (!assessment) return // unchanged GHC prerequisite
        if (!claims.has(key)) claims.set(key,{ids,title,assessment,sources:[],key})
        const [credit,url] = site ? pinLink(site.via ?? publication.pin,undefined,site.firstLine,text) : []
        claims.get(key).sources.push({text,dated:row.date,publication:url ? {...publication,url,title:credit} : publication,...extra})
      }
      const parent = (from,to) => link(edgeKey(from,to),[from,to],from+' → '+to)
      switch (kind) {
        case 'introduce':
          proposedOn.set(a,row)
          candidates.set(a,{alias:b,kind:Object.hasOwn(bases,a)?'Operation slot':'Proposed class'})
          link((Object.hasOwn(bases,a)?'slot/':'class/')+a,[a],a)
          break
        case 'operationSlot': link('slot/'+a,[a],a); break
        case 'pairFamily':
          for(const target of [c,d]) parent(a,target)
          break
        case 'slotFamily': familySources.set(a,text); break
        case 'adjoints':
          for (const id of [a,b]) adjunctions.set(id,{left:a,right:b,text})
          break
        case 'fillSlot': {
          if (a===b) familySources.set(b,text)
          const {equations,parents} = catalogue.slots.get(a)
          if (equations.length) {
            rationales.set(a,text)
            for (const p of parents) parent(p,a)
          } else {
            retired.add(a)
            link('retire/'+a,[a],'Remove '+a,{replacements:parents})
          }
          break
        }
        case 'parentsOf':
          rationales.set(a,text)
          for (const p of b) parent(p,a)
          break
        case 'requireParent': parent(a,b); break
        case 'withdraw': link('withdraw/'+a+'/'+b,[a,b],'Withdraw '+a+' → '+b); break
        case 'retire':
          retired.add(a)
          link('retire/'+a,[a],'Remove '+a,{replacements:b})
          break
        case 'restate': link('restate/'+a+'/'+b,[a,b],a+' restates '+b); break
        case 'mapsLaw': {
          const ids = [b,c].map(ref=>ref.lawOwner.class)
          link(a,ids,ids.join(' → '),{mapping:[b,c]})
          break
        }
        case 'worksAs': {
          const key = 'optics/'+a+'/'+b
          for (const id of [a,b]) candidates.set(id,{alias:id,kind:'Optic'})
          link(key,[a,b],a+' works as '+b,{requires:[c,d]})
          optics.push({from:a,to:b,key,kind:'optics'})
          break
        }
      }
    }
  }
}
if (hasLayers) {
  read(lawBook.statements)
  for (const work of lawBook.works)
    for (const [at,ps] of work.entries) read(ps,{...work.citation,pin:work.pin,at:at.contents})
  for (const [pkg,mod] of lawBook.modules) {
    const pin = {kind:'moduleSource',contents:[pkg,catalogue.packages[pkg],mod.name]}
    const citation = {pin,title:pkg+' · '+mod.name,url:'https://hackage-content.haskell.org/package/'+pkg+'-'+catalogue.packages[pkg]+'/docs/'+mod.name.replaceAll('.','-')+'.html'}
    read(mod.header,citation)
    for (const [,ps] of [...mod.sections,...mod.functions,...mod.instances ?? []]) if(ps) read(ps,citation)
    for (const cls of mod.classes) {
      read(cls.doc,citation)
      for (const [,ps] of cls.methods) read(ps,citation)
    }
  }
  for (const key of Object.keys(hierarchy.projection.assessments))
    if (!claims.has(key)) throw Error('Missing proposal source '+key)
}

const projection = hierarchy?.projection
const omitted = (arcs,e) => arcs?.some(([from,to,args]) => from === e.superclass && to === e.subclass &&
    args.length === e.arguments.length && args.every((v,i)=>v===e.arguments[i]))
export const current = classParents.filter(e => !omitted(projection?.redundantCurrent,e))
const changes = [
  ...(projection?.added ?? []).map(([from,to]) => ({from,to,key:edgeKey(from,to),kind:'proposal'})),
  ...projection.slotEdges.map(([from,to])=>({from,to,key:edgeKey(from,to),kind:'slot'})),
  ...optics,
].map(e => {
  const {assessment,sources} = claims.get(e.key)
  return {...e,level:assessment[0],change:proposalLabel(e.key,assessment),reason:sources[0].text}
})
export const proposed = [
  ...current.filter(e => !omitted(projection?.suppressed,e)).map(e =>
    ({from:e.superclass,to:e.subclass,kind:'superclass',reason:e.constraint})),
  ...changes,
]
export const proposalsFor = id => [...claims.values()].filter(c => c.ids.includes(id))
const button = id => `<button class="tag" data-go="${esc(id)}">${esc(id)}</button>`
const link = (url,title) => `<a href="${esc(url)}" target="_blank" rel="noopener noreferrer">${esc(title)}</a>`

function opticsExample(id) {
  if (id !== 'Phantom' || !guide.snippets[id]) return ''
  const imports = '{-# LANGUAGE RankNTypes #-}\nimport Data.Foldable (traverse_)\nimport Data.Functor.Contravariant (Contravariant(contramap))'
  const lens = link('https://hackage.haskell.org/package/lens/docs/Control-Lens-Type.html','lens')
  return '<h3>Getter and Fold in '+lens+'</h3>' +
    '<p>A Getter visits one focus. Its callback returns <code>f a</code>. ' +
    'With both Functor and Contravariant, <code>phantom</code> can return the same effect as <code>f s</code>.</p>' +
    '<p>A Fold visits zero or more focuses. Applicative includes Functor and lets <code>traverse_</code> combine the effects, even for an empty collection.</p>' +
    codeBlock(guide.snippets[id],'Getter and Fold',imports)
}

function modelDetails(heads,tests) {
  if (!heads) return tests.map(({scope,ok,result,domain,model})=>'<p><strong>'+
    (result ?? (ok?'Sampled':'Counterexample'))+'</strong> · '+esc([model,scope,domain].filter(Boolean).join(' · '))+'</p>').join('')
  return heads.map(([head,level,finding,role])=>{
    const rows = tests.filter(t=>JSON.stringify(t.head)===JSON.stringify(head))
    const label = {Passed:supportLabels[level],Falsified:role?'Refuted':'Counterexample',SampleOnly:'Sampled',Vacuous:'Vacuous'}[finding]
    return '<div class="modelResult" data-finding="'+esc(finding)+'"><p><code>'+esc(rows[0].model)+
      '</code> · '+(role ? role+' · ' : '')+'<strong>'+esc(label)+'</strong></p>' +
      (role ? '<p>'+esc(role==='Contrast' ? 'Expected a difference' : 'Expected agreement')+
        (finding==='Vacuous'?' · no distinct inputs':finding==='Passed'?' · supports the proposal':finding==='Falsified'?' · refutes the proposal':' · sample only')+'</p>' : '') +
      rows.map(t=>'<p>'+(rows.length>1?esc(t.result)+' · ':'')+referenceText(t.scope)+'</p><small>Domain · '+esc(t.domain)+'</small>'+domainDetails(t.axes)).join('')+'</div>'
  }).join('')
}

export function adjunctionDetails(id) {
  if (!adjunctions.has(id)) return ''
  const {left,right,text} = adjunctions.get(id)
  return '<section class="adjunction"><h3>Product and reader</h3><div>'+button(left)+
    ' ⊣ '+button(right)+'</div><p>'+esc(text)+'</p>'+
    '<details><summary>Currying both ways</summary>'+codeBlock(guide.snippets.Adjoints,'Product and reader','')+'</details></section>'
}

function slotDetails(id) {
  const slot = catalogue.slots?.get(id)
  if (!slot) return ''
  const {owner,signature,operation,equations,parents} = slot
  const siblings = [...catalogue.slots].filter(([k,s])=>k!==id && s.owner===owner)
  const equationsText = equations.length ? equations.map(law=>
    '<div class="law"><h4>'+esc(law.name)+'</h4><pre>'+esc(law.equation)+'</pre></div>').join('') :
    '<p>No compatibility equations. The two constraints stand independently.</p>'+parents.map(button).join(' + ')
  const trials = [...slot.results].map(([carrier,{result,scope,domain}])=>
    '<li><code>'+esc(carrier)+'</code> · <strong>'+esc(result==='Counterexample'?'Fails':result)+'</strong>'+
    '<small>'+esc(domain)+'</small>'+domainDetails(scope.axes)+'</li>')
  const example = guide.snippets[id]
  const code = example && candidates.has(id) ? '<details><summary>Traversal in Haskell</summary>'+
    codeBlock(example,id,'{-# LANGUAGE RankNTypes #-}'+(id==='AffineShape'?'\n'+guide.snippets.SingletonShape:''))+'</details>' : ''
  return '<section class="slotLaws"><h3>Operation slot</h3><pre>'+esc(signature)+'</pre>'+
    (operation?'<pre>'+esc(operation)+'</pre>':'')+equationsText+code+
    (trials.length?'<h4>Compatibility on the tested domains</h4><ul class="slotTrials">'+trials.join('')+'</ul>':'')+
    (siblings.length?'<p>Same laws · '+siblings.map(([k])=>button(k)).join(' ')+'</p>':'')+
    (id!==owner ? '<small>'+referenceText(familySources.get(owner))+'</small>':'')+'</section>'
}

export function proposalDetails(id,article) {
  const {previous} = hierarchy.evidence
  const observations = catalogue.proposalCases
  const rows = proposalsFor(id)
  const ownLaws = catalogue.lawSets.find(s=>s.id===id)?.conditions ?? []
  const incoming = proposed.filter(e=>e.to===id && e.kind!=='optics')
  const parents = incoming.filter(e=>e.kind!=='slot').map(e=>button(e.from))
  const slots = incoming.filter(e=>e.kind==='slot').map(e=>button(e.from))
  const family = catalogue.atlas.parallel.slots[id]
  const bag = family && catalogue.atlas.parallel.bags.find(b=>b.members.includes(family.prototype)&&!b.adapters[family.prototype])
  const meet = projection.conjunctions[id]
  const join = projection.pairFamilies[id]
  const term = ({lawOwner:o,lawName:n}) =>
    (o.class ? catalogue.concepts[o.class].laws : catalogue.lawSets.find(s=>s.id===o.set).conditions).find(l=>l.name===n).equation
  const variants = family ? [family,...family.refines.map(k=>catalogue.atlas.parallel.slots[k])] : []
  const trials = family ? [...Map.groupBy(variants.flatMap(s=>s.trials),t=>t.methods.join(' · '))].map(([name,ts])=>
    '<details><summary>'+esc(name)+'</summary>'+[...Map.groupBy(ts,t=>term(t.law))].map(([eq,rows])=>
      '<pre>'+esc(eq)+'</pre>'+rows.map(t=>'<p>'+esc(trialDomain(t.domain))+'</p><small>'+
        esc(t.failure?t.difference+' · '+t.failure:t.scope+' · '+prose.count(t.cases,'case'))+'</small>').join('')).join('')+'</details>').join('')+
    family.agreements.map(t=>'<p>'+esc(t.carrier+' · '+prose.count(t.counts[1],'comparison','agree',t.counts[0])+' · '+t.domain)+'</p>').join('') : ''
  const source = ({text,dated,publication,replacements,requires,mapping}) => {
    const url = publication?.url
    const credit = publication ? link(url,publication.title+(publication.at?' · '+publication.at:'')) : 'Functorium'
    const pair = mapping?.map(ref=>esc(ref.lawOwner.class+' · '+ref.lawName)).join(' ↔ ')
    return `<p>${referenceText(text)}</p>
      ${pair ? '<p>'+pair+'</p>' : ''}
      ${replacements ? '<p>Replace with '+replacements.map(button).join(' + ')+'</p>' : ''}
      ${requires ? '<p>Depends on '+requires.map(button).join(' → ')+'</p>' : ''}
      <small>${credit}${dated?' · '+esc(dated):''}</small>`
  }
  const detail = ({title,assessment,key,ids,sources}) => {
    const indirect = key.startsWith('edge/') && !changes.some(e=>e.key===key)
    const tests = observations.filter(t=>t.key===key)
    const terms = new Set(tests.flatMap(t=>t.law?.lawOwner.class ?
      catalogue.concepts[t.law.lawOwner.class].laws.filter(l=>l.name===t.law.lawName).map(l=>l.equation) : []))
    const derived = key.startsWith('class/')
    const ops = assessment[2].map(k=>{
      const op = operations.get(k)
      return derived ? '<button class="tag" data-operation="'+esc(k)+'">'+esc(op.name+' :: '+op.signature)+'</button>' : esc(op.name)
    })
    const other = ids.find(k=>k!==id)
    return `<details class="proposal"${ids.length===1 || tests.length || hasFailure(assessment) || key.startsWith('optics/') || key.startsWith('withdraw/') ? ' open' : ''}>
      <summary><span>${esc(title)}${indirect?' · inherited':''}</span><small>${projection.changes?.[key]?.tag==='Renamed' ? 'Renamed · ' : ''}${proposalLabel(key,assessment)}</small></summary>
      <div class="secBody">${changedRule(key)?'<p>Rule change · '+changedRule(key)+'</p>':''}
        ${sources.map(source).join('')}
        ${ops.length ? '<p>'+(derived ? 'Derived operation · ' : 'Shared operations · ')+ops.join(', ')+'</p>' : ''}
        ${[...terms].map(eq=>'<pre>'+esc(eq)+'</pre>').join('')}
        ${modelDetails(assessment[3],tests)}
        ${other ? button(other) : ''}
      </div></details>`
  }
  const rationale = rationales.get(id)
  const alias = candidates.get(id)?.alias
  const dropped = Object.entries(projection.changes ?? {}).filter(([,v])=>v.tag==='Dropped')
  const removed = dropped.map(([k])=>esc(k.split('/').slice(1).join(' → ')+' · '+previous.levels[k]))
  const introduction = proposedOn.get(id)
  const repo = 'https://github.com/bumbleblym/functorium/'
  function provenance({basis:{kind,contents},date}) {
    return kind==='firstCommit'
      ? 'First recorded '+esc(date)+' · '+link(repo+'commit/'+contents,contents.slice(0,7))
      : 'Proposed by '+esc(date)+' · '+link(repo+'blob/main/REFERENCES.md#personal-notes','Personal notes')
  }
  return `<section class="proposalList">${introduction?`<small>${provenance(introduction)}</small>`:''}
    <h2>${esc(candidates.get(id)?.kind ?? 'Proposed hierarchy')}</h2>
    ${alias && alias!==id ? '<p>Working name · '+esc(alias)+'</p>' : ''}
    ${slots.length?`<p>${family?'Slot prerequisites':'Operation slots'}</p><div class="proposalParents">${slots.join('')}</div>`:''}
    ${family?`<p>${esc(bases[id])} · A carrier can fill this slot more than once.</p>
      <p>${esc(family.variance)} · ${esc(id)}</p><pre>${esc(bag.display[family.prototype])}</pre><div class="tags">${family.fillers.map(k=>{
        const m=catalogue.atlas.parallel.members[k]
        return '<button class="tag" data-go="'+esc(m.class)+'">'+esc(k+(m.count?' · '+m.count:''))+'</button>'
      }).join('')}</div>`:''}
    ${variants.slice(1).map(v=>`<p>Refines ${esc(v.variance)}-${esc(v.base)}</p><div class="tags">${v.fillers.map(k=>
      '<button class="tag" data-go="'+esc(catalogue.atlas.parallel.members[k].class)+'">'+esc(k)+'</button>').join('')}</div>
      <small>Functor trials here require a separate Functor dictionary on the tested carrier.</small>`).join('')}
    ${parents.length ? '<p>Direct parents</p><div class="proposalParents">'+parents.join('')+'</div>' : ''}
    ${ownLaws.length && guide.snippets[id] && !catalogue.slots.has(id) ? codeBlock(guide.snippets[id],id,'') : ''}
    ${article || ownLaws.map(l=>'<div class="law"><h4>'+esc(l.name)+'</h4><pre>'+esc(l.equation)+'</pre></div>').join('')}
    ${trials}
    ${meet?'<h3>Conjunction</h3><p>'+meet.map(x=>button(x)).join(' ∧ ')+'</p>':''}
    ${join?'<h3>Common pairing laws</h3><p>Join of '+button(join[1])+' and '+button(join[2])+'</p>':''}
    ${slotDetails(id)}
    ${adjunctionDetails(id)}
    ${rows.map(detail).join('')}
    ${opticsExample(id)}
    ${rationale && !alias && !rows.some(r=>r.sources.some(s=>s.text===rationale)) ? '<p>'+referenceText(rationale)+'</p>' : ''}
    ${!rows.length && !rationale && !adjunctions.has(id) ? '<p>No change proposed for this class.</p>' : ''}
    ${removed.length ? '<details><summary>Dropped since the pinned release</summary><p>'+removed.join('<br>')+'</p></details>' : ''}
    <small>Package set ${link("https://github.com/NixOS/nixpkgs/tree/"+catalogue.nixpkgs,"nixpkgs "+catalogue.nixpkgs.slice(0,7))}. Compared with ${link('https://github.com/bumbleblym/functorium/tree/'+previous.revision,previous.revision.slice(0,7))}. Checks apply to the named model.</small>
  </section>`
}
