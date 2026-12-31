import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {polaris} from '../web/polaris.js'

const source=readFileSync('PHILOSOPHY.md','utf8')
const page=readFileSync('dist/polaris.html','utf8')
const headings=[...source.matchAll(/^(#+) (.+)$/gm)]
assert.deepEqual([...page.matchAll(/<h([2-4]) [^>]+>([^<]+)</g)].map(([,n,t])=>[+n,t]),
  headings.map(([,marks,t])=>[marks.length+1,t]))
assert.deepEqual(headings.filter(([,m])=>m==='##').map(m=>m[2]),['Code','Documents','Pipeline'])
for (const [,id] of page.matchAll(/href="#([^"]+)"/g)) assert(page.includes('<section id="'+id+'"'))
assert.equal(polaris(source),page)
assert(polaris(source+'\nAnother paragraph.').includes('<p>Another paragraph.</p>'))
const first=headings.find(([,m])=>m==='###')[0]
assert.throws(()=>polaris(source.replace(first,'')),/every point/)
assert.throws(()=>polaris(source.replace(first,'### Something else')),/every point/)

// The published article must contain every paragraph in order. Compare
// the reader's text, independently of where the renderer places tags.
const prose=source.split(/\n\n+/).filter(p=>!p.startsWith('#')).map(p=>
  p.replace(/\[([^\]]+)\]\([^)]+\)/g,'$1').replaceAll('**','').replaceAll('`','').replace(/\s+/g,' ').trim())
function checkArticle(html) {
  const body=html.slice(html.indexOf('<section '))
  const paragraphs=[...body.matchAll(/<p\b[^>]*>(.*?)<\/p>/gs)].map(([,p])=>
    p.replace(/<[^>]*>/g,'').replaceAll('&lt;','<').replaceAll('&gt;','>').replaceAll('&amp;','&').trim())
  assert.deepEqual(paragraphs,prose)
}
checkArticle(page)
assert.throws(()=>checkArticle(page.replace(/<section ([^>]+)>/, '<section $1><p>Extra material</p>')),assert.AssertionError)
