import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync, appendFileSync } from 'node:fs'
import { checkEditions, hasDraft, webEdition } from './editions.mjs'
import { findingFacts } from '../web/facts.js'
import { projectCatalogue } from '../web/laws.js'
import { materialised, stored } from './stored.mjs'
import { editorial, interpretation } from './interpretation.mjs'
import { mapClassIds } from '../web/identities.js'
import { migrate } from './migrate.mjs'
import { writeReview } from './report.mjs'
import './build-controls.mjs'
import './commit-controls.mjs'
import './controls.mjs'

const exec = (command,...args) => execFileSync(command,args,{encoding:'utf8',maxBuffer:64<<20}).trim()
const git = (...args) => exec('git',...args)
const read = (rev,path) => JSON.parse(git('show',rev+':'+path))
const { GITHUB_EVENT_PATH, GITHUB_EVENT_NAME, GITHUB_REF, GITHUB_STEP_SUMMARY, FUNCTORIUM_EXPORT } = process.env

function startingPoint(head) {
  const event = GITHUB_EVENT_PATH && JSON.parse(readFileSync(GITHUB_EVENT_PATH))
  if (GITHUB_EVENT_NAME==='pull_request') return event.pull_request.base.sha
  if (GITHUB_REF==='refs/heads/main' && GITHUB_EVENT_NAME==='push') return event.before
  const base = git('merge-base','origin/main',head)
  if (base!==head) return base
  // On an already promoted release its parent can still be a draft.
  let parent = git('rev-parse',head+'^')
  while (hasDraft(parent)) parent = git('rev-parse',parent+'^')
  return parent
}

function reviewed(record,ledger,wire) {
  const positions = []
  function collect(value) {
    if (!value || typeof value!=='object') return
    if (Object.hasOwn(value,'quotationTextAt')) {
      positions.push([value.quotationTextAt,value.position,value.sourceRef[0]])
    } else Object.values(value).forEach(collect)
  }
  collect(wire.lawBook.facts.readings)
  const expanded = execFileSync('python3',['-B','nix/record.py'],{
    input:JSON.stringify([record,ledger,positions]),encoding:'utf8',maxBuffer:64<<20})
  // Remove the obsolete marker only from historical batch envelopes.
  const facts = stored(JSON.parse(expanded),ledger.map(({inheritedFrom,...batch})=>batch),wire)
  return {...facts, materialised:materialised(record,ledger)}
}

function projectionsFor(head) {
  // Check the exact release supplied to the independent web shell even
  // when a local review ends in an unpublished draft.
  const current = webEdition(head,FUNCTORIUM_EXPORT)
  const layers = new Map(), projections = new Map()
  return (rev,edition) => {
    // Sharing a projection is safe only after verifying the build. Two
    // commits with different stored facts can still print the same bytes.
    const hash = edition.sha256
    if (!projections.has(hash)) {
      const wire = hash===current.sha256 ? current.wire : migrate(edition.wire,current.wire)
      const findings = findingFacts(projectCatalogue(structuredClone(wire)))
      const data = mapClassIds(wire, key=>key)
      projections.set(hash,{wire:data,interpretation:interpretation(data,findings),content:editorial(data.findings)})
    }
    const {wire,...facts} = projections.get(hash)
    const paths = ['src/laws/readings.json','src/laws/judgements.json']
    const key = git('rev-parse',...paths.map(path=>rev+':'+path))+'\n'+hash
    if (!layers.has(key)) layers.set(key,reviewed(...paths.map(path=>read(rev,path)),wire))
    return {...layers.get(key),...facts}
  }
}

function compare(output, revision) {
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
