import './test/slots.mjs'
import './test/inflection.mjs'
import './test/findings.mjs'
import './test/questions.mjs'
import './test/exports.mjs'
import './test/views.mjs'
import './test/atlas.mjs'
import './test/preferences.mjs'
import './test/edges.mjs'
import './test/guide.mjs'
import './test/camera.mjs'
import './test/operations.mjs'
import './test/formula.mjs'
import './test/model.mjs'
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { catalogue as data, entries, pairings, structuralLinks } from './dist/data.js'
import layouts from './dist/orion.json' with { type: 'json' }
import { unionLayout, layoutFor, route, pathFor, nodeW, nodeH } from './dist/graph.js'
import { pages, unionOf, project, libraries } from './dist/model.js'

execFileSync(process.execPath, ['--check', 'dist/app.js'])
for (const file of ['LICENSE', 'THIRD_PARTY_NOTICES.txt']) {
  assert.deepEqual(readFileSync('dist/' + file), readFileSync(file))
}
const { concepts, relationships, comparisons } = data
const classes = Object.keys(concepts).filter((id) => concepts[id].kind === 'class')
const forms = Object.keys(concepts).filter((id) => concepts[id].kind === 'presentation')
assert.deepEqual(Object.values(pairings).sort(), forms.sort())
const declared = data.atlas.superclasses
assert(declared.every(r => r.kind === 'superclass'))
assert(relationships.every(r => r.kind !== 'superclass'))
const parents = declared.filter(edge => edge.classParent)
const unique = new Set()
for (const r of [...declared, ...relationships]) {
  let a, b
  switch (r.kind) {
    case 'superclass':
      a = r.superclass
      b = r.subclass
      assert(classes.includes(a) && classes.includes(b))
      assert(r.constraint && concepts[b].definition.split('=>')[0].includes(r.constraint))
      break
    case 'equivalence':
      a = r.classId
      b = r.presentationId
      assert(classes.includes(a) && forms.includes(b) && r.assumptions)
      assert.equal(pairings[a], b)
      if (concepts[b].source.kind === 'class') assert.equal(concepts[b].source.id, a)
      break
    case 'conceptual':
      a = r.from
      b = r.to
      assert(['extension', 'analogy'].includes(r.basis))
      assert(r.reason && entries[a] && entries[b])
      assert(structuralLinks.some(link => link.basis === r.basis && link.from === a && link.to === b))
      break
    default:
      assert.fail('Unexpected relationship kind')
  }
  assert.notEqual(a, b)
  const key = [r.kind, a, b].join('/')
  assert(!unique.has(key), key)
  unique.add(key)
}
for (const { left, right, text } of comparisons) {
  assert(entries[left] && entries[right] && left !== right && text)
}
assert(structuralLinks.some((r) => r.kind === 'conceptual' && r.from === 'Bind' && r.to === 'Monad'))
assert(declared.some((r) => r.subclass === 'Bifunctor' && r.constraint === 'forall a. Functor (p a)'))

const names = Object.keys(entries)
function checkParents(nodes) {
  const checked=new Set()
  function visit(id,path){
    if(checked.has(id))return
    assert(nodes[id],'unknown parent '+id)
    assert(!path.has(id),'Superclass cycle at '+id)
    path.add(id)
    for(const parent of nodes[id].parents)visit(parent,path)
    path.delete(id)
    checked.add(id)
  }
  for(const id of Object.keys(nodes))visit(id,new Set())
}
checkParents(entries)
assert.throws(()=>checkParents({A:{parents:['B']}}),/unknown parent/)
assert.throws(()=>checkParents({A:{parents:['B']},B:{parents:['A']}}),/Superclass cycle/)

const links = new Set(),
  visited = new Set()
for (const [k, d] of Object.entries(entries)) {
  assert.equal(d.kind, concepts[k].kind, k)
  assert(d.op, k)
  assert.deepEqual(
    d.parents,
    parents.filter((r) => r.subclass === k).map((r) => r.superclass),
  )
  assert.ok(
    d.description &&
      d.def &&
      d.example.includes('--') &&
      d.instances.length &&
      d.laws.length &&
      d.url.startsWith('https:'),
    k,
  )
  assert.ok(
    d.laws.every((t,i) => t.length === 2 && t[0] === concepts[k].laws[i] &&
      t[0].name && t[0].equation && Array.isArray(t[1]) && t[1].every(([id,ls]) => id && ls.length && ls.every(l => l.name && l.equation))) &&
      d.instances.every(([head, description]) => head && typeof description === 'string') &&
      d.instances.some(([, description]) => description),
    k,
  )
  assert.ok(!/undefined|\[object Object\]/.test(JSON.stringify(d)))
}

