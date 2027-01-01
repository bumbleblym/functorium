// Project the law index without mutating the wire data.
import { ownerId, carrierSources, modelSources, uniqueRefs } from './facts.js'
import { sourceViews } from './facts.js'
import { anchoredCatalogue } from "./identities.js"
export function projectCatalogue(data) {
  return projectViews(sourceViews(anchoredCatalogue(data)))
}

// The method scope and the hierarchy must start at the same direct parents.
// Keep roots in the index so a missing declaration is distinct from a root.
export function parentIndex(concepts, classParents) {
  const parents = new Map(Object.keys(concepts).map(id => [id, []]))
  for (const { subclass, superclass } of classParents) parents.get(subclass).push(superclass)
  return parents
}

export function projectViews(data) {

  const {symbols,blocks,contexts,quotations,claims:facts,modules,works,observations,articles} = data.lawBook

  const classes = new Map(data.relationships.filter(e => e.kind === 'equivalence')
    .map(e => [e.presentationId,e.classId]).concat(contexts))
  const concepts = Object.fromEntries(Object.values(data.concepts).map(c => [c.anchor,{...c}]))
  const lawSources = {}, lawCredits = {}, lawSets = []
  const unread = new Map(data.lawBook.pending)
  const docs = new Map(works.map(d => [d.documentId,d]))
  const scoped = new Map()
  const parents = parentIndex(concepts, data.atlas.superclasses.filter(e => e.classParent))
  const methods = id => {
    if (!scoped.has(id)) scoped.set(id, new Set([
      ...declarations.get(id),
      ...parents.get(id).flatMap(parent => [...methods(parent)]),
    ]))
    return scoped.get(id)
  }
  const declarations = new Map()
  const packages = new Map(Object.entries(data.packages).map(([name,version]) => [name,{name,version,modules:[]}]))
  const claims = new Map()
  const key = ref => JSON.stringify([ownerId(ref.lawOwner),ref.lawName])
  const assessment = new Map(data.lawAssessment?.map(([r,scope,bad,base,heads]) =>
    [key(r),{scope,bad,base,heads}]))
  const shapes = Map.groupBy(data.lawBook.shapeTrials,t=>key(t.law))
  const trials = new Map(data.lawBook.trials?.map(([r,heads]) => [key(r),heads]))
  const reports = (data.reports ?? []).map(({ref,head,status})=>({ref,head,status,sourceRefs:carrierSources(data.origins,ref,head)}))
  const reportsByLaw = Map.groupBy(reports,t=>key(t.ref))
  const byOwner = new Map()
  const byHead = new Map()
  function instanceName(owner,head,documented=false) {
    const id = classes.get(owner) ?? owner
    if (!byHead.has(id))
      byHead.set(id,new Map(concepts[id].instances.map(i=>[JSON.stringify(i.key),i.type])))
    const label = byHead.get(id).get(JSON.stringify(head))
    // A source can name a head for which this release has no dictionary.
    // Experiments and search results still require a declared instance.
    if (!label && documented) return head.join(' ')+' (no catalogued instance)'
    if (!label) throw Error('Unknown carrier '+id+' '+head)
    return label
  }
  const descriptions = {AllInstances:'Required',Desirable:'Ideal',Restricted:'Named',Refuted:'Refuted',Conjecture:'Conjecture',Qualified:'Qualified'}
  const judgements = new Map(), support = new Map(), ours = new Map(), notes = new Map(), summary = new Map()
  const selections = new Map()
  function passages(ps,publication,origin) {
    return ps.map(([q,links,site,sourceRef]) => {
      const quotationText = quotations[q]
      if (!quotationText) throw new Error('Unknown quotation ' + q)
      const assertions = links.map(i => {
        const disposition = facts[i]
        const {kind,contents} = disposition
        const entry = {sourceRef,pin:site.via ?? origin, firstLine:site.firstLine}
        if (kind === 'written') {
          const [ref,wording,review] = contents
          entry.equation = review.raw
          entry.rendered = review.rendered
          entry.printed = review.printed
          entry.reasons = review.reasons
          if (wording.kind === 'denial') support.set(wording.contents[0],{kind:'byQuotation'})
          const k = key(ref)
          if (!claims.has(k)) claims.set(k,[])
          claims.get(k).push({quotationText,wording,publication,pin:entry.pin,firstLine:entry.firstLine})
          return {...entry,wording,disposition:{kind,contents:ref}}
        }
        if (kind === 'omitted' && contents[2] != null) entry.equation = contents[2]
        if (kind === 'refers') {
          const [dest,why] = contents
          const [base,at] = dest.kind === 'within' ? dest.contents : [dest]
          const target = {...base,at}
          if (target.kind === 'documentTarget') {
            const doc = docs.get(target.contents)
            if (doc) target.contents = doc.citation
            else if (unread.has(target.contents)) return {...entry,disposition:{kind,contents:[
              {kind:'pinned',contents:unread.get(target.contents),at,unread:target.contents},why]}}
            else throw new Error('Unknown document ' + target.contents)
          }
          return {...entry,disposition:{kind,contents:[target,why]}}
        }
        return {...entry,disposition}
      })
      return {quotationText,assertions}
    })
  }
  {
    const local = data.lawBook.statements
    for (const {rationale:quotationText,conclusions} of local) for (const disposition of conclusions) {
      const {kind,contents:c} = disposition
      if (kind === 'original') ours.set(key(c[0]),{source:c[1],kind:c[2],statement:quotationText})
      if (kind === 'judges') {
        const [law,head,verdict] = c
        const label = {RefutedInstance:'Refuted instance',LawBoundary:'Limit of the law',NotRequired:'Not required'}[verdict]
        judgements.set(JSON.stringify([key(law),head]),{verdict,label,reason:quotationText})
      }
      if (kind === 'supports') support.set(c[0],{kind:'byReason',contents:quotationText})
      if (kind === 'models') {
        const [key,name,role] = c, id = ['model',key,name].join('/')
        support.set(id,{contents:quotationText,role,key,name})
      }
      if (kind === 'summary') summary.set(c,quotationText)
      if (kind === 'explains') {
        if (!notes.has(c)) notes.set(c,[])
        notes.get(c).push(quotationText)
      }
    }
  }
  for (const [pkg,m] of modules) {
    const group = packages.get(pkg)
    const origin = {kind:'moduleSource',contents:[pkg,group.version,m.name]}
    const read = ps => passages(ps,undefined,origin)
    const pairs = rows => rows.map(([n,ps]) => [n,ps && read(ps)])
    const mod = {name:m.name,header:read(m.header),sections:pairs(m.sections),instances:pairs(m.instances ?? []),
      additional:m.additional.map(([n,doc,ms]) => [n,doc && read(doc),pairs(ms)]),
      functions:pairs(m.functions),classes:[]}
    group.modules.push(mod)
    for (const c of m.classes) {
      const cls = {name:c.name,doc:read(c.doc),methods:pairs(c.methods)}
      mod.classes.push(cls)
      Object.assign(concepts[c.name],{package:pkg,module:m.name})
      declarations.set(c.name,c.methods.map(([n]) => n))
      const row = articles[c.name]
      const {selection,...article} = {coverage:row[0],selection:row[1],lawless:row[2],notes:notes.get(c.name) ?? []}
      selections.set(c.name,selection)
      const whole = cls.doc.concat(cls.methods.flatMap(([,rows]) => rows))
      const lines = whole.map(p => p.quotationText)
      lawSources[c.name] = {...article,
        excerpts:selection.kind === 'fullPassage' ? whole.map(({quotationText,assertions}) =>
          ({quotationText,pin:assertions[0].pin,firstLine:assertions[0].firstLine})) : undefined,
        passage:selection.kind === 'fullPassage' ? lines.join('\n')
        : selection.kind === 'excerpt' ? selection.contents : summary.get(c.name)}
    }
  }
  const documents = works.map(d => ({...d,entries:d.entries.map(([at,ps]) =>
    [at,passages(ps,{kind:'paper',citation:d.citation,location:at},d.pin)])}))
  const refs = symbols.map(([r]) => r.kind === 'builtin' ? {...r,constructor:r.arity != null} : r)
  const fixities = new Map(symbols.map(([,op],i) => [refs[i],op]))
  const env = {refs,fixities,equality:' ≡ '}
  symbols.forEach(([, ,role],i) => { if (role) env[role] = refs[i] })
  // An owner can span several blocks. Keep their order for both the
  // article and the index that pairs terms with their printed identifiers.
  for (const [id,group] of Map.groupBy(blocks,b=>ownerId(b.owner))) {
    const {owner} = group[0]
    const definitions = group.flatMap(b=>b.definitions)
    const context = owner.class ?? classes.get(id)
    const laws = definitions.map(tree => projectLaw(tree,env,methods(context)))
    byOwner.set(id,{definitions,laws})
    const status = {}
    let publication
    for (const tree of definitions) {
      const {name} = tree
      const k = JSON.stringify([id,name])
      const statements = claims.get(k) ?? []
      const original = ours.get(k)
      const named = statements.flatMap(({wording:w}) => w.kind === 'only' ? w.contents : [])
      const verdict = descriptions[assessment.get(k).scope]
      const labels = named.map(([,args,base]) => [base,...args].join(' '))
      const info = status[name] = {...original,verdict,...(labels.length ? {named:[...new Set(labels)]} : {})}
      info.reports = (reportsByLaw.get(k) ?? [])
        .map(({head,status})=>({instance:instanceName(id,head,true),status}))
      info.shapes = shapes.get(k) ?? []
      if (owner.class || trials.has(k)) info.tested = trials.get(k)?.length ?? 0
      {
        const {base,heads} = assessment.get(k)
        if (!Array.isArray(heads)) throw Error('Missing carrier assessments '+k)
        info.defaultLevel = base
        info.carriers = heads.map(([head,level,finding]) =>
          ({head,instance:instanceName(id,head,true),level,finding,
            sourceRefs:carrierSources(data.origins,{lawOwner:owner,lawName:name},head)}))
        // Every sampled search also has a generic domain. Show the two
        // bounds together without upgrading finite agreement to a proof.
        const counts = new Map(trials.get(k)?.map(([h,n])=>[JSON.stringify(h),n]))
        info.shapes = info.shapes.map(t=>({...t,samples:counts.get(JSON.stringify(t.head))}))
      }
      if (owner.presentation) publication ??= statements.find(s => s.publication)?.publication
      const selection = selections.get(id)
      if (selection?.kind === 'forLaw' && selection.contents === name) {
        const excerpts = statements.filter(s => !s.publication)
        lawSources[id].excerpts = excerpts
        lawSources[id].passage = [...new Set(excerpts.map(s => s.quotationText))].join('\n')
      }
    }
    if (owner.class) lawSources[id].status = status
    else lawCredits[id] = status
    if (owner.set) lawSets.push({id,conditions:laws})
    else {
      concepts[id].laws = laws
      if (owner.presentation) concepts[id].source = publication ?? {kind:'class',id:context}
    }
  }
  const proposalCases = [], lawCases = []
  for (const raw of observations) {
    const row = {...raw,law:raw.subject ?? raw.law}
    if (row.law.proposal) {
      const statement = support.get(row.support)
      proposalCases.push({sourceRefs:modelSources(data.origins,row.law.proposal,row.support),
        supportId:row.support,role:statement?.role,key:row.law.proposal,head:row.instance,model:row.instance.join(' '),
        scope:statement?.contents,axes:row.scope?.axes,domain:row.input,result:witnessResult(row)})
      continue
    }
    const id = ownerId(row.law.lawOwner)
    const outcome = row.left === row.right ? 'Agrees' : 'Differs'

    const matches = head => JSON.stringify(head) === JSON.stringify(row.instance)
    const instance = instanceName(id,row.instance)
    const backing = support.get(row.support)
    const binds = assessment.get(key(row.law)).bad.some(matches)
    const result = witnessResult(row)
    const judgement = row.scope.kind==='genericProbe' && judgements.get(JSON.stringify([key(row.law),row.instance]))
    lawCases.push({...row,...observationInput(row),sourceRefs:carrierSources(data.origins,row.law,row.instance),judgement,result,head:row.instance,instance,support:backing,supportId:row.support,binds,outcome})
  }
  {
    const witnesses = groupRows(lawCases,t=>t.supportId)
    const links = data.lawBook.statements.flatMap(s=>s.conclusions).concat(facts)
    for (const d of links) {
      if (d.kind!=='proposes' || d.contents.kind!=='usesWitness') continue
      const [key,id,role] = d.contents.contents
      for (const t of witnesses.get(id) ?? [])
        proposalCases.push({key,role,head:t.head,model:t.instance,scope:t.law.lawName,law:t.law,
          supportId:id,sourceRefs:uniqueRefs([...modelSources(data.origins,key,id),...carrierSources(data.origins,t.law,t.head)]),
          axes:t.scope?.axes,domain:t.domain ?? 'The test uses the following input.',code:t.code,result:t.result})
    }
  }
  const atlas = projectInteractions(data.atlas,concepts,lawCases,lawSources,lawSets,lawCredits,data.origins)
  const slots = instantiate(data,byOwner,env,methods)
  return {...data,reports,atlas,concepts,lawSources,lawCredits,lawSets,lawCases,proposalCases,slots,
    lawRecord:{packages:[...packages.values()],documents,unread:data.lawBook.pending}}
}

