import findings from '../dist/frontier.json' with { type: 'json' }
import assert from 'node:assert/strict'
import {openQuestions,lines,orderOf} from '../dist/questions.js'

const titles=openQuestions(findings.notes)
assert(new Set(titles).size>=2)
const example=openQuestions([
  {basis:'Question',headline:'A topic'},
  {basis:'Question',headline:'Another open question?'},
  {basis:'Proof',headline:'An answered question?'},
  {basis:'Question',headline:'Something new?'}
])
assert.deepEqual(example,['A topic','Another open question?','Something new?'])

// Select by basis even when a topic heading needs to be rewritten as a question.
function checkHeadlines(headlines){
  for(const title of headlines)assert.match(title,/\p{L}.*\?$/u,'Expected a question: '+title)
}
assert.throws(()=>checkHeadlines(example),/Expected a question: A topic/)
checkHeadlines(titles)

// Keep each word whole and each row within its budget, including spaces.
function checkLines(title,wrap){
  const words=title.split(' ')
  const width=Math.max(...words.map(word=>word.length))
  const rows=wrap(words,width,text=>text.length)
  assert.equal(rows.join(' '),title,'lost words')
  assert(rows.every(row=>row.length<=width),'overflow')
}

for(const title of titles)checkLines(title,lines)
assert.throws(()=>checkLines('one two',()=>['one']),/lost words/)
assert.throws(()=>checkLines('one two',()=>['one two']),/overflow/)

// Exercise every draw for three questions. All starts and both orders
// of the remaining pair must occur, with no repeats within a cycle.
function checkDeals(shuffle){
  const deals=new Set()
  for(const a of [0,.5,.99])for(const b of [0,.99]){
    const draws=[a,b]
    const deal=shuffle(3,()=>draws.shift())
    assert.deepEqual([...deal].sort(),[0,1,2])
    deals.add(deal.join())
  }
  assert.equal(deals.size,6)
}
checkDeals(orderOf)
assert.throws(()=>checkDeals(()=>[0,1,2]),assert.AssertionError)
assert.throws(()=>checkDeals(()=>[0,1,1]),assert.AssertionError)
assert.deepEqual(orderOf(1),[0])
