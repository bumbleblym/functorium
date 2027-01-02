// Correlate browser callback gaps with the page thread's Linux CPU clock.
import assert from 'node:assert/strict'
import { readFileSync, readdirSync, readSync, openSync, closeSync } from 'node:fs'
import { execFileSync } from 'node:child_process'
import { Worker, workerData, parentPort } from 'node:worker_threads'
import { sum } from './timing.mjs'

function fields(stat) {
  // comm may itself contain spaces and parentheses.
  return stat.slice(stat.lastIndexOf(')') + 1).trim().split(/\s+/)
}

export function pageThread(name = 'WPEWebProcess') {
  const pages = []
  for (const pid of readdirSync('/proc').filter(v => /^\d+$/.test(v))) {
    try {
      if (readFileSync('/proc/'+pid+'/comm','utf8').trim() !== name) continue
      let parent = Number(pid)
      while (parent > 1) {
        parent = Number(fields(readFileSync('/proc/'+parent+'/stat','utf8'))[1])
        if (parent === process.pid) {
          pages.push('/proc/'+pid+'/schedstat')
          break
        }
      }
    } catch (error) {
      if (!['ENOENT','ESRCH','EACCES'].includes(error.code)) throw error
    }
  }
  assert.equal(pages.length, 1, 'expected one Linux browser content process ' + name + ' ' + pages)
  return pages[0]
}

export function costs(samples, start, gaps) {
  // Interpolate both cumulative clocks at the same frame boundaries,
  // including the click and handoff.
  assert(samples[0][0] <= start && sum(gaps) > 0 && start + sum(gaps) <= samples.at(-1)[0],
    [samples[0][0], start, sum(gaps), samples.at(-1)[0]].join(' '))
  let i = 1
  function clocks(t) {
    while (samples[i][0] < t) i++
    const left = samples[i-1], right = samples[i]
    const fraction = (t-left[0]) / (right[0]-left[0])
    return left.slice(1).map((x,j) => x + (right[j+1]-x)*fraction)
  }
  let previous = clocks(start)
  return gaps.map(gap => {
    const current = clocks(start += gap)
    const deltas = current.map((x,j) => x - previous[j])
    previous = current
    return deltas
  })
}

export function accounting(stat, machine, hz) {
  // utime/stime aggregate the process's threads. Steal time is machine
  // wide. Neither can be subtracted from any wall interval.
  const process = fields(stat)
  const cpu = Number(process[11]) + Number(process[12])
  const steal = Number(machine.split(/\s+/)[8])
  return [cpu * 1000 / hz, steal * 1000 / hz]
}

export function nativeCosts(trace, samples, totals) {
  const whole = costs(totals, trace.start, trace.display)
  return costs(samples, trace.start, trace.display).map((page,i) => [page, whole[i]])
}

// Sampling lives outside the page and Playwright's event loop. The worker
// reads Linux clocks through every callback, including a final reading
// after the command finishes. Its only messages are startup and completion.
function sample({path, renderer, shared}) {
  const done = new Int32Array(shared, 0, 1)
  const end = new Float64Array(shared, 8, 1)
  const hz = Number(execFileSync('getconf', ['CLK_TCK'], {encoding:'utf8'}))
  assert(hz > 0)
  const files = []
  const buffer = Buffer.alloc(4096)
  function source(name) {
    const fd = openSync(name, 'r')
    files.push(fd)
    return () => buffer.toString('utf8', 0, readSync(fd, buffer, 0, buffer.length, 0))
  }
  const clock = source(path), stat = source(path.replace(/schedstat$/, 'stat'))
  const machine = source('/proc/stat'), draw = renderer && source(renderer)
  function scheduler(read) {
    const [cpu, wait] = read().split(/\s+/)
    return [Number(cpu)/1e6, Number(wait)/1e6]
  }
  const samples = [], totals = []
  try {
    for (;;) {
      const finished = Atomics.load(done, 0)
      const page = scheduler(clock)
      const at = performance.timeOrigin + performance.now()
      samples.push(draw ? [at, ...page, ...scheduler(draw)] : [at, ...page])
      if (finished || !totals.length || at - totals.at(-1)[0] >= 5)
        totals.push([at, ...accounting(stat(), machine(), hz)])
      if (samples.length === 1) parentPort.postMessage('ready')
      if (finished) {
        if (at >= end[0]) break
        assert(end[0]-at < 4, 'Page and host clocks diverged')
      }
      Atomics.wait(done, 0, finished, 1)
    }
  } finally {
    files.forEach(closeSync)
  }
  parentPort.postMessage({samples, totals})
}

if (workerData?.sampler) sample(workerData)

export async function measure(path, action, {renderer, delivery} = {}) {
  const shared = new SharedArrayBuffer(16)
  const done = new Int32Array(shared, 0, 1)
  const worker = new Worker(new URL(import.meta.url),
    { workerData: { sampler: true, path, renderer, shared } })
  const ready = Promise.withResolvers(), result = Promise.withResolvers()
  const timer = setTimeout(() => ready.reject(new Error('Web process sampler did not start')), 2000)
  worker.on('message', msg => msg === 'ready' ? ready.resolve() : result.resolve(msg))
  worker.on('error', error => { ready.reject(error); result.reject(error) })
  worker.on('exit', code => {
    const error = new Error('Sampler exited before sending its readings, status ' + code)
    ready.reject(error)
    result.reject(error)
  })
  // Await the worker even on a failed action, retaining its failure.
  result.promise.catch(() => {})
  let trace, readings
  try {
    await ready.promise
    trace = await action()
    new Float64Array(shared, 8, 1)[0] = trace.start + sum(trace.gaps)
  } finally {
    clearTimeout(timer)
    Atomics.store(done, 0, 1)
    Atomics.notify(done, 0)
    readings = await result.promise
  }
  const {samples, totals} = readings
  const page = costs(samples, trace.start, trace.gaps)
  trace.cpu = page.map(row => row[0])
  trace.wait = page.map(row => row[1])
  if (renderer) trace.drawCosts = costs(samples, trace.start, trace.display)
  assert(Math.max(...trace.cpu) > 0 && Math.min(...trace.cpu) >= 0 && Math.min(...trace.wait) >= 0,
    'bad Web process samples')
  const work = costs(totals, trace.start, trace.gaps)
  trace.work = work.map(row => row[0])
  trace.steal = work.map(row => row[1])
  // Decode native delivery only after sampling stops.
  if (delivery) {
    trace.display = delivery(trace)
    trace.nativeCosts = nativeCosts(trace, samples, totals)
  }
  return trace
}
