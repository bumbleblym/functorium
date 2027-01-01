import assert from 'node:assert/strict'
import { checkRange } from './commits.mjs'
const base = {record:'',judgements:'',interpretation:'a'}
const content = {...base,record:'fact\n',interpretation:'b'}
const changed = {...base,interpretation:'b'}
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
assert.match(review([base,'interpretation']).lines[0],/unused declaration/)
assert.match(review([content,'interpretation']).lines[0],/unused declaration/)
assert.doesNotMatch(review([changed,'interpretation']).lines[0],/unused/)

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
