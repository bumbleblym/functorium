// Exercise the inflector itself even when every page uses it faithfully.
import assert from 'node:assert/strict'
import {prose} from '../dist/markup.js'

const count=prose.count
assert.equal(count(1,'optional Boolean'),'1 optional Boolean')
assert.equal(count(2,'carrier head'),'2 carrier heads')
assert.equal(count(1,'comparison','agree',1),'1 of 1 comparison agrees')
assert.equal(count(0,'comparison','agree',0),'0 of 0 comparisons agree')
assert.equal(count(11,'comparison','agree',7),'7 of 11 comparisons agree')

for(const [singular,plural] of [
  ['optional Boolean','optional Booleans'],['instance declaration','instance declarations'],
  ['class','classes'],['category','categories'],['coordinate axis','coordinate axes'],
  ['analysis','analyses'],['adjacent vertex','adjacent vertices'],
  ['child','children'],['missing person','missing people'],['field mouse','field mice']
]){
  for(const n of [0,1,2]){
    assert.equal(count(n,singular),n+' '+(n===1?singular:plural))
    assert.throws(()=>count(n,plural),/singular noun/)
  }
}
assert.equal(count(1,'series'),'1 series')
assert.equal(count(2,'series'),'2 series')
assert.equal(count('1','child','agree','1'),'1 of 1 child agrees')
assert.equal(count(2,'child','agree',1),'1 of 2 children agree')
