// Both sides use this codec. Check the inverse against the authored trees,
// including unvisited slots, empty readings, batch receipts and older editions.
import assert from 'node:assert/strict'
import {storedJudgements} from './references.mjs'
import { json, checked, parse } from './text.mjs'

const ordered = xs => xs.map(json).sort().map(s => JSON.parse(s))
const own = (x, name) => Object.hasOwn(x, name)
const moduleId = r => [r.package, r.version, r.module.name]
const docId = d => [d.documentId, d.pin]
const tables = ['sections', 'functions', 'instances']

// A pending target survives a visit. The reading adds a document line.
// A slot likewise gains a visit, without replacing an earlier line.
export function recordFacts(record) {
  const facts = []
  const add = (key, value = true) => facts.push([key, value])
  const slot = (key, rows) => {
    add(['slot', ...key])
    if (rows === null) return
    add(['visited', ...key])
    for (const {address, ...passage} of rows) add(['passage', address], {slot:key, passage})
  }
  for (const key of record.unread) add(['target', ...key])
  for (const partition of ['readings','archive']) for (const r of record[partition]) {
    const id = r.document ? ['document', ...docId(r.document)] :
      r.module ? ['module', ...moduleId(r)] : ['functorium']
    if (partition === 'archive') add(['archived', ...id])
    if (r.functorium) {
      add(id)
      for (const {entry:{address,...passage}, ...observation} of r.functorium)
        add(['passage',address], {slot:id, passage, observation})
    } else if (r.document) {
      const {documentId,pin,entries,...meta} = r.document
      add(['target',documentId,pin])
      add(id,meta)
      for (const [where, rows] of entries) slot([...id,where],rows)
    } else {
      add(id)
      const m = r.module
      slot([...id,'header'],m.header)
      for (const tab of tables) for (const [subject,rows] of m[tab]) slot([...id,tab,subject],rows)
      function cls(kind, name, doc, methods) {
        const subject = [...id,kind,name]
        slot(subject,doc)
        for (const [method,rows] of methods) slot([...subject,method],rows)
      }
      for (const c of m.classes) cls('classes',c.name,c.doc,c.methods)
      for (const args of m.additional) cls('additional',...args)
    }
  }
  return facts
}

export function restoreRecord(facts) {
  const record = {readings:[], archive:[], unread:[]}
  const values = new Map(facts.map(([k,v])=>[json(k),v]))
  const has = k => values.has(json(k))
  const children = new Map(), passages = new Map()
  function append(table,k,v) {
    const key = json(k)
    if (!table.has(key)) table.set(key,[])
    table.get(key).push(v)
  }
  for (const [[kind,...key],v] of facts) {
    if (kind==='slot') append(children,key.slice(0,-1),key.at(-1))
    if (kind==='passage') append(passages,v.slot,{address:key[0],...v.passage})
  }
  const docs = k => has(['visited',...k]) ? passages.get(json(k)) ?? [] : null
  const pairs = k => (children.get(json(k)) ?? []).map(name=>[name,docs([...k,name])])
  for (const [id,meta] of facts) {
    const [kind,...key] = id
    const into = has(['archived',...id]) ? record.archive : record.readings
    if (kind==='target' && !has(['document',...key])) record.unread.push(key)
    if (kind==='document') into.push({document:{
      documentId:key[0],pin:key[1],...meta,entries:pairs(id)}})
    if (kind==='functorium') into.push({functorium:(passages.get(json(id)) ?? []).map(entry=>({
      ...values.get(json(['passage',entry.address])).observation,entry}))})
    if (kind==='module') {
      const [pkg,version,name] = key
      const m = {name,header:docs([...id,'header'])}
      for (const tab of tables) m[tab] = pairs([...id,tab])
      m.classes = pairs([...id,'classes']).map(([name,doc])=>({
        name,doc,methods:pairs([...id,'classes',name])}))
      m.additional = pairs([...id,'additional']).map(([n,d])=>[n,d,pairs([...id,'additional',n])])
      into.push({package:pkg,version,module:m})
    }
  }
  return record
}