// Read what the browser receives. Both layers must use these positions,
// including their curves and the straight run under each arrowhead.
function layoutAsset(original,edges,stored){
  const {w,h,coords,outline,compact}=original
  const wires=edges.map(edge=>pathFor(original,edge))
  assert.deepEqual(stored,JSON.parse(JSON.stringify({w,h,coords,outline,compact,wires})),'stale Orion asset')
}
const toy={w:300,h:300,coords:{A:[100,50],B:[100,250]}}
const arrow={from:'A',to:'B'}
assert.throws(()=>layoutAsset(toy,[arrow],{...toy,wires:[]}),/stale Orion asset/)

function checkWire(graph, edge, lines) {
  const { from, to } = edge
  const path = route(graph, edge)
  const obstacles = Object.entries(graph.coords).map(([name, [cx, cy]]) => {
    const gap = name === from || name === to ? -0.1 : 5
    return { name, cx, cy, dx: nodeW(name) / 2 + gap, dy: nodeH / 2 + gap }
  })
  function checkSegment([ax,ay],[bx,by],control,trace) {
    let px=ax, py=ay
    assert(ax !== bx || ay !== by, from + ' → ' + to + ' has a directionless segment')
    for (let j = 0; j <= 100; j++) {
      const t = j / 100, u = t * t * (3 - 2 * t)
      const point = (a,b,c) => control ? (1-u)**2*a+2*u*(1-u)*c+u*u*b : a+u*(b-a)
      const x = point(ax,bx,control?.[0]), y = point(ay,by,control?.[1])
      // Reuse the samples to flatten each bend into twenty chords.
      if (trace && j && j%(control ? 5 : 100)===0) {
        trace.push([px,py,x-px,y-py])
        px=x
        py=y
      }
      assert(x >= 0 && x <= graph.w && y >= 0 && y <= graph.h, from + ' → ' + to + ' outside canvas')
      for (const { name, cx, cy, dx, dy } of obstacles) {
        if (!(Math.abs(x - cx) >= dx || Math.abs(y - cy) >= dy))
          assert.fail(`${from} → ${to} obstructed by ${name} at ${x},${y} compact=${graph.compact}`)
      }
    }
  }
  assert(path.length >= 2)
  if (path.length>2) for (let i = 1; i < path.length; i++) checkSegment(path[i-1],path[i])

  const [move,...segments] = pathFor(graph,edge).split(/ (?=[A-Z])/)
  assert.equal(move,'M'+path[0])
  assert.equal(segments.at(-1),'L'+path.at(-1))
  let start = path[0]
  for (const [index,segment] of segments.entries()) {
    const command=segment[0]
    const points=segment.slice(1).split(' ').map(p=>p.split(',').map(Number))
    assert(command==='Q' && points.length===2 || command==='L' && points.length===1)
    const end=points.at(-1), control=command==='Q' && points[0]
    checkSegment(start,end,control,lines)
    if (index===segments.length-1)
      assert(Math.hypot(end[0]-start[0],end[1]-start[1])>=9-1e-6,from+' → '+to+' short final tangent')
    start=end
  }
  return path
}

// Count proper crossings, ignoring coincident endpoints. Test each
// visible layer separately since its exclusive paths never meet.
function crosses([x,y,u,v],[a,b,c,d]) {
  const det=u*d-v*c
  if (!det) return false
  const t=((a-x)*d-(b-y)*c)/det, s=((a-x)*v-(b-y)*u)/det
  return t>0 && t<1 && s>0 && s<1
}
assert(crosses([0,0,2,2],[0,2,2,-2]))
assert(!crosses([0,0,2,2],[0,0,1,2]))

function checkCrossings(layer,paths) {
  const keys=[...new Set([...layer].map(e=>e.from+'/'+e.to))]
  for (const [i,key] of keys.entries()) for (const other of keys.slice(i+1)) {
    let count=0
    for (const a of paths.get(key)) for (const b of paths.get(other))
      if (crosses(a,b)) count++
    assert(count<=1,key+' crosses '+other+' more than once')
  }
}
assert.throws(()=>checkWire({...toy,coords:{...toy.coords,C:[100,150]}},arrow),/obstructed by C/)
assert.throws(()=>checkCrossings([arrow,{from:'C',to:'D'}],new Map([
  ['A/B',[[0,0,4,0]]],['C/D',[[1,-1,0,2],[1,1,2,0],[3,1,0,-2]]]
])),/more than once/)

function separation(coords){
  const positions=Object.entries(coords)
  for(const [i,[a,[x,y]]] of positions.entries())
    for(const [b,[u,v]] of positions.slice(i+1))
      assert(Math.abs(y-v)>=nodeH+16 || Math.abs(x-u)>=(nodeW(a)+nodeW(b))/2+10,a+' overlaps '+b)
}
assert.throws(()=>separation({A:[5,6],B:[5,7]}),/overlaps/)

