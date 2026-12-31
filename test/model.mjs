import findings from '../dist/frontier.json' with { type: 'json' }
import assert from 'node:assert/strict'
import { branchesFor, branchFrame, nodeH, nodeW } from '../dist/branches.js'
import { separators, catalogue, entries, pairings, sourceRoots } from '../dist/data.js'
import {
  pages,
  pageById,
  locate,
  slotOf,
  readRoute,
  writeRoute,
  prerequisites,
  ecosystem,
  libraries,
  graphLayer,
  unionOf,
} from '../dist/model.js'

const nearest = (id) => (id === 'Monad' ? 'Bind' : 'Monad')
const read = (hash) => readRoute(hash, nearest)
function checkPages(list){
  const ids=new Set()
  for(const p of list){
    assert(p.title && !ids.has(p.id),'unnamed or duplicate page')
    ids.add(p.id)
  }
  for(const [id,arity] of Object.entries(catalogue.atlas.parallel.subjects)){
    const found=list.filter(p=>p.members.includes(id))
    assert.deepEqual(found,[list[arity]],'wrong page for '+id)
    assert.equal(locate(id)?.id,found[0].id)
  }
}
checkPages(pages)
assert.throws(()=>checkPages([...pages,pages[0]]),/duplicate page/)
assert.throws(()=>checkPages(pages.map(p=>({...p,members:[]}))),/wrong page/)
assert.equal(read('').page.id, 'functor')
assert.equal(read('').operation,null)
assert.equal(writeRoute({...read(''),mode:'orion'}),'#orion=functor')
for (const suffix of ['', '=id-sum.dual-sum&projection=nested', '=id-product.id-product&selected=Apply']) {

  const alias = read('#operations'+suffix)
  assert.deepEqual(read('#atlas'+suffix),alias)
  assert.match(writeRoute(alias),/^#atlas=/)
  assert.deepEqual(read(writeRoute(alias)),alias)
}
assert.equal(read('#graph').focused, false)
assert.equal(read('#selected=constructor&view=-1').selected, 'Applicative')
assert.equal(read('#selected=Monad&gemini=1&a=Monad&b=Monad').b, 'Bind')
for (const old of ['#graph','#graph=functor','#page=functor','#view=1','#view=graph',
  '#compare=1&a=Monad&b=Apply','#findings','#mondrian','#bifrost','#errata','#errata&finding=note%2Ffoo',
  '#gemini=0','#frontier=unknown','#frontier=constructor'])
  assert.equal(read(old).mode,'operations')
for (const p of pages) {
  const state=read('#orion='+p.id)
  assert.equal(state.mode,'orion')
  assert.equal(state.page,p)
  assert.equal(writeRoute(state),'#orion='+p.id)
}
assert(!pageById('composition'))
for (const id of Object.keys(entries)) {
  assert(locate(id), id)
  for (let i = 0; i < 6; i++)
    for (const mode of ['standard', 'fine']) {
      const state = read(
        '#' + new URLSearchParams({ selected: id, view: i, mode, gemini: 1, a: 'Unit & join', b: 'Monad' }),
      )
      assert.equal(state.selected, id)
      assert.equal(state.mode, 'gemini')
      assert.match(writeRoute(state),/^#gemini=1&/)
      assert.equal(state.a, 'Unit & join')
      assert.equal(state.b, 'Monad')
      assert(state.page.slots.includes(slotOf(id)))
      assert.equal(state.hidden.size, 0)
      assert.deepEqual(read(writeRoute(state)), state)
    }
}
assert.deepEqual([...read('#hide=base&hide=unknown&hide=comonad').hidden], ['base', 'comonad'])
for (const e of ecosystem) assert.equal(e.kind, 'superclass')
for (const [id, form] of Object.entries(pairings)) {
  assert.equal(slotOf(form), id)
  assert(!ecosystem.some((e) => e.from === form || e.to === form))
}

const atLeast = (pkg, major, minor) => {
  const [x, y] = sourceRoots[pkg].slice(pkg.length + 1).split('.').map(Number)
  return x > major || (x === major && y >= minor)
}
const splitZip = atLeast('semialign', 1, 4)
const indexedFilter = atLeast('witherable', 0, 5)
for (const [root, ancestors] of [
  ['MonadPlus', ['Monad', 'Alternative', 'Applicative', 'Functor']],
  ['Traversable1', ['Foldable1', 'Traversable', 'Foldable', 'Functor']],
  ['Comonad', ['Functor']],
  ['Decidable', ['Divisible', 'Contravariant']],
  ['Arrow', ['Category']],
  ['Bifunctor', []],
  ['Bitraversable', ['Bifunctor','Bifoldable']],
  ['Profunctor', []],
  ['Functor', []],
  ['Invariant', []],
  ['Internative', ['Inplus', 'Inplicative', 'Inalt', 'Inply', 'Invariant']],
  ['ZipWithKey', ['Keyed', 'Key.Zip', 'Functor']],
  ['RepeatWithIndex', ['ZipWithIndex', 'Repeat', 'SemialignWithIndex', 'Zip', 'FunctorWithIndex',
                       'Semialign', 'Functor', ...(splitZip ? ['Unzip'] : [])]],
  ['Unzip', splitZip ? ['Functor'] : ['Zip', 'Semialign', 'Functor']],
  ['WitherableWithIndex', ['TraversableWithIndex', ...(indexedFilter ? ['FilterableWithIndex'] : []), 'Witherable', 'FunctorWithIndex',
                           'FoldableWithIndex', 'Traversable', 'Filterable', 'Functor', 'Foldable']],
  ['Adjunction', ['Representable', 'Distributive', 'Functor']],
  ['Contra.Adjunction', ['Contra.Representable', 'Contravariant']],
  ['ComonadStore', ['Comonad', 'Functor']],
]) {
  assert.deepEqual(prerequisites(root).slots,new Set([root,...ancestors]))
}

for (const page of pages) {
  assert(page.slots.includes(page.start))
  assert.equal(new Set(page.slots).size, page.slots.length)
  for (const slot of page.slots) {
    assert(entries[slot])
    for (const parent of entries[slot].parents)
      assert(page.slots.includes(parent), slot + ' missing ' + parent)
  }
}

import { unionLayout, rankedLayout, pathFor } from '../dist/graph.js'
const chain = [{from:'A',to:'B'},{from:'B',to:'C'}]
const simple = rankedLayout(['B','C','A'], chain, false)
assert.deepEqual(simple,rankedLayout(['A','C','B'],chain.toReversed(),false))
assert(simple.coords.A[1]<simple.coords.B[1] && simple.coords.B[1]<simple.coords.C[1])
assert.throws(()=>rankedLayout(['A','B','C'],[...chain,{from:'C',to:'A'}],true),/cycle/)
// A side branch can make the two arms unequal in degree and label width.
const diamond = [['Peak','Left'],['Peak','RightArm'],['Left','Join'],['RightArm','Join'],
  ['Left','Side']].map(([from,to])=>({from,to}))
const outer = [...diamond, {from:'RightArm',to:'OtherSide'}, {from:'Side',to:'End'},
  {from:'OtherSide',to:'End'}, {from:'Join',to:'End'}]
const diagram = edges => rankedLayout([...new Set(edges.flatMap(e=>[e.from,e.to]))],edges,true)
// Neighbour averages alone interleave two forks, crossing A → F and
// B → E. A lies between B and C with E, D, F in the matching order.
const forks = ['AD','AF','BD','BE','CF','FG','FI'].map(([from,to])=>({from,to}))
const ordered = diagram(forks)
assert.deepEqual(ordered, diagram(forks.toReversed()))
const across = id=>ordered.coords[id][0] * Math.sign(ordered.coords.C[0]-ordered.coords.B[0])
assert(across('B')<across('A') && across('A')<across('C'))
assert(across('E')<across('D') && across('D')<across('F'))
const flat = diagram(diamond)
assert.equal(flat.coords.Join[1],flat.coords.Side[1])
assert.equal(flat.coords.Peak[0],flat.coords.Join[0])
assert(Math.abs(flat.coords.Left[0]+flat.coords.RightArm[0]-2*flat.coords.Join[0])<=1)
const nested = diagram(outer)
assert.deepEqual(nested, diagram(outer.toReversed()))
assert(nested.coords.Join[1]>nested.coords.Side[1])
assert(nested.coords.Join[1]<nested.coords.End[1])
assert.equal(nested.coords.Peak[0],nested.coords.End[0])
// A disconnected pair must stay clear of both wings of the main diagram.
const columns = diagram([...outer,{from:'Source',to:'Target'}])
const right = Math.max(...Object.keys(nested.coords).map(id=>columns.coords[id][0]+nodeW(id)/2))
for (const id of ['Source','Target']) assert(columns.coords[id][0]-nodeW(id)/2>right)
assert.equal(diagram(outer.filter(e=>e.from!=='OtherSide')).outline,undefined)
const functor = pageById('functor')
const groups=layer=>branchesFor(functor,layer)
for(const layer of ['current','proposed']){
  const {family,support}=groups(layer).get('Composition')
  for(const k of ['Monad','Bind','Comonad','Extend','Traversable','Crosswalk','Distributive','MonadPlus','MonadFix','MonadFail'])
    assert(family.has(k),k)
  for(const k of ['Bind × Apply','Bind × Zip'])assert.equal(family.has(k),layer==='proposed')
  assert(!family.has('Alternative') && support.has('Alternative'))
  assert(!groups(layer).has('Keys'))
  assert(groups(layer).get('Pairing').family.has('Key.Zip'))
  assert(groups(layer).get('Product unit').family.has('Repeat'))
  assert(groups(layer).get('Choice unit').family.has('Plus'))
  assert(groups(layer).get('Choice').family.has('Alt'))
}
// Work backwards from each visible class. It belongs iff it or an
// ancestor owns an operation in the family. Do not use the branch seeds.
function auditBranches(page,layer,actual) {
  const {members,bags,slots}=catalogue.atlas.parallel
  const visible=layer==='current'?page.slots:unionOf(page).slots
  const edges=[...(layer==='current'?unionOf(page).old:unionOf(page).next)].filter(e=>!['conceptual','optics'].includes(e.kind))
  const classes=new Map()
  for(const [id,m] of Object.entries(members)){
    if(!visible.includes(m.class))continue
    const titles=Object.entries(slots).filter(([k,f])=>k===m.class||f.fillers.includes(id)).map(([,f])=>f.role)
    for(const s of catalogue.atlas.slices)if(s.id!=='composition'&&s.rows?.map(r=>r.operation).includes(m.operation))titles.push(s.name)
    if(Object.values(members).some(x=>x.composition&&x.operation===m.operation))titles.push('Composition')
    if(!titles.length)titles.push(m.operation.split('/')[0]==='cube'?'Other cube operations':'Other signatures')
    for(const title of titles)classes.set(title,[...(classes.get(title)??[]),id])
  }
  assert.deepEqual(new Set(actual.keys()),new Set(classes.keys()))
  for(const [name,ids] of classes){
    const {family,support,signatures,slots:frame}=actual.get(name)
    const roots=ids.map(k=>members[k].class)
    const expected=visible.filter(k=>roots.some(r=>prerequisites(k,edges).slots.has(r)))
    const context=new Set(expected.flatMap(k=>[...prerequisites(k,edges).slots]))
    assert.deepEqual(family,new Set(expected),name)
    assert.deepEqual(support,context.difference(family))
    assert.deepEqual(new Set(frame),context)
    const expectedMethods=bags.flatMap(b=>b.members.filter(k=>ids.includes(k)).map(k=>[k,b.display[k]]))
    assert.deepEqual(signatures.flatMap(b=>b.methods.map(m=>[m,b.signature])).sort(),expectedMethods.sort())
  }
}
for(const page of pages)for(const layer of ['current','proposed'])auditBranches(page,layer,branchesFor(page,layer))
const padded=structuredClone(groups('current'))
padded.get('Composition').family.add('Alternative')
assert.throws(()=>auditBranches(functor,'current',padded),/Composition/)
assert.deepEqual(new Set(functor.slots.map(id => entries[id].pkg)), new Set([
  'base', 'semigroupoids', 'contravariant', 'invariant', 'functor-combinators', 'semialign',
  'keys', 'adjunctions', 'witherable', 'comonad', 'distributive', 'indexed-traversable',
]))
for (const id of ['Key.Zip', 'Contra.Representable', 'Contra.Adjunction']) {
  const name = id.split('.')[1]
  assert.notEqual(entries[id].url, entries[name].url)
  assert.equal(new URL(entries[id].url).hash, '#t:' + name)
  assert.equal(read('#orion=functor&selected=' + id).selected, id)
}
for (const compact of [false, true]) {
  const graph = unionLayout(functor,compact)
  for (const {slots:group} of [...groups("current").values(),...groups("proposed").values()]) {
    for (const [w, h] of [[300, 366], [382, 624], [462, 226], [918, 684]]) {
      const { x, y, scale } = branchFrame(graph, group, w, h)
      for (const id of group) {
        const [u, v] = graph.coords[id]
        assert((Math.abs(x-u) + nodeW(id)/2) * scale <= w/2, id + ' outside branch width')
        assert((Math.abs(y-v) + nodeH/2) * scale <= h/2, id + ' outside branch height')
      }
    }
  }
}

import { hasLayers, candidates, renames, proposed, proposalsFor, proposalDetails, levelChange } from '../dist/hierarchy.js'

// The DOM indexes nodes and shipped paths by union order. Check that index
// against the two hierarchies before using it across masks and selections.
const declared = catalogue.atlas.superclasses.filter(e=>e.classParent)
  .map(({superclass:from,subclass:to,kind})=>({from,to,kind}))
const extensions = catalogue.relationships.filter(e=>e.basis==='extension')
const address = e=>[e.from,e.to,e.kind].join('/')
function closure(roots,edges) {
  const seen=new Set(), pending=[...roots]
  while (pending.length) {
    const id=pending.pop()
    if (seen.has(id)) continue
    seen.add(id)
    for (const e of edges) if (e.to===id) pending.push(e.from)
  }
  return seen
}
// Encode package membership once from the published concepts. A wire
// belongs to both endpoints. Proposed-only nodes have no package.
const masks = new Map(libraries.map((pkg,i)=>[pkg,2**i]))
for (const id of Object.keys(catalogue.atlas.parallel.subjects))
  assert(masks.has(catalogue.concepts[id].package),'unfilterable class '+id)
const packageBit = slot=>masks.get(catalogue.concepts[slot]?.package) ?? 0
const all = 2**libraries.length-1
const boundaries = [[0,new Set()], [all,new Set(libraries)], ...libraries.map(pkg=>[masks.get(pkg),new Set([pkg])])]
function* allMasks() {
  for (let mask=0;mask<=all;mask++)
    yield [mask,new Set(libraries.filter((_,i)=>mask & (1<<i)))]
}
function checkLayer(view,nodes,edges,mask) {
  assert.equal(view.nodes.length,nodes.length,'Orion node count')
  assert.equal(view.edges.length,edges.length,'Orion wire count')
  for (let i=0;i<nodes.length;i++) {
    const n=view.nodes[i], expected=nodes[i]
    if (n.slot!==expected.slot || n.id!==expected.id || n.active!==expected.active || n.dim!==expected.dim)
      assert.fail('wrong Orion node or focus '+expected.slot)
    if (n.filtered!==!!(mask & expected.bit)) assert.fail('node filter '+n.slot+' mask '+mask)
  }
  for (let i=0;i<edges.length;i++) {
    const e=view.edges[i], expected=edges[i]
    if (e.from!==expected.from || e.to!==expected.to || e.kind!==expected.kind ||
        e.active!==expected.active || e.lit!==expected.lit)
      assert.fail('wrong Orion wire or focus '+address(expected))
    if (e.filtered!==!!(mask & expected.bit)) assert.fail('wire filter '+address(e)+' mask '+mask)
  }
}

function rejectBrokenLayers(view,check) {
  const {nodes,edges}=view
  assert.throws(()=>check({edges,nodes:nodes.slice(1)}),/Orion node count/)
  assert.throws(()=>check({nodes,edges:edges.slice(1)}),/Orion wire count/)
  assert.throws(()=>check({edges,nodes:nodes.map(n=>({...n,filtered:false}))}),/node filter/)
  assert.throws(()=>check({nodes,edges:edges.map(e=>({...e,filtered:false}))}),/wire filter/)
  assert.throws(()=>check({edges,nodes:nodes.map(n=>({...n,dim:false}))}),/wrong Orion node/)
  assert.throws(()=>check({nodes,edges:edges.map(e=>({...e,lit:false}))}),/wrong Orion wire/)
  assert.throws(()=>check({nodes,edges:edges.toReversed()}),/wrong Orion wire/)
}

for (const page of pages) {
  const current = closure(page.members,declared)
  const next = closure(page===functor ? [...current,...candidates.keys()] : current,proposed)
  const within = slots=>e=>slots.has(e.from) && slots.has(e.to)
  const oldWires = [...declared,...extensions].filter(within(current))
  const newWires = proposed.filter(within(next))
  const union = unionOf(page)
  const wires = new Map([...oldWires,...newWires].map(e=>[address(e),e]))
  assert.deepEqual([...union.slots].sort(),[...next].sort())
  assert.deepEqual(union.edges.map(address).sort(),[...wires.keys()].sort())

  for (const [layer,active,links] of [['current',current,oldWires],['proposed',next,newWires]]) {
    const shown = new Set(links.map(address))
    const parents = links.filter(e=>e.kind!=='conceptual')
    function exercise(root,selected,maskCases) {
      const focused = !!root
      const path = focused && active.has(root) ? closure([root],parents) : null
      const nodes = union.slots.map(slot=>({
        slot,id:slot===root?selected:slot,bit:packageBit(slot),active:active.has(slot),dim:!!path && !path.has(slot),
      }))
      const edges = union.edges.map(edge=>{
        const key=address(edge), {from,to,kind}=wires.get(key)
        return {from,to,kind,bit:packageBit(from)|packageBit(to),active:shown.has(key),
          lit:!!path && shown.has(key) && kind!=='conceptual' && path.has(to)}
      })
      for (const [mask,hidden] of maskCases) {
        const view = graphLayer(page,{layer,focused,selected,hidden})
        checkLayer(view,nodes,edges,mask)
        if (page===functor && root===page.start && mask===all)
          rejectBrokenLayers(view,candidate=>checkLayer(candidate,nodes,edges,mask))
      }
    }
    // Sweep every library subset, then cross the boundary masks with
    // each focus, including presentations and inactive proposed slots.
    exercise(null,page.start,allMasks())
    for (const root of next) {
      exercise(root,root,boundaries)
      if (pairings[root]) exercise(root,pairings[root],boundaries)
    }
  }
}

if (hasLayers) {

  for(const id of candidates.keys())assert(unionOf(functor).slots.includes(id))
  for (const compact of [false,true]) {
    const {coords,ranks} = unionLayout(functor,compact)
    assert.equal(coords.Invariant[1],Math.min(...Object.values(coords).map(p=>p[1])))
    const x = k=>coords[k][0], y = k=>coords[k][1]
    for (const k of ['Internative','Phantom']) assert.equal(x(k),x('Invariant'))
    for (const [a,b] of [['Contravariant','Functor'],['Inalt','Inply'],['Decide','Product'],
      ['Divise','Sum'],['Inplus','Inplicative'],
      ['Divisible','UnitalSum']]) {
      assert.equal(y(a),y(b),a+' / '+b)
      assert(x(a)<x(b) && Math.abs(x(a)+x(b)-2*x('Invariant'))<=1,a+' / '+b)
    }
    // The covariant side has one more law between the two forks.
    for (const [outer,inner] of [['Applicative','Conclude'],['Apply','Decide'],['Plus','Divisible'],['Alt','Divise'],['Alternative','Decidable']]) {
      assert(x(inner)<x('Invariant') && x('Invariant')<x(outer))
      assert.equal(ranks[outer]-ranks[inner],1)
      assert(y(outer)>y(inner))
    }
    assert.deepEqual(Object.keys(coords).filter(k=>y(k)>y('Phantom')),[])
    assert.equal(x('Zip'),x('RepeatWithIndex'))
    assert(Math.abs(x('Repeat')+x('ZipWithIndex')-2*x('Zip'))<=1)
    const graph = unionLayout(functor,compact)
    const {pathsByPair} = graph
    assert(Math.abs(x(functor.start)-graph.outline.axis)+nodeW(functor.start)/2<=graph.outline.radius)
    for (const arm of graph.outline.arms) {
      assert.match(pathFor(graph,{from:'Invariant',to:arm}),/^M[^ ]+ L[^ ]+$/)
      if (arm==='Contravariant') assert.match(pathFor(graph,{from:arm,to:'Phantom'}),/ Q.* Q.* L/)
      else assert(!pathsByPair.has(arm+'/Phantom'))
    }
    const departures = [...pathsByPair].filter(([key])=>key.startsWith('Functor/'))
      .map(([,path])=>path[0]).filter(([u])=>u>x('Functor')+nodeW('Functor')/2)
    assert(departures.length>2)
    const heights=departures.map(([,v])=>v).sort((a,b)=>a-b)
    for (let i=1; i<heights.length; i++) assert(heights[i]-heights[i-1]>=1.25,'overlapping fan')
    const arms = (['Contravariant']).map(k=>pathsByPair.get(k+'/Phantom'))
    {
      for (const from of ['AffineShape','Witherable']) assert(pathsByPair.has(from+'/Phantom'))
      assert.match(proposalDetails('Phantom'),/phantom :: f a -&gt; f b/)
    }
    for (const [i,points] of arms.entries())
      for (const [u] of points) assert(i ? u>x('Invariant') : u<x('Invariant'))
  }

  const priorNames = new Map([...renames].map(([prior,next]) => [next,prior]))
  const name = s => s
  assert(renames.size && renames.size === priorNames.size)
  for (const [prior,next] of renames) {
    assert.equal(candidates.has(prior),false)
    assert.equal(candidates.has(next),true)
    const state = read('#orion=functor&layer=proposed&selected='+prior)
    assert.equal(state.selected,name(next))
    assert.equal(new URLSearchParams(writeRoute(state).slice(1)).get('selected'),name(next))
  }
  {
    const {evidence,projection} = catalogue.hierarchy
    assert.deepEqual([...renames],evidence.renames)
    {
      const {changes,assessments} = projection
      const oldKeys = new Set(), newKeys = new Set()
      for (const [key,{tag,contents}] of Object.entries(changes)) {
        if (tag!=='New') oldKeys.add(contents ?? key)
        if (tag!=='Dropped') newKeys.add(key)
      }
      assert.deepEqual(oldKeys,new Set(Object.keys(evidence.previous.levels)))
      assert.deepEqual(newKeys,new Set(Object.keys(assessments)))
      for (const [k,delta] of Object.entries(changes))
        assert.equal(delta.tag,k in assessments ?
          (k in evidence.previous.levels?'Kept':delta.contents?'Renamed':'New'):'Dropped')
    }
    // Check every assessment in the reverse direction, including both
    // endpoints, against the unmodified keys of the earlier release.
    for (const [key,[,prior]] of Object.entries(projection.assessments)) {
      const [tag,...ids] = key.split('/')
      const before = key in evidence.previous.levels ? key : [tag,...ids.map(id => priorNames.get(id) ?? id)].join('/')
      assert.equal(prior,evidence.previous.levels[before] ?? null,key)
    }
    for (const id of priorNames.keys())
      assert(projection.assessments['class/'+id][1])
  }
  const {operationSlots,added,slotEdges}=catalogue.hierarchy.projection
  const declared = catalogue.lawBook.statements.flatMap(s=>s.conclusions)
    .filter(q=>q.kind==='proposes' && q.contents.kind==='operationSlot').map(q=>q.contents.contents)
  const {assessments,slotParents,pairFamilies}=catalogue.hierarchy.projection
  const slotsByName=catalogue.atlas.parallel.slots
  assert(declared.length)
  assert.deepEqual(Object.fromEntries(declared),operationSlots)
  assert.deepEqual([...new Set(Object.values(slotsByName).map(s=>s.base))].sort(),Object.keys(operationSlots).sort())
  for(const [slot,role] of declared) {
    assert.equal(candidates.get(slot).kind,'Operation slot')
    assert(assessments['slot/'+slot] && !assessments['class/'+slot])
    assert(slotEdges.some(([from])=>from===slot))
    assert(!added.some(([from,to])=>[from,to].includes(slot)))
    const {fillers,trials}=slotsByName[slot]
    assert.equal(slotsByName[slot].role,role)
    assert(fillers.length>1)
    for(const m of fillers) assert(trials.some(t=>t.methods[0]===m && t.cases>0),m)
  }
  assert(!candidates.has("Pointed"))
  for(const [unit,methods] of [["One",["Applicative.pure","Repeat.repeat"]],["Zero",["Alternative.empty","Plus.zero","MonadPlus.mzero","Align.nil"]],["Invariant-One",["Inplicative.knot"]],["Invariant-Zero",["Inplus.reject"]]]){
    for(const method of methods) assert.deepEqual(Object.keys(slotsByName).filter(k=>slotsByName[k].fillers.includes(method)),[unit],method)
  }
  for (const [id,slot] of Object.entries(slotsByName)) {
    if (slot.variance==='Covariant') assert.deepEqual(slot.refines,['Invariant-'+id])
    else {
      assert.equal(slot.variance,'Invariant')
      assert.equal(slot.laws.length,0)
      for(const m of slot.fillers)assert(slot.trials.some(t=>t.methods[0]===m),m)
    }
  }
  const trials=Object.values(slotsByName).flatMap(s=>s.trials)
  const trial=(head,law,...methods)=>trials.find(t=>t.domain.carrier===head &&
    t.law.lawName===law && t.methods.join('/')===methods.join('/'))
  assert.equal(trial('IO','Invariant zero','Plus.zero','Inplus.reject').failure,null)
  assert.match(trial('IO','Agreement with Alternative','Plus.zero','Alternative.empty').failure,/ErrorCall.*≠.*IOException/)
  assert.equal(trial('Cofree Maybe','Agreement with Applicative','Apply.<.>','Applicative.<*>').difference,'count')
  assert.equal(trial('Identity','Agreement with Applicative','Apply.<.>','Applicative.<*>').failure,null)
  for(const name of ['Writer [Bool]','Lazy Writer [Bool]','ExceptT Bool Identity']){
    assert.equal(trial(name,'Agreement of compatible pairings','MonadZip.mzip','Applicative.<*>').failure,null)
    assert.match(trial(name,'Join preserves pairing','MonadZip.mzip').failure,
      name.includes('Writer')?/True,False.*≠.*False,True/:/Left True.*≠.*Left False/)
  }
  for(const [experiment,pass] of Object.entries({'cofree-old':false,'cofree-repair':true,'map-unit':true,'map-partial-unit':false}))
    assert.equal(findings.experiments[experiment].counterexample===null,pass)
  const atList=(m,n)=>trials.find(t=>t.methods[0]===m&&t.domain.carrier==='[]'&&t.law.lawName===n)
  for(const m of ['Applicative.pure','Repeat.repeat','Apply.<.>','Zip.zip']) assert.equal(atList(m,'Naturality').failure,null)
  assert(atList('Apply.<.>','Diagonal').failure)
  assert.equal(atList('Zip.zip','Diagonal').failure,null)
  const zippy = head=>trial(head,'Agreement of compatible pairings','Zip.zip','Apply.<.>')
  assert.equal(zippy('ZipList').failure,null)
  assert.match(zippy('[]').failure,/≠/)
  // Follow every proposed prerequisite path, including declared refinements
  // such as Repeat. Only a separate parameter may bring along Apply.
  for(const id of new Set(proposed.map(e=>e.to))){
    const {slots}=prerequisites(id,proposed)
    if(!slots.has('ZipPair'))continue
    const independent=Object.values(pairFamilies).some(([base,,zip])=>
      slots.has(zip) && prerequisites(base).slots.has('Apply'))
    assert.equal(slots.has('Apply'),independent,id)
    assert(!proposed.some(e=>e.from==='Apply' && e.to===id),id)
  }
  for(const [m,z] of [['Alt.<!>','Plus.zero'],['Alternative.<|>','Alternative.empty'],['MonadPlus.mplus','MonadPlus.mzero'],['Inalt.swerved','Inplus.reject']])
    for(const side of ['Left unit','Right unit']) assert.deepEqual(atList(m,side).methods,[m,z])
  for(const [parent,[,apply,zip,laws]] of Object.entries(pairFamilies)){
    assert(laws.length)
    assert(laws.every(r=>r.lawOwner.set===parent))
    assert(slotEdges.some(([p,n])=>p==='Product'&&n===parent),parent)
    assert.deepEqual(slotParents[apply],[parent,'Apply'])
    assert.deepEqual(slotParents[zip],[parent,'ZipPair'])
  }
  assert.deepEqual(catalogue.hierarchy.projection.conjunctions.Plus,['Alt','UnitalSum'])
  assert.deepEqual(Object.values(slotsByName).flatMap(s=>s.agreements).filter(t=>t.holds).map(t=>t.carrier).sort(),['Identity','Traced'])
  for (const model of ['Cartesian lists','Pointwise lists']) {
    const role = c=>assessments[(operationSlots[c]?'slot/':'class/')+c][3].find(([[m]])=>m===model).slice(1)
    assert.deepEqual(role('Product'),['Checked','Passed','Witness'])
    assert.deepEqual(role('ZipPair'),['Checked','Passed',model==='Cartesian lists'?'Contrast':'Witness'])
  }
  for (const [child,parents] of Object.entries({
    Invariant:'', Functor:'Invariant', Contravariant:'Invariant', Inply:'Invariant', Inalt:'Invariant',
    Inplicative:'Inply', Inplus:'Inalt', Internative:'Inplicative Inplus',
    Apply:'Product', Product:'Functor Inply', Sum:'Functor Inalt', Alt:'Sum', Applicative:'Apply Inplicative One', Plus:'Alt UnitalSum',
    Alternative:'Applicative Plus Internative', Branch:'Apply Alt', Fallback:'Applicative Alt',
    Lookup:'Functor', Align:'Union UnitalBand', Indexable:'Lookup',
    ...({Union:'Branch Lookup Semialign RegularBand', TotalLookup:'Lookup',Representable:'TotalLookup Distributive'}),
    Divise:'Contravariant Inply',
    Decide:'Contravariant Inalt', Divisible:'Divise Inplicative', Conclude:'Decide Inplus',
    Decidable:'Divisible Conclude Internative', Filterable:'Functor', Crosswalk1:'Crosswalk Foldable1', AffineShape:'Traversable Crosswalk',
    ...({One:'Functor',Zero:'Functor'}),
    SingletonShape:'AffineShape Traversable1 Crosswalk1', ...({Phantom:'Contravariant Witherable AffineShape'}),
    ComonadPair:'Comonad Product', ComonadZip:'ComonadPair ZipPair',
    BindPair:'Bind Product', 'Bind × Apply':'BindPair', 'Bind × Zip':'BindPair ZipPair',
    IdempotentSum:'Sum', UnitalSum:'Sum Zero Inplus', UnitalIdempotentSum:'UnitalSum IdempotentSum',
    UnitalBand:'Band Plus UnitalIdempotentSum', Band:'Alt IdempotentSum', Regular:'Alt', RegularBand:'Band Regular', LeftSidedBand:'RegularBand',
    ComonadApply:'ComonadPair Apply', ZipPair:'Product', ZipRetract:'ZipPair',
    ZipAssociative:'ZipRetract', ZipIsomorphism:'ZipAssociative',
    Zip:'ZipIsomorphism Semialign', Repeat:'Zip', Monad:'Applicative Bind', Category:'Semigroupoid',
    Arrow:'Category Strong ProductProfunctor', ArrowChoice:'Arrow Choice SumProfunctor',
    ArrowLoop:'Arrow Costrong', Traversing:'Choice Strong', Mapping:'Closed Traversing',
  })) {
    const direct = proposed.filter(e=>e.to===name(child) && e.kind!=='optics').map(e=>e.from)
    assert.deepEqual(direct.sort(),parents.split(' ').filter(Boolean).map(name).sort(),child)
  }
  for (const {from,to,kind,key} of proposed) {
    if (key) for (const id of [from,to])
      assert(proposalsFor(id).some(c=>c.key===key && c.sources.some(s=>s.text)),key)
    assert(pages.some(p=>[...unionOf(p).next].some(e=>e.from===from && e.to===to && e.kind===kind)),from+' → '+to)
  }
  assert.deepEqual(proposed.filter(e=>e.kind==='optics').map(e=>[e.from,e.to]).sort(),
    [['Fold1','Fold'],['Traversal1','Traversal']])
  assert(!proposed.some(e=>[e.from,e.to].includes('MonadZip')))
  assert(prerequisites('MonadZip').slots.has('Monad'))
  assert.equal(prerequisites('Align',proposed).slots.has('Semialign'),true)
  assert.equal(prerequisites('Representable',proposed).slots.has('Indexable'),false)
  assert(prerequisites('Decidable',proposed).slots.has('Decide'))
  assert(!prerequisites('Apply',proposed).slots.has(name('ZipRetract')))
  assert(!prerequisites(name('ZipRetract'),proposed).slots.has('Apply'))
  const cube = ['Sum','Alt','IdempotentSum','Band','UnitalSum','Plus','UnitalIdempotentSum','UnitalBand']
  for (const [i,a] of cube.entries()) for (const [j,b] of cube.entries()) if (i!==j) {
    const before = (i & j)===i
    assert.equal(prerequisites(b,proposed).slots.has(a),before,a+' < '+b)
    assert.equal(proposed.some(e=>e.from===a && e.to===b),before && [1,2,4].includes(j-i),a+' → '+b)
  }
  assert.match(proposalDetails('Category'),/semigroupoids-.*classes.dot/)
  assert.match(proposalDetails('Decide'),/Decide → Decidable · inherited/)
  assert.match(proposalDetails('Arrow'),/Arrow restates Strong/)
  assert.match(proposalDetails('Arrow'),/docs\/src\/Data\.Profunctor\.Strong\.html#line-[1-9][0-9]*/)
  const arrow = proposalsFor('Arrow').find(c=>c.key==='restate/Arrow/Strong').assessment
  {
    assert.equal(arrow[0],'ByType')
    {
      assert.deepEqual(arrow[3],[[['wrapped-arrow'],'Checked','Passed','Witness']])
      assert.doesNotMatch(proposalDetails('Alternative'),/Rule change/)
      assert.doesNotMatch(proposalDetails('Arrow'),/Rule change/)
      assert.deepEqual(catalogue.hierarchy.projection.ruleChanges,{})
    }
    const edge = proposed.find(e=>e.key==='edge/Apply/ComonadApply')
    assert.equal(edge.level,'ByLaws')
    const html = proposalDetails('ComonadApply')
    {
      assert.doesNotMatch(edge.change,/Counterexample|Refuted/)
      const {slots} = catalogue
      const equations = id=>slots.get(id).equations.map(l=>l.equation).join('\n')
      assert.match(equations('ComonadApply'),/extract \(p <\.> q\)/)
      assert.match(equations('ComonadZip'),/duplicate \(zipApply p q\)/)
      assert.doesNotMatch(equations('ComonadApply')+equations('ComonadZip'),/<@>/)
      assert.equal(equations('MonadZip'),'')
      assert.match(proposalDetails('MonadZip'),/No compatibility equations/)
      assert.match(proposalDetails('ComonadZip'),/natural pairing/)
      assert.match(html,/Store · left focus/)
      {
        const split = id=>[...slots.get(id).results].filter(([,t])=>t.result==='Checked').map(([name])=>name).sort()
        assert.deepEqual(split('ComonadApply'),['Env','Identity','Traced'])
        assert.deepEqual(split('ComonadZip'),['Identity','NonEmpty','Traced','Tree'])
        for (const name of ['NonEmpty','Tree']) assert.equal(slots.get('ComonadApply').results.get(name).result,'Counterexample')
        assert(!prerequisites('ComonadZip',proposed).slots.has('Apply'))
        assert.deepEqual(slots.get('Traversable1').parents,['Traversable'])
        assert.match(equations('Traversable1'),/ApplyTransformation/)
        assert.deepEqual(slots.get('Traversable1').equations.map(l=>l.name).sort(),['Composition','Identity','Naturality'])
      }
      const base = slots.get('Traversable').equations
      for (const id of ['SingletonShape','AffineShape']) {
        const laws = slots.get(id).equations
        assert.deepEqual(laws.map(l=>[l.name,l.terms]),base.map(l=>[l.name,l.terms]))
        assert.match(proposalDetails(id),/Traversal in Haskell/)
        assert.doesNotMatch(equations(id),/ApplicativeTransformation/)
      }
      assert.match(equations('AffineShape'),/point-preserving/)
      assert.match(equations('SingletonShape'),/is a natural transformation/)
      {
        const models = catalogue.proposalCases.filter(t=>t.key==='class/SingletonShape' && t.law)
        assert.match(proposalDetails('SingletonShape'),/duplicate x ≡ x &lt;\$ x/)
        for (const name of ['Tagged','Arg','(,)']) assert(models.some(m=>m.model.includes(name) && m.result==='Checked'))
        assert(models.some(m=>m.model.includes('NonEmpty') && m.result==='Counterexample'))
      }
      assert.match(proposalDetails('AffineShape'),/f₀ \+ f₁ × a/)
      for (const id of ['SingletonShape','Representable']) {
        const page = proposalDetails(id)
        assert.match(page,/Product and reader/)
        assert.match(page,/f a ≅ \(S, a\)/)
        assert.match(page,/a → \(S → b\)/)
      }
      assert.match(html,/Contrast · <strong>Checked/)
      assert.match(html,/Witness · <strong>Checked/)
    }
    for (const id of ['Branch','Fallback']) {
      const models = catalogue.hierarchy.projection.assessments['class/'+id][3]
      assert(models.some(([,level])=>level==='Checked'))
      assert.equal(models.some(([,,f])=>f==='Falsified'),false)
    }
  }
  assert.match(proposalDetails('ArrowChoice'),/ArrowChoice restates Choice/)

  assert.equal(levelChange(['Supported','Proposed']),'Proposed → Supported')
  for (const id of candidates.keys()) {
    const state = read('#orion=functor&layer=proposed&selected='+id)
    assert.equal(state.selected,id)
    for (const layer of ['current','proposed']) {
      const route = {...state,layer}
      assert.deepEqual(read(writeRoute(route)), route)
      const graph = graphLayer(state.page,route)
      assert.equal(graph.nodes.find(n=>n.id===id).active,layer==='proposed')
    }
  }
}

{
  const pair = r => r.head.length===1 && r.head[0]==='(,) a'
  const forward = separators('Apply','Applicative')
  const example = forward.find(pair)
  assert.match(example.from,/Semigroup .* => Apply /)
  assert.match(example.to,/Monoid .* => Applicative /)
  assert.deepEqual(example.missing,['Monoid a'])
  assert.match(example.models[0].model,/First Bool/)
  assert.equal(example.models[0].level,'Checked')
  assert.equal(catalogue.proposalCases.find(t=>t.supportId===example.models[0].id).role,'Contrast')
  for (const [to,head] of [['Apply','(,) a'],['Extend','(->) a']])
    assert.deepEqual(separators('Functor',to).find(r=>r.head[0]===head).missing,['Semigroup a'])
  const edges = [...catalogue.atlas.superclasses.map(e=>[e.superclass,e.subclass]),
                 ...catalogue.relationships.map(e=>[e.from,e.to])]
  for(const {from,to} of catalogue.atlas.contextGaps)
    assert(edges.some(([a,b])=>a===from&&b===to||b===from&&a===to))
  const skipped = catalogue.atlas.contextGaps.filter(r=>r.notCompared)
  assert(skipped.length)
  for (const {from,to,notCompared} of skipped)
    assert(separators(from,to).some(row=>row.notCompared===notCompared && !row.missing && !row.models.length))
  assert(!separators('Applicative','Apply').some(pair))
  assert(!separators('Apply','Apply').length)
  assert(forward.some(r=>!r.models.length))
  assert(!separators('Bind','Applicative').length)
  assert(!separators('Semigroupal','Apply').length)
}
