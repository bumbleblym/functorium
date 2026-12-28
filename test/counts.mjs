// Exercise the production renderers with a visible boundary around each
// use of the inflector. No matching by value: even an identical phrase
// on the same page must have been built by its own call.
import assert from 'node:assert/strict'
import {mock} from 'node:test'
import {readFileSync} from 'node:fs'
import {prose,shapeRow,trialDomain} from '../dist/markup.js'
import {atlas, catalogue, entries, operations, slices, separators} from '../dist/data.js'
import {pages,findingViews} from '../dist/model.js'
import {candidates} from '../dist/hierarchy.js'
import {branchesFor} from '../dist/branches.js'
import {branchMenu, guideArticle, orionArticle, readingBody, geminiArticle, compareContexts, showGap} from '../dist/articles.js'
import {tableView,operationDetails,answer} from '../dist/atlas.js'
import {charts,pairs,vertices} from '../dist/space.js'
import {describe} from '../dist/edges.js'
import {renderStudy} from '../dist/study.js'
import {renderInventory} from '../dist/findings.js'
import {card,itinerary,landing,launchSummary,findingTotal} from '../dist/elevator.js'

const plain=prose.count
assert.equal(plain(1,'optional Boolean'),'1 optional Boolean')
assert.equal(plain(2,'carrier head'),'2 carrier heads')
assert.equal(plain(1,'comparison','agree',1),'1 of 1 comparison agrees')
assert.equal(plain(0,'comparison','agree',0),'0 of 0 comparisons agree')
assert.equal(plain(11,'comparison','agree',7),'7 of 11 comparisons agree')

const issued=[]
const marked=mock.method(prose,'count',(...args)=>{
  const phrase=plain(...args)
  return '\uE000'+issued.push(phrase)+':'+phrase+'\uE001'
})
function audit(label,html){
  // Opaque source passages, code, illustrations and dates have their own
  // grammars. Inline markup can split one phrase. Blocks are independent.
  const copy=html
    .replace(/<(pre|code|kbd|blockquote|q|svg|time)\b[^>]*>.*?<\/\1>/gs,'|')
    .replace(/<\/?(?:article|aside|br|button|details|div|dd|dt|footer|h[1-6]|header|li|nav|option|p|section|summary|td|th)\b[^>]*>/gi,'|')
    .replace(/<[^>]+>/g,'')
    .replace(/&nbsp;|&#160;|&#32;|&#x20;/gi,' ')
    .replace(/\uE000(\d+):([^\uE001]*)\uE001/g,(_,id,phrase)=>{
      assert.equal(phrase,issued[id-1],label)
      return '|'
    })
    // Dimensions, publication dates and numbered sections are not
    // cardinalities. Keep the *end* of a numeric range in scope.
    .replace(/\b\d+\s*×\s*\d+\b/g,'|')
    .replace(/\b\d{1,2} [A-Z][a-z]+ \d{4}\b/g,d=>Number.isFinite(Date.parse(d+' UTC'))?'|':d)
    .replace(/\b\d+ to (?=\d)/g,'|')
  const found=/(?<![\w.])\d+\s+\p{L}/u.exec(copy)
  if(found)assert.fail(label+' · unmarked count · '+copy.slice(Math.max(0,found.index-24),found.index+48))
}
try{
  audit('Valid','Run with '+prose.count(2,'carrier head')+' or '+prose.count(1,'optional Boolean'))
  for(const bad of ['all 1 shapes','2 new label','1 label agree','0 labels agrees',
    'Try with 1 rows in the sample.', 'After 2 row, stop.', 'With 1 parallel pairs left',
    'Try 1 optional Booleans.', '0–1 rows', '1 to 2 rows', 'of <b>1</b> <small>instance</small> declarations tested',
    'of 1&nbsp;<span>instance declarations</span> tested',prose.count(2,'carrier head')+' and 2 carrier heads'])
    assert.throws(()=>audit('Control',bad),/unmarked count/)
  assert.throws(()=>audit('Edited',prose.count(1,'row').replace('row','rows')))
  audit('Index',readFileSync('dist/index.html','utf8'))
  audit('Guide',guideArticle())
  for(const trial of catalogue.lawBook.shapeTrials)audit('Shape trial',shapeRow(trial))
  for(const slot of Object.values(atlas.parallel.slots))
    for(const trial of slot.trials)audit('Slot trial',trialDomain(trial.domain))
  const ids=Object.keys(entries)
  for(const layer of ['current','proposed']){
    for(const page of pages)audit('Branches',branchMenu(branchesFor(page,layer)))
    audit('Overview',orionArticle({layer},operations.keys().next().value))
    for(const selected of [...ids,...candidates.keys()])audit('Orion '+selected,orionArticle({focused:true,selected,layer}))
  }
  for(const [i,id] of ids.entries()){
    audit('Readings '+id,readingBody(entries[id].readings??[]))
    audit('Gemini '+id,geminiArticle(id,ids[(i+1)%ids.length]))
  }
  for(const {from,to} of new Map(atlas.contextGaps.map(g=>[g.from+'/'+g.to,g])).values()){
    for(const gap of separators(from,to))audit('Gap',showGap(gap))
    audit('Gemini',compareContexts(from,to))
  }
  for(const [id,slice] of slices)if(slice.rows)audit('Slice '+id,tableView(slice))
  for(const id of operations.keys())audit('Operation '+id,operationDetails(id))
  for(const bag of atlas.parallel.bags){
    for(const {left,right} of bag.pairs)audit('Parallel',answer(left,right,bag))
  }
  for(const {left,right} of atlas.parallel.mixed)audit('Gemini methods',answer(left,right))
  for(const chart of Object.keys(charts)){
    for(const op of vertices)audit('Study '+op.className,renderStudy(op,chart))
    for(const pair of pairs.values())audit('Edge '+pair.id,describe(pair,chart))
  }
  const rows=renderInventory(),byId=new Map(rows.map(r=>[r.id,r]))
  for(const row of rows)for(const mode of row.pages)audit('Frontier '+row.id,card(row,mode,byId))
  for(const [i,stop] of itinerary(rows).entries())audit('Journey '+stop.title,landing(stop,i,true,byId))
  for(const mode of Object.keys(findingViews)){
    const list=rows.filter(r=>r.pages.includes(mode))
    audit(mode,findingTotal(mode,list.length))
    audit(mode,launchSummary(mode==='bifrost',list))
  }
}finally{
  marked.mock.restore()
}
console.log('Count provenance verified across Atlas, Orion, Gemini and Frontier')
