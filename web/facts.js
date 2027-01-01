
// One row per unsigned proposition. Polarity belongs to the assertion or
// trial. A contradiction requires the same subject, extent and precision.
const tagged = (kind,contents) => contents === undefined ? {kind} : {kind,contents}
const key = JSON.stringify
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
  const candidates = new Map()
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
  return {...data,candidates,conflicts,reports,lawBook:{...book,modules,works,statements:statements.filter(s=>s.conclusions.length),claims,quotations,observations,pending}}
}
