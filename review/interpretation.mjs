import assert from 'node:assert/strict'
import { json, checked } from './text.mjs'

// The input here is the semantic projection, never a view or a layout.
// Wire reference numbers are local to one publication. Resolve them
// before sorting so an insertion does not renumber unrelated laws.
export function laws(book) {
  function resolve(x) {
    if (Array.isArray(x)) return x.map(resolve)
    if (!x || typeof x !== 'object') return x
    if (x.kind === 'match') {
      const [i,...args] = x.contents
      return {...x,contents:[resolve({kind:'ref',contents:i}).contents,...args.map(resolve)]}
    }
    if (x.kind === 'ref') {
      assert(Number.isInteger(x.contents) && book.symbols[x.contents], 'Unknown law symbol')
      return {...x,contents:book.symbols[x.contents][0]}
    }
    return Object.fromEntries(Object.entries(x).map(([k,v]) => [k, resolve(v)]))
  }
  return book.blocks.flatMap(({owner,definitions}) => definitions.map(({name,...statement}) =>
    [['law',{lawOwner:owner,lawName:name}],resolve(statement)]))
}

const sorted = rows => rows.map(json).sort().map(s=>JSON.parse(s))

export function interpretation(data, findings) {
  const {atlas,lawBook:book,hierarchy:{projection},lawAssessment} = data
  const records = laws(book)
  const fact = (kind,id,value) => records.push([[kind,id], value])
  function relation(kind, table) {
    for (const [id,value] of Object.entries(table)) fact(kind,id,value)
  }

  relation('package', data.packages)
  for (const [id,entry] of Object.entries(data.concepts)) {
    fact('concept',id,{kind:entry.kind,operations:sorted(entry.operations),
      ...(entry.kind === 'class' && {occurrence:entry.occurrence,inferredBinders:entry.inferredBinders})})
    for (const row of entry.instances) if (row.key) fact('instance',[id,row.key],true)
  }
  for (const [symbol,fixity,role] of book.symbols) fact('symbol',symbol,{fixity,role})
  for (const [id,owner] of book.contexts) fact('context',id,owner)
  for (const [id,law,op] of book.pairingParameters) fact('parameter',[id,law],op)
  for (const [id,modality,failures,level,carriers] of lawAssessment) {
    fact('verdict',id,{modality,level})
    for (const head of failures) fact('failure',[id,head],true)
    for (const [head,support,outcome] of carriers) fact('carrier',[id,head],{support,outcome})
  }

  for (const {proposition,attributions,evidence,candidates,...other} of book.facts.propositions) {
    assert.deepEqual(other,{},'Unclassified proposition fields')
    fact('proposition',proposition,true)
    for (const [source,claims] of Map.groupBy(attributions,([source])=>source)) {
      const assertions = claims.map(([,credit])=>{
        // Excerpt spellings belong to the quotation and printer. Retain the decision.
        if (!credit.review) return credit
        const {raw,rendered,printed,...review} = credit.review
        return {...credit,review}
      })
      fact('attribution',[proposition,source],sorted(assertions))
    }
    for (const [key,...result] of evidence) fact('evidence',[proposition,key],result)
    for (const [head,trial] of Object.entries(candidates ?? {})) fact('candidate',[proposition,head],trial)
  }
  for (const [law,heads] of book.trials)
    for (const [head,...outcome] of heads) fact('trial',[law,head],outcome)
  for (const {law,head,...result} of book.shapeTrials)
    fact('shape',[law,head,result.domain.carrier],result)

  for (const {subclass,superclass,constraint,...details} of atlas.superclasses)
    fact('superclass',[subclass,superclass],details)
  for (const {from,to,reason,assumptions,classId,presentationId,...rest} of data.relationships)
    fact('relationship',[from ?? classId,to ?? presentationId],{...rest,...(assumptions && {assumptions})})
  for (const {id,term} of atlas.operations) fact('operation',id,term)
  for (const {class:owner,operation,witness,basis,display,effectDisplay,signature,...rest} of atlas.provisions)
    fact('provision',[owner,operation,witness,basis],rest)
  for (const {id,a,b,...flip} of atlas.pairs) fact('flip',[a,b],flip)
  for (const {id,cells,rows} of atlas.slices)
    for (const row of cells ?? rows)
      fact('slice',[id,row.id ?? row.operation],{operation:row.operation,direction:row.direction,...(cells ? {unit:row.unit,unitFree:row.unitFree,converse:row.converse,mirror:row.mirror} : {requires:row.requires,strong:row.strong})})
  for (const {instance,members,laws,keys,unit,binary,kinds,implementations} of atlas.interactions)
    fact('interaction',[instance,members],{laws:sorted(laws),keys,unit,binary,kinds,implementations})
  relation('member',atlas.parallel.members)
  for (const {left,right,laws} of atlas.parallel.mixed) fact('mixed',[left,right],sorted(laws))
  for (const [id,{trials,...slot}] of Object.entries(atlas.parallel.slots)) {
    fact('slot',id,slot)
    for (const {law,methods,...result} of trials)
      fact('slot trial',[id,law,methods,result.domain.carrier],result)
  }

  // Release-relative deltas are not claims about the current hierarchy.
  for (const kind of ['added','suppressed','slotEdges','redundantCurrent'])
    for (const [parent,child,...terms] of projection[kind]) fact(kind,[parent,child],terms)
  for (const kind of ['conjunctions','operationSlots','pairFamilies','slotParents']) relation(kind,projection[kind])
  for (const [id,[support,level,links,models]] of Object.entries(projection.assessments)) {
    fact('proposal',id,{support,level,links:sorted(links)})
    for (const [head,...result] of models) fact('model',[id,head],result)
  }

  for (const {slug,headline,argument,place,...note} of data.findings.notes)
    fact('claim',slug,note)
  for (const key of ['experiments','derivations','headComparisons']) relation(key,data.findings[key])
  for (const [family,rows] of Object.entries(findings)) {
    for (const {id,sourceRefs,...body} of rows)
      fact('finding',[family,id],{...body,sourceRefs:sorted(sourceRefs)})
  }
  for (const [name,rows] of Map.groupBy(records,([[tag]])=>tag)) fact('count',name,rows.length)
  return checked(records)
}
