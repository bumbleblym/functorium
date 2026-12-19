import './test/model.mjs'
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import data from './dist/catalogue.json' with { type: 'json' }
import { entries, pairings, structuralLinks } from './dist/data.js'
import { views, edgesFor, wirePath, layoutFor, nodeW } from './dist/graph.js'

execFileSync(process.execPath, ['--check', 'dist/app.js'])
// Captured from the TypeScript exporter before migration. Keep no second catalogue.
const digest = execFileSync(process.execPath, ['test/semantic-hash.mjs', 'dist/catalogue.json'], { encoding: 'utf8' })
assert.equal(digest.trim(), readFileSync('test/catalogue.sha256', 'utf8').trim(), 'Catalogue content changed')
assert.equal(data.schemaVersion, 1)
for (const file of ['LICENSE', 'THIRD_PARTY_NOTICES.txt']) {
  assert.deepEqual(readFileSync('dist/' + file), readFileSync(file))
}
const { concepts, relationships, comparisons } = data
const classes = Object.keys(concepts).filter((id) => concepts[id].kind === 'class')
const forms = Object.keys(concepts).filter((id) => concepts[id].kind === 'presentation')
assert.equal(classes.length, 38)
assert.equal(forms.length, 6)
assert.deepEqual(Object.values(pairings).sort(), forms.sort())
// The presence of Plus must not hide the Alt / Sum pairing equivalence.
const formEdges = edgesFor(views.findIndex(v => v.custom), true).filter(e => e.kind === 'equivalence')
assert.equal(formEdges.length, forms.length)
for (const [id, form] of Object.entries(pairings)) {
  assert(formEdges.some(({from, to}) => (from === id && to === form) || (from === form && to === id)), form)
}
const declared = relationships.filter((r) => r.kind === 'superclass')
assert.equal(declared.length, 34)
const unique = new Set()
for (const r of relationships) {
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
      assert(r.reason && entries[a] && entries[b])
      if (r.basis === 'analogy') assert(entries[a].analogies.includes(b))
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
assert.deepEqual(entries.Monad.parents, ['Applicative'])
assert.deepEqual(entries.Applicative.parents, ['Functor'])
assert.equal(pairings.Applicative, 'Monoidal')
assert(structuralLinks.some((r) => r.kind === 'conceptual' && r.from === 'Bind' && r.to === 'Monad'))
assert(declared.some((r) => r.subclass === 'Bifunctor' && r.constraint === 'forall a. Functor (p a)'))

// Retain the original layout, reachability, and wire obstruction checks.
const names = Object.keys(entries)
const links = new Set(),
  visited = new Set()
for (const [k, d] of Object.entries(entries)) {
  assert(d.tone && d.op)
  assert.deepEqual(
    d.parents,
    declared.filter((r) => r.subclass === k).map((r) => r.superclass),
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
    d.laws.concat(d.instances).every((t) => t.length === 2 && t[1]),
    k,
  )
  assert.ok(!/undefined|\[object Object\]/.test(JSON.stringify(d)))
  for (const p of d.parents) assert.ok(entries[p], p)
  const parentPaths = (n, stack = []) => {
    assert(!stack.includes(n))
    entries[n].parents.forEach((p) => parentPaths(p, [...stack, n]))
  }
  parentPaths(k)
}

for (const [index] of views.entries())
  for (const narrow of [false, true])
    for (const fine of [false, true]) {
      const v = layoutFor(index, narrow)
      const map = fine ? v.fine : v.std
      assert(map[v.start])
      for (const [id, [x, y]] of Object.entries(map)) {
        visited.add(id)
        assert(entries[id], id)
        assert(fine || entries[id].pkg !== 'semigroupoids')
        for (const [other, [x2, y2]] of Object.entries(map))
          if (id !== other)
            assert(
              Math.abs(y2 - y) > 68 || Math.abs(x2 - x) > (nodeW(id) + nodeW(other)) * 0.5 + 3,
              id + ' collides with ' + other,
            )
      }
      for (const { from: a, to: b, kind } of edgesFor(index, fine)) {
        assert(map[a] && map[b])
        if (kind === 'superclass') {
          assert(entries[b].parents.includes(a))
          links.add(a + '→' + b)
        } else {
          assert(
            structuralLinks.some(
              (r) =>
                r.kind === kind &&
                ((r.from === a && r.to === b) || (kind === 'equivalence' && r.from === b && r.to === a)),
            ),
          )
        }
        let path = wirePath(a, b, map, index, fine, narrow)
        let [x, y, x1, y1, x2, y2, x3, y3] = path.match(/-?[0-9.]+/g).map(Number)
        if (path.includes('H')) {
          x3 = x1
          y3 = y2 = y1 = y
          x2 = x3
        }
        let blocked = new Set()
        for (let t = 0; t <= 1; t += 0.01) {
          let u = 1 - t,
            xx = u ** 3 * x + 3 * t * u * u * x1 + 3 * t * t * u * x2 + t ** 3 * x3,
            yy = u ** 3 * y + 3 * t * u * u * y1 + 3 * t * t * u * y2 + t ** 3 * y3
          for (const [name, [cx, cy]] of Object.entries(map))
            if (name !== a && name !== b && Math.abs(xx - cx) < nodeW(name) / 2 + 4 && Math.abs(yy - cy) < 36)
              blocked.add(name)
        }
        if (blocked.size) {
          console.error('Covered edge', v.title, fine, a, b, [...blocked])
          process.exitCode = 1
        }
      }
    }
assert.equal(visited.size, names.length)
for (const d of Object.values(entries))
  for (const p of d.parents) assert(links.has(p + '→' + d.id), 'unreachable ' + p + '→' + d.id)
const c = Object.keys(pairings).length
console.log(
  names.length - c,
  'classes,',
  c,
  'presentations,',
  links.size,
  'distinct declared edges,',
  views.length * 4,
  'layouts checked',
)