// Instantiate references in the printer environment. In particular a
// prefix zip application does not inherit the infix fixity of (<@>).
function deriveSlots(data,proposals,byOwner) {
  const declared = data.atlas.provisions.filter(e=>e.basis==='declared').map(e=>{
    const {context,body}=e.term
    const predicate=context.length===1 && context[0].tag==='Requires' && context[0].contents
    return {...e,typeKey:JSON.stringify(e.term),
      effect:predicate && predicate[0],underEffect:predicate && JSON.stringify([predicate[1],body])}
  })
  const direct = id=>data.atlas.superclasses.filter(e=>e.classParent && e.subclass===id).map(e=>e.superclass)
  const of = kind=>proposals.filter(p=>p.kind===kind).map(p=>p.contents)
  const parents = new Map(of('parentsOf'))
  const supplied = of('providesSlot')
  const one = xs=>{
    if(xs.length!==1) throw Error('Unknown or ambiguous slot method')
    return xs[0]
  }
  function ancestors(id,seen=new Set()) {
    if (!seen.has(id)) {
      seen.add(id)
      for (const p of parents.get(id) ?? direct(id)) ancestors(p,seen)
    }
    return seen
  }
  const own = id=>declared.filter(e=>e.class===id)
  const method = (id,m)=>one(own(id).filter(e=>e.witness===m))
  const apply = method('Apply','<.>').typeKey, pair = method('Zip','zip').typeKey
  const map = method('Functor','fmap').typeKey, point = method('Applicative','pure').typeKey
  const through = method('Traversable','traverse').underEffect
  const capabilities = new Set([map,apply,point])
  const offers = id=>supplied.filter(([n])=>n===id).map(([,c,m])=>method(c,m))
  const caps = id=>new Set([...ancestors(id)].flatMap(c=>[...own(c),...offers(c)])
    .map(e=>e.typeKey).filter(t=>capabilities.has(t)))
  const traversal = id=>{
    const es = own(id).filter(e=>e.effect && e.underEffect===through)
    return es.filter(e=>!es.some(f=>f!==e && ancestors(e.effect).has(f.effect)))
  }
  const families = new Map()
  for (const [,owner,b] of of('fillSlot')) {
    if (families.has(owner)) continue
    const walk = b.kind==='viaEffect'
    const slot = walk ? one(traversal(owner)) : one(own(owner).filter(e=>[apply,pair].includes(e.typeKey)))
    const shape = walk ? {kind:'traversal'} :
      {kind:slot.typeKey===apply?'applicationOf':'pairingOf',contents:one(direct(owner))}
    const op=slot.witness
    // Discover the family from the ordinary projection. Only a slot's
    // own printer environment requires expanding its definitions again.
    const {definitions,laws} = byOwner.get(owner)
    const terms = definitions.filter((_,i)=>{
      const used=laws[i].identifiers.filter(r=>r.kind==='method')
      if (!used.some(r=>r.class===owner && r.name===op && !r.instance)) return false
      return shape.kind==='traversal' ?
        used.every(r=>r.class===owner ? r.name===op : method(r.class,r.name).typeKey===map)
        : used.some(r=>r.class===shape.contents)
    })
    families.set(owner,{op,shape,terms,signature:slot.display,effectDisplay:slot.effectDisplay})
  }
  return {families,caps,apply,point,capabilities,pointDisplay:method('Applicative','pure').display}
}

