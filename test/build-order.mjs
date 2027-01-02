// Standalone upstream reproducers. Run with Node, GHC and Haddock on PATH.
// A match on one schedule does not establish that the upstream bug is fixed.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const cwd = mkdtempSync(join(tmpdir(), 'build-order-'))
const read = path => readFileSync(join(cwd, path))
const write = (path, text) => writeFileSync(join(cwd, path), text)
const run = (command, ...args) => execFileSync(command, args, {cwd, stdio:'inherit'})
function compare(label, build) {
  const serial = build('-j1')
  const parallel = build('-j4')
  const changed = Object.keys(serial).filter(file => !serial[file].equals(parallel[file]))
  console.log(label, changed.length ? 'different ' + changed.join(', ') : 'identical')
  return changed
}

try {
  run('ghc', '--version')
  run('haddock', '--version')
  // B must have access to the same unfoldings whichever module first
  // imports Data.Map.Strict. Compare B alone, before any linking.
  write('B.hs', `module B where
import Data.Map.Strict
test :: Map Int Int -> Int
test m = sum (elems m)
`)
  for (const flags of ['-O0', '-O0 -fno-ignore-interface-pragmas']) {
    write('A.hs', `{-# OPTIONS_GHC ${flags} #-}
{-# LANGUAGE TemplateHaskell #-}
module A where
import Data.Map.Strict
import Control.Concurrent
import Language.Haskell.TH.Syntax
hold :: Map Int Bool
hold = $(runIO (threadDelay 200000) >> [|empty|])
`)
    const changed = compare(flags, jobs => {
      run('ghc', '--make', '-no-link', '-O', '-fobject-determinism', '-fforce-recomp', jobs, 'A.hs', 'B.hs')
      return {'B.o':read('B.o')}
    })
    if (flags !== '-O0') assert.deepEqual(changed, [])
  }

  for (const file of ['A.hi', 'A.o', 'B.hi', 'B.o']) rmSync(join(cwd, file), {force:true})
  // Two same-spelling exports. Delay the first module so the two orders
  // are distinguishable even on a small machine.
  write('A.hs', `{-# LANGUAGE TemplateHaskell #-}
module A (axis) where
import Control.Concurrent (threadDelay)
import Language.Haskell.TH.Syntax (runIO)
axis :: Int
axis = $(runIO (threadDelay 350000) >> [|1|])
`)
  write('B.hs', 'module B where\naxis :: Int\naxis = 2\n')
  compare('Haddock', jobs => {
    run('haddock', jobs, '--html', '-o', 'html', '--dump-interface=both.haddock',
      '--optghc=-fprefer-byte-code', '--optghc=-fbyte-code', 'A.hs', 'B.hs')
    const index = read('html/doc-index.html')
    const links = index.toString().match(/[AB]\.html#v:axis/g)
    console.log(jobs, links)
    assert.deepEqual(links.toSorted(), ['A.html#v:axis','B.html#v:axis'])
    return {'both.haddock':read('both.haddock'), 'doc-index.html':index}
  })
} finally {
  rmSync(cwd, {recursive:true, force:true})
}
