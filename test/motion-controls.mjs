// Exercise exactly the limits and clocks used by all three motion probes.
import assert from 'node:assert/strict'
import { measurements, PREFIX, runAll } from './timing.mjs'
import { Outliers, verify } from './outliers.mjs'
import { deadline, frameP90, frameWork, motionSamples, wheelBudget, frameIntervals } from './performance.mjs'
import { budget } from './mobile.mjs'

// Uncaught Node errors abbreviate deep cause chains. A failed journey
// must name each lost observation in the supervisor's own message.
await assert.rejects(runAll(['phone'], device =>
  runAll(['flight'], route =>
    runAll(['launch'], motion =>
      runAll(['presentation','pixels'], check => {
        throw Error('missing frame')
      })))), error => {
  for (const label of ['phone','flight','launch','presentation','pixels','missing frame'])
    assert(error.message.includes(label), 'Lost '+label+' in nested failure')
  return true
})

function tick(ms, cpu, pid=1, tid=1) {
  const event = {name:'DrawFrame',ts:ms*1000,pid,tid}
  if (cpu != null) event.tts = cpu*1000
  return event
}

// Never mix PID/TID pairs, infer missing thread time, or discount a slow draw.
const events = [tick(0,1),tick(65,10),tick(16,8),tick(30,100,2),tick(32,200,1,2),tick(81),tick(140,90)]
assert.deepEqual(frameIntervals(events,'DrawFrame',10000,90000),[[6,49,2],[55,16,null]])

function boundary(delay) {
  const draws = Array.from({length:24},(_,i) => (delay+i*17)*1000)
  wheelBudget('boundary',0,draws,draws.at(-1)+17000)
}

// Eight real draws, including a 197 ms gap. The lost frames must be
// accounted for, and the remaining samples must still pass validation.
const frames = [14,36,233,303,426,438,455,472]
function closing(times=frames, losses=21) {
  wheelBudget('close',0,times.map(t => t*1000),480000,undefined,losses)
}

function slow(poses=6, missing=false) {
  const gaps = [200,...Array(6).fill(17)]
  const data = {gaps,cpu:Array(7).fill(2),poses,motion:200,firstChange:1}
  if (!missing) data.display = gaps
  budget('open',data,new Outliers())
}

// Keep synthetic controls strict even when nested in a live sample.
// Capture diagnostic text so injected faults never look like live misses.
const host = process.env.GITHUB_ACTIONS, report = console.error, emit = console.log
try {
  for (const hosted of [false,true]) {
    const diagnostics = []
    console.error = console.log = line => diagnostics.push(line)
    process.env.GITHUB_ACTIONS = String(hosted)
    measurements(() => {
      for (const [poses,available] of [[30,31],[31,40],[1,1]])
        assert.throws(() => motionSamples('launch',poses,available,32,true),/missing motion/)
      for (const [overrun,reason] of [
        [slow,/worst gap/], [closing,/severe wall stall/],
        [() => boundary(120),/severe wall stall/],
        [() => frameWork('test',[30]),/stalled thread/],
        [() => deadline('launch',1601,1600),/launch/],
        [() => frameP90('pan',[...Array(47).fill(17),120],35),/severe wall stall/],
      ]) {
        if (hosted) assert.throws(overrun,reason)
        else {
          const before = diagnostics.length
          overrun()
          assert(diagnostics.slice(before).some(line => line.startsWith(PREFIX) && reason.test(line)))
        }
      }
      assert.throws(() => slow(1),assert.AssertionError)
      assert.throws(() => slow(6,true),/missing display trace/)
      assert.throws(() => closing(frames,0),/incomplete draw evidence/)
      assert.throws(() => closing([]),/incomplete draw evidence/)
      assert.throws(() => closing(frames.toReversed()),assert.AssertionError)
      assert.throws(() => frameWork('test',[null]),assert.AssertionError)
      measurements(() => assert.throws(() => deadline('launch',1601,1600),/launch/),false)
    })
    assert.throws(() => deadline('launch',1601,1600),/launch/)
  }

  // An isolated miss can clear. The same action missed again, even at
  // another offset, must still produce a cadence warning or strict failure.
  const sample = gap => {
    const observations = new Outliers()
    observations.frame('launch',[gap],0,60)
    return observations
  }
  let visits = 0
  await verify('isolated',() => sample(++visits === 1 ? 61 : 20))
  assert.equal(visits,3)
  await assert.rejects(verify('repeated',() => sample(61)),/recurring wall miss/)
} finally {
  console.error = report
  console.log = emit
  if (host === undefined) delete process.env.GITHUB_ACTIONS
  else process.env.GITHUB_ACTIONS = host
}

console.log('Motion clocks, missing frames, severe stalls and timing policy checked')
