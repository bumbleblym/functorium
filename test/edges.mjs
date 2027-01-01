import assert from 'node:assert/strict'
import { charts, pairs, pairFor, interactions, roundTripCases, vertices } from '../dist/space.js'
import guide from '../dist/guide.json' with { type: 'json' }
import { wireAt } from '../dist/edges.js'
// Intersecting segments with opposite slopes in depth. DOM order
// must not decide which one gets the pointer.
const segment = (a, b, pair) => ({
  u: { px: a[0], py: a[1], depth: a[2], divisor: a[3] ?? 1 },
  v: { px: b[0], py: b[1], depth: b[2], divisor: b[3] ?? 1 },
  pair,
  visible: true,
})
const vertical = segment([2, 0, 1], [2, 10, -1], 'vertical')
const horizontal = segment([0, 4, -1], [10, 4, 1], 'horizontal')
for (const candidates of [
  [vertical, horizontal],
  [horizontal, vertical],
]) {
  assert.equal(wireAt(2, 4, candidates), 'vertical')
  assert.equal(wireAt(2.5, 4, candidates), 'horizontal')
  assert.equal(wireAt(2, 4, [...candidates, { ...horizontal, visible: false }]), 'vertical')
}
assert.equal(wireAt(2, 4, [{ ...vertical, visible: false }, horizontal]), 'horizontal')
// At the crossing, affine interpolation gives depth 0, while
// perspective puts the sloped segment at +0.1, ahead of the flat one.
const sloped = segment([0, 0, -1, 1.1], [10, 10, 1, 0.9], 'slope')
const flat = segment([0, 10, 0.05], [10, 0, 0.05], 'flat')
assert.equal(wireAt(5, 5, [sloped, flat]), 'slope')
assert.equal(wireAt(5, 5, [flat, { ...sloped, u: sloped.v, v: sloped.u }]), 'slope')
// Resolve both endpoints through the same public lookup as a tap.
for(const [i,a] of vertices.entries())for(const b of vertices.slice(i+1)){
  const pair=pairFor(a,b)
  assert.deepEqual(new Set([pair.a,pair.b]),new Set([a,b]))
  assert.equal(pairFor(b,a),pair)
}
for (const pair of pairs.values()) {
  for (const [name, chart] of Object.entries(charts)) {
    const changed = chart.axes.flatMap((d, i) => (d.value(pair.a) !== d.value(pair.b) ? [i] : []))
    assert.deepEqual(pair[name], changed)
    assert.equal(
      chart.edges.some((e) => e.pair === pair),
      changed.length === 1,
    )
  }
  const reversed = (str) => str.split(' -> ').reverse().join(' -> ')
  assert.equal(
    pair.reversed,
    reversed(pair.a.signature) === pair.b.signature &&
      reversed(pair.a.unitSignature) === pair.b.unitSignature,
  )
}
for (const i of interactions) {
  assert(i.members.length >= 2 && i.assumptions)
  for (const id of i.refs) assert(guide.references[id])
  for (const code of i.implementations) assert(guide.snippets[code])
}
// Interaction titles are editable. The independently known identities
// belong to the instance and must survive reordering or relabelling.
function identities(records){
  const evidence=new Map(records.filter(i=>i.binary).map(i=>[i.instance.join(' '),
    [i.binary,i.unit].flatMap(p=>[p.section.status,p.retraction.status])]))
  const yes='Checked',unit='Vacuous',no='Counterexample'
  for(const [key,result] of [
    ['(->) a',[yes,yes,unit,unit]],
    ['base:Prelude.Maybe',[no,yes,unit,no]],
    ['base:Data.List.List',[no,no,unit,no]],
  ])assert.deepEqual(evidence.get(key),result,'round trip for '+key)
}
identities(interactions)
console.log(pairs.size,'pairs, references and independent binary/unit identities checked')

