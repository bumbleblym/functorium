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
