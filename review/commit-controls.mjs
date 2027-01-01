import assert from 'node:assert/strict'
import { checkRange } from './commits.mjs'
const base = {record:'',judgements:'',interpretation:'a\n'}
const content = {...base,record:'fact\n',interpretation:'b\n'}
const changed = {...base,interpretation:'b\n'}
function review(...steps) {
  return checkRange(0,steps.map(([,trailers],i)=>({rev:i+1,trailers})),rev=>rev?steps[rev-1][0]:base)
}
// Same endpoint, different permissions. Even a reverted change must be visible.
assert.deepEqual(review([base,'refactor'],[content,'']).errors,[])
assert.deepEqual(review([changed,'interpretation'],[base,'interpretation']).errors,[])
const wrong = review([changed,''],[base,'interpretation'])
assert.equal(wrong.errors.length,1)
assert.match(wrong.errors[0],/^1 .*without new sources/)
assert.match(review([content,'refactor'],[content,'']).errors[0],/Refactor changed/)
assert.match(review([base,'interpretation']).steps[0].verdict,/unused declaration/)
assert.match(review([content,'interpretation']).steps[0].verdict,/unused declaration/)
assert.doesNotMatch(review([changed,'interpretation']).steps[0].verdict,/unused/)

import { predicateName, markReferences } from './migrate.mjs'
assert.equal(predicateName('class/pkg/Public.Example/C'),'C')
assert.equal(predicateName('local/v'),'v')
for (const key of ['class/M/C','class/pkg/M/extra/C','class/pkg//C','other/pkg/M/C'])
  assert.throws(()=>predicateName(key))
const typed = {newRef:{$class:'key'},class:'a quotation'}
assert.deepEqual(markReferences({newRef:'old',class:'old'},typed,k=>'new-'+k),
  {newRef:{$class:'new-old'},class:'old'})

import {witnessAddress} from './references.mjs'
const key = 'class/p/M/Zip'
assert.equal(witnessAddress('search/M.Zip/Law/M.Zip','M.Zip',key),'search/'+key+'/Law/M.Zip')
assert.equal(witnessAddress('positions/ClassOwner MZip/Law/x','M.Zip',key),'positions/'+key+'/Law/x')
assert.equal(witnessAddress('search/Other/Law/x','M.Zip',key),'search/Other/Law/x')

// Read the published Markdown. A range diff alone loses both changes.
import { mkdtempSync, readFileSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { writeReview } from './report.mjs'
const output = mkdtempSync(join(tmpdir(),'functorium-review-'))
const read = path => readFileSync(join(output,path),'utf8')
try {
  const roundTrip = review([changed,'interpretation'],[changed,'refactor'],[base,'interpretation'])
  const summary = writeReview(output,roundTrip)
  assert.equal(read('catalogue.diff'),'')
  const report = read('review.md')
  assert.equal(summary,report)
  const [,forward,empty,back] = report.split(/^### /m)
  assert.match(forward,/^`1` interpretation.*\n\n```diff\n--- 0\/interpretation\n\+\+\+ 1\/interpretation\n@@.*\n-a\n\+b\n/)
  assert.match(empty,/^`2` refactor\s+The commit diff is empty\./)
  assert.match(back,/^`3` interpretation.*\n\n```diff\n--- 2\/interpretation\n\+\+\+ 3\/interpretation\n@@.*\n-b\n\+a\n/)
  writeReview(output,wrong)
  assert.match(read('review.md'),/^### `1` content \*\*Rejected\*\*.*\n\n```diff\n--- 0\/interpretation/m)

  const added = {...content,judgements:'["judgement","new",1]\t{"decision":{}}\n'}
  writeReview(output,review([added,'']))
  for (const [layer,text] of Object.entries(added)) {
    assert(read('review.md').includes('--- 0/'+layer+'\n+++ 1/'+layer+'\n'))
    assert(read('catalogue.diff').includes('--- base/'+layer+'\n+++ candidate/'+layer+'\n'))
    assert.equal(read('candidate/'+layer+'.txt'),text)
  }

  // A diff can contain Markdown, including the review's own delimiter.
  const fence = '`'.repeat(5)
  const embedded = writeReview(output,review([{...base,interpretation:fence+'\n'},'interpretation']))
  const delimiter = embedded.match(/^(`+)diff$/m)[1]
  assert(delimiter.length > fence.length)
  assert(embedded.includes('+'+fence+'\n'+delimiter+'\n'))

  // The Actions summary has a byte budget. The downloadable review stays complete.
  const large = 'Δ'.repeat(1<<19)+'\n'
  const brief = writeReview(output,review([{...base,interpretation:large},'interpretation']))
  assert(Buffer.byteLength(brief) < (1<<20) && brief.includes('review.md'))
  assert(read('review.md').includes('+'+large))
  assert(read('catalogue.diff').includes('+'+large))
  assert.equal(read('candidate/interpretation.txt'),large)
} finally {
  rmSync(output,{recursive:true})
}

// Editorial content is mutable. It never licenses edits to the law record
// or unexplained changes in the interpretation.
const edited = {...base,content:'new title\n'}
assert.match(review([edited,'refactor']).errors[0],/Refactor/)
assert.match(review([edited,'content']).steps[0].verdict,/editorial content changed/)
assert.match(review([{...edited,...changed},'content']).errors[0],/without new sources/)

import { editorial } from './interpretation.mjs'
const note = {slug:'n',headline:'Question?',argument:'Explanation'}
const edition = (notes,stop)=>editorial({notes,journey:{milestones:[{id:'stop',...stop}]}})
const initial = edition([note],{files:['a']})
assert.notEqual(initial,edition([note],{}))
assert.notEqual(initial,edition([{...note,headline:'Why?'}],{files:['a']}))
assert.notEqual(initial,edition([note],{files:['a'],extensions:[{revision:'def'}]}))
