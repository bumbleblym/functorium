// Migration of the original judgement vocabulary. The positional arguments
// here are the old Proposal and Binding constructors, frozen at that edition.
// A proposed name belongs to the hierarchy. Only its declared classes are in
// the historical dictionary. Quoted text and signed trial keys are opaque.
import assert from 'node:assert/strict'
import {fileURLToPath} from "node:url"
import {readFileSync} from 'node:fs'

export function qualifyJudgements(ledger, classes) {
  const ids = new Set(classes.values())
  const name = s => classes.get(s) ?? s
  const required = s => {
    const id = name(s)
    assert(ids.has(id),'Unknown stored class '+s)
    return id
  }
  function claim(s) {
    const [kind,a,b,...rest] = s.split('/')
    if (rest.length) return s // already qualified
    switch (kind) {
      case 'edge': case 'restate': case 'withdraw': return [kind,name(a),name(b)].join('/')
      case 'class': return name(a) === a ? s : name(a)
      case 'retire': case 'slot': return kind+'/'+name(a)
      default: return s
    }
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
      case 'derivesOperation': c[0]=name(c[0]); break
      case 'modelAt': case 'mapsLaw': case 'usesWitness': c[0]=claim(c[0]); break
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
