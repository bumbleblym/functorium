// Adapt the portable catalogue to the existing graph and inspector.
import { projectCatalogue, ownerId, parentIndex } from './laws.js'
import { unpackViews } from './columns.js'
import views from './views.json' with { type: 'json' }

export const catalogue = projectCatalogue(unpackViews(views))
const { concepts, packages, relationships, comparisons } = catalogue
export const lawCredits = catalogue.lawCredits
const lawSets = new Map(catalogue.lawSets?.map(set => [set.id, set.conditions]))
// Index the audit once, including readings with no equations and citations
// from another class. The catalogue stores each passage only at its source.
export function lawAddress(ref) {
  return [ownerId(ref.lawOwner),ref.lawName]
}

const pins = new Map(catalogue.lawRecord?.documents?.map(d => [d.citation,d.pin]))
export function edition(citation) {
  return pinLink(pins.get(citation))
}
export function targetLink({kind,contents}) {
  if (kind === 'pinned') return pinLink(contents)
  if (kind === 'packageFile') {
    const [pkg,path] = contents
    const version = pkg+'-'+packages[pkg]
    return [version+' · '+path,'https://hackage-content.haskell.org/package/'+version+'/src/'+path]
  }
}
export function pinLink(pin,url,line,passage) {
  const {kind,contents:key} = pin ?? {}
  const identifier = Array.isArray(key) ? key[0] : key
  switch (kind) {
    case 'moduleSource': {
      const [pkg,version,name] = key
      // Hackage gives a block comment one line anchor. The exact text
      // fragment also reaches quotations starting inside that block.
      const text = passage ? ':~:text='+encodeURIComponent(passage).replaceAll('-', '%2D') : ''
      return [name+' · '+pkg+' '+version+(line ? ' · L'+line : ''),
        'https://hackage-content.haskell.org/package/'+pkg+'-'+version+'/docs/src/'+name+'.html'+(line ? '#line-'+line+text : '')]
    }
    case 'releaseFile': {
      const [pkg,version,path] = key
      return [pkg+' '+version+' · '+path,'https://hackage-content.haskell.org/package/'+pkg+'-'+version+'/src/'+path]
    }
    case 'arXiv': return ['arXiv ' + identifier, 'https://arxiv.org/abs/' + identifier]
    case 'doi': return ['DOI ' + identifier, 'https://doi.org/' + identifier]
    case 'retrieved': {
      const [page,date,archive,digest] = key
      return ['Retrieved '+date+(digest ? ' · SHA-256 '+digest : ''),archive ?? page]
    }
    case 'archived': return ['Archived ' + key[0], key[1]]
    case 'gitRevision': return [key[2]+' · '+key[1].slice(0,12), key[0]+'/blob/'+key[1]+'/'+key[2]+(line ? '#L'+line : '')]
    case 'release': return [key.join(' '), url ?? 'https://hackage.haskell.org/package/'+key.join('-')]
  }
}

export function citationTitle({title,authors,year}, at) {
  const work = title + (authors.length ? ' · ' + authors.join(' & ') : '') + (year ? ' (' + year + ')' : '')
  return at ? work + ' · ' + at.kind[0].toUpperCase() + at.kind.slice(1) + ' ' + at.contents : work
}

// One quotation may assert several claims.
function claims(rows) {
  return rows.flatMap(row => row.assertions.map(assertion => ({passage:row.quotationText, ...assertion})))
}