// Ignore only container order. Keep all fields, signed statements and
// argument lists untouched, independently of the encoder above.
function unorderedRecord(data) {
  const copy = structuredClone(data)
  const rows = docs => docs===null ? null : ordered(docs)
  const pairs = xs => ordered(xs.map(([key,ps])=>[key,rows(ps)]))
  for (const r of [...copy.readings,...copy.archive]) {
    if (r.functorium) r.functorium=ordered(r.functorium)
    if (r.document) r.document.entries=pairs(r.document.entries)
    if (!r.module) continue
    const m=r.module
    m.header=rows(m.header)
    for (const k of tables) m[k]=pairs(m[k])
    m.classes=ordered(m.classes.map(c=>({...c,doc:rows(c.doc),methods:pairs(c.methods)})))
    m.additional=ordered(m.additional.map(([n,doc,ms])=>[n,rows(doc),pairs(ms)]))
  }
  for (const k of ['readings','archive','unread']) copy[k]=ordered(copy[k])
  return copy
}

// The name in a historical window participates in its address. Project it
// through the package and module of that window and verify the inverse
// without rewriting either the archived source or the quoted text.
function readingKeys(record, wire) {
  const slots = structuredClone(record)
  const names = new Map()
  const classes = r => [...r.readings,...r.archive].flatMap(source =>
    (source.module?.classes ?? []).map(c=>[source,c]))
  if (wire) for (const [r,c] of classes(slots)) {
    const owner = ['class',r.package,r.module.name,c.name.split('.').at(-1)].join('/')
    assert(wire.concepts[owner]?.kind==='class','Unknown class in source slot '+owner)
    const slot = json([...moduleId(r),owner])
    assert(!names.has(slot),'Duplicate class in source slot '+owner)
    names.set(slot,c.name)
    c.name=owner
  }
  return {slots, restore(data) {
    if (wire) for (const [r,c] of classes(data)) c.name=names.get(json([...moduleId(r),c.name]))
    return data
  }}
}

export function stored(record, ledger, wire) {
  if (wire) ledger = storedJudgements(ledger, wire)
  const {slots,restore}=readingKeys(record,wire)
  const readings = checked(recordFacts(slots))
  assert.deepStrictEqual(unorderedRecord(restore(restoreRecord(parse(readings)))), unorderedRecord(record),
    'Reading lost data in print')
  const facts = []
  for (const {judgements, ...batch} of ledger) {
    const id = [batch.reviewer,batch.date,batch.reason]
    facts.push([['batch',id],batch])
    for (const {passage,...decision} of judgements) {
      const revision = (decision.supersedes ?? 0)+1
      facts.push([['judgement',passage,revision],{batch:id,decision}])
    }
  }
  const judgements = checked(facts)
  const batches = new Map()
  for (const [[kind,key],value] of parse(judgements)) {
    if (kind==='batch') batches.set(json(key),{...value,judgements:[]})
    else batches.get(json(value.batch)).judgements.push({passage:key,...value.decision})
  }
  const normal = groups => ordered(groups.map(g=>({...g,judgements:ordered(g.judgements)})))
  assert.deepStrictEqual(normal([...batches.values()]), normal(ledger), 'Judgement lost data in print')
  return {record:readings,judgements}
}

// The logical review compares the same facts across storage formats.
// Show the materialised fields separately so their deletion is visible.
export function materialised(record, ledger) {
  const rows = []
  for (const [[tag,key],value] of recordFacts(record)) {
    if (tag !== 'passage' || !key) continue
    const site = value.passage.site
    rows.push([['address',key],site ? {firstLine:site.firstLine} : {}])
  }
  for (const [i,batch] of ledger.entries())
    if (own(batch,'inheritedFrom')) rows.push([['batch',i],{inheritedFrom:batch.inheritedFrom}])
  return checked(rows)
}
