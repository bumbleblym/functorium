import { catalogue, classParents, operations, pinLink } from './data.js'
import { prose, numerals, sentence, list, trialDomain, codeBlock, esc, testDomain, domainDetails, referenceText } from './markup.js'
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
  old === null ? 'New — '+supportLabels[now] : old === now ? supportLabels[now] : supportLabels[old]+' → '+supportLabels[now]

const hasFailure = assessment => assessment[3]?.some(([,,finding])=>finding==='Falsified')
const rules = {
  ModelScope:'Previously a passing model raised the whole proposal. Checks now apply only to their named models.',
  BindingViolation:'The previous release already recorded this law violation. A mapping now loses support when a required law fails.'
}
const changedRule = key => rules[hierarchy.projection.ruleChanges?.[key]]
const proposalLabel = (key,assessment) => levelChange(assessment) +
  (changedRule(key) ? '. Rule change' : '') +
  (hasFailure(assessment) ? ('. Refuted') : '')

const proposedOn = new Map()
function read(passages, publication) {
  for (const row of passages) {
    const [q,ids,site,sourceRef] = Array.isArray(row) ? row : []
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
        claims.get(key).sources.push({sourceRef:row.sourceRef ?? sourceRef,text,dated:row.date,publication:url ? {...publication,url,title:credit} : publication,...extra})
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

const promises = {
  ComonadZip:'would pair positions compatibly with extraction and duplication',
  ZipRetract:'would recover both inputs of equal shape',
  ZipAssociative:'would also require associativity of zipping',
  ZipIsomorphism:'would let you reverse zipping in both directions',
  Traversal1:'visits at least 1 position',
  Traversal:'can visit any number of positions',
  Fold1:'reads at least 1 position',
  Fold:'can read any number of positions',
  'Bind × Apply':'would make flattening preserve application',
  'Bind × Zip':'would make flattening preserve a separate zip',
  Crosswalk1:'would align effects without needing an empty result',
  Branch:'would distribute application over a choice of functions',
  Fallback:'would keep an initial pure success',
  Union:'would keep keys present on either side',
  AffineShape:'would allow at most 1 position',
  SingletonShape:'would require exactly 1 position',
  Phantom:'would ignore its type parameter',
  TotalLookup:'would return a value for every key',
  Band:'would require associativity and idempotence of choice',
  Regular:'would require regularity of choice',
  RegularBand:'would require both idempotence and regularity',
  LeftSidedBand:'would let you drop a later repeated choice',
  ZipPair:'would pair each value with itself on identical inputs',
  Sum:'would choose between alternatives',
  IdempotentSum:'would require idempotence of choice',
  UnitalSum:'would add an empty choice',
  UnitalIdempotentSum:'would add a unit to idempotent choice',
  UnitalBand:'would require associativity, idempotence and a unit for choice',
  Product:'would pair results without choosing how to combine effects',
  BindPair:'would make flattening preserve a pairing',
  ComonadPair:'would keep pairing compatible with extraction and duplication',
  One:'would put a value into a context',
  Zero:'would supply an empty choice',
}
export const proposalClaim = id => promises[id] ?? 'would add a requirement to the hierarchy'

function opticsExample(id) {
  if (id !== 'Phantom' || !guide.snippets[id]) return ''
  const imports = '{-# LANGUAGE RankNTypes #-}\nimport Data.Foldable (traverse_)\nimport Data.Functor.Contravariant (Contravariant(contramap))'
  const lens = link('https://hackage.haskell.org/package/lens/docs/Control-Lens-Type.html','lens')
  return '<h3>A Getter visits 1 value and a Fold can visit many</h3>' +
    '<p>A Getter visits 1 focus. Its callback returns <code>f a</code>. ' +
    'With both Functor and Contravariant, <code>phantom</code> can return the same effect as <code>f s</code>.</p>' +
    '<p>A Fold visits 0 or more focuses. Applicative includes Functor and lets <code>traverse_</code> combine the effects, even for an empty collection.</p>' +
    codeBlock(guide.snippets[id],'Getter and Fold',imports)+'<small>The types come from '+lens+'.</small>'
}

const supportMeaning = {
  Stated:'The source states the relationship.',
  Proposed:'The relationship is a proposal.',
  ByType:'The operation types match. Their implementations may still disagree.',
  ByLaws:'The relationship connects equations for the 2 operations. Each test applies only to the model it names.',
  Supported:'The named interpretation supports this relationship.',
  Checked:'The check covers the displayed inputs.',
  Proved:'A proof establishes the claim under its assumptions.',
}
function explanation(text) {
  const wording = text.replace('a point.', 'a way to insert a new value.')
    .replace('the first success or the last error','the first Right value or the last error')
    .replace('First success has this property. Last success replaces', 'Taking the first available value has this property. Taking the last available value replaces')
    .replace('constant at c = f ().', 'constant at the type obtained by applying it to the unit type.')
  return referenceText(numerals(sentence(wording)))
}
export function modelLabel(name) {
  if(name==='First success')return 'first available value'
  if(name==='Last success')return 'last available value'
  const [carrier,...methods] = name.split(' · ')
  return methods.length ? carrier+' ('+list(methods)+')' : carrier
}
const modelNames = {
  'First success':'This choice keeps the first alternative that returns a value.',
  'Last success':'This choice keeps the final alternative that returns a value.',
  Span:'Span keeps the first left endpoint and the last right endpoint.',
  NOR:'NOR negates the disjunction of 2 Boolean tags and keeps the first payload.',
  Capped:'Capped concatenates nonempty lists and keeps the first 2 entries.',
  Cyclic:'Cyclic chooses the winner in rock-paper-scissors and breaks ties to the left.',
  'Optional cyclic':'Optional cyclic adds an empty choice to rock-paper-scissors.',
  'Annihilating Maybe':'Annihilating Maybe keeps the first value only when both are present.',
  Exclusive:'Exclusive discards 2 successes and keeps a single success.',
}
function modelDetails(heads,tests) {
  if (!heads) return tests.map(({scope,ok,result,domain,code,model})=>'<p>The result for <code>'+
    esc(modelLabel(model))+'</code> is <strong>'+esc(result ?? (ok?'Sampled':'Counterexample'))+'</strong>. '+
    explanation(scope)+'</p>'+testDomain(domain,code)).join('')
  return heads.map(([head,level,finding,role])=>{
    const rows = tests.filter(t=>JSON.stringify(t.head)===JSON.stringify(head))
    const {model} = rows[0]
    const label = {Passed:supportLabels[level],Falsified:role?'Refuted':'Counterexample',SampleOnly:'Sampled',Vacuous:'Vacuous'}[finding]
    const name = role==='Contrast' ? 'Contrast' : 'Witness'
    const prediction = role==='Contrast' ? 'a difference' : 'agreement'
    const result = {
      Vacuous:'The test has no distinct inputs.',
      Passed:'The result supports the proposal for this model.',
      Falsified:'The result contradicts the proposal for this model.',
      SampleOnly:'The result covers only the sample.',
    }[finding]
    return '<div class="modelResult" data-finding="'+esc(finding)+'"><p>The verdict is <strong>'+esc(label)+'</strong> for <code>'+esc(modelLabel(model))+'</code>.</p>' +
      (modelNames[model]?'<p>'+modelNames[model]+'</p>':'')+
      (role ? '<p>'+name+' tests look for '+prediction+'. '+result+'</p>' : '')+
      rows.map(t=>{
        const scope = t.law ? 'The test uses the “'+esc(t.scope.replaceAll(' · ',' — '))+'” law.' : explanation(t.scope)
        return '<p>'+scope+'</p>'+(rows.length>1?'<p>The result was “'+esc(t.result)+'”.</p>':'')+
          testDomain(t.domain,t.code)+domainDetails(t.axes)
      }).join('')+'</div>'
  }).join('')
}

export function adjunctionDetails(id) {
  if (!adjunctions.has(id)) return ''
  const {left,right} = adjunctions.get(id)
  return '<section class="adjunction"><h3>Product and reader are adjoint</h3><div>'+button(left)+
    ' ⊣ '+button(right)+'</div><p>A function that accepts a pair can instead take its arguments separately. This reversible change is currying. Here the first argument is a fixed environment.</p>'+
    '<pre>S = f ()\nf a ≅ (S, a)\n(S, a) → b  ≅  a → (S → b)</pre>'+
    '<details><summary>Currying both ways</summary>'+codeBlock(guide.snippets.Adjoints,'Product and reader','')+'</details></section>'
}

function slotDetails(id) {
  const slot = catalogue.slots?.get(id)
  if (!slot) return ''
  const {owner,signature,operation,equations,parents} = slot
  const siblings = [...catalogue.slots].filter(([k,s])=>k!==id && s.owner===owner)
  const equationsText = equations.length ? equations.map(law=>
    '<div class="law"><h4>The operation must satisfy “'+esc(law.name)+'”</h4><pre>'+esc(law.equation)+'</pre></div>').join('') :
    '<p>No compatibility equations connect these 2 requirements.</p>'+parents.map(button).join(' + ')
  const trials = [...slot.results].map(([carrier,{result,scope,domain}])=>
    '<li>The result for <code>'+esc(modelLabel(carrier))+'</code> is <strong>'+esc(result)+'</strong>.'+
    testDomain(domain)+domainDetails(scope.axes)+'</li>')
  const example = guide.snippets[id]
  const code = example && candidates.has(id) ? '<details><summary>Traversal in Haskell</summary>'+
    codeBlock(example,id,'{-# LANGUAGE RankNTypes #-}'+(id==='AffineShape'?'\n'+guide.snippets.SingletonShape:''))+'</details>' : ''
  return '<section class="slotLaws"><h3>The laws depend on the operation chosen</h3>'+
    '<p>A slot is a place for an operation in a law. For instance, you can pair lists position by position or take every combination.</p>'+
    (id==='AffineShape'?'<p>Here point inserts a value into a context, as pure does in Maybe.</p>':'')+'<pre>'+esc(signature)+'</pre>'+
    (operation?operation.startsWith('Use ')?'<p>'+esc(operation)+'</p>':'<pre>'+esc(operation)+'</pre>':'')+equationsText+code+
    (trials.length?'<h4>Compatibility on the tested domains</h4><ul class="slotTrials">'+trials.join('')+'</ul>':'')+
    (siblings.length?'<p>The same laws apply to '+list(siblings.map(([k])=>button(k)))+'.</p>':'')+
    (id!==owner ? '<small>'+explanation(familySources.get(owner))+'</small>':'')+'</section>'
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
  const trials = family ? [...Map.groupBy(variants.flatMap(s=>s.trials),t=>list(t.methods))].map(([name,ts])=>
    '<details><summary>Checks for '+esc(name)+'</summary>'+[...Map.groupBy(ts,t=>term(t.law))].map(([eq,rows])=>
      '<pre>'+esc(eq)+'</pre>'+rows.map(t=>'<p>'+esc(trialDomain(t.domain))+'</p>'+
        (t.failure?'<small>The results differ in '+esc(t.difference)+'.</small><pre>'+esc(t.failure)+'</pre>':
          '<small>The '+(t.scope==='Prefix'?'output prefixes':'results')+' agree in '+prose.count(t.cases,'case')+'.</small>')).join('')).join('')+'</details>').join('')+
    family.agreements.map(t=>'<p>For <code>'+esc(t.carrier)+'</code>, '+prose.count(t.counts[1],'comparison','agree',t.counts[0])+
      '.</p>'+testDomain(t.domain)).join('') : ''
  function source({text,dated,publication,replacements,requires,mapping}) {
    const location = publication?.at
    const title = publication?.title.replaceAll(' · ', ', ')
    const credit = publication ? link(publication.url,title+(location && !title.endsWith(location)?', '+location:'')) : 'Functorium'
    const pair = mapping?.map(ref=>esc(ref.lawOwner.class+'’s “'+ref.lawName+'” law'))
    const snippet = text.match(/\b(?:zip|choose) :: .*? -> f (?:\(a, b\)|a)(?= needs| combines)/)?.[0]
    const body = publication ? '<pre>'+esc(text)+'</pre>' :
      '<p>'+explanation(snippet ? text.replace(snippet,snippet.split(' ')[0]) : text)+'</p>'+
      (snippet ? '<pre>'+esc(snippet)+'</pre>':'')
    return body +
      (pair ? '<p>'+pair[0]+' corresponds to '+pair[1]+'.</p>' : '') +
      (replacements ? '<p>The proposal replaces this requirement with '+list(replacements.map(button))+'.</p>' : '') +
      (requires ? '<p>This depends on '+requires.map(button).join(' implying ')+'.</p>' : '') +
      '<small>'+credit+(dated?' ('+esc(dated)+')':'')+'</small>'
  }
  function detail({title,assessment,key,ids,sources}) {
    const indirect = key.startsWith('edge/') && !changes.some(e=>e.key===key)
    const tests = observations.filter(t=>t.key===key)
    const terms = new Set(tests.filter(t=>t.law).map(t=>term(t.law)))
    const derived = key.startsWith('class/')
    const ops = assessment[2].map(k=>{
      const op = operations.get(k)
      return derived ? '<button class="tag" data-operation="'+esc(k)+'">'+esc(op.name+' :: '+op.signature)+'</button>' : '<code class="method">'+esc(op.name)+'</code>'
    })
    const other = ids.find(k=>k!==id)
    const [now,old]=assessment
    const inherited=indirect?' through another class':''
    const claim=key.startsWith('edge/') ? ids[1]+' would require '+ids[0]+inherited :
      key.startsWith('retire/') ? 'The proposal would remove '+ids[0] :
      ids.length===1 ? 'What '+ids[0]+' requires' : title
    const status = old===null ? 'New proposal. ' : old!==now ? 'Previously “'+supportLabels[old]+'”. ' : ''
    return `<details class="proposal"${ids.length===1 || tests.length || hasFailure(assessment) || key.startsWith('optics/') || key.startsWith('withdraw/') ? ' open' : ''}>
      <summary><span>${esc(claim)}</span><small>${projection.changes?.[key]?.tag==='Renamed' ? 'Renamed. ' : ''}${supportLabels[now]}${hasFailure(assessment)?' (refuted)':''}</small></summary>
      <div class="secBody"><p>${status}${supportMeaning[now]}</p>${changedRule(key)?'<p>Rule change. '+changedRule(key)+'</p>':''}
        ${ops.length ? derived ? '<p>The proposal derives the following operation.</p>'+ops.map(op=>'<pre>'+op+'</pre>').join('') :
          '<p>The 2 classes share '+list(ops)+'.</p>' : ''}
        ${[...terms].map(eq=>'<pre>'+esc(eq)+'</pre>').join('')}
        ${modelDetails(assessment[3],tests)}
        ${sources.map(source).join('')}
        ${other ? button(other) : ''}
      </div></details>`
  }
  const rationale = rationales.get(id)
  const alias = candidates.get(id)?.alias
  const dropped = Object.entries(projection.changes ?? {}).filter(([,v])=>v.tag==='Dropped')
  const removed = dropped.map(([k])=>esc(k.split('/').slice(1).join(' → ')+' — '+previous.levels[k]))
  const introduction = proposedOn.get(id)
  const repo = 'https://github.com/bumbleblym/functorium/'
  function provenance({basis:{kind,contents},date}) {
    return kind==='firstCommit'
      ? 'First recorded '+esc(date)+' in '+link(repo+'commit/'+contents,contents.slice(0,7))
      : 'Proposed by '+esc(date)+' according to '+link(repo+'blob/main/REFERENCES.md#personal-notes','Personal notes')
  }
  const gloss = {
    ZipRetract:'2 lists of equal length must come back unchanged after zipping and unzipping. The working name R stands for this recovery law.',
    ZipAssociative:'R means recovering both equal-length inputs after zipping. A adds associativity, so regrouping 3 lists keeps their elements in place.',
    ZipIsomorphism:'S requires zipping after unzipping to recover the original pairs. A requires associativity, so regrouping 3 lists keeps their elements in place.',
    One:'A point inserts a value into a context. For example, pure creates a singleton list.',
    Zero:'For lists, the empty list leaves either side of concatenation unchanged.',
    Regular:'Regularity lets you erase the middle of 3 identical choices, even with other choices in between.',
    RegularBand:'Idempotence means a choice between 2 copies gives the original. Regularity lets you erase the middle of 3 occurrences, even with other choices in between.',
    AffineShape:'Nothing has no positions, and Just has 1.',
    SingletonShape:'Identity holds 1 value. A pair with a fixed first component also has 1 position available for mapping.',
    Phantom:'Changing the parameter of Proxy leaves its value unchanged.',
    ComonadZip:'For a nonempty list, you can zip corresponding positions and read the head of the result.',
    Product:'2 lists can produce every pair or only the pairs at matching positions.',
    Sum:'For lists, concatenation makes results from either side available.',
  }
  const intro = candidates.has(id) ? null :
    rows.length ? 'The proposal changes the requirements around '+id : 'The proposal keeps '+id
  return `<section class="proposalList">
    ${intro ? '<h2>'+esc(intro)+'</h2>' : gloss[id] ? '<p class="lead">'+esc(gloss[id])+'</p>' : ''}
    ${alias && alias!==id ? '<p>The working name is “'+esc(numerals(alias))+'”.</p>' : ''}
    ${slots.length?`<p>The proposal requires these operations.</p><div class="proposalParents">${slots.join('')}</div>`:''}
    ${family?`<p>1 type can supply several implementations. For example, lists support both position-by-position pairing and every possible combination.</p>
      <p>The ${esc(family.variance.toLowerCase())} version supplies ${esc(bases[family.base].toLowerCase())}.</p><pre>${esc(bag.display[family.prototype])}</pre><div class="tags">${family.fillers.map(k=>{
        const m=catalogue.atlas.parallel.members[k]
        return '<button class="tag" data-go="'+esc(m.class)+'">'+esc(k+(m.count?' ('+m.count+')':''))+'</button>'
      }).join('')}</div>`:''}
    ${variants.slice(1).map(v=>`<p>This operation refines the ${esc(v.variance.toLowerCase())} version of ${esc(v.base)}.</p><div class="tags">${v.fillers.map(k=>
      '<button class="tag" data-go="'+esc(catalogue.atlas.parallel.members[k].class)+'">'+esc(k)+'</button>').join('')}</div>
      <small>These tests need a separate Functor instance for the type being checked.</small>`).join('')}
    ${parents.length ? '<p>The proposed hierarchy requires these classes directly.</p><div class="proposalParents">'+parents.join('')+'</div>' : ''}
    ${ownLaws.length && guide.snippets[id] && !catalogue.slots.has(id) ? codeBlock(guide.snippets[id],id,'') : ''}
    ${article || ownLaws.map(l=>'<div class="law"><h4>The proposal requires “'+esc(l.name)+'”</h4><pre>'+esc(l.equation)+'</pre></div>').join('')}
    ${trials}
    ${meet?'<h3>Both requirements apply</h3><p>'+meet.map(x=>button(x)).join(' ∧ ')+'</p>':''}
    ${join?'<h3>These classes share the pairing laws</h3><p>'+button(join[1])+' and '+button(join[2])+'</p>':''}
    ${slotDetails(id)}
    ${adjunctionDetails(id)}
    ${rows.map(detail).join('')}
    ${opticsExample(id)}
    ${rationale && !alias && !rows.some(r=>r.sources.some(s=>s.text===rationale)) ? '<p>'+explanation(rationale)+'</p>' : ''}
    ${!rows.length && !rationale && !adjunctions.has(id) ? '<p>Its current prerequisites still apply.</p>' : ''}
    ${removed.length ? '<details><summary>Dropped since the pinned release</summary><p>'+removed.join('<br>')+'</p></details>' : ''}
    ${introduction?`<small>${provenance(introduction)}</small>`:''}
    <small>Functorium uses ${link("https://github.com/NixOS/nixpkgs/tree/"+catalogue.nixpkgs,"nixpkgs "+catalogue.nixpkgs.slice(0,7))} and compares the proposal with ${link('https://github.com/bumbleblym/functorium/tree/'+previous.revision,previous.revision.slice(0,7))}. Checks apply to the named model.</small>
  </section>`
}
