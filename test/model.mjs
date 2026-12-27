import assert from 'node:assert/strict'
import { branches, branchFrame, extraBranches, nodeH, nodeW } from '../dist/branches.js'
import { catalogue, entries, pairings, sourceRoots } from '../dist/data.js'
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
  project,
} from '../dist/model.js'

const nearest = (id) => (id === 'Monad' ? 'Bind' : 'Monad')
const read = (hash) => readRoute(hash, nearest)
assert.deepEqual(
  pages.map((p) => p.title),
  ['Algebra', 'Functor', 'Functor composition', 'Profunctor'],
)
assert.equal(read('').page.id, 'functor')
assert.equal(read('').operation,null)
assert.equal(writeRoute({...read(''),mode:'graph'}),'#page=functor')
for (const suffix of ['', '=id-sum.dual-sum&projection=nested', '=id-product.id-product&selected=Apply']) {
  const old = read('#operations'+suffix)
  assert.deepEqual(read('#atlas'+suffix),old)
  assert.match(writeRoute(old),/^#atlas=/)
  assert.deepEqual(read(writeRoute(old)),old)
}
assert.equal(read('#graph').focused, false)
assert.equal(read('#selected=constructor&view=-1').selected, 'Applicative')
assert.equal(read('#selected=Monad&compare=1&a=Monad&b=Monad').b, 'Bind')
for (const [i, start] of [
  'Applicative',
  'Monoidal',
  'Traversable',
  'Monad',
  'Arrow',
  'Contravariant',
].entries()) {
  assert.equal(read('#view=' + i).selected, start)
}
for (const [page, ids] of Object.entries({
  algebra: ['Semigroup', 'Monoid'],
  functor: [
    'Contravariant',
    'Decide',
    'Apply',
    'Alt',
    'Alternative',
    'Foldable1',
    'Traversable1',
    'Sum pairing',
  ],
  composition: ['Bind', 'Monad', 'Extend', 'Comonad', 'Join', 'Unit & join', 'MonadPlus'],
  profunctor: ['Profunctor', 'Bifunctor', 'Bitraversable', 'Category', 'Arrow', 'Semigroupoid'],
})) {
  for (const id of ids) assert.equal(locate(id).id, page, id)
}
assert.equal(locate('Functor', pageById('composition')).id, 'composition')
assert(!pageById('functor').slots.includes('Bind'))
assert(!pageById('functor').slots.includes('Monad'))
for (const id of Object.keys(entries)) {
  assert(locate(id), id)
  for (let i = 0; i < 6; i++)
    for (const mode of ['standard', 'fine']) {
      const state = read(
        '#' + new URLSearchParams({ selected: id, view: i, mode, compare: 1, a: 'Unit & join', b: 'Monad' }),
      )
      assert.equal(state.selected, id)
      assert.equal(state.mode, 'compare')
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
  const path = prerequisites(root)
  assert.deepEqual(path.slots, new Set([root, ...ancestors]))
  const expected = ecosystem.filter((e) => path.slots.has(e.to))
  assert.deepEqual(path.edges, new Set(expected))
  const { nodes, edges } = project(locate(root), { focus: root, hidden: new Set(libraries) })
  assert.deepEqual(new Set(nodes.filter((n) => !n.dim).map((n) => n.slot)), path.slots)
  assert.equal(edges.filter((e) => e.lit).length, expected.length)
  assert(edges.every((e) => !e.lit || e.kind === 'superclass'))
}
assert.equal(prerequisites('MonadPlus').edges.size, 5)
assert.equal(prerequisites('Traversable1').edges.size, 5)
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
assert.deepEqual(new Set(Object.values(branches).flat()), new Set(functor.slots))
assert.deepEqual(new Set(functor.slots.map(id => entries[id].pkg)), new Set([
  'base', 'semigroupoids', 'contravariant', 'invariant', 'functor-combinators', 'semialign',
  'keys', 'adjunctions', 'witherable', 'comonad', 'distributive', 'indexed-traversable',
]))
for (const id of ['Key.Zip', 'Contra.Representable', 'Contra.Adjunction']) {
  const name = id.split('.')[1]
  assert.notEqual(entries[id].url, entries[name].url)
  assert.equal(new URL(entries[id].url).hash, '#t:' + name)
  assert.equal(read('#page=functor&selected=' + id).selected, id)
}
for (const compact of [false, true]) {
  const graph = unionLayout(functor,compact)
  for (const group of [...Object.values(branches),...Object.values(extraBranches)]) {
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
import { graphLayer, unionOf } from '../dist/model.js'

if (hasLayers) {
  const scoped = catalogue.schemaVersion >= 10
  assert.deepEqual(new Set(Object.values(extraBranches).flat()),new Set(candidates.keys()))
  for (const compact of [false,true]) {
    const {coords} = unionLayout(functor,compact)
    assert.equal(coords.Invariant[1],Math.min(...Object.values(coords).map(p=>p[1])))
    const x = k=>coords[k][0], y = k=>coords[k][1]
    for (const k of scoped ? ['Internative','Phantom'] : ['Internative','Phantom','EmptyShape']) assert.equal(x(k),x('Invariant'))
    for (const [a,b] of [['Contravariant','Functor'],['Inalt','Inply'],['Decide','Apply'],
      ['Divise','Alt'],['Inplus','Inplicative'],['Conclude','Applicative'],
      ['Divisible','Plus'],['Decidable','Alternative']]) {
      assert.equal(y(a),y(b),a+' / '+b)
      assert(x(a)<x(b) && Math.abs(x(a)+x(b)-2*x('Invariant'))<=1,a+' / '+b)
    }
    assert.deepEqual(Object.keys(coords).filter(k=>y(k)>y('Phantom')),scoped ? [] : ['EmptyShape'])
    assert.equal(x('Zip'),x('RepeatWithIndex'))
    assert(Math.abs(x('Repeat')+x('ZipWithIndex')-2*x('Zip'))<=1)
    const graph = unionLayout(functor,compact)
    const {pathsByPair} = graph
    for (const arm of graph.outline.arms) {
      assert.match(pathFor(graph,{from:'Invariant',to:arm}),/^M[^ ]+ L[^ ]+$/)
      if (!scoped || arm==='Contravariant') assert.match(pathFor(graph,{from:arm,to:'Phantom'}),/ Q.* Q.* L/)
      else assert(!pathsByPair.has(arm+'/Phantom'))
    }
    const departures = [...pathsByPair].filter(([key])=>key.startsWith('Functor/'))
      .map(([,path])=>path[0]).filter(([u])=>u>x('Functor')+nodeW('Functor')/2)
    assert(departures.length>2)
    const heights=departures.map(([,v])=>v).sort((a,b)=>a-b)
    for (let i=1; i<heights.length; i++) assert(heights[i]-heights[i-1]>=1.25,'overlapping fan')
    const arms = (scoped ? ['Contravariant'] : ['Contravariant','Functor']).map(k=>pathsByPair.get(k+'/Phantom'))
    if (scoped) {
      for (const from of ['AffineShape','Witherable']) assert(pathsByPair.has(from+'/Phantom'))
      assert.match(proposalDetails('Phantom'),/phantom :: f a -&gt; f b/)
    }
    for (const [i,points] of arms.entries())
      for (const [u] of points) assert(i ? u>x('Invariant') : u<x('Invariant'))
  }
  const old = catalogue.schemaVersion === 4
  const priorNames = new Map([...renames].map(([prior,next]) => [next,prior]))
  const name = s => old && priorNames.get(s) || s
  assert(renames.size && renames.size === priorNames.size)
  for (const [prior,next] of renames) {
    assert.equal(candidates.has(prior),old)
    assert.equal(candidates.has(next),!old)
    const state = read('#page=functor&layer=proposed&selected='+prior)
    assert.equal(state.selected,name(next))
    assert.equal(new URLSearchParams(writeRoute(state).slice(1)).get('selected'),name(next))
  }
  if (catalogue.schemaVersion >= 6) {
    const {evidence,projection} = catalogue.hierarchy
    assert.deepEqual([...renames],evidence.renames)
    if (scoped) {
      const {changes,assessments} = projection
      const oldKeys = new Set(), newKeys = new Set()
      for (const [key,{tag,contents}] of Object.entries(changes)) {
        if (tag!=='New') oldKeys.add(contents ?? key)
        if (tag!=='Dropped') newKeys.add(key)
      }
      assert.deepEqual(oldKeys,new Set(Object.keys(evidence.previous.levels)))
      assert.deepEqual(newKeys,new Set(Object.keys(assessments)))
      assert.equal(changes['class/EmptyShape'].tag,'Dropped')
      assert.equal(changes['class/Phantom'].tag,'Kept')
      assert.equal(changes['class/SingletonShape'].tag,'Renamed')
      assert.equal(changes['edge/Witherable/Phantom'].tag,'New')
    }
    // Check every assessment in the reverse direction, including both
    // endpoints, against the unmodified keys of the earlier release.
    for (const [key,[,prior]] of Object.entries(projection.assessments)) {
      const [tag,...ids] = key.split('/')
      const before = [tag,...ids.map(id => priorNames.get(id) ?? id)].join('/')
      assert.equal(prior,evidence.previous.levels[before] ?? null,key)
    }
    for (const id of priorNames.keys())
      assert(projection.assessments['class/'+id][1])
  }
  for (const [child,parents] of Object.entries({
    Invariant:'', Functor:'Invariant', Contravariant:'Invariant', Inply:'Invariant', Inalt:'Invariant',
    Inplicative:'Inply', Inplus:'Inalt', Internative:'Inplicative Inplus',
    Apply:'Functor Inply', Alt:'Functor Inalt', Applicative:catalogue.schemaVersion>=14?'Apply Inplicative Pointed':'Apply Inplicative', Plus:'Alt Inplus',
    Alternative:'Applicative Plus Internative', Branch:'Apply Alt', Fallback:'Applicative Alt',
    Lookup:'Functor', Align:'Union Plus', Indexable:'Lookup',
    ...(old ? {Union:'Branch Lookup',Representable:'Union Fallback Indexable Distributive'} :
      {Union:'Branch Lookup Semialign RegularBand', TotalLookup:'Lookup',Representable:scoped?'TotalLookup Distributive':'Union Fallback TotalLookup Distributive'}),
    Divise:'Contravariant Inply',
    Decide:'Contravariant Inalt', Divisible:'Divise Inplicative', Conclude:'Decide Inplus',
    Decidable:'Divisible Conclude Internative', Filterable:'Functor', Crosswalk1:'Crosswalk Foldable1', AffineShape:'Traversable Crosswalk',
    ...(catalogue.schemaVersion>=14?{Pointed:'Functor'}:{}),
    SingletonShape:catalogue.schemaVersion>=14?'AffineShape Traversable1 Crosswalk1':'AffineShape', ...(scoped ? {Phantom:'Contravariant Witherable AffineShape'} :
      {Phantom:'Functor Contravariant',EmptyShape:'Phantom Alternative Decidable Filterable AffineShape Representable'}),
    ...(catalogue.schemaVersion>=13?{ComonadZip:catalogue.schemaVersion>=14?'Comonad ZipRetract':'Comonad ZipAssociative'}:{}),
    'Bind × Apply':'Bind', 'Bind × Zip':'Bind ZipRetract',
    Band:'Alt', Regular:'Alt', RegularBand:'Band Regular', LeftSidedBand:'RegularBand',
    ComonadApply:'Comonad Apply', ZipRetract:'Functor',
    ZipAssociative:'ZipRetract Apply', ZipIsomorphism:'ZipAssociative',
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
  assert.equal(prerequisites('Align',proposed).slots.has('Semialign'),!old)
  assert.equal(prerequisites('Representable',proposed).slots.has('Indexable'),old)
  assert(prerequisites('Decidable',proposed).slots.has('Decide'))
  assert(!prerequisites('Apply',proposed).slots.has(name('ZipRetract')))
  assert(!prerequisites(name('ZipRetract'),proposed).slots.has('Apply'))
  assert.match(proposalDetails('Category'),/semigroupoids-.*classes.dot/)
  assert.match(proposalDetails('Decide'),/Decide → Decidable · inherited/)
  assert.match(proposalDetails('Arrow'),/Arrow restates Strong/)
  assert.match(proposalDetails('Arrow'),catalogue.schemaVersion >= 8
    ? /docs\/src\/Data\.Profunctor\.Strong\.html#line-[1-9][0-9]*/
    : /src\/Data\/Profunctor\/Strong.hs/)
  const arrow = proposalsFor('Arrow').find(c=>c.key==='restate/Arrow/Strong').assessment
  if (catalogue.schemaVersion >= 12) {
    assert.equal(arrow[0],'ByType')
    if (catalogue.schemaVersion>=13) {
      assert.deepEqual(arrow[3],[[['wrapped-arrow'],'Checked','Passed','Witness']])
      assert.match(proposalDetails('Alternative'),/By laws → By type · Rule change/)
      assert.match(proposalDetails('Plus'),/already recorded this law violation/)
      assert(!catalogue.hierarchy.projection.ruleChanges['class/Phantom'])
      assert.match(proposalDetails('Arrow'),/Supported → By type · Rule change/)
    } else assert.deepEqual(arrow[3],[[['wrapped-arrow'],'Checked','Passed']])
    const edge = proposed.find(e=>e.key==='edge/Apply/ComonadApply')
    assert.equal(edge.level,'ByLaws')
    const html = proposalDetails('ComonadApply')
    if (catalogue.schemaVersion>=13) {
      assert.doesNotMatch(edge.change,/Counterexample|Refuted/)
      const {slots} = catalogue
      const equations = id=>slots.get(id).equations.map(l=>l.equation).join('\n')
      assert.match(equations('ComonadApply'),/extract \(p <\.> q\)/)
      assert.match(equations('ComonadZip'),/duplicate \(zipApply p q\)/)
      assert.doesNotMatch(equations('ComonadApply')+equations('ComonadZip'),/<@>/)
      assert.equal(equations('MonadZip'),'')
      assert.match(proposalDetails('MonadZip'),/No compatibility equations/)
      assert.match(proposalDetails('ComonadZip'),/retracting zip/)
      assert.match(html,/Store · left focus/)
      if (catalogue.schemaVersion>=14) {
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
        assert.deepEqual(laws.map(l=>[l.name,l.expressions]),base.map(l=>[l.name,l.expressions]))
        assert.match(proposalDetails(id),/Traversal in Haskell/)
        assert.doesNotMatch(equations(id),/ApplicativeTransformation/)
      }
      assert.match(equations('AffineShape'),/point-preserving/)
      assert.match(equations('SingletonShape'),/is a natural transformation/)
      if (catalogue.schemaVersion>=14) {
        const models = catalogue.proposalCases.filter(t=>t.key==='class/SingletonShape' && t.law)
        assert.match(proposalDetails('SingletonShape'),/duplicate x ≡ x &lt;\$ x/)
        for (const name of ['Tagged','Arg','(,)']) assert(models.some(m=>m.model.includes(name) && m.result==='Checked'))
        assert(models.some(m=>m.model.includes('NonEmpty') && m.result==='Counterexample'))
      } else assert.match(proposalDetails('SingletonShape'),/duplicate x = x &lt;\$ x/)
      assert.match(proposalDetails('AffineShape'),/f₀ \+ f₁ × a/)
      for (const id of ['SingletonShape','Representable']) {
        const page = proposalDetails(id)
        assert.match(page,/Product and reader/)
        assert.match(page,/f a ≅ \(S, a\)/)
        assert.match(page,/a → \(S → b\)/)
      }
      assert.match(html,/Contrast · <strong>Checked/)
      assert.match(html,/Witness · <strong>Checked/)
    } else {
      assert.match(edge.change,/Counterexample/)
      assert.match(html,/cartesian<\/code> · <strong>Counterexample/)
      assert.match(html,/pointwise<\/code> · <strong>Checked/)
    }
    for (const id of ['Branch','Fallback']) {
      const models = catalogue.hierarchy.projection.assessments['class/'+id][3]
      assert(models.some(([,level])=>level==='Checked'))
      assert.equal(models.some(([,,f])=>f==='Falsified'),catalogue.schemaVersion<13 && id==='Fallback')
    }
  } else assert.equal(arrow[0],scoped?'Checked':'Supported')
  assert.match(proposalDetails('ArrowChoice'),/ArrowChoice restates Choice/)
  if (catalogue.schemaVersion<13) assert.match(proposalDetails('ComonadApply'),/Counterexample/)
  assert.equal(levelChange(['Supported','Proposed']),'Proposed → Supported')
  for (const id of candidates.keys()) {
    const state = read('#page=functor&layer=proposed&selected='+id)
    assert.equal(state.selected,id)
    for (const layer of ['current','proposed']) {
      const route = {...state,layer}
      assert.deepEqual(read(writeRoute(route)), route)
      const graph = graphLayer(state.page,route)
      assert.equal(graph.nodes.find(n=>n.id===id).active,layer==='proposed')
    }
  }
}