// The atlas alpha-normalises parameters in binder order.
function instantiate(data,byOwner,env,methods) {
  const proposals = data.lawBook.statements.flatMap(s=>s.conclusions)
    .filter(d=>d.kind==='proposes').map(d=>d.contents)
  const derived = deriveSlots(data,proposals,byOwner)
  const families = derived.families, slots = new Map()
  const witnessed = new Map(data.lawBook.observations.map(t=>[t.support,t]))
  const method = (c,m)=>r=>r.kind==='method' && r.class===c && r.name===m && !r.instance
  for (const {kind,contents:[target,owner,binding]} of proposals) if (kind==='fillSlot') {
    const family = families.get(owner)
    const parents = data.hierarchy.projection.slotParents[target]
    if (!family || slots.has(target) || !parents) throw Error('Unknown or duplicate slot '+target)
    const {op,shape,terms} = family, arg = binding.contents
    const use = method(owner,op)
    let replacement, transformation, signature, operation
    if (binding.kind==='viaEffect' && shape.kind==='traversal') {
      const caps = derived.caps(arg)
      transformation = caps.size===derived.capabilities.size ? undefined : caps.has(derived.point) ? 'a point-preserving natural transformation' :
        caps.has(derived.apply) ? 'an '+data.lawBook.contexts.find(([,c])=>c===arg)?.[0] :
        'a natural transformation'
      const [parameter,body]=family.effectDisplay
      signature = op+' :: '+arg+' '+parameter+' => '+body
      operation = (!caps.has(derived.apply) && caps.has(derived.point)) ? 'point :: '+derived.pointDisplay : ''
    } else if (shape.kind==='applicationOf') {
      if (binding.kind==='viaMethod') {
        replacement = env.refs.find(method(...arg))
        if (!replacement) throw Error('Unknown slot method')
        operation = 'Use '+arg[0]+'’s declared operation.'
      } else if (binding.kind==='viaZip') {
        replacement = {kind:'local',name:'zipApply'}
        operation = 'zipApply = zipWith ($)'
      } else throw Error('Invalid application slot')
      signature = (env.fixities.get(replacement)?'('+replacement.name+')':replacement.name)+' :: '+family.signature
    } else if (shape.kind==='pairingOf' && binding.kind==='viaZip') {
      signature = op+' :: '+family.signature
    } else throw Error('Invalid slot shape')
    const local = {...env,transformation,refs:env.refs.map(r=>use(r) && replacement ? replacement : r)}
    const equations = terms.map(tree=>projectLaw(tree,local,methods(owner)))
    const results = new Map()
    if (shape.kind==='applicationOf') {
      const tests = data.candidates.get(target)
      if (!tests) throw Error('Missing slot trials')
      for (const [name,{kind,contents}] of Object.entries(tests)) {
        const t = kind==='reuses' ? witnessed.get(contents) :
          {input:contents[0],left:contents[1],right:contents[2],scope:contents[3]}
        if (!t?.scope) throw Error('Missing slot result')
        results.set(name,{result:witnessResult(t),scope:t.scope,domain:t.input})
      }
    }
    slots.set(target,{owner,signature,operation,equations,parents,results})
  }
  return slots
}

