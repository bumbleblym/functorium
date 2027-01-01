// Let each commit's flake and lock determine the derivation. A pin states
// an expected result. It cannot tell us whether the inputs have changed.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'
import { gunzipSync } from 'node:zlib'
import { published, sha256 } from '../publication.mjs'
import { checkRange } from './commits.mjs'
import { semanticHash } from '../test/semantic-hash.mjs'

const git = (...args) => execFileSync('git',args,{encoding:'utf8'}).trim()
const draft = 'review/draft.json'
export const hasDraft = rev => git('ls-tree','--name-only',rev,'--',draft) === draft
const pin = (rev,file) => JSON.parse(git('show',rev+':'+file))

function build(rev,target) {
  assert.match(rev,/^[0-9a-f]{40}$/)
  const root = pathToFileURL(git('rev-parse','--show-toplevel'))
  const ref = 'git+'+root.href+'?ref=HEAD&rev='+rev+'#'+target
  return execFileSync('nix',['build','--no-update-lock-file','--no-link','--print-out-paths',ref],
    {encoding:'utf8',stdio:['ignore','pipe','inherit']}).trim()
}

function decode(bytes) {
  const catalogue = JSON.parse(bytes)['catalogue.json']
  return {sha256:sha256(bytes),semantic:semanticHash(Buffer.from(catalogue)),wire:JSON.parse(catalogue)}
}

function verify(edition,expected,rev) {
  assert.equal(edition.sha256,expected.sha256,rev+' publication sha256 mismatch')
  assert.equal(edition.semantic,expected.semantic,rev+' semantic hash mismatch')
  return edition
}

// Anchor the comparison in the actual published bytes. A draft never
// changes the archive the independent web shell consumes.
export function webEdition(rev,path) {
  return verify(decode(readFileSync(path ?? build(rev,'web.archive'))),pin(rev,published),rev)
}

// Every revision goes through Nix, including reverts and commits with
// unchanged pins. Only decoding an identical store output is shared.
// Compare the expected hashes on every use, even on a cache hit.
const outputs = new Map()
export function buildEdition(rev) {
  const expected = pin(rev,hasDraft(rev) ? draft : published)
  const path = build(rev,'publication')
  if (!outputs.has(path)) {
    const bytes = gunzipSync(readFileSync(join(path,'export.json.gz')))
    const generated = JSON.parse(readFileSync(join(path,'export.json')))
    outputs.set(path,{...verify(decode(bytes),generated,rev),path})
  }
  return verify(outputs.get(path),expected,rev)
}

// Compare against the released base. Only an explicit historical range
// can start at an unpublished intermediate commit.
export function checkEditions(base,commits,project) {
  return checkRange(base,commits,rev=>{
    const edition = rev===base && !hasDraft(rev) ? webEdition(rev) : buildEdition(rev)
    return project(rev,edition)
  })
}