const presentation = new Map(Object.entries(pairings))
for (const page of pages) {
  const { edges } = project(page, { hidden: new Set() })
  for (const edge of edges) {
    if (edge.kind === 'superclass') {
      assert(entries[edge.to].parents.includes(edge.from))
      links.add(edge.from + '→' + edge.to)
    } else assert.equal(edge.basis, 'extension')
  }
  for (const slot of page.slots) {
    visited.add(slot)
    if (pairings[slot]) visited.add(pairings[slot])
  }

  const union = unionOf(page)
  const address=e=>[e.from,e.to,e.kind]
  assert.deepEqual([...union.old].map(address),edges.map(address))
  const uniqueEdges = [...new Map(union.edges.map(e=>[e.from+'/'+e.to,e])).values()]
  for (const [i,compact] of [false,true].entries()) {
    const graph = unionLayout(page,compact)
    layoutAsset(graph,union.edges,layouts[page.id][i])
    assert.deepEqual(Object.keys(graph.coords).sort(),[...union.slots].sort())
    // Prove the current geometry is a restriction first. The union checks
    // then cover both layers without sampling the same curves twice.
    const current = layoutFor(page,compact)
    assert.deepEqual(Object.keys(current.coords).sort(),[...page.slots].sort())
    for (const slot of page.slots) assert.deepEqual(current.coords[slot],graph.coords[slot])
    for (const edge of edges){
      assert.deepEqual(route(current,edge),route(graph,edge))
      assert.equal(pathFor(current,edge),pathFor(graph,edge))
    }
    separation(graph.coords)
    // Compute the earliest legal rank independently from the exported covers.
    // A compact band may have staggered labels, never interleaved ranks.
    const incoming = new Map(union.slots.map(id=>[id,[]]))
    for (const {from,to} of union.next) {
      assert(graph.coords[from][1]<graph.coords[to][1],from+' → '+to)
      incoming.get(to).push(from)
    }
    const depth = id => 1+Math.max(-1,...incoming.get(id).map(depth))
    const expected = new Map([...incoming.keys()].map(id=>[id,depth(id)]))
    if (expected.has('Phantom')) expected.set('Phantom',Math.max(...expected.values())+1)
    for (const id of new Set([...union.next].flatMap(e=>[e.from,e.to])))
      assert.equal(graph.ranks[id],expected.get(id),id+' has wrong rank')
    for (const a of union.slots) for (const b of union.slots)
      if (graph.ranks[a]<graph.ranks[b])
        assert(graph.coords[a][1]+nodeH<graph.coords[b][1],a+' intrudes on '+b+' rank')
    const paths=new Map()
    const tips = uniqueEdges.map(e=>{
      const lines=[]
      paths.set(e.from+'/'+e.to,lines)
      return checkWire(graph,e,lines).at(-1)
    })
    checkCrossings(union.old,paths)
    checkCrossings(union.next,paths)
    for(const [i,[x,y]] of tips.entries())
      for(const [a,b] of tips.slice(i+1)) assert(Math.hypot(a-x,b-y)>=14,'Overlapping union arrows')
  }

  // Exercise all masks once and cross focus with their boundaries.
  const ids = page.slots.map(slot => pairings[slot] ?? slot)
  const wires = edges.map(e => e.from + '/' + e.to)
  const checkProjection = (hidden, focus) => {
    const { nodes, edges } = project(page, { hidden, focus, presentation })
    assert.deepEqual(nodes.map(n => n.slot), page.slots)
    assert.deepEqual(nodes.map(n => n.id), ids)
    assert.deepEqual(edges.map(e => e.from + '/' + e.to), wires)
    for (const n of nodes) assert.equal(n.filtered, hidden.has(entries[n.slot].pkg))
    for (const e of edges)
      assert.equal(e.filtered, hidden.has(entries[e.from].pkg) || hidden.has(entries[e.to].pkg))
  }
  for (let mask = 0; mask < 2 ** libraries.length; mask++) {
    const hidden = new Set(libraries.filter((_, i) => mask & (1 << i)))
    checkProjection(hidden, null)
  }
  for (const focus of page.slots)
    for (const mask of [[], libraries, ...libraries.map(pkg => [pkg])])
      checkProjection(new Set(mask), focus)
}
assert.deepEqual(visited, new Set(names))
assert.deepEqual(links, new Set(parents.map(r => r.superclass + '→' + r.subclass)))
console.log(
  classes.length,
  'classes,',
  forms.length,
  'presentations,',
  links.size,
  'declared edges across',
  pages.length,
  'pages checked at desktop and mobile sizes',
)
