// Keep the endpoint diff for reviewers. A permission or an addition in a
// different commit cannot explain even a transient change to these facts.
import { guard } from './guard.mjs'

export function assess(before, after, trailers) {
  return guard('assess',JSON.stringify([before,after,trailers]))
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
  // Reuse only a successful verdict on the same verified projections
  // and identical declaration. The build of each revision still runs.
  let previous
  function decide(before,after,trailers) {
    if (previous?.before===before && previous.after===after && previous.trailers===trailers)
      return previous.verdict
    const verdict=assess(before,after,trailers)
    previous={before,after,trailers,verdict}
    return verdict
  }
  const first = inspect(base)
  let before = first.facts, parent = base
  for (const {rev,trailers} of commits) {
    const {facts:after,failure} = inspect(rev)
    let verdict
    try {
      verdict = !after || !before ?
        (trailers || 'content')+' '+(failure ?? 'Parent unbuilt') :
        decide(before,after,trailers)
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
