import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { appendFileSync } from 'node:fs'
import { editions, projections } from './editions.mjs'
import { findingFacts } from '../web/facts.js'
import { projectCatalogue } from '../web/laws.js'
import { guard } from './guard.mjs'
import { writeReview } from './report.mjs'
import './build-controls.mjs'

function git(...args) {
  return execFileSync('git',args,{encoding:'utf8',maxBuffer:64<<20})
}

function project(raw,ledger,bytes) {
  const catalogue = JSON.parse(bytes)['catalogue.json']
  const findings = findingFacts(projectCatalogue(JSON.parse(catalogue)))
  const inputs = [raw,ledger,catalogue,JSON.stringify(findings)]
  return JSON.parse(guard('project','['+inputs.join(',')+']'))
}

function compare(output, options) {
  const preview = options.length===1 && options[0]==='--preview'
  if (options.length && !preview) throw Error('Usage: compare.mjs DIRECTORY [--preview]')
  assert.equal(git('status','--porcelain','--untracked-files=no'),'','Commit tracked inputs before comparing')
  const head = git('rev-parse','HEAD').trim()
  const {base,declarations} = JSON.parse(execFileSync('python3',['-B','test/release_range.py','--range',...options]))
  guard('controls','')
  const [prior,bytes] = editions(base,preview)
  const read = rev => ['readings','judgements'].map(file=>git('show',rev+':src/laws/'+file+'.json'))
  const [before,after] = projections(project,read(base),read(head),prior,bytes)
  let verdict, failure
  try { verdict = guard('assess',JSON.stringify([before,after,declarations])) }
  catch (error) { failure = error; verdict = '**Rejected** '+error.message }
  assert.equal(git('rev-parse','HEAD').trim(),head,'Revision changed during comparison')
  const summary = writeReview(output,{base,head,before,after,verdict})
  console.log(summary)
  if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY,summary)
  if (failure) throw failure
}

compare(process.argv[2] ?? 'result-review',process.argv.slice(3))
