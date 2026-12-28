import assert from 'node:assert/strict'
import {catalogue} from '../dist/data.js'
import {openQuestions,lines} from '../dist/questions.js'

const titles=openQuestions(catalogue.findings.notes)
assert(new Set(titles).size>=2)
assert.deepEqual(openQuestions([
  {basis:'Question',headline:'A topic'},
  {basis:'Question',headline:'Another open question?'},
  {basis:'Proof',headline:'An answered question?'},
  {basis:'Question',headline:'Something new?'}
]),['Another open question?','Something new?'])

// Keep each word whole and each row within its budget, including spaces.
for(const title of titles){
  const words=title.split(' ')
  const width=Math.max(...words.map(word=>word.length))
  const rows=lines(words,width,text=>text.length)
  assert.equal(rows.join(' '),title)
  assert(rows.every(row=>row.length<=width))
}
