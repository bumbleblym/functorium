// Project the law index for the inspector. A downloaded v1 snapshot
// already contains its display fields. Never mutate the imported JSON.
import { sourceViews } from './facts.js'
export function projectCatalogue(data) {
  return projectViews(sourceViews(data))
}

export function projectViews(data) {
  if (data.schemaVersion === 1) return data
  const current = [3,4,5,6,7,8,9,10,11,12,13,14].includes(data.schemaVersion)
  if (!current && data.schemaVersion !== 2) throw new Error('Unsupported catalogue version')
  const {symbols,blocks,contexts,quotations,claims:facts,modules,works,editorial,observations,articles} = data.lawBook
  const reviewed = data.schemaVersion >= 8
  const classes = new Map(data.relationships.filter(e => e.kind === 'equivalence')
    .map(e => [e.presentationId,e.classId]).concat(contexts))
  const concepts = Object.fromEntries(Object.entries(data.concepts).map(([id,c]) => [id,{...c}]))
  const lawSources = {}, lawCredits = {}, lawSets = []
  const unread = new Map(data.lawBook.pending)
  const docs = new Map(works.map(d => [d.documentId,d]))
  const scoped = new Map()
  const parents = data.atlas.superclasses.filter(e => e.classParent)
  const methods = id => {
    if (!scoped.has(id)) scoped.set(id, new Set([
      ...declarations.get(id),
      ...parents.filter(e => e.subclass === id).flatMap(e => [...methods(e.superclass)]),
    ]))
    return scoped.get(id)
  }
  const declarations = new Map()
  const packages = new Map(Object.entries(data.packages).map(([name,version]) => [name,{name,version,modules:[]}]))
  const claims = new Map()
  const key = ref => JSON.stringify([ownerId(ref.lawOwner),ref.lawName])
  const assessment = new Map(data.lawAssessment?.map(([r,scope,bad,base,heads]) =>
    [key(r),{scope,bad,base,heads}]))
  const trials = new Map(data.lawBook.trials?.map(([r,heads]) => [key(r),heads]))
  const definitionsByLaw = new Map()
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
  const support = new Map(), ours = new Map(), notes = new Map(), summary = new Map()
  const selections = new Map()
  function passages(ps,publication,origin) {
    return ps.map(([q,links,site]) => {
      const quotationText = quotations[q]
      if (!quotationText) throw new Error('Unknown quotation ' + q)
      const assertions = links.map(i => {
        const {disposition,...entry} = reviewed ? {disposition:facts[i]} : facts[i]
        if (reviewed) {
          entry.pin = site.via ?? origin
          entry.firstLine = site.firstLine
        }
        const {kind,contents} = disposition
        if (kind === 'written') {
          const [ref,wording,review] = contents
          if (reviewed) {
            entry.equation = review.raw ?? (review.quoted.kind === 'prose' ? quotationText : review.quoted.contents)
            entry.rendered = review.rendered ?? entry.equation
            entry.printed = review.printed
            entry.reasons = review.reasons
          }
          if (current && wording.kind === 'denial') support.set(wording.contents[0],{kind:'byQuotation'})
          const k = key(ref)
          if (!claims.has(k)) claims.set(k,[])
          claims.get(k).push({quotationText,wording,publication,pin:entry.pin,firstLine:entry.firstLine})
          return {...entry,wording,disposition:{kind,contents:ref}}
        }
        if (reviewed && kind === 'omitted' && contents[2] != null) entry.equation = contents[2]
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
  if (current) {
    const local = reviewed ? data.lawBook.statements : passages(editorial).map(({quotationText,assertions}) =>
      ({rationale:quotationText,conclusions:assertions.map(a => a.disposition)}))
    for (const {rationale:quotationText,conclusions} of local) for (const disposition of conclusions) {
      const {kind,contents:c} = disposition
      if (kind === 'original') ours.set(key(c[0]),{source:c[1],kind:c[2],statement:quotationText})
      if (kind === 'supports') support.set(c[0],{kind:'byReason',contents:quotationText})
      if (kind === 'models') {
        const [key,name,role] = c, id = ['model',key,name].join('/')
        if (support.has(id)) throw Error('Duplicate model '+id)
        support.set(id,{contents:quotationText,role,key,name})
      }
      if (kind === 'summary') summary.set(c,quotationText)
      if (kind === 'explains') {
        if (!notes.has(c)) notes.set(c,[])
        notes.get(c).push(quotationText)
      }
    }
  } else for (const [ref,source,kind] of editorial) ours.set(key(ref),{source,kind})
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
      const {selection,...article} = current
        ? {coverage:row[0],selection:row[1],lawless:row[2],notes:notes.get(c.name) ?? []} : row
      selections.set(c.name,selection)
      const whole = cls.doc.concat(cls.methods.flatMap(([,rows]) => rows))
      const lines = whole.map(p => p.quotationText)
      lawSources[c.name] = {...article,
        excerpts:reviewed && selection.kind === 'fullPassage' ? whole.map(({quotationText,assertions}) =>
          ({quotationText,pin:assertions[0].pin,firstLine:assertions[0].firstLine})) : undefined,
        passage:selection.kind === 'fullPassage' ? lines.join('\n')
        : selection.kind === 'excerpt' ? selection.contents : summary.get(c.name)}
    }
  }
  const documents = works.map(d => ({...d,entries:d.entries.map(([at,ps]) =>
    [at,passages(ps,{kind:'paper',citation:d.citation,location:at},d.pin)])}))
  const refs = symbols.map(([r]) => r.kind === 'builtin' ? {...r,constructor:r.arity != null} : r)
  const fixities = new Map(symbols.map(([,op],i) => [refs[i],op]))
  const env = {refs,fixities,legacy:!current,equality:data.schemaVersion < 8 ? ' = ' : ' ≡ '}
  symbols.forEach(([, ,role],i) => { if (role) env[role] = refs[i] })
  for (const {owner,definitions} of blocks) {
    const id = ownerId(owner)
    const context = owner.class ?? classes.get(id)
    const laws = definitions.map(tree => projectLaw(tree,env,methods(context)))
    const status = {}
    let publication
    for (const tree of definitions) {
      const {name} = tree
      const k = JSON.stringify([id,name])
      definitionsByLaw.set(k,tree)
      const statements = claims.get(k) ?? []
      const original = ours.get(k)
      if (!original && !statements.length) throw new Error('Unwritten law '+k)
      const forces = new Set(statements.map(s => s.wording.kind))
      const named = statements.flatMap(({wording:w}) => w.kind === 'only' ? w.contents : [])
      const verdict = current ? descriptions[assessment.get(k).scope] : original ? (original.source === 'Proposed' ? 'Conjecture' : 'Required')
        : forces.has('required') ? 'Required' : forces.has('ideal') ? 'Ideal'
        : forces.has('only') ? 'Named' : 'Refuted'
      const labels = current ? named.map(([n,args]) => [n.split(/[.:]/).at(-1),...args].join(' ')) : named
      const info = status[name] = {...original,verdict,...(labels.length ? {named:[...new Set(labels)]} : {})}
      if (data.reports) info.reports = data.reports.filter(t=>key(t.ref)===k)
        .map(({head,status})=>({instance:instanceName(id,head,true),status}))
      if (current && owner.class) info.tested = trials.get(k)?.length ?? 0
      if (data.schemaVersion >= 11) {
        const {base,heads} = assessment.get(k)
        if (!['ByLaws','ByType'].includes(base)) throw Error('Carrier level used as a general claim')
        if (!Array.isArray(heads)) throw Error('Missing carrier assessments '+k)
        info.defaultLevel = base
        info.carriers = heads.map(([head,level,finding]) =>
          ({head,instance:instanceName(id,head,true),level,finding}))
        // The search records only differences. A completed trial with
        // no difference is still a sample, even if it tried many inputs.
        const observed = new Set(heads.map(([head])=>JSON.stringify(head)))
        info.samples = (trials.get(k) ?? []).filter(([h])=>!observed.has(JSON.stringify(h)))
          .map(([h,n])=>({instance:instanceName(id,h),count:n}))
      }
      if (owner.presentation) publication ??= statements.find(s => s.publication)?.publication
      const selection = selections.get(id)
      if (selection?.kind === 'forLaw' && selection.contents === name) {
        const excerpts = statements.filter(s => !s.publication)
        if (reviewed) lawSources[id].excerpts = excerpts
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
    if (data.schemaVersion >= 12 && row.scope?.kind === 'exhaustive' && !row.scope.evaluatedInputs)
      throw Error('Missing evaluated inputs')
    if (data.schemaVersion >= 13 && ['exhaustive','proof'].includes(row.scope?.kind) && !row.scope.axes)
      throw Error(row.scope.kind==='proof'?'Invalid law derivation':'Missing input domain')
    if (row.law.proposal) {
      const statement = support.get(row.support)
      if (!statement) throw Error('Missing evidence '+row.support)
      if (data.schemaVersion>=13 && (row.law.proposal!==statement.key ||
          row.instance.length!==1 || statement.name!==row.instance[0])) throw Error('Wrong proposal model')
      proposalCases.push({role:statement.role,key:row.law.proposal,head:row.instance,model:row.instance.join(' '),
        scope:statement.contents,axes:row.scope?.axes,domain:row.input,result:witnessResult(row)})
      continue
    }
    const id = ownerId(row.law.lawOwner)
    const outcome = row.left === row.right ? 'Agrees' : 'Differs'
    if (!current) { lawCases.push({...row,outcome,result:witnessResult(row)}); continue }
    const matches = head => JSON.stringify(head) === JSON.stringify(row.instance)
    const instance = instanceName(id,row.instance)
    const backing = support.get(row.support)
    if (!backing) throw new Error('Unresolved observation ' + row.support)
    const {scope,bad} = assessment.get(key(row.law))
    const binds = bad.some(matches)
    if (data.schemaVersion >= 11 && outcome==='Differs' && !binds) {
      const named = kind => claims.get(key(row.law))?.some(({wording:w}) =>
        w.kind===kind && w.contents.some(([name,args]) =>
          matches([[name,...args.map((_,i)=>String.fromCharCode(97+i))].join(' ')])))
      if ((scope==='AllInstances' || named('only')) && !named('upToLaziness'))
        throw Error('Missing law violation '+key(row.law))
    }
    const result = witnessResult(row,definitionsByLaw.get(key(row.law)))
    lawCases.push({...row,result,head:row.instance,instance,support:backing,supportId:row.support,binds,outcome})
  }
  if (data.schemaVersion >= 13) {
    const differences = new Set(lawCases.filter(t=>t.outcome==='Differs')
      .map(t=>JSON.stringify([key(t.law),t.head,t.supportId])))
    for (const [k,heads] of trials) for (const [head,count,failure] of heads) {
      if (!Number.isSafeInteger(count) || count<=0 ||
          (failure!==null && !differences.has(JSON.stringify([k,head,failure]))))
        throw Error('Missing failed evaluation '+k+' '+head)
    }
  }
  if (data.schemaVersion >= 10) {
    const witnesses = groupRows(lawCases,t=>t.supportId)
    const links = data.lawBook.statements.flatMap(s=>s.conclusions).concat(facts)
    for (const d of links) {
      if (d.kind!=='proposes' || d.contents.kind!=='usesWitness') continue
      const [key,id,role] = d.contents.contents
      if (!witnesses.has(id)) throw Error('Missing law witness '+id)
      for (const t of witnesses.get(id))
        proposalCases.push({key,role,head:t.head,model:t.instance,scope:t.law.lawName,law:t.law,
          axes:t.scope?.axes,domain:t.input,result:t.result})
    }
  }
  if (data.schemaVersion >= 12) {
    const projection = data.hierarchy.projection.assessments
    const observed = groupRows(proposalCases,t=>t.key)
    for (const [k,[base,,,heads]] of Object.entries(projection)) {
      if (!['Stated','ByType','ByLaws'].includes(base)) throw Error('Model level used as a general claim')
      if (!Array.isArray(heads)) throw Error('Missing model assessments '+k)
      checkFindings(k,heads,observed.get(k) ?? [],base,data.schemaVersion>=13)
    }
    for (const k of observed.keys()) if (!Object.hasOwn(projection,k)) throw Error('Missing proposal '+k)
  }
  if (data.schemaVersion >= 11) {
    const observed = groupRows(lawCases,t=>key(t.law))
    for (const [k,{heads}] of assessment) checkFindings(k,heads,observed.get(k) ?? [])
  }
  const atlas = data.schemaVersion < 10 ? data.atlas : projectInteractions(data.atlas,concepts,lawCases,lawSources)
  const slots = data.schemaVersion>=13 ? instantiate(data,definitionsByLaw,env,methods) : new Map()
  return {...data,atlas,concepts,lawSources,lawCredits,lawSets,lawCases,proposalCases,slots,
    lawRecord:{packages:[...packages.values()],documents,unread:data.lawBook.pending}}
}

// Instantiate references in the printer environment. In particular a
// prefix zip application does not inherit the infix fixity of (<@>).
// Only canonical declared signatures introduce a slot. Recompute parents
// from them before using any part of the publisher's hierarchy projection.
function deriveSlots(data,proposals,definitions,env,methods) {
  const declared = data.atlas.provisions.filter(e=>e.basis==='declared')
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
  const apply = method('Apply','<.>').signature, pair = method('Zip','zip').signature
  const map = method('Functor','fmap').signature, point = method('Applicative','pure').signature
  const traverse = method('Traversable','traverse').signature
  const through = traverse.slice(traverse.indexOf(' '))
  const capabilities = new Set([map,apply,point])
  // All subsets retaining fmap, each represented exactly once.
  const effectsRequired = 2 ** (capabilities.size - 1)
  const offers = id=>supplied.filter(([n])=>n===id).map(([,c,m])=>method(c,m))
  const caps = id=>new Set([...ancestors(id)].flatMap(c=>[...own(c),...offers(c)])
    .map(e=>e.signature).filter(t=>capabilities.has(t)))
  const traversal = id=>{
    const es = own(id).filter(e=>e.signature.endsWith(through))
      .map(e=>({...e,effect:e.signature.slice(0,-through.length)}))
    return es.filter(e=>!es.some(f=>f!==e && ancestors(e.effect).has(f.effect)))
  }
  const bindings = of('fillSlot')
  const families = new Map(), expected = new Map()
  const subset = (s,t)=>[...s].every(x=>t.has(x))
  const weaker = (s,t)=>s.size<t.size && subset(s,t)
  for (const [target,owner,b] of bindings) {
    const arg = b.contents
    let slot,shape,ps
    if (b.kind==='viaEffect') {
      slot=one(traversal(owner))
      const effects=bindings.filter(([,c,f])=>c===owner && f.kind==='viaEffect')
        .map(([n,,f])=>({n,id:f.contents,c:caps(f.contents)}))
      const here=caps(arg)
      if (effects.length!==effectsRequired || !here.has(map) || (target===owner)!==(here.size===capabilities.size) ||
          (data.concepts[target] && one(traversal(target)).effect!==arg) ||
          effects.some(e=>subset(e.c,here)!==ancestors(arg).has(e.id) || (e.id!==arg && subset(e.c,here) && subset(here,e.c))) ||
          effects.filter(e=>e.id===arg).length!==1) throw Error('Invalid traversal effect '+arg)
      ps=effects.filter(e=>weaker(here,e.c) && !effects.some(f=>weaker(here,f.c)&&weaker(f.c,e.c))).map(e=>e.n).sort()
      shape={kind:'traversal'}
    } else {
      slot=one(own(owner).filter(e=>[apply,pair].includes(e.signature)))
      const base=one(direct(owner))
      shape={kind:slot.signature===apply?'applicationOf':'pairingOf',contents:base}
      const zip=b.kind==='viaZip'
      const supplier=zip?arg:arg[0]
      const candidate=zip ? one(offers(arg)) : method(...arg)
      if (candidate.operation!==slot.operation || candidate.signature!==(zip?pair:apply) ||
          (!zip && (b.kind!=='viaMethod' || slot.signature!==apply ||
            [...ancestors(supplier)].some(c=>c!==supplier && own(c).some(e=>e.signature===apply)))))
        throw Error('Incompatible slot method')
      ps=[base,supplier]
    }
    const op=slot.witness
    const laws=[]
    for (const [k,term] of definitions) {
      const [c,name]=JSON.parse(k)
      if (c!==owner) continue
      const used=projectLaw(term,env,methods(c)).identifiers.filter(r=>r.kind==='method')
      if (!used.some(r=>r.class===c && r.name===op && !r.instance)) continue
      const mixed=shape.kind==='traversal' ?
        used.every(r=>r.class===c ? r.name===op : method(r.class,r.name).signature===map)
        : used.some(r=>r.class===shape.contents)
      if (mixed) laws.push(name)
    }
    if (shape.kind==='traversal' && !laws.length) throw Error('Missing traversal laws')
    families.set(owner,{op,shape,laws,signature:slot.signature})
    expected.set(target,ps)
  }
  const published=data.hierarchy.projection.slotParents
  if (Object.keys(published).length!==expected.size ||
      [...expected].some(([n,ps])=>JSON.stringify(published[n])!==JSON.stringify(ps)))
    throw Error('Invalid slot parents')
  return {families,expected,caps,apply,point,capabilities}
}

// The atlas alpha-normalises parameters in binder order.
function displayType(signature,letters) {
  return signature.replace(/\b[a-z]\b/g,c=>letters[c.charCodeAt(0)-97] ?? c)
}

function instantiate(data,definitions,env,methods) {
  const proposals = data.lawBook.statements.flatMap(s=>s.conclusions)
    .filter(d=>d.kind==='proposes').map(d=>d.contents)
  const derived = data.schemaVersion>=14 && deriveSlots(data,proposals,definitions,env,methods)
  const families = derived ? derived.families : new Map(), slots = new Map()
  for (const {kind,contents:[owner,op,shape,laws]} of proposals) if (kind==='slotFamily') {
    if (families.has(owner) || new Set(laws).size!==laws.length || !methods(owner).has(op))
      throw Error('Invalid slot family '+owner)
    families.set(owner,{op,shape,laws})
  }
  const method = (c,m)=>r=>r.kind==='method' && r.class===c && r.name===m && !r.instance
  for (const {kind,contents:[target,owner,binding]} of proposals) if (kind==='fillSlot') {
    const family = families.get(owner)
    const parents = derived ? derived.expected.get(target) : data.hierarchy.projection.slotParents[target]
    if (!family || slots.has(target) || !parents) throw Error('Unknown or duplicate slot '+target)
    const {op,shape,laws} = family, arg = binding.contents
    const use = method(owner,op)
    let replacement, transformation, signature, operation
    if (binding.kind==='viaEffect' && shape.kind==='traversal') {
      const caps = derived && derived.caps(arg)
      const effect = derived ? [arg+' g',
        caps.size===derived.capabilities.size ? undefined : caps.has(derived.point) ? 'a point-preserving natural transformation' :
        caps.has(derived.apply) ? 'an '+data.lawBook.contexts.find(([,c])=>c===arg)?.[0] :
        'a natural transformation'] : {
        ApplicativeEffect:['Applicative g',undefined],
        PointedEffect:['(Functor g, Pointed g)','a point-preserving natural transformation'],
        FunctorEffect:['Functor g','a natural transformation']
      }[arg]
      if (!effect) throw Error('Invalid traversal effect')
      transformation = effect[1]
      signature = op+' :: '+displayType(family.signature.replace(/^\S+/,arg),'tgab')
      operation = (derived ? !caps.has(derived.apply) && caps.has(derived.point) : arg==='PointedEffect') ? 'point :: '+displayType(derived.point,'ga') : ''
    } else if (shape.kind==='applicationOf') {
      if (binding.kind==='viaMethod') {
        replacement = env.refs.find(method(...arg))
        if (!replacement) throw Error('Unknown slot method')
        operation = 'Use '+arg[0]+'’s declared operation.'
      } else if (binding.kind==='viaZip') {
        replacement = {kind:'local',name:'zipApply'}
        operation = 'zipApply = zipWith ($)'
      } else throw Error('Invalid application slot')
      signature = (env.fixities.get(replacement)?'('+replacement.name+')':replacement.name)+' :: '+displayType(family.signature,'wab')
    } else if (shape.kind==='pairingOf' && binding.kind==='viaZip') {
      signature = op+' :: '+displayType(family.signature,'mab')
    } else throw Error('Invalid slot shape')
    const local = {...env,transformation,refs:env.refs.map(r=>use(r) && replacement ? replacement : r)}
    const equations = laws.map(name=>{
      const tree = definitions.get(JSON.stringify([owner,name]))
      if (!tree || !projectLaw(tree,env,methods(owner)).identifiers.some(use))
        throw Error('Missing slot law '+owner+' '+name)
      return projectLaw(tree,local,methods(owner))
    })
    const results = new Map()
    if (derived && shape.kind==='applicationOf') {
      const tests = data.candidates.get(target)
      if (!tests || !Object.keys(tests).length) throw Error('Missing slot trials')
      const witnessed = new Map(data.lawBook.observations.filter(t=>t.subject.proposal?.split('/').at(-1)===target)
        .map(t=>[t.support,t]))
      for (const [name,{kind,contents}] of Object.entries(tests)) {
        let t
        if (kind==='reuses') {
          t=witnessed.get(contents)
          if (!t || t.instance[0]!==name) throw Error('Invalid slot evidence')
          witnessed.delete(contents)
        } else {
          const [input,left,right,scope]=contents
          if (kind!=='measured' || scope.kind!=='exhaustive' || !scope.axes) throw Error('Invalid slot trial')
          t={input,left,right,scope}
        }
        results.set(name,{result:witnessResult(t),scope:t.scope,domain:t.input})
      }
      if (witnessed.size) throw Error('Missing slot model')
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

// Read the projection in both directions. A named head can come from
// documentation alone, but no experiment can disappear from the verdict.
function checkFindings(k,heads,observations,modelBase,expectations) {
  const observed = groupRows(observations,t=>JSON.stringify(t.head))
  const seen = new Set()
  for (const [head,level,finding,role] of heads) {
    const h = JSON.stringify(head)
    if (seen.has(h)) throw Error('Duplicate carrier assessment '+k)
    seen.add(h)
    const rows = observed.get(h) ?? []
    const difference = rows.some(t=>t.result==='Counterexample')
    if (expectations && (!['Witness','Contrast'].includes(role) || rows.some(t=>t.role!==role)))
      throw Error('Inconsistent model expectation '+k+' '+h)
    if (expectations && role==='Contrast') {
      if (!rows.length || finding!==(difference?'Passed':'Falsified') ||
          level!==(difference?'Checked':modelBase==='Stated'?'Stated':'ByType'))
        throw Error('Inconsistent model finding '+k+' '+h)
      continue
    }
    const failed = difference
    if (modelBase && (!rows.length || failed!==(finding==='Falsified')))
      throw Error('Inconsistent model finding '+k+' '+h)
    if (failed && (finding!=='Falsified' || level!==(modelBase==='Stated'?'Stated':'ByType')))
      throw Error('Missing carrier failure '+k+' '+h)
    if (modelBase && !failed) {
      const best = ['Proved','Checked','Sampled','Vacuous'].find(s=>rows.some(t=>t.result===s))
      const expected = {Sampled:'SampleOnly',Vacuous:'Vacuous'}[best] ?? 'Passed'
      if (finding!==expected || level!==(expected==='Passed'?best:modelBase))
        throw Error('Unsupported model assessment '+k+' '+h)
    }
    if (['Checked','Proved'].includes(level) || finding==='Passed') {
      if (finding!=='Passed' || !rows.some(t=>t.result===level) || failed)
        throw Error('Unsupported carrier assessment '+k)
    }
  }
  for (const h of observed.keys())
    if (!seen.has(h)) throw Error('Missing observed carrier '+k+' '+h)
}

// Downloads may come from a different build. A proof must close every
// goal in the referenced symbol-indexed term, without relying on its text.
function proves({premises,expressions},steps) {
  const assumptions = premises.filter(p=>p.kind==='assuming').map(p=>p.contents)
  const equal = (a,b)=>JSON.stringify(a)===JSON.stringify(b)
  function check(d,x,y) {
    const c = d?.contents
    switch (d?.kind) {
      case 'reflexivity': return equal(x,y)
      case 'hypothesis': return Number.isInteger(c) && equal(assumptions[c],[x,y])
      case 'symmetry': return check(c,y,x)
      case 'congruence': return x.kind==='apply' && y.kind==='apply' && Array.isArray(c) && c.length===2 &&
        c.every((part,i)=>check(part,x.contents[i],y.contents[i]))
      default: return false
    }
  }
  return Array.isArray(steps) && steps.length>0 && steps.length===expressions.length-1 &&
    steps.every((d,i)=>check(d,expressions[i],expressions[i+1]))
}

// A counterexample survives any scope. Agreement requires both a
// declared domain and distinct values before it can raise support.
export function witnessResult({left,right,scope,input},term) {
  if (scope?.axes) {
    const {axes,evaluatedInputs,kind,proofSteps} = scope
    if (!['proof','exhaustive'].includes(kind) || !Array.isArray(axes) || !axes.length ||
        axes.some(d=>!Array.isArray(d) || d.some(x=>typeof x!=='string'||!x.trim())))
      throw Error('Invalid finite trial')
    const n = axes.reduce((n,d)=>n*d.length,1), m = Number(left)
    // First two distinct rows in product order, without expanding the product.
    const expected = n ? [axes.map(d=>d[0])] : []
    for (let i=axes.length-1;n && i>=0;i--) {
      const different = axes[i].find(v=>v!==axes[i][0])
      if (different!==undefined) { expected.push(expected[0].with(i,different)); break }
    }
    if (!input?.trim() || !Number.isSafeInteger(n) || !Number.isSafeInteger(m) ||
        String(n)!==right || String(m)!==left || m<0 || m>n || 'contents' in scope ||
        JSON.stringify(expected)!==JSON.stringify(evaluatedInputs))
      throw Error('Invalid finite trial')
    if (kind==='proof' && (m!==n || !term || !Array.isArray(proofSteps) || !proves(term,proofSteps)))
      throw Error('Invalid law derivation')
    if (m!==n) return 'Counterexample'
    return expected.length<2 ? 'Vacuous' : kind==='proof' ? 'Proved' : 'Checked'
  }
  if (scope?.kind === 'exhaustive' && scope.evaluatedInputs) {
    const xs = scope.evaluatedInputs
    const m = Number(left), n = Number(right)
    if (!input?.trim() || !Array.isArray(xs) || xs.some(x=>!x.trim()) || new Set(xs).size!==xs.length ||
        !Number.isSafeInteger(m) || !Number.isSafeInteger(n) || String(m)!==left || String(n)!==right ||
        m<0 || m>n || xs.length>Math.min(2,n) || (xs.length===0)!==(n===0) || 'contents' in scope)
      throw Error('Invalid finite trial')
    if (m!==n) return 'Counterexample'
    return xs.length===2 ? 'Checked' : 'Vacuous'
  }
  if (scope?.kind === 'proof' && (left !== right || !term || !proves(term,scope.contents[0])))
    throw Error('Invalid law derivation')
  if (left !== right) return 'Counterexample'
  if (!scope) return 'Sampled' // earlier snapshots carry no proof of coverage
  if (scope.kind === 'sampled') return 'Sampled'
  const [domain,contrast] = scope.contents
  if (!domain || !['exhaustive','proof'].includes(scope.kind)) throw Error('Unknown witness scope')
  if (!contrast || contrast[0] === contrast[1]) return 'Vacuous'
  return scope.kind === 'proof' ? 'Proved' : 'Checked'
}

function projectInteractions(source,concepts,observations,sources) {
  const at = (head,ref) => {
    const id = ownerId(ref.lawOwner)
    const law = concepts[id]?.laws.find(l => l.name === ref.lawName)
    const same = xs => JSON.stringify(xs) === JSON.stringify(head)
    const instance = concepts[id]?.instances.find(i => same(i.key))
    if (!law || !instance) throw Error('Missing interaction target '+JSON.stringify([ref,head]))
    const rows = observations.filter(t => ownerId(t.law.lawOwner) === id &&
      t.law.lawName === ref.lawName && same(t.head))
    const carrier = sources[id]?.status[ref.lawName].carriers?.find(c=>same(c.head))
    const statuses = {Falsified:'Counterexample',LazyOnly:'Up to laziness',Untested:'Open',
      Passed:carrier?.level,SampleOnly:'Sampled',Vacuous:'Vacuous'}
    const status = carrier ? statuses[carrier.finding] :
      ['Counterexample','Proved','Checked','Sampled','Vacuous'].find(s=>rows.some(t=>t.result===s)) ?? 'Open'
    const best = rows.find(t=>t.result===status)
    const reason = best ? [best.input,best.support.contents,
      best.result === 'Counterexample' && best.left+' ≠ '+best.right].filter(Boolean).join(' · ') : ''
    return {law:ref,claim:law.equation,reason,status,instance:instance.type}
  }
  const interactions = source.interactions.map(i => {
    const linked = new Set()
    const read = ref => {
      const key = JSON.stringify([ownerId(ref.lawOwner),ref.lawName])
      if (linked.has(key)) throw Error('Duplicate law in interaction')
      linked.add(key)
      return at(i.instance,ref)
    }
    const trips = p => p && {section:read(p.section),retraction:read(p.retraction)}
    return {...i,laws:i.laws.map(read),binary:trips(i.binary),unit:trips(i.unit)}
  })
  const disagreements = source.disagreements.map(d => {
    const evidence = at(d.instance,d.law)
    if (evidence.status !== 'Counterexample' || !evidence.reason) throw Error('Unbacked disagreement')
    return {...d,instance:evidence.instance.slice(d.left.class.length+1),evidence}
  })
  return {...source,interactions,disagreements}
}

export const ownerId = owner => owner.class ?? owner.presentation ?? owner.set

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
  const premises = expand(tree.premises), expressions = expand(tree.expressions)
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
      : env.legacy && r.kind === 'builtin' && scope.has(r.name) ? 'Function.' : ''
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
  write(join(expressions.map((e,i) => render(e,null,null,expressions.filter((_,j) => i !== j))),equality))
  const equation = spans.map(s => typeof s === 'string' ? s : s[1]).join('')
  const [dot,f,g] = binary(expressions[0])
  const inverse = !premises.length && expressions.length === 2 && dot && dot === env.dot &&
    head(f) && head(g) && head(expressions[1]) === env.identity
  return {name:tree.name,premises,expressions,identifiers,spans,equation,...(inverse ? {kind:'leftInverse'} : {})}
}
