// WPEPlatform emits one buffer-rendered signal per completed buffer.
// Keep the native view identity and full wall time in microseconds.
import assert from 'node:assert/strict'
import { existsSync, mkdtempDisposableSync, readFileSync, writeFileSync } from 'node:fs'
import { execFileSync } from 'node:child_process'
import { tmpdir } from 'node:os'
import { dirname, join } from 'node:path'
import { differences, sum, fixed } from './timing.mjs'

const event = /^WPE buffer (\d+) (0x[0-9a-f]+)$/
const lines = log => readFileSync(log,'utf8').split('\n')

function submissions(lines, start, elapsed) {
  const frames = []
  let active
  for (const line of lines) {
    if (!line.startsWith('WPE buffer ')) continue
    const match = event.exec(line.trimEnd())
    assert(match, 'invalid WPE event '+line)
    const [,us,surface] = match
    const offset = Number(us) - 1000*start
    if (0 <= offset && offset <= 1000*elapsed) {
      assert(active == null || active === surface, 'mixed WPE surfaces')
      active = surface
      frames.push(offset/1000)
    }
  }
  return frames
}

export function intervals(frames, elapsed) {
  assert(frames.length >= 2,'missing buffer submissions '+frames)
  // Keep both edges of the measurement. Neither counts as a buffer.
  const gaps = differences([0,...frames,elapsed])
  assert(gaps.every(gap => gap >= 0),'out of order '+gaps)
  return gaps.filter(gap => gap > 0)
}

export async function controls() {
  // Neither extra surfaces nor callback messages can fill the 42 ms gap.
  const records = [
    'WPE buffer 4294964999 0x2',
    'WPE buffer 4294966296 0x1',
    'frame callback 4294967296 0x1',
    'WPE buffer 4295008296 0x1',
    'WPE buffer 4295050000 0x2',
  ]
  const at = submissions(records,4294965,80)
  assert.deepEqual(at,[1.296,43.296])
  assert.equal(at[1]-at[0],42)
  assert.deepEqual(submissions(records,4294965,26),at.slice(0,1))
  assert.throws(() => submissions([...records,'WPE buffer 4295009000 0x2'],4294965,80),/mixed WPE surfaces/)
  assert.deepEqual(intervals([34,65,82],132),[34,31,17,50])
  assert.deepEqual(intervals([0,17,34],34),[17,17])
  for (const invalid of [[],[2],[21,20],[16,41]])
    assert.throws(() => intervals(invalid,40), assert.AssertionError)

  // A second cold launch must write a private trace and preserve the first.
  const screen = new Display('/bin/sh', async (engine,{executablePath,env}) => {
    assert.equal(engine,'webkit')
    assert.equal(dirname(dirname(env.WPE_LOG)), '/dev/shm')
    assert(!existsSync(env.WPE_LOG))
    execFileSync(executablePath,['-c','echo "$1" >&2','webkit',records.join('\n')],{env})
    return {path: env.WPE_LOG, close(){}}
  })
  let first, second
  await screen.launch({}, async original => {
    first = original.path
    await screen.launch({}, async other => {
      second = other.path
      assert.notEqual(first,second)
      assert.equal(screen.log,second)
      assert.deepEqual(submissions(lines(second),4294965,80),at)
    })
    assert.equal(screen.log,first)
    assert(!existsSync(second))
    assert.deepEqual(submissions(lines(first),4294965,80),at)
  })
  assert.equal(screen.log,undefined)
  assert(!existsSync(first))
}

export class Display {
  constructor(binary, start) {
    this.binary = binary
    this.start = start
  }

  async launch(env, visit) {
    // Playwright consumes stderr. Have the native process write directly to
    // a private RAM file so the Node harness never polls inside a frame.
    using tmp = mkdtempDisposableSync(join(tmpdir(),'wpe-'))
    using logs = mkdtempDisposableSync('/dev/shm/wpe-')
    const log = join(logs.path,'display.log'), executablePath = join(tmp.path,'webkit')
    writeFileSync(executablePath, '#!/bin/sh\nLD_PRELOAD="$FUNCTORIUM_DISPLAY" exec "$WPE_BROWSER" "$@" 2>> "$WPE_LOG"\n',
      {mode:0o700})
    const previous = this.log
    this.log = log
    try {
      const browser = await this.start('webkit',{executablePath,env:{...env,WPE_LOG:log,WPE_BROWSER:this.binary}})
      try {
        return await visit(browser)
      } finally {
        await browser.close()
      }
    } finally {
      this.log = previous
      if (existsSync(log))
        for (const line of lines(log)) if (line && !event.test(line)) console.error(line)
    }
  }

  report(label, trace) {
    const elapsed = sum(trace.gaps)
    const frames = submissions(lines(this.log),trace.start,elapsed)
    const gaps = intervals(frames,elapsed)
    console.log(label,'WPE buffers='+frames.length,'first='+fixed(frames[0])+'ms',
      'last='+fixed(frames.at(-1))+'ms','peak='+fixed(Math.max(...gaps))+'ms',
      'process CPU per buffer ~'+fixed(sum(trace.work)/frames.length)+'ms',
      'intervals='+gaps.map(fixed).join(','))
    return gaps
  }
}
