// Check the rendered reading order independently of the data projection. A
// subject must survive on a folded sheet, but cannot stand in for its claim.
import assert from 'node:assert/strict'
import { orionArticle, geminiArticle } from '../dist/articles.js'
import { entries, contrasts } from '../dist/data.js'
import { candidates } from '../dist/hierarchy.js'
import { esc } from '../dist/markup.js'

const page = (selected,layer='current') =>
  orionArticle({selected,layer,focused:true})
function heading(id,html) {
  const title=html.match(/<h1>(.*?)<\/h1>/s)?.[1].replaceAll('<wbr>','')
  assert.ok(title?.includes('<span class="subject">'+esc(id)+'</span>'),id+' lost its name')
  assert.match(title,/<span class="claim"> [^<]+<\/span>/,id+' has no claim')
}
function resultFirst(html) {
  const equation=html.indexOf('class="law"')
  const citation=html.indexOf('class="lawSource"')
  assert(equation>=0 && citation>equation,'source before result')
  assert(!/<code>[^<]*(?: ≡ | = | :: )/.test(html.replaceAll(/<pre[^>]*>.*?<\/pre>/gs,'')),
    'inline equation')
}
for(const d of Object.values(entries)) {
  const html=page(d.id)
  heading(d.id,html)
  if(d.laws.length && d.lawSource) resultFirst(html)
  for(const t of d.cases) {
    const sample=html.split('data-support="'+esc(t.supportId)+'">')[1]?.split('</li>')[0]
    assert(sample?.includes('<pre>') && t.input.split('\n').every(line=>sample.includes(esc(line))),t.supportId)
    if(t.scope.kind==='exhaustive')assert(sample.includes('<p>'+esc(t.input)+'</p>'),t.supportId)
    if(t.outcome==='Differs' && !t.scope.evaluatedInputs) assert(sample.includes('≠') && sample.includes(esc(t.left)) && sample.includes(esc(t.right)))
  }
}
for(const id of candidates.keys()) heading(id,page(id,'proposed'))
for(const [a,b] of contrasts) {
  const html=geminiArticle(a,b)
  const title=html.match(/<h1>(.*?)<\/h1>/s)[1]
  assert(title.includes(esc(a)) && title.includes(esc(b)),title)
  if(entries[a].lawSource) resultFirst(html)
}
const apply=page('Apply')
assert.throws(()=>heading('Apply',apply.replace(/<span class="claim">.*?<\/span>/,'')),/has no claim/)
assert.throws(()=>resultFirst('<div class="lawSource"></div>'+apply),/source before result/)
assert.throws(()=>resultFirst(apply+'<code>fmap id ≡ id</code>'),/inline equation/)
assert.match(apply,/<table class="relations">.*?<th scope="row">Superclasses<\/th>.*?data-go="Functor"/s)
assert.match(page('MonadZip'),/mzip stops at the shorter input/)
assert.match(page('Functor'),/Mapping length over an optional string returns an optional number/)
for (const [owner,law] of [['MonadZip','Agreement with Apply pairing'],['ComonadApply','Extraction']]) {
  const html=page(owner)
  const evidence=html.split('data-assessment="'+law+'">')[1].split('<ul')[0]
  assert.match(evidence,/The checks (?:passed for .* and )?failed for [^<]+\./)
  assert.doesNotMatch(evidence,/ · /)
}
// The same descriptions also appear in searches and comparisons. Keep
// complete sentences in the catalogue instead of rewriting one view.
function checkDescription(description) {
  assert.doesNotMatch(description,/^(?:\w+s (?:over|a|the) |Not compared \()| — /,'fragmentary instance note')
  assert.match(description,/[.!?]$/)
}
for(const {instances} of Object.values(entries))
  for(const [,description] of instances)if(description)checkDescription(description)
assert.throws(()=>checkDescription('Maps over each element.'),/fragmentary instance note/)