function groupRows(rows,key) {
  const index = new Map()
  for (const row of rows) {
    const k = key(row)
    if (!index.has(k)) index.set(k,[])
    index.get(k).push(row)
  }
  return index
}

// A finite search names its domain. A sample gives literal inputs.
// Shape probes include a sentence explaining the tuples that follow.
function observationInput({scope,input}) {
  if (scope?.kind==='exhaustive') return {domain:input}
  if (scope?.kind==='genericProbe') {
    const [domain,...lines] = input.split('\n')
    return {domain,code:lines.join('\n')}
  }
  return {code:input}
}

// The producer certifies trials. The view needs their outcome and whether
// the published example includes two distinct inputs, never the proof tree.
export function witnessResult({left,right,scope}) {
  if (left !== right) return 'Counterexample'
  if (!scope || scope.kind === 'sampled') return 'Sampled'
  if (scope.evaluatedInputs.length < 2) return 'Vacuous'
  return scope.kind === 'proof' ? 'Proved' : 'Checked'
}

function projectInteractions(source,concepts,observations,sources,sets,credits,origins) {
  const resolve = (id,name) => (concepts[id]?.laws ?? sets.find(s=>s.id===id)?.conditions)?.find(l=>l.name===name)
  const participants = law => law.identifiers.filter(r=>r.kind==='method' && !r.instance).map(r=>r.class)
  const at = (head,ref) => {
    const id = ownerId(ref.lawOwner)
    const law = resolve(id,ref.lawName)
    const same = xs => JSON.stringify(xs) === JSON.stringify(head)
    const instance = (concepts[id]?[id]:participants(law)).flatMap(c=>concepts[c].instances).find(i=>same(i.key))
    if (!law || !instance) throw Error('Missing interaction target '+JSON.stringify([ref,head]))
    const rows = observations.filter(t => ownerId(t.law.lawOwner) === id &&
      t.law.lawName === ref.lawName && same(t.head))
    const carrier = (sources[id]?.status ?? credits[id])[ref.lawName].carriers?.find(c=>same(c.head))
    const statuses = {Falsified:'Counterexample',LazyOnly:'Up to laziness',Untested:'Open',
      Passed:carrier?.level,GenericAgreement:'Generic agreement',SampleOnly:'Sampled',Vacuous:'Vacuous'}
    const status = carrier ? statuses[carrier.finding] :
      ['Counterexample','Proved','Checked','Sampled','Vacuous'].find(s=>rows.some(t=>t.result===s)) ?? 'Open'
    const best = rows.find(t=>t.result===status)
    return {law:ref,claim:law.equation,witness:best,status,instance:instance.type,
      sourceRefs:carrierSources(origins,ref,head)}
  }
  const interactions = source.interactions.map(i => {
    const read = ref => at(i.instance,ref)
    const trips = p => p && {section:read(p.section),retraction:read(p.retraction)}
    return {...i,laws:i.laws.map(read),binary:trips(i.binary),unit:trips(i.unit)}
  })
  // Resolve provider identities from the actual method slots. The
  // publisher retains witness ordering within each cube coordinate.
  const {members,bags} = source.parallel
  const providers = ids=>[...new Set(ids.map(k=>members[k].class))]
  const slices = source.slices.map(s=>s.cells ? {...s,cells:s.cells.map(c=>{
    const binary = providers(c.methods)
    return {...c,providers:binary,unitProviders:providers(c.unitMethods),relatedClass:binary[0] ?? null}
  })} : s)
  const failures = Map.groupBy(observations.filter(t=>t.outcome==='Differs'),
    t=>JSON.stringify([ownerId(t.law.lawOwner),t.law.lawName]))
  const disagreements = new Map()
  for (const bag of bags) for (const {left,right,laws} of bag.pairs) {
    const a=members[left], b=members[right]
    if (a.operation!==b.operation || a.class===b.class) continue
    for (const law of laws) {
      const owner=ownerId(law.lawOwner)
      const id=law.lawOwner.class ?? participants(resolve(owner,law.lawName)).find(c=>c===a.class||c===b.class)
      if (a.class!==id && b.class!==id) continue
      const [first,second]=a.class===id?[a,b]:[b,a]
      for (const t of failures.get(JSON.stringify([owner,law.lawName])) ?? []) {
        const evidence=at(t.head,law)
        const args=source.counterexampleHeads.find(([h])=>JSON.stringify(h)===JSON.stringify(t.head))
        const instance=args[1].join(' ')
        disagreements.set(JSON.stringify([left,right,law,t.head]),{
          operation:a.operation,left:first,right:second,law,head:t.head,instance,evidence,
        })
      }
    }
  }
  return {...source,slices,interactions,disagreements:[...disagreements.values()]}
}

