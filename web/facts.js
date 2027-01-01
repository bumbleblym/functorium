
// One row per unsigned proposition. Polarity belongs to the assertion or
// trial. A contradiction requires the same subject, extent and precision.
const tagged = (kind,contents) => contents === undefined ? {kind} : {kind,contents}
const key = JSON.stringify
export const ownerId = owner => owner.class ?? owner.presentation ?? owner.set
export const lawId = ref => 'law/'+ownerId(ref.lawOwner)+'/'+ref.lawName

// Keep the whole claim distinct from a single carrier. A report about
// one head must not become the source for a result at a different head.
function cite(index,id,ref) {
  if (!index.has(id)) index.set(id,new Map())
  index.get(id).set(ref[0],ref)
}
export const uniqueRefs = refs => [...new Map(refs.map(r=>[r[0],r])).values()]
export const traces = (index,...ids) => uniqueRefs(ids.flatMap(id => [...index.get(id)?.values() ?? []]))
export const carrierSources = (index,law,head) =>
  traces(index,key([lawId(law)]),key([lawId(law),head]))
export const modelSources = (index,owner,id) => traces(index,key(['model',owner,id]))
const sameEdition = (versions,about) =>
  Object.entries(about ?? {}).every(([pkg,v])=>versions[pkg] === v)

export function agreement({attributions,evidence},versions) {
  const reports = attributions.filter(([,a])=>a.review && a.polarity==='Fails')
  const relevant = reports.filter(([,a])=>sameEdition(versions,a.about))
  const failed = evidence.some(([,,left,right])=>left!==right)
  if (relevant.length) return failed ? 'Reported and reproduced' : 'Reported but not reproduced'
  if (failed) return 'Found but unreported'
  if (reports.length) return 'Reported for another version'
}

