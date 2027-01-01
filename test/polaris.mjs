import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {polaris} from '../polaris.mjs'

const visible=s=>s.replace(/<[^>]*>/g,'').replaceAll('&lt;','<').replaceAll('&gt;','>').replaceAll('&amp;','&')
const source=readFileSync('PHILOSOPHY.md','utf8')
const page=readFileSync('dist/polaris.html','utf8')

// The author chooses the branches. Siblings can have different depths
// and unrelated contents, with no repeated list of points.
const example=`# Whole

A question.

## Part

Something local.

[Whole](#whole) › Part

### Detail

A closer look.

[Whole](#whole) › [Part](#part) › Detail

One case.

## Another

A leaf.

[Whole](#whole) › Another`
const sample=polaris(example)
assert.throws(()=>polaris('# Whole\n\n### Detail'),/Skipped heading depth/)
assert.throws(()=>polaris('# Whole\n\n# Second'),/one root/)
assert.throws(()=>polaris('# Whole\n\n## Part\n\n## PART'),/Duplicate/)
assert.equal(polaris(source),page)
assert(polaris(source+'\nAnother paragraph.').includes('<p>Another paragraph.</p>'))

// Read the section nesting, addresses and text back from the published
// article. A flat list of headings alone misses a misplaced paragraph.
function checkArticle(markdown,html) {
  const body=html.slice(html.indexOf('<section '),html.lastIndexOf('</section>')+10)
  const blocks=markdown.trim().split(/\n\s*\n/).map(p=>p.replace(/\s+/g,' '))
  let owner
  const path=[],trails=[]
  const expected=blocks.map(block=>{
    if(block.startsWith('#')){
      const title=block.replace(/^#+ /,'')
      path.length=block.indexOf(' ')-1
      path.push(title)
      if(path.length>1)trails.push(path.join(' › '))
      owner=title.toLowerCase().replaceAll(' ','-')
      return block
    }
    return [owner,block.replace(/\[([^\]]+)\]\([^)]+\)/g,'$1').replaceAll('**','').replaceAll('`','')]
  })
  const actual=[],ids=new Set(),stack=[]
  for(const [,id,end,level,title,tag,text] of body.matchAll(/<section id="([^"]+)"[^>]*>|<(\/section)>|<h([2-4]) [^>]+>([^<]+)<\/h\3>|<(p|pre)\b[^>]*>(.*?)<\/\5>/gs)){
    if(id){
      assert(!ids.has(id))
      ids.add(id)
      stack.push(id)
    }else if(end){
      assert(stack.pop())
    }else if(level){
      assert.equal(+level,stack.length+1)
      assert.equal(stack.at(-1),title.toLowerCase().replaceAll(' ','-'))
      actual.push('#'.repeat(stack.length)+' '+title)
    }else{
      assert(stack.length)
      if(/ (?:=|→) /.test(visible(text)))assert.equal(tag,'pre','inline equation')
      actual.push([stack.at(-1),visible(text)])
    }
  }
  assert.equal(stack.length,0)
  assert.deepEqual(actual,expected)
  assert.doesNotMatch(body,/<\/h[2-4]>\s*<p class="(?:breadcrumb|index)">/,
    'Each section needs a summary before navigation')
  assert.deepEqual([...body.matchAll(/<p class="breadcrumb">(.*?)<\/p>/gs)].map(m=>visible(m[1])),
    trails,'Show the path from the root to each section')
  for(const [,id] of html.matchAll(/href="#([^"]+)"/g))assert(ids.has(id),id)
  const base='https://github.com/bumbleblym/functorium/blob/main/'
  assert.deepEqual([...body.matchAll(/href="([^"]+)"/g)].map(([,url])=>url),
    [...markdown.matchAll(/\]\(([^)]+)\)/g)].map(([,url])=>url.startsWith('#')?url:base+url))
}
checkArticle(example,sample)
// Keep exactly the same words in order, but move the example to its parent.
const misplaced=sample.replace('<p>One case.</p>\n</section>','</section>\n<p>One case.</p>')
assert.throws(()=>checkArticle(example,misplaced),assert.AssertionError)
checkArticle(source,page)
// A faithful rendering can still open a branch with navigation alone.
const bare='# Whole\n\nA question.\n\n## Part\n\n[Whole](#whole) › Part\n\nDetail.'
assert.throws(()=>checkArticle(bare,polaris(bare)),/summary before navigation/)
for(const broken of [
  page.replace('class="breadcrumb"','class="index"'),
  page.replace('<pre>', '<p>').replace('</pre>', '</p>'),
  page.replace(/<section ([^>]+)>/, '<section $1><p>Extra material</p>'),
  page.replace(/<h3 .*?<\/h3>/,''),
  page.replace('<h3 ','</section><h3 '),
  page.replace(/href="#[^"]+"/,'href="#missing"'),
  page.replace(/href="https:[^"]+"/,'href="https://example.org"')
])assert.throws(()=>checkArticle(source,broken),assert.AssertionError)

// Faithful rendering alone would also reproduce a misleading original.
// Keep the repetition with the expansion, outside the atom's sentence.
function factoring(html) {
  const passage=html.match(/<p><strong>Factoring\.<\/strong>(.*?)<\/p>/s)
  assert(passage)
  const [atom, expansion]=visible(passage[1]).split('. ')
  assert.match(atom,/These a b.*a and b once each/)
  assert.match(expansion,/expand.*3 alternatives.*repeat.*twice/i,'Attribute repetition to the expansion')
}
factoring(page)
const ambiguous=page.replace(/Expanding [^.]*twice\./,'Its cases repeat each type twice.')
assert.throws(()=>factoring(ambiguous),/Attribute repetition to the expansion/)