import { readRoute, writeRoute } from '../dist/model.js'
import { difference, describe } from '../dist/edges.js'
function checkComparison(pair,html){
  const endpoints=[pair.a,pair.b]
  const signatures=[...html.matchAll(/<pre><b>(.*?)<\/b> ::\n(.*?)<\/pre>/gs)]
    .map(([,name,sig])=>[name,sig.replaceAll(/<\/?mark>/g,'').replaceAll('&gt;','>')])
  assert.deepEqual(signatures,[
    ...endpoints.map(op=>[op.operationName,op.signature]),
    ...endpoints.map(op=>[op.unitName,op.unitSignature])
  ],'mislabelled comparison')
  const trip=html.includes('<table><thead><tr><th><pre>g . f = id')
  assert.equal(trip,pair.reversed,'misplaced round trip')
  if(trip){
    const body=html.split('f . g = id</pre></th>')[1].split('</table>')[0]
    const rows=[...body.matchAll(/<tr><td>(.*?)<\/td><td>(.*?)<\/td><td>(.*?)<\/td><\/tr>/g)]
      .map(([,s,r,label])=>[s==='Yes',r==='Yes',label])
    assert.deepEqual(rows.sort(),roundTripCases.toSorted())
  }
  const sources=[...html.matchAll(/<div class="studyRefs">(.*?)<\/div>/gs)].at(-1)[1]
  const urls=[...sources.matchAll(/href="([^"]*)"/g)].map(m=>m[1])
  assert(urls.every(url=>Object.values(guide.references).some(r=>r.url===url)),'unrelated source')
  for(const [direction,ref] of [['Lax','Monoidal'],['Oplax','OplaxArticle']])
    assert.equal(urls.includes(guide.references[ref].url),endpoints.some(op=>op.direction===direction),'wrong source')
}
{
  const pair=[...pairs.values()].find(p=>p.reversed)
  // A lost reversal bit in the input must remove the actual table.
  assert.throws(()=>checkComparison(pair,describe({...pair,reversed:false},'operational')),/misplaced round trip/)
}
const parse = (hash) => readRoute(hash, () => 'Monad')
assert.equal(parse('#operations&edge=invalid').edge, null)
for (const pair of pairs.values()) {
  const route = parse('#edge=' + pair.b.id + '~' + pair.a.id)
  assert.equal(route.edge, pair)
  assert.equal(route.mode, 'operations')
  for (const system of Object.keys(charts)) {
    const next = parse(writeRoute({ ...route, system }))
    assert.equal(next.edge, pair)
    assert.equal(next.system, system)
    const html = describe(pair, system)
    assert(html.includes(pair.a.className) && html.includes(pair.b.className) && !html.includes('undefined'))
    checkComparison(pair,html)
  }
}
const variable = (variable,...args) => ({ head:{ variable }, args })
const applied = x => variable('f',variable(x))
const arrow = (a,b) => ({ head:{ former:'Fun' }, args:[a,b] })
assert.deepEqual(difference(applied('a'), applied('a')), ['f a', 'f a'])
assert(difference(applied('a'), applied('b')).every((s) => s.includes('<mark>')))
const higherOrder = ['(a -> b) -> f a -> f b', '(a -> b) -> f b -> f a']
const higher = (a,b) => arrow(arrow(variable('a'),variable('b')),arrow(applied(a),applied(b)))
const compared = difference(higher('a','b'), higher('b','a'))
assert.deepEqual(compared.map(s => s.replaceAll(/<\/?mark>/g, '').replaceAll('&gt;', '>')), higherOrder)
assert(compared.every(s => s.includes('f <mark>') && s.startsWith('(a -&gt; b) -> ')))

for (const pair of pairs.values()) {
  const html=describe(pair,'operational')
  const stale = {...pair,a:{...pair.a,signature:'stale -> display',unitSignature:'forged'}}
  checkComparison(pair,describe(stale,'operational'))
  stale.a.term={body:arrow(applied('changed'),applied('result'))}
  assert.throws(()=>checkComparison(pair,describe(stale,'operational')),/mislabelled comparison/)
  const title=html.match(/<h1>(.*?)<\/h1>/)[1]
  assert(title.includes(pair.a.className) && title.includes(pair.b.className),title)
  assert.doesNotMatch(html,/ · <strong>|<p><code>|Take f = | · [^<]* ≠ /)
  if (pair.reversed) assert(html.includes('<pre>f = '))
}