// Rebuild the article and experiment indices used by the inspector.
export function sourceViews(data) {
  if (!/^[0-9a-f]{40}$/.test(data.nixpkgs)) throw Error('Missing locked package set')

  const {facts,...book} = data.lawBook
  if (!facts || ['claims','statements','observations','works','modules'].some(k=>k in book))
    throw Error('Expected a proposition index')
  const {readings,propositions,pending} = facts
  const modules = [], works = [], statements = [], observations = [], quotations = [], claims = []
  const candidates = new Map(), origins = new Map()
  const sources = new Map(), conflicts = [], reports = []
  const passage = (p,local=false)=>{
    if (!p.quotationTextAt.trim() || local===!!p.position) throw Error('Invalid source passage')
    const items = []
    const [address, revision] = p.sourceRef
    if (!address || sources.has(address) || !Number.isInteger(revision) || revision < 1)
      throw Error('Invalid source reference')
    sources.set(address,{p,items,local})
    if (local) return {sourceRef:p.sourceRef,rationale:p.quotationTextAt,conclusions:items}
    let i = quotations.indexOf(p.quotationTextAt)
    if (i<0) i=quotations.push(p.quotationTextAt)-1
    return [i,items,p.position,p.sourceRef]
  }
  const ps = xs=>xs?.map(p=>passage(p)) ?? null
  const pairs = xs=>xs.map(([k,x])=>[k,ps(x)])
  let localRead = false
  for (const {package:pkg,version,module:m,document:d,functorium} of readings) {
    if (m) {
      modules.push([pkg,{...m,header:ps(m.header),sections:pairs(m.sections),
        classes:m.classes.map(c=>({...c,doc:ps(c.doc),methods:pairs(c.methods)})),
        instances:pairs(m.instances),additional:m.additional.map(([k,x,ms])=>[k,ps(x),pairs(ms)]),
        functions:pairs(m.functions)}])
    } else if (d) works.push({...d,entries:pairs(d.entries)})
    else {
      if (localRead || !functorium.length) throw Error('Empty or duplicate local reading')
      localRead=true
      const replaced=new Map(functorium.map(r=>[r.supersedes,r]))
      for (const {date,basis,entry} of functorium) {
        if (typeof date!=='string') throw Error('Missing observation date')
        const row = passage(entry,true)
        const [id]=entry.sourceRef
        if (replaced.has(id)) sources.get(id).superseded=replaced.get(id)
        statements.push({...row,date,basis})
      }
    }
  }
  if (!localRead) throw Error('Missing Functorium reading')
  for (const row of propositions) {
    const {proposition:p,attributions,evidence:ts} = row
    const introduction=p.kind==='hierarchy' && p.contents.kind==='introduce'
    const as = attributions.filter(([i])=>{
      const replacement=sources.get(i)?.superseded
      return !replacement || (introduction && !replacement.basis)
    })
    if (!as.length && attributions.length && !ts.length) continue
    if (row.candidates) {
      if (p.kind!=='hierarchy' || p.contents.kind!=='fillSlot') throw Error('Misplaced slot trials')
      candidates.set(p.contents.contents[0],row.candidates)
    }
    const [owner,extent,precision] = p.kind==='hierarchy'?[]:p.contents, model = p.kind==='modelAt'
    const hs = model ? [[extent]] : extent?.kind==='heads' ? extent.contents : []
    const head = hs[0]
    const polarity = new Set()
    for (const [i,c] of as) {
      const {items,local} = sources.get(i) ?? {}
      const {attitude,review,witness,original} = c
      const positive = c.polarity==='Holds'
      if (!items || !['Requires','Recommends','States'].includes(attitude) ||
          !['Holds','Fails'].includes(c.polarity)) throw Error('Invalid attribution')
      const ref = sources.get(i).p.sourceRef
      if (p.kind==='lawAt') {
        const id = lawId(owner)
        cite(origins,id,ref)
        if (hs.length) for (const h of hs) cite(origins,key([id,h]),ref)
        else cite(origins,key([id]),ref)
      }
      if (model) {
        cite(origins,owner,ref)
        cite(origins,key(['model',owner,witness]),ref)
      }
      if (sameEdition(data.packages,c.about)) polarity.add(c.polarity)
      if (model && local && witness && witness!==['model',owner,extent].join('/')) {
        items.push(tagged('proposes',tagged('usesWitness',[owner,witness,positive?'Witness':'Contrast'])))
        continue
      }
      if (p.kind==='hierarchy') {
        items.push(tagged('proposes',p.contents))
      }
      else if (p.kind==='methodType') items.push(tagged('statedType',p.contents))
      else if (p.kind==='instanceAt') items.push(tagged('statedInstance',p.contents))
      else if (model) {
        items.push(tagged('models',[owner,extent,positive?'Witness':'Contrast']))
      } else if (p.kind!=='lawAt') throw Error('Unknown proposition')
      else if (local && original) items.push(tagged('original',[owner,...original]))
      else if (local && witness) items.push(tagged('supports',[witness,owner,positive?'Agrees':'Differs']))
      else if (!local && review) {
        const names = hs.map(([h])=>{
          const type = data.atlas.namedHeads[h]
          return type ? [type.key,type.arguments,type.base] : [h,[],h]
        })
        const wording = witness ? tagged('denial',[witness])
          : attitude==='States' ? tagged(positive?'stated':'reported',names)
          : precision==='ModuloLaziness' ? tagged('upToLaziness',names)
          : hs.length ? tagged(positive?'only':'failsAt',names)
          : tagged(attitude==='Requires'?'required':'ideal')
        items.push(tagged('written',[owner,wording,review]))
      } else throw Error('Attribution at wrong source')
    }
    for (const [support,input,left,right,scope] of ts) {
      polarity.add(left===right?'Holds':'Fails')
      observations.push({subject:model?{proposal:owner}:owner,instance:head,support,input,left,right,scope})
    }
    if (polarity.size>1) conflicts.push(p)
    if (p.kind==='lawAt' && head) {
      const status = agreement({...row,attributions:as},data.packages)
      if (status) reports.push({ref:owner,head,status})
    }
  }
  const ids = new Map()
  for (const {items,local,p,superseded} of sources.values()) {
    if (superseded) continue
    if (p.coverageNotes.some(n=>!(local && n.kind==='judges') && !['omitted','outside','summary','explains'].includes(n.kind)))
      throw Error('Invalid coverage note')
    for (const {kind,contents} of p.coverageNotes) {
      if (kind==='judges') {
        const [law,head]=contents
        cite(origins,lawId(law),p.sourceRef)
        cite(origins,key([lawId(law),head]),p.sourceRef)
      }
      if (kind==='explains') cite(origins,'explains/'+contents,p.sourceRef)
    }
    items.push(...p.references.map(pair=>tagged('refers',pair)),...p.coverageNotes)
    if (!items.length) throw Error('Empty passage')
    if (!local) for (const [i,d] of items.entries()) {
      if (!ids.has(key(d))) ids.set(key(d),claims.push(d)-1)
      items[i]=ids.get(key(d))
    }
  }
  for (const {basis,conclusions} of statements) {
    if (conclusions.some(d=>d.kind==='proposes' && d.contents.kind==='introduce') &&
        !(basis?.kind==='designNotes' && !Object.hasOwn(basis,'contents') ||
          basis?.kind==='firstCommit' && typeof basis.contents==='string'))
      throw Error('Invalid introduction basis')
  }
  return {...data,origins,candidates,conflicts,reports,lawBook:{...book,modules,works,statements:statements.filter(s=>s.conclusions.length),claims,quotations,observations,pending}}
}

