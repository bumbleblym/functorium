// Check agreement and the singular-input contract at the page boundary.
import assert from 'node:assert/strict'
import {prose} from '../dist/markup.js'

const count=prose.count
assert.equal(count(1,'optional Boolean'),'1 optional Boolean')
assert.equal(count(2,'carrier head'),'2 carrier heads')
assert.equal(count(1,'comparison','agree',1),'1 of 1 comparison agrees')
assert.equal(count(0,'comparison','agree',0),'0 of 0 comparisons agree')
assert.equal(count(11,'comparison','agree',7),'7 of 11 comparisons agree')

assert.equal(count(2,'adjacent vertex'),'2 adjacent vertices')
assert.throws(()=>count(2,'adjacent vertices'),/singular noun/)
assert.equal(count('1','child','agree','1'),'1 of 1 child agrees')
assert.equal(count(2,'child','agree',1),'1 of 2 children agree')
