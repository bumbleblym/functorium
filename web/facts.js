import schemaVersion from './schema.json' with { type: 'json' }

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
  if (data.schemaVersion !== schemaVersion) throw Error('Unsupported catalogue version')

  const {facts,...book} = data.lawBook
  if (!facts || ['claims','statements','observations','works','modules'].some(k=>k in book))
    throw Error('Expected a proposition index')
  const {readings,propositions,pending} = facts
  const modules = [], works = [], statements = [], observations = [], quotations = [], claims = []
  const candidates = new Map(), reuses = []
  const sources = [], identities = new Set(), witnesses = new Set(), conflicts = [], reports = []
  const passage = (p,local=false)=>{
    if (!p.quotationTextAt.trim() || local===!!p.position) throw Error('Invalid source passage')
    const items = []
    sources.push({p,items,local})
    if (local) return {rationale:p.quotationTextAt,conclusions:items}
    let i = quotations.indexOf(p.quotationTextAt)
    if (i<0) i=quotations.push(p.quotationTextAt)-1
    return [i,items,p.position]
  }
  const ps = xs=>xs?.map(p=>passage(p)) ?? null
  const pairs = xs=>xs.map(([k,x])=>[k,ps(x)])
  let localRead = false
  for (const {package:pkg,version,module:m,document:d,functorium} of readings) {
    // This order is the Traversable instance of ModuleF and ClassF.
    if (m) {
      if (version!==data.packages[pkg]) throw Error('Reading version drift')
      modules.push([pkg,{...m,header:ps(m.header),sections:pairs(m.sections),
        classes:m.classes.map(c=>({...c,doc:ps(c.doc),methods:pairs(c.methods)})),
        instances:pairs(m.instances),additional:m.additional.map(([k,x,ms])=>[k,ps(x),pairs(ms)]),
        functions:pairs(m.functions)}])
    } else if (d) works.push({...d,entries:pairs(d.entries)})
    else {
      if (localRead || !functorium.length) throw Error('Empty or duplicate local reading')
      localRead=true
      for (const {date,versions,entry} of functorium) {
        const day=new Date(date)
        if (!date || !Number.isFinite(+day) || day.toISOString().slice(0,10)!==date ||
            !versions || typeof versions!=='object' || Array.isArray(versions) ||
            Object.values(versions).some(v=>!/^(\d+\.)*\d+$/.test(v)))
          throw Error('Invalid local observation date or versions')
        statements.push({...passage(entry,true),date,versions})
      }
    }
  }
  if (!localRead) throw Error('Missing Functorium reading')
  for (const row of propositions) {
    const {proposition:p,attributions:as,evidence:ts} = row
    if (!as.length || identities.has(key(p))) throw Error('Empty or duplicate proposition')
    identities.add(key(p))
    if (row.candidates) {
      if (p.kind!=='hierarchy' || p.contents.kind!=='fillSlot') throw Error('Misplaced slot trials')
      candidates.set(p.contents.contents[0],row.candidates)
    }
    const [owner,extent,precision] = p.kind==='hierarchy'?[]:p.contents, model = p.kind==='modelAt'
    const hs = model ? [[extent]] : extent?.kind==='heads' ? extent.contents : []
    if (extent?.kind==='heads' && (!hs.length || hs.some((h,i)=>!h.length ||
        (i && h.join('\0')<=hs[i-1].join('\0'))))) throw Error('Unordered proposition heads')
    const head = hs[0]
    const polarity = new Set(), linked = new Map()
    for (const [i,c] of as) {
      const {items,local} = sources[i] ?? {}
      const {attitude,review,witness,original} = c
      const positive = c.polarity==='Holds'
      if (!items || !['Requires','Recommends','States'].includes(attitude) ||
          !['Holds','Fails'].includes(c.polarity)) throw Error('Invalid attribution')
      if (sameEdition(data.packages,c.about)) polarity.add(c.polarity)
      if (model && local && witness && witness!==['model',owner,extent].join('/')) {
        reuses.push([witness,extent])
        items.push(tagged('proposes',tagged('usesWitness',[owner,witness,positive?'Witness':'Contrast'])))
        continue
      }
      if (witness) {
        if (witnesses.has(witness)) throw Error('Duplicate witness link')
        witnesses.add(witness)
        linked.set(witness,c)
      }
      if (p.kind==='hierarchy') {
        if (p.contents.kind==='usesWitness') throw Error('Witness in proposition')
        items.push(tagged('proposes',p.contents))
      }
      else if (model) {
        if (!local || witness!==['model',owner,extent].join('/')) throw Error('Invalid model attribution')
        items.push(tagged('models',[owner,extent,positive?'Witness':'Contrast']))
      } else if (p.kind!=='lawAt') throw Error('Unknown proposition')
      else if (local && original) items.push(tagged('original',[owner,...original]))
      else if (local && witness) items.push(tagged('supports',[witness,owner,positive?'Agrees':'Differs']))
      else if (!local && review) {
        const names = hs.map(([h])=>{const [n,...args]=h.split(' ');return [n,args]})
        const wording = witness ? tagged('denial',[witness])
          : attitude==='States' ? tagged(positive?'stated':'reported',names)
          : precision==='ModuloLaziness' ? tagged('upToLaziness',names)
          : hs.length ? tagged(positive?'only':'failsAt',names)
          : tagged(attitude==='Requires'?'required':'ideal')
        items.push(tagged('written',[owner,wording,review]))
      } else throw Error('Attribution at wrong source')
    }
    for (const [support,input,left,right,scope] of ts) {
      const a = linked.get(support)
      if (!a || hs.length!==1 || (!model && (precision!=='Strictly' || (left===right)!==(a.polarity==='Holds'))))
        throw Error('Unlinked evidence '+support)
      linked.delete(support)
      polarity.add(left===right?'Holds':'Fails')
      observations.push({subject:model?{proposal:owner}:owner,instance:head,support,input,left,right,scope})
    }
    if (linked.size) throw Error('Missing linked evidence')
    if (polarity.size>1) conflicts.push(p)
    if (p.kind==='lawAt' && head) {
      const status = agreement(row,data.packages)
      if (status) reports.push({ref:owner,head,status})
    }
  }
  const evaluated = new Map(observations.filter(o=>!o.subject.proposal).map(o=>[o.support,o.instance.join(' ')]))
  for (const [witness,carrier] of reuses)
    if (evaluated.get(witness)!==carrier) throw Error('Model and trial disagree on carrier')
  const ids = new Map()
  for (const {items,local,p} of sources) {
    if (p.coverageNotes.some(n=>!['omitted','outside','summary','explains'].includes(n.kind)))
      throw Error('Invalid coverage note')
    items.push(...p.references.map(pair=>tagged('refers',pair)),...p.coverageNotes)
    if (!items.length) throw Error('Empty passage')
    if (!local) for (const [i,d] of items.entries()) {
      if (!ids.has(key(d))) ids.set(key(d),claims.push(d)-1)
      items[i]=ids.get(key(d))
    }
  }
  const introduced = new Map()
  for (const {date,conclusions} of statements) for (const d of conclusions)
    if (d.kind==='proposes' && d.contents.kind==='introduce') introduced.set(d.contents.contents[0],date)
  for (const {date,versions,conclusions} of statements) {
    const solo = conclusions.length===1 && conclusions[0].kind==='proposes' && conclusions[0].contents.kind==='introduce'
    if (!solo && !Object.keys(versions).length) throw Error('Missing observation edition')
    function checkNames(value) {
      if (typeof value==='string') {
        for (const n of value.split('/')) if (introduced.get(n)>date)
          throw Error('Statement on '+date+' predates '+n)
      } else if (value && typeof value==='object') Object.values(value).forEach(checkNames)
    }
    for (const d of conclusions) {
      if (d.kind==='proposes') checkNames(d.contents.contents)
      if (d.kind==='original' || d.kind==='supports' || d.kind==='models') checkNames(d.contents)
    }
  }
  return {...data,candidates,conflicts,reports,lawBook:{...book,modules,works,statements,claims,quotations,observations,pending}}
}
