import './test/exports.mjs'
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
import { unionLayout, layoutFor, route, nodeW, nodeH } from './dist/graph.js'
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
const checked = new Set()
function checkParents(id, path = new Set()) {
  if (checked.has(id)) return
  assert(!path.has(id), 'Superclass cycle at ' + id)
  path.add(id)
  for (const parent of entries[id].parents) {
    assert(entries[parent], parent)
    checkParents(parent, path)
  }
  path.delete(id)
  checked.add(id)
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
  checkParents(k)
}

// Check every segment of both direct and routed arrows.
function checkWire(graph, edge) {
  const { from, to } = edge
  const path = route(graph, edge)
  const obstacles = Object.entries(graph.coords).map(([name, [cx, cy]]) => {
    const gap = name === from || name === to ? -0.1 : 5
    return { name, cx, cy, dx: nodeW(name) / 2 + gap, dy: nodeH / 2 + gap }
  })
  assert(path.length >= 2)
  for (let i = 1; i < path.length; i++) {
    const [ax, ay] = path[i-1], [bx, by] = path[i]
    assert(ax !== bx || ay !== by, from + ' → ' + to + ' has a directionless segment')
    for (let j = 0; j <= 100; j++) {
      // Keep the same 101 sample locations, concentrated near the ends.
      const t = j / 100, u = t * t * (3 - 2 * t)
      const x = ax + u * (bx - ax), y = ay + u * (by - ay)
      assert(x >= 0 && x <= graph.w && y >= 0 && y <= graph.h, from + ' → ' + to + ' outside canvas')
      for (const { name, cx, cy, dx, dy } of obstacles) {
        if (!(Math.abs(x - cx) >= dx || Math.abs(y - cy) >= dy))
          assert.fail(`${from} → ${to} obstructed by ${name} at ${x},${y} compact=${graph.compact}`)
      }
    }
  }
  return path
}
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

  for (const compact of [false, true]) {
    const graph = layoutFor(page, compact)
    const positions = Object.entries(graph.coords)
    assert.deepEqual(Object.keys(graph.coords).sort(), [...page.slots].sort())
    // Clearance is symmetric. Check each unordered pair once per layout.
    for (const [i, [slot, [x, y]]] of positions.entries()) {
      for (const [other, [u, v]] of positions.slice(i + 1)) {
        assert(
          Math.abs(y - v) >= nodeH + 16 || Math.abs(x - u) >= (nodeW(slot) + nodeW(other)) / 2 + 10,
          slot + ' too close to ' + other,
        )
      }
    }
    const paths = edges.map(edge => checkWire(graph, edge))
    for (let i = 0; i < edges.length; i++) {
      const [x, y] = paths[i].at(-1)
      for (const other of paths.slice(i + 1)) {
        const [u, v] = other.at(-1)
        assert(Math.hypot(x - u, y - v) >= 14, 'Overlapping arrows at ' + edges[i].to)
      }
    }
  }

  const union = unionOf(page)
  const uniqueEdges = [...new Map(union.edges.map(e=>[e.from+'/'+e.to,e])).values()]
  for (const compact of [false,true]) {
    const graph = unionLayout(page,compact)
    assert.deepEqual(Object.keys(graph.coords).sort(),[...union.slots].sort())
    for (const [a,[x,y]] of Object.entries(graph.coords)) {
      for (const [b,[u,v]] of Object.entries(graph.coords)) if(a < b)
        assert(Math.abs(y-v)>=nodeH+16 || Math.abs(x-u)>=(nodeW(a)+nodeW(b))/2+10,a+' overlaps '+b)
    }
    const current = layoutFor(page,compact)
    for (const slot of page.slots) assert.deepEqual(current.coords[slot],graph.coords[slot])
    // Compute the earliest legal rank independently from the exported covers.
    // A compact band may have staggered labels, never interleaved ranks.
    const incoming = new Map(union.slots.map(id=>[id,[]]))
    for (const {from,to} of union.next) {
      assert(graph.coords[from][1]<graph.coords[to][1],from+' → '+to)
      incoming.get(to).push(from)
    }
    const depth = id => 1+Math.max(-1,...incoming.get(id).map(depth))
    const expected = new Map([...incoming.keys()].map(id=>[id,depth(id)]))
    if (expected.has('Phantom')) {
      expected.set('Phantom',Math.max(...expected.values()))
      expected.set('EmptyShape',expected.get('Phantom')+1)
    }
    for (const id of new Set([...union.next].flatMap(e=>[e.from,e.to])))
      assert.equal(graph.ranks[id],expected.get(id),id+' has wrong rank')
    for (const a of union.slots) for (const b of union.slots)
      if (graph.ranks[a]<graph.ranks[b])
        assert(graph.coords[a][1]+nodeH<graph.coords[b][1],a+' intrudes on '+b+' rank')
    const tips = uniqueEdges.map(e=>checkWire(graph,e).at(-1))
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
