// A live Actions sample enforces CPU, severe stalls, loading and deadlines.
// Synthetic faults are always strict, even when nested in a local visit.
import assert from 'node:assert/strict'
import { AsyncLocalStorage } from 'node:async_hooks'
import { inspect } from 'node:util'

const sample = new AsyncLocalStorage()
export const PREFIX = 'Timing diagnostic: '

export function measurements(fn, enabled = true) {
  const host = process.env.GITHUB_ACTIONS === 'true' ? 'hosted' : 'local'
  return sample.run(enabled ? host : undefined, fn)
}

const describe = detail => typeof detail === 'string' ? detail : inspect(detail, {depth: null})
export function require(condition, detail) {
  if (condition) return
  if (sample.getStore() !== 'local') assert.fail(describe(detail))
  console.error(PREFIX + describe(detail))
}

export function frameTarget(condition, detail) {
  if (condition) return
  if (sample.getStore() !== 'hosted') return require(false, detail)
  const message = describe(detail).replaceAll('%','%25').replaceAll('\r','%0D').replaceAll('\n','%0A')
  console.log('::warning title=Frame delivery::' + message)
}

// Run every independent check, preserving causes even if another one fails.
export async function runAll(items, check) {
  const errors = []
  for (const item of items) {
    try {
      await check(item)
    } catch (cause) {
      errors.push(new Error(item+' — '+(cause.message ?? String(cause)), {cause}))
    }
  }
  if (errors.length) throw new AggregateError(errors, 'Browser checks failed\n'+errors.map(e => e.message).join('\n'))
}

export const sum = values => values.reduce((s, x) => s + x, 0)
export const mean = values => sum(values) / values.length
export const fixed = value => value.toFixed(1)
export function accumulated(gaps) {
  let t = 0
  return gaps.map(gap => t += gap)
}
export function differences(ticks) {
  return ticks.slice(1).map((time, i) => time - ticks[i])
}
