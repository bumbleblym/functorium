// Exercise the real Git and Nix boundary without another native build.
// Keep the web release fixed even while a reviewed edition comes and goes.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { gzipSync, gunzipSync } from 'node:zlib'
import { files, published, sha256 } from '../publication.mjs'
import { semanticHash } from '../test/semantic-hash.mjs'
import { buildEdition, checkEditions } from './editions.mjs'

function edition(title) {
  const atlas = {superclasses:[],operations:[],provisions:[],slices:[]}
  const body = JSON.stringify({title,concepts:{},atlas})
  const data = Object.fromEntries(files.map(f => [f,f==='catalogue.json'?body:'{}']))
  const bytes = JSON.stringify(data)
  const pin = {sha256:sha256(bytes),semantic:semanticHash(Buffer.from(body))}
  return {pin, archive:gzipSync(bytes)}
}

const git = (...args) => execFileSync('git',args,{encoding:'utf8'}).trim()
function commit(name,{pin,archive},expected=pin) {
  writeFileSync('edition/export.json.gz',archive)
  writeFileSync('edition/export.json',JSON.stringify(pin))
  if (expected) writeFileSync('review/draft.json',JSON.stringify(expected))
  else rmSync('review/draft.json',{force:true})
  git('add','-f','-A')
  git('-c','user.name=Review','-c','user.email=review@example.org','commit','--no-gpg-sign','-qm',name)
  return git('rev-parse','HEAD')
}

const home = process.cwd(), repo = mkdtempSync(join(tmpdir(),'edition-'))
try {
  process.chdir(repo)
  git('init','-q')
  for (const dir of ['published','edition','review']) mkdirSync(dir)
  // No external inputs. The Nix output depends on the edition alone.
  writeFileSync('flake.nix',`{ outputs = {self}: {
    web.archive = builtins.path { name = "baseline"; path = ./published/archive; };
    publication = builtins.path { name = "edition"; path = ./edition; };
  }; }`)
  const a = edition('original'), b = edition('changed')
  writeFileSync(published,JSON.stringify(a.pin))
  writeFileSync('published/archive',gunzipSync(a.archive))
  const first = commit('publish',a,null)
  const changed = commit('change',b)
  writeFileSync('notes','unrelated')
  const last = commit('revert',a,null)
  const claims = [changed,last].map(rev=>({rev,trailers:'refactor'}))
  const review = checkEditions(first,claims,(_,edition)=>({
    record:'',judgements:'',interpretation:'',content:edition.wire.title
  }))
  assert.deepEqual(review.before,review.after)
  assert.deepEqual(review.steps.map(s=>s.after.content),['changed','original'])
  assert.deepEqual(review.errors.map(e=>e.split(' ')[0]),[changed,last])
  const unpinned = commit('change without a draft',b,null)
  const stale = commit('keep the old draft pin',a,b.pin)
  const corrupt = commit('swap only the archive',{...b,archive:a.archive})
  const mismatched = commit('swap only the generated pin',{...b,pin:a.pin},b.pin)
  const wrong = commit('misstate both semantic hashes',{...b,pin:{...b.pin,semantic:a.pin.semantic}})

  const before = buildEdition(first), during = buildEdition(changed)
  assert.equal(before.wire.title,'original')
  assert.equal(during.wire.title,'changed')
  assert.notEqual(before.path,during.path)
  assert.throws(()=>buildEdition(unpinned),/sha256/i)
  assert.throws(()=>buildEdition(stale),/sha256/i)
  assert.throws(()=>buildEdition(corrupt),/sha256/i)
  assert.throws(()=>buildEdition(mismatched),/sha256/i)
  assert.throws(()=>buildEdition(wrong),/semantic/i)
  assert.deepEqual(buildEdition(last),before)
  // Fail at a real edition boundary, then recover and compare the next pair.
  const gap = checkEditions(first,[unpinned,changed,last].map(rev=>({rev,trailers:'refactor'})),
    (_,edition)=>({record:'',judgements:'',interpretation:'',content:edition.wire.title}))
  assert.match(gap.steps[0].verdict,/Unbuilt.*sha256/)
  assert.match(gap.steps[1].verdict,/Parent unbuilt/)
  assert.deepEqual(gap.errors.map(e=>e.split(' ')[0]),[unpinned,last])
} finally {
  process.chdir(home)
  rmSync(repo,{recursive:true,force:true})
}

// A broken revision must leave the following reviews in the artifact,
// with neither side of the gap labelled as an empty commit diff.
import { checkRange } from './commits.mjs'
import { writeReview } from './report.mjs'
const output=mkdtempSync(join(tmpdir(),'broken-edition-'))
try {
  for (const missing of ['base','b','d']) {
    const seen=[]
    const result=checkRange('base',['a','b','c','d'].map(rev=>({rev,trailers:'refactor'})),rev=>{
      seen.push(rev)
      if (rev===missing) throw Error('deliberate build failure')
      return {record:'',judgements:'',interpretation:rev+'\n',content:''}
    })
    assert.deepEqual(seen,['base','a','b','c','d'])
    assert(result.errors.some(e=>e.startsWith(missing+' ') && e.includes('deliberate build failure')))
    writeReview(output,result)
    const report=readFileSync(join(output,'review.md'),'utf8')
    assert.match(report,/Unbuilt.*deliberate build failure/)
    assert(!report.includes('commit diff is empty'))
    assert(report.includes(missing==='d' ? '--- b/interpretation' : '--- c/interpretation'))
    assert.equal(readFileSync(join(output,'catalogue.diff'),'utf8').includes('+++ candidate/interpretation'),missing==='b')
  }
} finally { rmSync(output,{recursive:true,force:true}) }
