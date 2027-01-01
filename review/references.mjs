// Migration of the original judgement vocabulary. The positional arguments
// here are the old Proposal and Binding constructors, frozen at that edition.
// A proposed name belongs to the hierarchy. Only its declared classes are in
// the historical dictionary. Quoted text and signed trial keys are opaque.
import {isDeepStrictEqual} from 'node:util'
import assert from 'node:assert/strict'
import {fileURLToPath} from 'node:url'
import {readFileSync} from 'node:fs'

// The class tag introduces either a local name or package/module/name.
// Parse just the endpoints of an address. A following law or witness name
// is opaque, so it may itself contain slashes.
export function claimAddress(id,resolve,aliases) {
  const [kind,...parts] = id.split('/')
  const endpoint = () => resolve(parts[0]==='class' ? parts.splice(0,4).join('/') : parts.shift())
  switch (kind) {
    case 'edge': case 'restate': case 'withdraw': case 'heads':
      return [kind,endpoint(),endpoint(),...parts].join('/')
    case 'class': {
      const subject = resolve(parts.length===1 || aliases.has(parts[0]) ? parts.shift() : 'class/'+parts.splice(0,3).join('/'))
      return [subject.startsWith('class/') ? subject : 'class/'+subject,...parts].join('/')
    }
    case 'law': case 'erratum': case 'slot': case 'explains': case 'retire':
      return [kind,endpoint(),...parts].join('/')
    default: return id
  }
}

export function qualifyJudgements(ledger, classes) {
  const ids = new Set(classes.values())
  const name = s => classes.get(s) ?? s
  const required = s => {
    const id = name(s)
    assert(ids.has(id),'Unknown stored class '+s)
    return id
  }
  function visit(x) {
    if (Array.isArray(x)) return x.map(visit)
    if (!x || typeof x !== 'object') return x
    const row = Object.fromEntries(Object.entries(x).map(([k,v])=>[k,visit(v)]))
    if (Object.hasOwn(row,'class')) row.class=required(row.class)
    const c = row.contents
    switch (row.kind) {
      case 'explains': case 'summary': case 'classTarget': row.contents=required(c); break
      case 'statedType': case 'statedInstance': case 'methodType': case 'instanceAt': case 'viaMethod':
        c[0]=required(c[0]); break
      case 'fillSlot': case 'providesSlot': c[0]=name(c[0]); c[1]=required(c[1]); break
      case 'restate': case 'withdraw': case 'requireParent': case 'adjoints': case 'pairFamily':
        row.contents=c.map(name); break
      case 'worksAs': c[2]=name(c[2]); c[3]=name(c[3]); break
      case 'parentsOf': case 'retire': case 'conjunction':
        c[0]=name(c[0]); c[1]=c[1].map(name); break
      case 'viaEffect': case 'viaZip': row.contents=name(c); break
      case 'introduce': case 'operationSlot': case 'derivesOperation': c[0]=name(c[0]); break
      case 'modelAt': case 'mapsLaw': case 'usesWitness': c[0]=claimAddress(c[0],name,classes); break
    }
    return row
  }
  return visit(ledger)
}

if (fileURLToPath(import.meta.url) === process.argv[1]) {
  const {ledger,classes} = JSON.parse(readFileSync(0))
  process.stdout.write(JSON.stringify(qualifyJudgements(ledger,new Map(Object.entries(classes)))))
}

export function classDictionary({concepts}) {
  const classes = new Map()
  for (const [id,c] of Object.entries(concepts)) if (c.kind === 'class') {
    assert(!classes.has(c.anchor), 'Ambiguous stored class '+c.anchor)
    classes.set(c.anchor,id)
  }
  return classes
}

// Derive the proposed namespace from introductions, including any retained
// for historical judgements after withdrawal. A second declaration cannot
// silently take over the unqualified spelling.
export function proposalDictionary(data) {
  const classes=new Map()
  for (const {proposition:p} of data.lawBook?.facts.propositions ?? []) {
    if (p.kind !== 'hierarchy' || p.contents.kind !== 'introduce') continue
    const [name] = p.contents.contents
    classes.set(name,'class/functorium/Functorium.Hierarchy/'+name)
  }
  return classes
}

// Accept the original or the migrated spelling of the ledger. In either
// case the printed keys must recover its precise sequence of decisions.
export function storedJudgements(ledger, data) {
  const declared = classDictionary(data)
  const proposed = proposalDictionary(data)
  const invert = dictionary => new Map([...dictionary].map(([k,v])=>[v,k]))
  const known = qualifyJudgements(ledger,declared)
  if (!isDeepStrictEqual(known,ledger))
    assert.deepStrictEqual(qualifyJudgements(known,invert(declared)),ledger,'Irreversible class migration')
  const keys = [...declared.values()].map(k=>[k,k])
  const all = new Map([...keys,...proposed])
  const printed = qualifyJudgements(known,all)
  assert.deepStrictEqual(qualifyJudgements(printed,invert(all)),known,'Irreversible proposal migration')
  return printed
}
