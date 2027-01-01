// Keep the endpoint diff for reviewers. A permission or an addition in a
// different commit cannot explain even a transient change to these facts.
import { enforce, policy } from './policy.mjs'

export function assess(before, after, trailers) {
  const intent = policy(trailers)
  const added = before.record !== after.record || before.judgements !== after.judgements
  const editorial = before.content !== after.content
  const changed = before.interpretation !== after.interpretation
  const unused = intent === 'interpretation' && (!changed || added) ||
    intent === 'content' && trailers.trim() && !added && !editorial
  const result = [intent, editorial && 'editorial content changed', added && 'new source or judgement', changed && 'interpretation changed',
    unused && 'unused declaration'].filter(Boolean).join(', ')
  enforce(before,after,intent)
  return result
}

export function checkRange(base, commits, edition) {
  const steps = [], errors = []
  function inspect(rev) {
    try { return {facts:edition(rev)} }
    catch (error) {
      const message=error.message.replace(/\s+/g,' ').slice(0,600)
      errors.push(rev+' '+message)
      return {failure:'**Unbuilt** '+message}
    }
  }
  const first = inspect(base)
  let before = first.facts, parent = base
  for (const {rev,trailers} of commits) {
    const {facts:after,failure} = inspect(rev)
    let verdict
    try {
      verdict = !after || !before ?
        (trailers || 'content')+' '+(failure ?? 'Parent unbuilt') :
        assess(before,after,trailers)
    } catch (error) {
      verdict = (trailers || 'content')+' **Rejected** '+error.message
      errors.push(rev+' '+error.message)
    }
    steps.push({parent,rev,before,after,verdict})
    parent = rev
    before = after
  }
  return {base,head:parent,before:first.facts,baseFailure:first.failure,after:before,steps,errors}
}
