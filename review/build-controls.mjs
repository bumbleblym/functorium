import assert from 'node:assert/strict'
import { mkdtempSync, readFileSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { candidate, projections, checkTransition } from './editions.mjs'
import { writeReview } from './report.mjs'

const bytes = Buffer.from('publication'), changed = Buffer.from('publicatioN')
const pin = {sha256:'digest',semantic:'meaning'}
const matched = {actual:pin,generated:pin,pin,bytes,download:bytes}
candidate(matched)
for (const key of ['sha256','semantic']) {
  const wrong = {...pin,[key]:'wrong'}
  assert.throws(()=>candidate({...matched,pin:wrong}),new RegExp('Candidate .*'+key))
  assert.throws(()=>candidate({...matched,actual:wrong}),new RegExp('Generated .*'+key))
  assert.throws(()=>candidate({...matched,generated:wrong},true),new RegExp('Generated .*'+key))
}
assert.throws(()=>candidate({...matched,download:changed}),/publication differ/)

const inputs = {revision:'before',tree:'law-record'}
const project = (...args)=>args
for (const [rows,body] of [[inputs,changed],[{revision:'after',tree:'edited'},bytes]]) {
  const [a,b] = projections(project,inputs,rows,bytes,body)
  assert.deepEqual(a,[inputs,bytes])
  assert.deepEqual(b,[rows,body])
}
const [first,last] = projections(project,inputs,{...inputs,revision:"other"},bytes,Buffer.from(bytes))
assert.equal(first,last)

const output = mkdtempSync(join(tmpdir(),'edition-'))
try {
  const data = {moves:[['old','new','a\n| quote'],['prior','now','other']],base:'base',head:'head',verdict:'interpretation changed',
    before:{interpretation:'["a"]\t1\n'},after:{interpretation:'["a"]\t2\n'}}
  writeReview(output,data)
  const read = file => readFileSync(join(output,file),'utf8')
  const rows = read('addresses.jsonl').trim().split('\n')
  assert.deepEqual(rows.map(line=>JSON.parse(line)),[
    {oldKey:'old',newKey:'new',quotation:'a\n| quote'}, {oldKey:'prior',newKey:'now',quotation:'other'}])
  for (const row of rows) assert(read('review.md').includes(row))
  assert.match(read('catalogue.diff'),/-\["a"\]\t1\n\+\["a"\]\t2/)
  assert.match(read('review.md'),/interpretation \(\+1, −1\)/)
  assert.throws(()=>writeReview(output,{...data,after:{}}),/Missing comparison layer/)
} finally { rmSync(output,{recursive:true,force:true}) }

const transition = ['before',[['old','new','quote']],'expected']
assert.throws(()=>checkTransition([transition,['after',[],'changed']]),/differs beyond/)
assert.throws(()=>checkTransition([['before',[],'same'],['after',[],'same']]),/Missing published/)
