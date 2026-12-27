// Generated builds pin authored content across different GHC package sets.
// A downloaded snapshot may predate the checkout. Check its compatibility
// with the frontend even when its content differs from the current pin.
import assert from 'node:assert/strict'
import { semanticHash } from './semantic-hash.mjs'
import { spawnSync } from 'node:child_process'
import { existsSync, readFileSync } from 'node:fs'
import { frontendOnly, published } from '../snapshot.mjs'

if (frontendOnly) {
  const file = 'dist/revision.txt'
  const revision = existsSync(file) && readFileSync(file, 'utf8').trim()
  console.log('Snapshot revision', revision || 'unknown')
  // A downloaded site can be tested without Git or a source checkout.
  const git = (...args) => spawnSync('git', args, { encoding: 'utf8' })
  const head = git('rev-parse', 'HEAD')
  if (!revision) {
    console.warn('Warning: missing snapshot revision.txt. Exports may be stale.')
  } else if (head.status === 0) {
    const checkout = head.stdout.trim()
    if (revision !== checkout)
      console.warn(`Warning: snapshot differs from checkout ${checkout}. Exports may be stale.`)
    else if (git('diff', '--quiet', 'HEAD', '--', 'src', 'app', 'catalogue.mjs', 'functorium.cabal', 'flake.lock', 'cabal.project', 'web/renames.json', 'published').status === 1)
      console.warn('Warning: local export inputs changed. Exports may be stale.')
  }
}

const digest = semanticHash('dist/catalogue.json')
const pinned = existsSync(published)
  ? JSON.parse(readFileSync(published)).semantic
  : readFileSync('test/catalogue.sha256', 'utf8').trim()
if (frontendOnly && digest !== pinned)
  console.warn('Warning: stale catalogue exports differ from this checkout. Refresh the downloaded snapshot.')
else
  assert.equal(digest, pinned, 'Catalogue content changed')
