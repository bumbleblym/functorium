import { addresses } from './addresses.mjs'
import assert from 'node:assert/strict'
import { json, checked } from './text.mjs'

// A partial projection has to account for the rest, even on containers.
// Named exclusions below are display text, layout or data printed elsewhere.
// Complete payloads (including ...rest in a fact) carry new fields through.
function exhausted(kind, extra) {
  const fields = Object.keys(extra)
  assert(!fields.length, 'Unclassified '+kind+' fields: '+fields.join(', '))
}
function tuples(kind, width, rows) {
  for (const row of rows) assert(Array.isArray(row) && row.length===width,
    'Unclassified '+kind+' tuple of length '+row.length)
  return rows
}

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
  return book.blocks.flatMap(({owner,definitions,...extra}) => {
    exhausted('law block',extra)
    return definitions.map(({name,...statement}) =>
      [['law',{lawOwner:owner,lawName:name}],resolve(statement)])
  })
}

const sorted = rows => rows.map(json).sort().map(s=>JSON.parse(s))

export function interpretation(data, findings) {
  const {atlas,lawBook:book,hierarchy,lawAssessment,comparisons,nixpkgs,packages,concepts,
    findings:claims,relationships,...catalogue} = data
  exhausted('catalogue',catalogue)
  const {articles,pinVocabulary,blocks,contexts,facts,pairingParameters,shapeTrials,symbols,trials,...bookExtra} = book
  exhausted('law book',bookExtra)
  const {propositions,readings,pending,...factsExtra} = facts
  exhausted('facts',factsExtra)
  const {superclasses,operations,pairs,provisions,slices,interactions,parallel,
    contextGaps,counterexampleHeads,derivedCoverage,namedHeads,roundTripCases,...atlasExtra} = atlas
  exhausted('atlas',atlasExtra)
  const {members,mixed,slots,bags,effects,lengths,subjects,...parallelExtra} = parallel
  exhausted('parallel',parallelExtra)
  const {projection,evidence,...hierarchyExtra} = hierarchy
  exhausted('hierarchy',hierarchyExtra)
  const {changes,ruleChanges,added,suppressed,slotEdges,redundantCurrent,conjunctions,
    operationSlots,pairFamilies,slotParents,assessments,...projectionExtra} = projection
  exhausted('hierarchy projection',projectionExtra)
  const {notes,journey,review,experiments,derivations,headComparisons,...claimsExtra} = claims
  exhausted('findings',claimsExtra)
  const ids = addresses(data)
  const records = laws(book)
  const fact = (kind,id,value) => records.push([[kind,id], value])
  function relation(kind, table) {
    for (const [id,value] of Object.entries(table)) fact(kind,id,value)
  }

  relation('package', packages)
  for (const [id,entry] of Object.entries(concepts)) {
    const {kind,anchor,alternative,definition,description,detail,example,instances,operations,...fields} = entry
    const {occurrence,inferredBinders,...extra} = fields
    exhausted('concept',kind === 'class' ? extra : fields)
    fact('concept',id,{kind,operations:sorted(operations),
      ...(kind === 'class' && {occurrence,inferredBinders})})
    for (const {key,type,description,...other} of instances) {
      exhausted('instance',other)
      if (key) fact('instance',[id,key],true)
    }
  }
  for (const [symbol,fixity,role] of tuples('symbol',3,symbols)) fact('symbol',symbol,{fixity,role})
  for (const [id,owner] of tuples('context',2,contexts)) fact('context',id,owner)
  for (const [id,law,op] of tuples('parameter',3,pairingParameters)) fact('parameter',[id,law],op)
  for (const [id,modality,failures,level,carriers] of tuples('verdict',5,lawAssessment)) {
    fact('verdict',id,{modality,level})
    for (const head of failures) fact('failure',[id,head],true)
    for (const [head,support,outcome] of tuples('carrier',3,carriers)) fact('carrier',[id,head],{support,outcome})
  }

  for (const {proposition:subject,attributions,evidence,candidates,...other} of propositions) {
    exhausted('proposition',other)
    const proposition = ids.proposition(subject)
    const witness = id=>ids.witness(id,subject.kind==='lawAt' ? subject.contents[0] : undefined)
    fact('proposition',proposition,true)
    for (const [source,claims] of Map.groupBy(tuples('attribution',2,attributions),([source])=>source)) {
      const assertions = claims.map(([,credit])=>{
        // Excerpt spellings belong to the quotation and printer. Retain the decision.
        if (credit.witness) credit = {...credit,witness:witness(credit.witness)}
        if (!credit.review) return credit
        const {raw,rendered,printed,...review} = credit.review
        return {...credit,review}
      })
      fact('attribution',[proposition,source],sorted(assertions))
    }
    for (const [key,...result] of evidence) fact('evidence',[proposition,witness(key)],result)
    for (const [head,trial] of Object.entries(candidates ?? {})) fact('candidate',[proposition,head],
      trial.kind==='reuses' ? {...trial,contents:ids.address(trial.contents)} : trial)
  }
  for (const [law,heads] of tuples('trial',2,trials))
    for (const [head,n,failure] of tuples('trial result',3,heads))
      fact('trial',[law,head],[n,ids.witness(failure,law)])
  for (const {law,head,...result} of shapeTrials)
    fact('shape',[law,head,result.domain.carrier],
      result.failure ? {...result,failure:ids.witness(result.failure,law)} : result)

  for (const {subclass,superclass,constraint,...details} of superclasses)
    fact('superclass',[subclass,superclass],details)
  for (const {from,to,reason,assumptions,classId,presentationId,...rest} of relationships)
    fact('relationship',[from ?? classId,to ?? presentationId],{...rest,...(assumptions && {assumptions})})
  for (const {id,term,name,signature,...extra} of operations) {
    exhausted('operation',extra)
    fact('operation',ids.address(id),term)
  }
  for (const {class:owner,operation,witness,basis,display,effectDisplay,signature,...rest} of provisions)
    fact('provision',[owner,ids.address(operation),witness,basis],rest)
  for (const {id,a,b,...flip} of pairs) fact('flip',[a,b],flip)
  for (const {id,cells,rows,name,shape,boundary,charts,...extra} of slices) {
    exhausted('slice',extra)
    assert(!!cells !== !!rows,'A slice must have either cells or rows')
    // The operation and provision tables own terms and witnesses.
    for (const {id:cell,operation,direction,unit,unitFree,converse,mirror,
      className,codomain,domain,methods,operationName,signature,term,
      unitMethods,unitName,unitSignature,unitTerm,variance,...other} of cells ?? []) {
      exhausted('cube cell',other)
      fact('slice',[id,cell],{operation,direction,unit,unitFree,converse,mirror})
    }
    for (const {operation,direction,requires,strong,display,name,signature,term,...other} of rows ?? []) {
      exhausted('slice row',other)
      fact('slice',[id,ids.address(operation)],{operation:ids.address(operation),direction,requires,strong})
    }
  }
  for (const {instance,members,laws,keys,unit,binary,kinds,implementations,assumptions,refs,title,...extra} of interactions) {
    exhausted('interaction',extra)
    fact('interaction',[instance,members],{laws:sorted(laws),keys,unit,binary,kinds,implementations})
  }
  for (const [id,m] of Object.entries(members))
    fact('member',ids.method(id),{...m,class:ids.owner(m.class),operation:ids.address(m.operation),
      ...(m.source && {source:ids.method(m.source)})})
  for (const {left,right,laws,...extra} of mixed) {
    exhausted('mixed law',extra)
    fact('mixed',[ids.method(left),ids.method(right)],sorted(laws))
  }
  for (const [id,{trials,...slot}] of Object.entries(slots)) {
    fact('slot',id,{...slot,base:ids.owner(slot.base),fillers:slot.fillers.map(ids.method),
      prototype:ids.method(slot.prototype),adapters:Object.fromEntries(
        Object.entries(slot.adapters).map(([k,v])=>[ids.method(k),v]))})
    for (const {law,methods,...result} of trials)
      fact('slot trial',[id,law,methods.map(ids.method),result.domain.carrier],result)
  }

  // Release-relative deltas are not claims about the current hierarchy.
  for (const [kind,edges] of Object.entries({added,suppressed,slotEdges,redundantCurrent}))
    for (const [parent,child,...terms] of edges) fact(kind,[ids.owner(parent),ids.owner(child)],terms)
  for (const [kind,table] of Object.entries({conjunctions,slotParents}))
    for (const [id,parents] of Object.entries(table)) fact(kind,ids.owner(id),parents.map(ids.owner))
  for (const [id,role] of Object.entries(operationSlots)) fact('operationSlots',ids.owner(id),role)
  for (const [id,[base,apply,zip,...laws]] of Object.entries(pairFamilies))
    fact('pairFamilies',ids.owner(id),[ids.owner(base),ids.owner(apply),ids.owner(zip),...laws])
  for (const [id,[support,level,links,models,...extra]] of Object.entries(assessments)) {
    exhausted('proposal',extra)
    fact('proposal',ids.address(id),{support,level,links:sorted(links.map(ids.address))})
    for (const [head,...result] of models) fact('model',[ids.address(id),head],result)
  }

  for (const {slug,headline,argument,place,...note} of notes)
    fact('claim',slug,ids.note(note))
  for (const [kind,table] of Object.entries({experiments,derivations})) relation(kind,table)
  for (const [id,n] of Object.entries(headComparisons)) fact('headComparisons',ids.address(id),n)
  for (const [family,rows] of Object.entries(findings)) {
    for (const {id,sourceRefs,...body} of rows)
      fact('finding',[family,ids.finding(id)],{...ids.note(body),sourceRefs:sorted(sourceRefs)})
  }
  for (const [name,rows] of Map.groupBy(records,([[tag]])=>tag)) fact('count',name,rows.length)
  return checked(records)
}

// Keep the copy and journey alongside the claims they present. A cut to
// an individual field should not obscure a retained milestone or argument.
export function editorial({notes, journey}) {
  const rows = []
  const fields = (key, value) => {
    for (const [name,item] of Object.entries(value)) rows.push([[...key,name],item])
  }
  for (const {slug,headline,argument} of notes) fields(['note',slug],{headline,argument})
  const {milestones,...rest} = journey
  fields(['journey'],rest)
  rows.push([['order'],milestones.map(m=>m.id)])
  for (const {id,extensions=[],...stop} of milestones) {
    fields(['milestone',id],stop)
    for (const [index,later] of extensions.entries()) fields(['later',id,index],later)
  }
  return checked(rows)
}