export {ownerId}

// Expand symbol references in traversal order. Tokens use those same
// identities after the printer rearranges an application into infix form.
export function projectLaw(tree,env,scope) {
  const equality = env.equality ?? ' ≡ '
  const identifiers = []
  function ref(i) {
    const r = env.refs[i]
    if (!r) throw new Error('Unknown law symbol '+i)
    identifiers.push(r)
    return r
  }
  function expand(node) {
    if (Array.isArray(node)) return node.map(expand)
    if (!node || typeof node !== 'object' || !('contents' in node)) return node
    const {kind,contents:c} = node
    return {kind,contents:kind === 'ref' ? ref(c) : kind === 'match' ? [ref(c[0]),expand(c[1])] : expand(c)}
  }
  const premises = expand(tree.premises), terms = expand(tree.terms)
  const spans = []
  function write(part) {
    if (typeof part === 'string') {
      if (typeof spans.at(-1) === 'string') spans[spans.length-1] += part
      else if (part) spans.push(part)
    } else if (Array.isArray(part)) part.forEach(write)
    else spans.push([identifiers.indexOf(part.ref),part.text])
  }
  const token = r => {
    const prefix = r.instance ? (r.instance === '[]' ? 'List' : r.instance) + '.'
      : ''
    return {ref:r,text:prefix+r.name}
  }
  const comma = {ref:env.pair,text:','}
  const op = r => env.fixities.get(r)
  const left = 'AssociatesLeft', right = 'AssociatesRight', app = [10,left]
  const parens = doc => ['(',doc,')']
  const join = (xs,sep) => xs.flatMap((x,i) => i ? [sep,x] : [x])
  const head = e => e?.kind === 'ref' ? e.contents : undefined
  function binary(e) {
    if (e?.kind !== 'apply' || e.contents[0].kind !== 'apply') return []
    const [[f,x],y] = [e.contents[0].contents,e.contents[1]]
    return [head(f),x,y]
  }
  function nested(e,r) {
    return e?.kind === 'lambda' ? nested(e.contents[1],r) : binary(e)[0] === r
  }
  function binds(n,p) {
    return p.kind === 'parameter' ? p.contents === n : p.kind === 'lazy' ? binds(n,p.contents)
      : p.kind === 'match' && p.contents[1].some(x => binds(n,x))
  }
  function uses(n,{kind,contents:c}) {
    return kind === 'variable' ? c === n : kind === 'apply' ? c.some(x => uses(n,x))
      : kind === 'lambda' && !c[0].some(p => binds(n,p)) && uses(n,c[1])
  }
  function binder({kind,contents:c}) {
    if (kind === 'parameter') return c
    if (kind === 'wildcard') return '_'
    if (kind === 'lazy') return ['~',binder(c)]
    const [r,args] = c
    if (r === env.pair) return parens([binder(args[0]),comma,' ',binder(args[1])])
    const name = render({kind:'ref',contents:r})
    return args.length ? parens([name,' ',join(args.map(binder),' ')]) : name
  }
  function render(e,outer,side,peers=[]) {
    const {kind,contents:c} = e
    const wrap = ([p,a],doc) => !outer || p > outer[0] ||
      (p === outer[0] && a === side && outer[1] === side) ? doc : parens(doc)
    if (kind === 'natural' || kind === 'variable') return String(c)
    if (kind === 'ref') return op(c) ? parens(token(c)) : token(c)
    const [f,arg] = c
    if (kind === 'lambda') {
      const [r,x,y] = binary(arg)
      if (f.length === 1 && f[0].kind === 'parameter' && x?.kind === 'variable' &&
          x.contents === f[0].contents && op(r) && r !== env.minus && !uses(x.contents,y))
        return parens([token(r),' ',render(y,op(r),right)])
      return wrap([-1,'NonAssociative'],['\\',f[0].kind === 'lazy' ? ' ' : '',join(f.map(binder),' '),' -> ',render(arg)])
    }
    const [r,x,y] = binary(e)
    if (r && r === env.pair) return parens([render(x),comma,' ',render(y)])
    if (op(r)) {
      function child(t,s) {
        const opposite = peers.some(other => {
          const [h,a,b] = binary(other)
          return h === r && nested(s === left ? b : a,r)
        })
        return opposite && nested(t,r) ? parens(render(t)) : render(t,op(r),s)
      }
      return wrap(op(r),[child(x,left),' ',token(r),' ',child(y,right)])
    }
    if (op(head(f))) return parens([render(arg,op(head(f)),left),' ',token(head(f))])
    return wrap(app,[render(f,app,left),' ',render(arg,app,right)])
  }
  for (const {kind,contents:c} of premises) {
    if (kind === 'define') write(['let ',c[0],' = ',render(c[1]),' in\n'])
    if (kind === 'assuming') write([render(c[0]),equality,render(c[1]),'  ⇒  '])
    if (kind === 'strict') write(['strict ',render(c),'  ⇒  '])
    if (kind === 'transformation') write([render(c[1]),' is ',env.transformation ?? 'an '+c[0],'  ⇒  '])
  }
  write(join(terms.map((e,i) => render(e,null,null,terms.filter((_,j) => i !== j))),equality))
  const equation = spans.map(s => typeof s === 'string' ? s : s[1]).join('')
  const [dot,f,g] = binary(terms[0])
  const inverse = !premises.length && terms.length === 2 && dot && dot === env.dot &&
    head(f) && head(g) && head(terms[1]) === env.identity
  return {name:tree.name,premises,terms,identifiers,spans,equation,...(inverse ? {kind:'leftInverse'} : {})}
}
