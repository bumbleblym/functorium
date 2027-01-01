// Run in the web shell. Both publications are fixed by their decompressed
// hashes, even when different gzip implementations produced the archives.
import assert from 'node:assert/strict'
import { execFileSync, spawnSync } from 'node:child_process'
import { mkdirSync, readFileSync, writeFileSync, appendFileSync } from 'node:fs'
import { join } from 'node:path'
import { sha256 } from '../publication.mjs'
import { findingFacts } from '../web/facts.js'
import { projectCatalogue } from '../web/laws.js'
import { stored } from './stored.mjs'
import { interpretation } from './interpretation.mjs'
import { mapClassIds } from '../web/identities.js'
import { migrate } from './migrate.mjs'
import { checkRange } from './commits.mjs'
import './commit-controls.mjs'
import './controls.mjs'

const exec = (command,...args) => execFileSync(command,args,{encoding:'utf8',maxBuffer:64<<20}).trim()
const git = (...args) => exec('git',...args)
const read = (rev,path) => JSON.parse(git('show',rev+':'+path))
const pin = rev => read(rev,'published/export.json').sha256
const { GITHUB_EVENT_PATH, GITHUB_EVENT_NAME, GITHUB_REF, GITHUB_STEP_SUMMARY, FUNCTORIUM_EXPORT } = process.env

function startingPoint(head) {
  const event = GITHUB_EVENT_PATH && JSON.parse(readFileSync(GITHUB_EVENT_PATH))
  if (GITHUB_EVENT_NAME==='pull_request') return event.pull_request.base.sha
  if (GITHUB_REF==='refs/heads/main' && GITHUB_EVENT_NAME==='push') return event.before
  const base = git('merge-base','origin/main',head)
  return base===head ? head+'^' : base
}

function publication(path, digest) {
  const bytes=readFileSync(path)
  assert.equal(sha256(bytes),digest,'Review publication differs from its Git pin')
  return JSON.parse(JSON.parse(bytes)['catalogue.json'])
}

// Project each distinct publication once. Stored editions can change
// independently of their export, so key those by both Git blobs as well.
function editions(head) {
  const latest = pin(head)
  const current = publication(FUNCTORIUM_EXPORT,latest)
  const layers = new Map(), releases = new Map()
  function release(rev) {
    const hash = pin(rev)
    if (!releases.has(hash)) {
      // The first change after this pin records its exact predecessor.
      // Use that revision's fixed-output derivation for intermediate releases.
      const next = hash === latest ? null :
        git('log','--first-parent','--reverse','--format=%H',rev+'..'+head,'--','published/export.json')
          .split('\n').find(id=>pin(id)!==hash)
      const ref = next && read(head,'published/previous.json').sha256 !== hash
        ? 'git+'+new URL('file://'+git('rev-parse','--show-toplevel')).href+'?rev='+next : '.'
      const wire = next ? migrate(publication(exec('nix','build','--no-update-lock-file',
        '--no-link','--print-out-paths',ref+'#previousArchive'),hash),current) : current
      const findings = findingFacts(projectCatalogue(structuredClone(wire)))
      const data = mapClassIds(wire, key=>key)
      releases.set(hash,{wire:data,interpretation:interpretation(data,findings)})
    }
    return releases.get(hash)
  }
  return rev => {
    const paths = ['src/laws/readings.json','src/laws/judgements.json']
    const blobs = git('rev-parse',...paths.map(path=>rev+':'+path))
    const {wire,interpretation} = release(rev)
    const key = blobs+'\n'+pin(rev)
    if (!layers.has(key)) layers.set(key,stored(...paths.map(path=>read(rev,path)),wire))
    return {...layers.get(key),interpretation}
  }
}

function compare(output, revision) {
  const head=git('rev-parse','HEAD')
  const base=git('rev-parse','--verify','--end-of-options',(revision ?? startingPoint(head))+'^{commit}')
  assert.notEqual(head,base,'The base must precede the candidate')
  git('merge-base','--is-ancestor',base,head)
  const revisions = git('rev-list','--first-parent','--reverse',base+'..'+head).split('\n')
  const commits = revisions.map(rev=>({rev,trailers:git('show','-s',
    '--format=%(trailers:key=Catalogue-Change,valueonly)',rev)}))
  assert.equal(git('rev-parse',revisions[0]+'^'),base,'Review requires a first-parent base')
  const {before,after,lines,errors} = checkRange(base,commits,editions(head))
  const filename=(side,layer)=>join(output,side,layer+'.txt')
  for (const side of ['base','candidate']) mkdirSync(join(output,side),{recursive:true})
  const summary=['## Catalogue review','', 'Comparing `'+base+'` with `'+head+'`.', '', ...lines,
    '', 'The **catalogue-review** artifact contains both readings and `catalogue.diff`.', '']
  const changes=[]
  for (const layer of Object.keys(before)) {
    const a=filename('base',layer), b=filename('candidate',layer)
    writeFileSync(a,before[layer])
    writeFileSync(b,after[layer])
    const result=spawnSync('diff',['-U0','--label','base/'+layer,'--label','candidate/'+layer,a,b],
      {encoding:'utf8',maxBuffer:64<<20,env:{...process.env,LC_ALL:'C'}})
    if (result.error) throw result.error
    assert.equal(result.status,Number(before[layer]!==after[layer]),result.stderr || 'Incorrect diff status')
    const text=result.stdout
    assert.equal(text.length===0,before[layer]===after[layer],'Diff lost changes')
    changes.push(text)
    const added = text.match(/^\+\[/gm)?.length ?? 0
    const removed = text.match(/^-\[/gm)?.length ?? 0
    summary.push('- '+layer+' (+'+added+', −'+removed+')')
  }
  const patch=changes.join('')
  writeFileSync(join(output,'catalogue.diff'),patch)
  if (patch) summary.push('', 'Review each changed interpretation against the new passages and judgements or the declared computation change.')
  else summary.push('','The text diff is empty.')
  const report=summary.join('\n')+'\n'
  writeFileSync(join(output,'review.md'),report)
  console.log(report)
  if (GITHUB_STEP_SUMMARY) appendFileSync(GITHUB_STEP_SUMMARY,report)
  // Leave the complete review available even when a policy gate rejects it.
  if (errors.length) throw Error(errors.join('\n'))
}

compare(process.argv[2] ?? 'result-review',process.argv[3])
