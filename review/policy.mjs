import assert from 'node:assert/strict'
import { parse } from './text.mjs'

// A trailer describes one commit.
export function policy(trailers) {
  const declarations = new Set(trailers.trim().split(/\s+/).filter(Boolean))
  assert(declarations.size <= 1, 'Conflicting Catalogue-Change declarations')
  const [kind='content'] = declarations
  assert(['content','interpretation','refactor'].includes(kind), 'Unknown Catalogue-Change: '+kind)
  return kind
}

export function enforce(before, after, kind) {
  let additions = false
  for (const layer of ['record','judgements']) {
    const rows = new Set(after[layer].split('\n'))
    for (const line of before[layer].split('\n')) {
      if (!rows.has(line)) throw Error('Removed or edited '+layer+' fact '+line.split('\t')[0])
    }
    additions ||= before[layer] !== after[layer]
  }
  // A revision is a new fact addressed beside its existing predecessor.
  const revisions = new Map()
  for (const [[tag,key,n],{decision}] of parse(after.judgements)) {
    if (tag !== 'judgement') continue
    if (!revisions.has(key)) revisions.set(key,new Set())
    assert.equal(n,(decision.supersedes ?? 0)+1)
    revisions.get(key).add(n)
  }
  for (const [key,ns] of revisions)
    for (const n of ns) assert(n===1 || ns.has(n-1), 'Missing judgement predecessor '+key)
  const changed = before.interpretation !== after.interpretation
  if (kind==='refactor' && (changed || additions || before.content !== after.content)) throw Error('Refactor changed catalogue facts')
  if (changed && !additions && kind!=='interpretation')
    throw Error('Interpretation changed without new sources or judgements. Explain the change and declare Catalogue-Change: interpretation.')
}
