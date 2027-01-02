import './test/articles.mjs'
import './test/prose.mjs'
import './test/polaris.mjs'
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
import { readdirSync, readFileSync } from 'node:fs'
import { gzipSync } from 'node:zlib'
import { catalogue as data, entries, pairings, structuralLinks } from './dist/data.js'
import { parentIndex } from './dist/laws.js'
import layouts from './dist/orion.json' with { type: 'json' }
import { retired } from "./dist/hierarchy.js"
import { nodeW, nodeH, rankedLayout, pathFor } from './dist/graph.js'
import { pages, unionOf, graphLayer } from './dist/model.js'

// Keep the same first-use boundaries. Measure the bytes paid on separate
// HTTP requests, not a single compressed concatenation of the scripts.
const modules = root => readdirSync(root).filter(f => f.endsWith('.js')).sort()
const transfer = root => modules(root).reduce((n,file) =>
  n + gzipSync(readFileSync(root + '/' + file), { level: 5 }).length, 0)
const authored = transfer('web')
function checkScripts(root) {
  assert.deepEqual(modules(root), modules('web'))
  assert(transfer(root) < authored, 'No script transfer saving')
}
assert.throws(() => checkScripts('web'), /No script transfer saving/)
checkScripts('dist')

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
const names = Object.keys(entries)
function checkParents(nodes) {
  const checked=new Set()
  function visit(id,path){
    if(checked.has(id))return
    assert(nodes.has(id),'unknown parent '+id)
    assert(!path.has(id),'Superclass cycle at '+id)
    path.add(id)
    for(const parent of nodes.get(id))visit(parent,path)
    path.delete(id)
    checked.add(id)
  }
  for(const id of nodes.keys())visit(id,new Set())
}
checkParents(new Map(Object.entries(entries).map(([id,entry]) => [id,entry.parents])))
{
  // Feed bad declarations to the same projection that populates class pages.
  const { subclass, superclass } = parents[0]
  const project = edge => parentIndex(concepts, [...parents, edge])
  const missing = project({subclass, superclass:'UnknownParent'})
  const cycle = project({subclass:superclass, superclass:subclass})
  assert.throws(() => checkParents(missing), /unknown parent UnknownParent/)
  assert.throws(() => checkParents(cycle), /Superclass cycle at /)
}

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
function checkWire(graph, {from,to}, drawing, lines) {
  function attached(id,[x,y]) {
    const [u,v]=graph.coords[id]
    const dx=Math.abs(u-x)-nodeW(id)/2, dy=Math.abs(v-y)-nodeH/2
    assert(Math.hypot(Math.max(dx,0),Math.max(dy,0))<=5,from+' → '+to+' detached from '+id)
  }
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
  const [move,...segments] = drawing.split(/ (?=[A-Z])/)
  assert(move.startsWith('M') && segments.at(-1)?.startsWith('L'))
  let start = move.slice(1).split(',').map(Number)
  attached(from,start)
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
  attached(to,start)
  return start
}

