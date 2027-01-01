import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { gunzipSync } from 'node:zlib'
import { published } from '../publication.mjs'
import { guard } from './guard.mjs'

function build(target) {
  return execFileSync('nix',['build','--no-update-lock-file','--no-link','--print-out-paths','.#'+target],
    {encoding:'utf8',stdio:['ignore','pipe','inherit']}).trim()
}

function verify(actual, expected, label) {
  assert.equal(actual.sha256,expected.sha256,label+' publication sha256 mismatch')
  assert.equal(actual.semantic,expected.semantic,label+' semantic hash mismatch')
}

export function candidate({actual,generated,pin,download,bytes}, preview=false) {
  verify(actual,generated,'Generated')
  if (!preview) {
    verify(actual,pin,'Candidate')
    assert(download.equals(bytes),'Producer and web publication differ')
  }
}

export function projections(project, old, current, prior, bytes) {
  const before = project(old,prior)
  const same = bytes.equals(prior) && old.tree===current.tree
  return [before,same ? before : project(current,bytes)]
}

export function editions(base, preview) {
  const released = JSON.parse(execFileSync('git',['show',base+':'+published]))
  const pin = JSON.parse(readFileSync(published))
  const download = readFileSync(process.env.FUNCTORIUM_EXPORT)
  const prior = pin.sha256 === released.sha256 ? download : readFileSync(build('previousArchive'))
  const baseline = JSON.parse(guard('hash',prior))
  verify(baseline,released,base)

  // Always request the locked producer, even if the committed pin is
  // unchanged. Share its typed decode only for byte-identical inputs.
  const directory = build('publication')
  const bytes = gunzipSync(readFileSync(join(directory,'export.json.gz')))
  const actual = bytes.equals(prior) ? baseline : JSON.parse(guard('hash',bytes))
  const generated = JSON.parse(readFileSync(join(directory,'export.json')))
  candidate({actual,generated,pin,download,bytes},preview)
  return [prior,bytes]
}

export function checkTransition([[before,moves,expected],[after,,actual]]) {
  assert(moves.length && expected,'Missing published quotation transition')
  assert.equal(actual,expected,'The law record differs beyond its checked address transition')
  return {before,after,moves}
}