// One quotation may assert several claims.
function claims(rows) {
  return rows.flatMap(row => row.assertions.map(assertion => ({passage:row.quotationText, ...assertion})))
}

export function* projectReadings(record) {
  for (const { name: pkg, version, modules } of record.packages) {
    const row = (kind, contents, entries) => ({
      source: { kind: 'haddock', contents: [pkg, version, { kind, contents }] }, entries,
    })
    for (const module of modules) {
      yield row('moduleHeader', module.name, claims(module.header))
      for (const [key, entries] of module.sections)
        yield row('moduleSection', [module.name,key], claims(entries))
      for (const [cls,doc,methods] of module.additional ?? []) {
        if (doc) yield row('otherClassDoc',[module.name,cls],claims(doc))
        for (const [n,ps] of methods)
          if (ps) yield row('otherMethodDoc',[module.name,cls,n],claims(ps))
      }
      for (const [name,ps] of module.instances ?? [])
        yield row('instanceDoc',[module.name,name],claims(ps))
      for (const [name,ps] of module.functions ?? [])
        if (ps) yield row('functionDoc',[module.name,name],claims(ps))
      for (const { name, doc, methods } of module.classes) {
        yield row('classDoc', name, claims(doc))
        for (const [method, ps] of methods) yield row('methodDoc', [name, method], claims(ps))
      }
    }
  }
  for (const { citation, entries } of record.documents) {
    const locations = new Map()
    for (const [at, entry] of entries) {
      const key = JSON.stringify(at)
      if (!locations.has(key)) locations.set(key, [at, []])
      locations.get(key)[1].push(...claims(entry))
    }
    for (const [at, claims] of locations.values()) {
      yield {source:{kind:'document',contents:[citation,at]}, entries:claims}
    }
  }
}

