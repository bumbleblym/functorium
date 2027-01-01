import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync, appendFileSync } from 'node:fs'
import { checkEditions, webEdition } from './editions.mjs'
import { findingFacts } from '../web/facts.js'
import { projectCatalogue } from '../web/laws.js'
import { migrate } from './migrate.mjs'
import { guard } from './guard.mjs'
import { writeReview } from './report.mjs'
import './build-controls.mjs'
import './commit-controls.mjs'

const exec = (command,...args) => execFileSync(command,args,{encoding:'utf8',maxBuffer:64<<20}).trim()
const git = (...args) => exec('git',...args)
const { GITHUB_EVENT_PATH, GITHUB_EVENT_NAME, GITHUB_REF, GITHUB_STEP_SUMMARY, FUNCTORIUM_EXPORT } = process.env

function startingPoint(head) {
  const event = GITHUB_EVENT_PATH && JSON.parse(readFileSync(GITHUB_EVENT_PATH))
  if (GITHUB_EVENT_NAME==='pull_request') return event.pull_request.base.sha
  if (GITHUB_REF==='refs/heads/main' && GITHUB_EVENT_NAME==='push') return event.before
  const base = git('merge-base','origin/main',head)
  if (base!==head) return base
  return exec('python3','-B','test/release_range.py','--promoted',head)
}

function projectionsFor(head) {
  const current = webEdition(head,FUNCTORIUM_EXPORT)
  const projections = new Map()
  return (rev,edition) => {
    // The guard receives the original bytes. The site supplies only its
    // reader-facing findings, which are checked against the typed export.
    const paths = ['src/laws/readings.json','src/laws/judgements.json']
    const key = git('rev-parse',...paths.map(path=>rev+':'+path))+'\n'+edition.sha256
    if (!projections.has(key)) {
      const wire = edition.sha256===current.sha256 ? current.wire : migrate(edition.wire,current.wire)
      const findings = findingFacts(projectCatalogue(structuredClone(wire)))
      const inputs = [...paths.map(path=>git('show',rev+':'+path)),JSON.stringify(wire),JSON.stringify(findings)]
      projections.set(key,JSON.parse(guard('project','['+inputs.join(',')+']')))
    }
    return projections.get(key)
  }
}

function compare(output, revision) {
  guard('controls','')
  const preview = revision === '--draft'
  if (preview) revision = undefined
  const head=git('rev-parse','HEAD')
  const base=git('rev-parse','--verify','--end-of-options',(revision ?? startingPoint(head))+'^{commit}')
  assert.notEqual(head,base,'The base must precede the candidate')
  git('merge-base','--is-ancestor',base,head)
  const revisions = git('rev-list','--first-parent','--reverse',base+'..'+head).split('\n')
  const commits = revisions.map(rev=>({rev,trailers:git('show','-s',
    '--format=%(trailers:key=Catalogue-Change,valueonly)',rev)}))
  assert.equal(git('rev-parse',revisions[0]+'^'),base,'Review requires a first-parent base')
  // Explicit historical comparisons can span several past releases.
  // Every candidate and the default local command enforce one iteration.
  if (!revision) execFileSync('python3',['-B','test/release_range.py',base,head,...(preview ? ['--draft'] : [])],
    {stdio:'inherit'})
  const review = checkEditions(base,commits,projectionsFor(head))
  const summary = writeReview(output,review)
  console.log(summary)
  if (GITHUB_STEP_SUMMARY) appendFileSync(GITHUB_STEP_SUMMARY,summary)
  // Leave the complete review available even when a policy gate rejects it.
  if (review.errors.length) throw Error(review.errors.join('\n'))
}

compare(process.argv[2] ?? 'result-review',process.argv[3])