function* projectReadings(record) {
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

export const lawReadings = [...projectReadings(catalogue.lawRecord)]
// Inverse of the Written relation. Deduplicate source locations, retaining
// every independent quotation in the source itself.
export const lawLocations = new Map()
const readings = new Map(), sections = new Map()
// A class can point to a reading whose entire content lies outside
// the law language. Retain it even when there is no Written relation.
const citedBy = new Map()
for (const {source, entries} of lawReadings) {
  const location = source.kind === 'haddock' && source.contents[2]
  if (location?.kind !== 'classDoc') continue
  for (const {disposition:d} of entries) {
    if (d.kind !== 'refers' || d.contents[0].kind !== 'documentTarget') continue
    const url = d.contents[0].contents.url
    if (!citedBy.has(url)) citedBy.set(url, new Set())
    citedBy.get(url).add(location.contents)
  }
}
const quotations = new Map()
export const quotesFor = (owner,law) => quotations.get(owner)?.get(law) ?? []
for (const reading of lawReadings) {
  const { source, entries } = reading
  const [pkg,,location] = source.contents
  const at = source.kind === 'document' ? {kind:'publication',contents:source.contents} : location
  const owners = new Set(source.kind === 'document' ? citedBy.get(pkg.url) : [])
  // A document can address multiple presentations at different locations.
  // Its written claims identify which owners get this particular reading.
  if (location?.kind === 'methodDoc') owners.add(location.contents[0])
  else if (location?.kind === 'classDoc') owners.add(location.contents)
  else if (['moduleSection','moduleHeader','instanceDoc','functionDoc','otherClassDoc','otherMethodDoc'].includes(location?.kind)) {
    const [module] = location.kind === 'moduleHeader' ? [location.contents] : location.contents
    for (const [id,c] of Object.entries(concepts)) if (c.package === pkg && c.module === module) {
      owners.add(id)
    }
  }
  for (const entry of entries) {
    const {disposition} = entry
    if (disposition.kind === 'written') {
      const [owner,name] = lawAddress(disposition.contents)
      if (entry.pin) {
        if (!quotations.has(owner)) quotations.set(owner,new Map())
        const byLaw = quotations.get(owner)
        if (!byLaw.has(name)) byLaw.set(name,[])
        byLaw.get(name).push(entry)
      }
      if (location?.kind === 'moduleSection' && concepts[owner]?.module === location.contents[0]) {
        const excerpt = catalogue.lawBook?.articles[owner]?.[1]
        if (excerpt?.kind !== 'forLaw' || excerpt.contents === name) {
          if (!sections.has(owner)) sections.set(owner,new Set())
          sections.get(owner).add(location.contents[1])
        }
      }
      owners.add(owner)
      if (!lawLocations.has(owner)) lawLocations.set(owner,new Map())
      const byName = lawLocations.get(owner)
      if (!byName.has(name)) byName.set(name,[])
      const refs = byName.get(name)
      if (at && !refs.includes(at)) refs.push(at)
    }
  }
  for (const id of owners) {
    if (!readings.has(id)) readings.set(id, [])
    readings.get(id).push(reading)
  }
}
export const sourceRoots = Object.fromEntries(
  Object.entries(packages).map(([pkg, version]) => [pkg, pkg + '-' + version]),
)
export const papers = catalogue.lawRecord?.documents
  ?.filter(d => d.kind === 'Paper')
  .map(({citation}) => ({title: citationTitle(citation), url: edition(citation)[1]}))
  ?? Object.values(concepts).filter(c => c.source?.kind === 'paper').map(c => c.source)
export const contrasts = comparisons.map(({ left, right, text }) => [left, right, text])
export const entries = Object.create(null)
export const pairings = Object.create(null)
export const structuralLinks = []
export const { atlas } = catalogue
export const declarations = atlas.superclasses
// Keep quantified constraints in class headers and in the downloaded atlas.
// A class slot stands for the class on its own variables.
export const classParents = declarations.filter(edge => edge.classParent)
const parents = parentIndex(concepts, classParents)

function moduleUrl(id) {
  const c = concepts[id]
  const mod = c.module.replaceAll('.', '-')
  return (
    'https://hackage-content.haskell.org/package/' + sourceRoots[c.package] + '/docs/' + mod + '.html#t:' + c.occurrence
  )
}

for (const [id, c] of Object.entries(concepts)) {
  const source = c.source
  entries[id] = {
    id,
    paper: source?.kind === 'paper',
    op: c.operations.join(' · '),
    kind: c.kind,
    pkg: c.package,
    mod: source?.citation ? citationTitle(source.citation,source.location) : c.module ?? source.title ?? source.id,
    url: source?.citation ? edition(source.citation)[1] : source?.citation?.url ?? source?.url ?? moduleUrl(source?.id ?? id),
    parents: parents.get(id),
    description: c.description,
    def: c.definition,
    inferred: c.inferredBinders,
    alt: c.alternative,
    lawSource: catalogue.lawSources?.[id],
    version: packages[c.package],
    section: sections.get(id)?.size === 1 ? [...sections.get(id)][0] : catalogue.lawSources?.[id]?.section,
    credits: catalogue.lawSources?.[id]?.status ?? lawCredits?.[id],
    readings: readings.get(id),
    cases: catalogue.lawCases?.filter(row => lawAddress(row.law)[0] === id) ?? [],
    laws: c.laws.map(law => [law,
      (law.premises ?? []).filter(p => p.kind === 'transformation' && lawSets.has(p.contents[0]))
        .map(({ contents: [id] }) => [id, lawSets.get(id)])]),
    instances: c.instances.map(({ type, description }) => [type, description]),
    example: c.example.code,
    imp: c.example.imports,
    detail: c.detail,
  }
}

for (const r of relationships) {
  switch (r.kind) {
    case 'equivalence':
      pairings[r.classId] = r.presentationId
      structuralLinks.push({
        kind: r.kind,
        from: r.classId,
        to: r.presentationId,
        reason: 'Equivalent presentation. ' + r.assumptions,
      })
      break
    case 'conceptual':
      structuralLinks.push(r)
      break
    default:
      throw new Error('Unknown relationship kind')
  }
}

// All views use the same component identities. A coordinate describes
// one presentation, while provisions point to the whole operation.
export const slices = new Map(atlas.slices.map(s => [s.id, s]))
export const operations = new Map(atlas.operations.map(o => [o.id, { ...o, edges: [], slices: [] }]))
// A previously separate component may now share a different public key.
// Keep every qualified method anchor routable after such a merge.
const methodAnchors = new Map()
export const operationId = key => operations.get(key)?.id ?? methodAnchors.get(key)
const operationsByClass = new Map(Object.keys(entries).map(id => [id, new Set()]))
for (const edge of atlas.provisions) {
  if (edge.basis === 'declared') methodAnchors.set('method/' + edge.class + '.' + edge.witness, edge.operation)
  operations.get(edge.operation).edges.push(edge)
  operationsByClass.get(edge.class).add(edge.operation)
}
for (const slice of atlas.slices) {
  const ids = slice.cells ? slice.cells.flatMap(c => [c.operation, c.unit]) : slice.rows.map(r => r.operation)
  for (const id of new Set(ids)) operations.get(id).slices.push(slice.id)
}
// The compiler orders cube witnesses with the mapping class first.
// Other operations retain the order of their first provision per class.
for (const cell of slices.get('cube').cells) {
  operations.get(cell.operation).providers = cell.providers
  operations.get(cell.unit).providers = cell.unitProviders
}
for (const op of operations.values()) {
  op.providers ??= [...new Set(op.edges.map(e => e.class))]
}

export const providersOf = id => operations.get(id)?.providers ?? []
export const operationsOf = id => operationsByClass.get(id)

// Keep each curated reason, and attach the actual common operations to
// class extensions. Shared signatures do not assert dictionary agreement.
for (const link of structuralLinks) {
  if (link.basis !== 'extension' || entries[link.from].kind !== 'class') continue
  link.evidence = [...operationsOf(link.from)].filter(id => operationsOf(link.to).has(id))
}

// An occurrence is local to one class and head. The model belongs to
// the same assessment shown in Orion. Never promote an untested gap.
export function separators(from,to) {
  return atlas.contextGaps.filter(r=>r.from===from && r.to===to).map(
    ({head,fromIndex,toIndex,missing,notCompared,evidence=[]})=>{
      const declaration = (id,i)=>concepts[id].instances.filter(r=>
        r.key.length===head.length && r.key.every((v,n)=>v===head[n]))[i].type
      const models = evidence.map(id=>{
        const t = catalogue.proposalCases.find(t=>t.supportId===id)
        const [,level] = catalogue.hierarchy.projection.assessments[t.key][3]
          .find(([head])=>JSON.stringify(head)===JSON.stringify(t.head))
        return {id,level,model:t.model,reason:t.scope}
      })
      return {head,missing,notCompared,models,from:declaration(from,fromIndex),to:declaration(to,toIndex)}
    })
}