export const edgeKey = (a,b) => 'edge/' + a + '/' + b
// A proposal has the same identity and sources in the comparison and the
// interactive hierarchy. Only the latter needs a navigation target.
export function proposalIndex(catalogue,pinLink=()=>[]) {
  const { hierarchy, lawBook } = catalogue
  const bases = hierarchy.projection.operationSlots
  const candidates = new Map()
  const retired = new Set()
  const adjunctions = new Map(), familySources = new Map()
  const claims = new Map(), rationales = new Map(), optics = []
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
  if (hierarchy) {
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

  return {bases,candidates,retired,adjunctions,familySources,claims,rationales,optics,proposedOn}
}

// This projection is independent of the journeys. In particular, hiding a
// research note or folding it into another note cannot erase its reasoning.
export function findingFacts(c, findings=c.findings, proposals=proposalIndex(c).claims,
                             readings=projectReadings(c.lawRecord)) {
  const carriers=[], models=[], research=[]
  const refs = (...ids) => uniqueRefs([...traces(c.origins,...ids),
    ...ids.flatMap(id=>proposals.get(id)?.sources.map(s=>s.sourceRef)??[])])
  const requireTrace = (rows,row) => {
    if (!row.sourceRefs.length) throw Error('No judgement for '+key(row.id))
    rows.push(row)
  }
  for (const [law] of c.lawAssessment) {
    const id=ownerId(law.lawOwner)
    const status=(c.lawSources[id]?.status??c.lawCredits[id])[law.lawName]
    for(const {head,level,finding,sourceRefs} of status.carriers)
      requireTrace(carriers,{id:[law,head],level,status:finding,sourceRefs})
  }

  const trials = Map.groupBy(c.proposalCases,t=>key([t.key,t.head]))
  for (const [id,p] of proposals) for (const [head,level,status,role] of p.assessment[3]) {
    const declared = p.sources.map(s=>s.sourceRef)
    const observed = trials.get(key([id,head])) ?? []
    requireTrace(models,{id:[id,head],level,status,role,
      sourceRefs:uniqueRefs([...declared,...observed.flatMap(t=>t.sourceRefs)])})
  }

  const {relations}=findings.review
  const checked=new Set()
  const slots=new Map(Object.values(c.atlas.parallel.slots).flatMap(s=>s.trials)
    .map(t=>[key([t.domain.carrier,t.law.lawName,...t.methods]),lawId(t.law)]))
  const positions=Map.groupBy(c.lawBook.shapeTrials,t=>lawId(t.law))
  const contexts=Map.groupBy(findings.notes.filter(n=>n.place.kind==='context'),n=>n.place.parent)
  const cite = address => 'law/'+address.join('/')
  for (const n of findings.notes) {
    const r=relations[n.slug]??{}
    const laws=(r.laws??[]).map(cite), shapes=(r.positions??[]).map(cite)
    const tested=(r.trials??[]).map(k=>slots.get(key(k)))
    if (tested.includes(undefined)) throw Error('Missing trial for '+n.slug)
    const claims=[...new Set([...n.cites,...laws,...shapes,...tested,
      ...(r.modelsFor?[r.modelsFor]:[]),...(contexts.get(n.slug)??[]).flatMap(x=>x.cites)])].sort()
    const checks=n.evidence.some(id=>findings.experiments[id]) || laws.length || tested.length ||
      shapes.some(id=>positions.has(id)) || r.modelsFor || r.axes
    const status=findings.derivations[n.slug]?.length?'Proved':checks?'Checked':n.basis==='Argument'?'Argued':'Conjectured'
    for(const id of laws) checked.add(id)
    requireTrace(research,{id:'note/'+n.slug,kind:n.place.kind==='erratum'?'ClassErratum':n.category,
      subject:n.subject,claims,status,sourceRefs:refs(...claims)})
  }
  for (const [subject,r] of Object.entries(relations)) if (r.model) {
    const id='class/'+subject
    requireTrace(research,{id,kind:'Class',subject,claims:[id],status:'Checked',sourceRefs:refs(id)})
  }
  for (const report of c.reports) {
    const id=lawId(report.ref)
    if (checked.has(id) || report.status==='Reported but not reproduced') continue
    if (!c.lawCases.some(t=>lawId(t.law)===id && t.result==='Counterexample')) continue
    checked.add(id)
    requireTrace(research,{id,kind:'Law',subject:ownerId(report.ref.lawOwner),claims:[id],status:'Checked',sourceRefs:refs(id)})
  }
  for (const {entries} of readings) for (const entry of entries) if (isErratum(entry)) {
    const ref = entry.disposition.contents
    requireTrace(research,{id:erratumId(entry),kind:'LawErratum',subject:ownerId(ref.lawOwner),
      claims:[lawId(ref)],status:'Argued',sourceRefs:[entry.sourceRef]})
  }
  return {research,carriers,models}
}
export const isErratum=entry=>entry.reasons?.some(r=>r.kind==='erratum')
export function erratumId({disposition:{contents:law},pin,firstLine}) {
  return ['erratum',ownerId(law.lawOwner),law.lawName,...pin.contents,firstLine].join('/')
}
