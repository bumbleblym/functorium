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
import { migrate } from './migrate.mjs'
import { enforce, policy } from './policy.mjs'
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

function edition(rev, wire) {
  const record=read(rev,'src/laws/readings.json')
  const ledger=read(rev,'src/laws/judgements.json')
  const findings=findingFacts(projectCatalogue(structuredClone(wire)))
  return {...stored(record,ledger),interpretation:interpretation(wire,findings)}
}

function compare(output, revision) {
  const head=git('rev-parse','HEAD')
  const base=git('rev-parse','--verify','--end-of-options',(revision ?? startingPoint(head))+'^{commit}')
  assert.notEqual(head,base,'The base must precede the candidate')
  git('merge-base','--is-ancestor',base,head)
  const intent=policy(git('log','--format=%(trailers:key=Catalogue-Change,valueonly)',base+'..'+head))
  const current=publication(FUNCTORIUM_EXPORT,pin(head))
  const old=pin(base)===pin(head) ? current : publication(
    exec('nix','build','--no-update-lock-file','--no-link','--print-out-paths','.#previousArchive'), pin(base))
  const before=edition(base,migrate(old,current))
  const after=edition(head,current)
  const filename=(side,layer)=>join(output,side,layer+'.txt')
  for (const side of ['base','candidate']) mkdirSync(join(output,side),{recursive:true})
  const summary=['## Catalogue review','', 'Comparing `'+base+'` with `'+head+'` ('+intent+').',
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
  enforce(before,after,intent)
}

compare(process.argv[2] ?? 'result-review',process.argv[3])
