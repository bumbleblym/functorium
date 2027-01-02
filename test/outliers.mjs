// Isolated and recurring wall-clock misses for each measured action.
import assert from 'node:assert/strict'
import { frameTarget, require, fixed } from './timing.mjs'

export const SEVERE_MS = 120
export const REFRESH_MS = 1000 / 60

export class Outliers {
  conclusive = false
  measured = new Set()
  misses = {}
  warnings = {}
  suspects = {}
  confirmations = {}

  constructor(strict = false) {
    this.strict = strict
  }

  watch(action, midpoint, gap, trigger = 30, confirm = 30) {
    // A shorter stall on another visit can confirm the original.
    if (gap >= confirm) (this.confirmations[action] ??= []).push(midpoint)
    if (gap >= trigger) (this.suspects[action] ??= []).push(midpoint)
  }

  warn(action, elapsed) {
    (this.warnings[action] ??= []).push(elapsed)
  }

  frame(name, gaps, index, limit, metric = 'worst gap') {
    assert(gaps[index] > 0, [name, metric, gaps[index]].join(' '))
    this.once(name, metric, gaps[index], limit, index)
  }

  once(name, metric, value, limit, key = metric) {
    assert(Number.isFinite(value) && value >= 0, [name, metric, value].join(' '))
    this.measured.add(name)
    if (value <= limit) return
    const detail = name + ' ' + metric + ' ' + fixed(value) + ' ms exceeds ' + limit + ' ms'
    if (value >= SEVERE_MS) {
      this.conclusive = true
      return require(false, detail)
    }
    if (this.strict) return frameTarget(false, detail)
    // One interval may cross both a general and a transition limit.
    const events = this.misses[name] ??= {}
    const reports = events[key] ??= []
    reports.push(detail)
    if (Object.keys(events).length === 2 && reports.length === 1) {
      this.conclusive = true
      frameTarget(false, [name, 'multiple wall stalls', events])
    }
  }
}

export function recurring(first, other) {
  // Two refreshes of drift plus one for the midpoint.
  return Object.fromEntries(Object.entries(first).map(([key, times]) =>
    [key, times.filter(x => other[key]?.some(y => Math.abs(x - y) <= 3 * REFRESH_MS))]))
}

export const any = events => Object.values(events).some(list => list.length)

// At most three visits. Confirmation never clears an earlier failure.
export async function verify(label, sample) {
  const seen = new Set(), earlier = []
  let late = {}
  for (let visit = 0; visit < 3; visit++) {
    const trace = await sample()
    if (visit) assert.deepEqual(trace.measured, earlier[0].measured, label + ' unmatched actions')
    if (trace.conclusive) return
    const misses = Object.keys(trace.misses)
    if (misses.length) console.log(label, 'wall misses on visit', visit + 1, trace.misses)
    const repeated = misses.filter(name => seen.has(name))
    if (repeated.length) return frameTarget(false, [label, 'recurring wall miss', repeated.sort()])
    for (const name of misses) seen.add(name)
    // Count any two visits, including a new phase on confirmation.
    // Never compare two gaps in a single trace.
    for (const prior of earlier) {
      for (const [first, second] of [[prior, trace], [trace, prior]]) {
        const common = recurring(first.suspects, second.confirmations)
        if (any(common)) return frameTarget(false, [label, 'recurring wall stall at offsets (ms)', common])
      }
    }
    earlier.push(trace)
    // Secondary software rasterizer warnings require all three visits,
    // anchored on the first timestamp.
    late = visit ? recurring(late, trace.warnings) : trace.warnings
    if (!seen.size && !any(late) && !earlier.some(v => any(v.suspects)) &&
        !(visit === 0 && any(trace.confirmations))) return
    if (visit < 2) console.log(label, 'checking wall timing again', [...seen].sort(), late,
      trace.suspects, trace.confirmations)
  }
  frameTarget(!any(late), [label, 'recurring wall stall at offsets (ms)', late])
}