// Count proper crossings, ignoring coincident endpoints. Test each
// visible layer separately since its exclusive paths never meet.
function crosses([x,y,u,v],[a,b,c,d]) {
  const det=u*d-v*c
  if (!det) return false
  const t=((a-x)*d-(b-y)*c)/det, s=((a-x)*v-(b-y)*u)/det
  return t>0 && t<1 && s>0 && s<1
}
function checkCrossings(layer,paths) {
  const keys=[...new Set([...layer].map(e=>e.from+'/'+e.to))]
  for (const [i,key] of keys.entries()) for (const other of keys.slice(i+1)) {
    let count=0
    for (const a of paths.get(key)) for (const b of paths.get(other))
      if (crosses(a,b)) count++
    assert(count<=1,key+' crosses '+other+' more than once')
  }
}
function separation(coords){
  const positions=Object.entries(coords)
  for(const [i,[a,[x,y]]] of positions.entries())
    for(const [b,[u,v]] of positions.slice(i+1))
      assert(Math.abs(y-v)>=nodeH+16 || Math.abs(x-u)>=(nodeW(a)+nodeW(b))/2+10,a+' overlaps '+b)
}
{
  // Lay out full labels with a faulty measure that sees only their initials.
  // The independent clearance check must still use their displayed widths.
  const row = measure => rankedLayout(['Functor','Contravariant'], [], false, measure).coords
  separation(row(nodeW))
  const crowded = row(id => nodeW(id[0]))
  assert.throws(() => separation(crowded), / overlaps /)
}
{
  // Route two parallel arrows. Sending one through the far lane takes it
  // across its neighbour and back. Both SVG paths must remain valid alone.
  const edges = [{from:'A',to:'C'}, {from:'B',to:'D'}]
  const graph = rankedLayout(['A','B','C','D'], edges, false, nodeW)
  function draw(layer, lane) {
    const paths = new Map()
    for (const edge of layer) {
      const {from,to} = edge, key = from+'/'+to
      let routing = graph
      if (from==='B' && lane!==undefined) {
        const [x,y] = graph.coords[from], [u,v] = graph.coords[to]
        const waypoints = [[x,y+nodeH/2+1], [lane,(y+v)/2], [u,v-nodeH/2-3]]
        routing = {...graph, boxes:[], pathsByPair:new Map([[key,waypoints]])}
      }
      const lines = []
      checkWire(graph,edge,pathFor(routing,edge),lines)
      paths.set(key,lines)
    }
    return paths
  }
  const diagonal = [{from:'A',to:'D'}, {from:'B',to:'C'}]
  checkCrossings(diagonal,draw(diagonal)) // one crossing is legal
  const near = graph.coords.B[0] > graph.coords.A[0] ? graph.w : 0
  checkCrossings(edges,draw(edges,near))
  const doubled = draw(edges,graph.w-near)
  assert.throws(() => checkCrossings(edges,doubled), /A\/C crosses B\/D more than once/)
}
for (const page of pages) {
  const { edges } = graphLayer(page, { layer: 'current', hidden: new Set() })
  for (const edge of edges) {
    if (!edge.active) continue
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
  for (const [i,compact] of [false,true].entries()) {
    const graph = layouts[page.id][i]
    assert.equal(graph.compact,compact)
    assert.equal(graph.wires.length,union.edges.length)
    assert.deepEqual(Object.keys(graph.coords).sort(),[...union.slots].sort())
    separation(graph.coords)
    // Compute the earliest legal rank independently from the exported covers.
    // A compact band may have staggered labels, never interleaved ranks.
    const incoming = new Map(union.slots.map(id=>[id,[]]))
    for (const {from,to} of [...union.next,...[...union.old].filter(e=>retired.has(e.to))]) {
      assert(graph.coords[from][1]<graph.coords[to][1],from+' → '+to)
      incoming.get(to).push(from)
    }
    const depth = id => 1+Math.max(-1,...incoming.get(id).map(depth))
    const expected = new Map([...incoming.keys()].map(id=>[id,depth(id)]))
    if (expected.has('Phantom')) expected.set('Phantom',Math.max(...expected.values())+1)
    for (const a of union.slots) for (const b of union.slots)
      if (expected.get(a)<expected.get(b))
        assert(graph.coords[a][1]+nodeH<graph.coords[b][1],a+' intrudes on '+b+' rank')
    const paths=new Map()
    const tips = []
    union.edges.forEach((e,index)=>{
      const lines=[], id=e.from+'/'+e.to
      const tip=checkWire(graph,e,graph.wires[index],lines)
      if (paths.has(id)) assert.deepEqual(lines,paths.get(id),'wire moves on layer change '+id)
      else {
        paths.set(id,lines)
        tips.push(tip)
      }
    })
    checkCrossings(union.old,paths)
    checkCrossings(union.next,paths)
    for(const [i,[x,y]] of tips.entries())
      for(const [a,b] of tips.slice(i+1)) assert(Math.hypot(a-x,b-y)>=14,'Overlapping union arrows')
  }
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

// Without an explicit icon, Firefox makes an undeclared /favicon.ico
// request even on a secondary page using the mark in its body.
for (const file of readdirSync('dist').filter(name => name.endsWith('.html'))) {
  const html = readFileSync('dist/' + file, 'utf8')
  assert.match(html, /<link rel="icon" href="mark\.svg"/, file)
}
