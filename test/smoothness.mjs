// Pace the controlled Chromium compositor independently of live wall clocks.
import assert from 'node:assert/strict'
import { measurements, require, runAll, differences, fixed } from './timing.mjs'

const HZ = 60
const PERIOD = 1000/HZ
const ACTIONS = ['launch', 'open', 'pick', 'confirm', 'reopen', 'cancel']

// Sample the actual camera and hull, on one clock for native and JS motion.
const TRIP = async ()=>{
  const q=s=>document.querySelector(s)
  const frame=()=>new Promise(resolve=>requestAnimationFrame(resolve))
  const panel=q('.stations'), menu=q('#destinations'), picker=q('.position')
  const mark=name=>performance.mark('reference-'+name)
  const vessel=q('.wheelVessel'), camera=q('.vehicle'), landing=q('.landing')
  const scale=transform=>{
    const {a,b}=new DOMMatrixReadOnly(transform)
    return Math.hypot(a,b)
  }
  const send=type=>picker.dispatchEvent(new PointerEvent(type,{
    pointerType:'touch',pointerId:1,isPrimary:true,button:0,bubbles:true
  }))
  const poses={}
  await frame()
  for(const [name,sel] of [['launch','.begin'],['open','.position'],['pick','#destinations [data-stop="2"]'],
                           ['confirm','.wheelConfirm'],['reopen','.position'],['cancel','.wheelCancel']]){
    const button=q(sel)
    const opening=button===picker
    const snapshot=()=>name==='launch'?parseFloat(getComputedStyle(camera).translate):
      name==='pick'?menu.scrollTop:scale(getComputedStyle(vessel).transform)
    if(opening){
      mark(name+'-press')
      send('pointerdown')
      if(+getComputedStyle(picker,'::after').opacity!==1)throw Error('No press feedback')
      await frame()
      send('pointerup')
    }
    let start=opening?null:snapshot()
    mark(name+'-start')
    button.click()
    if(opening)start=scale(vessel.style.transform||getComputedStyle(vessel).transform)
    const series=poses[name]=[start]
    do{
      await frame()
      series.push(snapshot())
      if(name==='launch'){
        const preview=panel.classList.contains('moving')
        if((getComputedStyle(landing).pointerEvents==='none')!==preview)
          throw Error('Landing hit targets out of sync with the handoff')
      }
      if(series.length>240)throw Error('Did not settle '+name)
    }while(panel.classList.contains('moving')||menu.classList.contains('turning'))
    mark(name+'-end')
    await frame()
    await frame()
  }
  return poses
}

export async function trace(page, capturesDelivery = false) {
  const session = await page.context().newCDPSession(page)
  const events = []
  let done
  session.on('Tracing.dataCollected', batch => events.push(...batch.value))
  session.on('Tracing.tracingComplete', data => { done = data })
  const categories = ['-*','blink.user_timing','devtools.timeline','disabled-by-default-devtools.timeline.frame']
  if (capturesDelivery) categories.push('disabled-by-default-display.framedisplayed')
  async function tick(options) {
    return session.send('HeadlessExperimental.beginFrame', options)
  }
  if (capturesDelivery) {
    await tick()
    await tick()
  }
  await session.send('Tracing.start', {categories: categories.join(',')})
  async function finish() {
    await session.send('Tracing.end')
    for (let i=0; !done && i<100; i++) await page.waitForTimeout(50)
    await session.detach()
    assert(done && !done.dataLossOccurred, 'Incomplete compositor trace')
    return events
  }
  return { tick, finish }
}

const monotonic = () => Number(process.hrtime.bigint())/1e6

function* pacedTicks(count) {
  // Dispatch from the last actual tick, even if a capture was late.
  // The document still receives every exact 60 Hz vsync.
  const clock = new Int32Array(new SharedArrayBuffer(4))
  const start = monotonic()
  let due = start
  for (let i=0; i<count; i++) {
    const remaining = due - monotonic()
    if (remaining > 0) Atomics.wait(clock, 0, 0, remaining)
    const sent = monotonic()
    yield [start + i*PERIOD, sent]
    due = sent + PERIOD
  }
}

async function record(page) {
  const { tick, finish } = await trace(page, true)
  await page.evaluate('window.trip = (' + TRIP + ')(); void 0')
  const ticks = [], damage = [], images = []
  for (const [at, sent] of pacedTicks(5*HZ)) {
    ticks.push(sent*1000)
    // A separate screenshot would advance Chrome and could miss a repeated image.
    const result = await tick({frameTimeTicks: at, interval: PERIOD, screenshot:{format:'jpeg', quality:96}})
    damage.push(result.hasDamage)
    images.push(result.screenshotData)
  }
  const events = await finish()
  const poses = await page.evaluate(() => Promise.race([window.trip, new Promise((_, reject) =>
    setTimeout(() => reject(Error('Unfinished trip')), 1000))]))
  assert.deepEqual(Object.keys(poses), ACTIONS)
  return {events, ticks, damage, images, poses}
}

// DevTools spans are inclusive. Charge overlapping CPU time once.
export function work(spans) {
  assert(spans.length, 'Missing rendering work')
  let total = 0, end = 0
  for (const [a,b] of spans.sort((x,y) => x[0]-y[0])) {
    total += Math.max(0, b-Math.max(a,end))
    end = Math.max(end,b)
  }
  return total/1000
}

function presentations(events, damage, label = 'control') {
  // Match the layer tree and sequence through all stages. A screenshot
  // can itself create a swap with no new app content.
  const key = e => e.args.layerTreeId + '/' + e.args.frameSeqId
  const requested = events.filter(e => e.name === 'BeginFrame').sort((a,b) => a.args.frameSeqId-b.args.frameSeqId)
  const draws = new Set(events.filter(e => e.name === 'DrawFrame').map(key))
  const swaps = events.filter(e => e.name === 'Display::FrameDisplayed').map(e => e.ts).sort((a,b) => a-b)
  const presented = new Set(), incomplete = new Set()
  for (const event of events) {
    if (event.name !== 'PipelineReporter' || event.ph !== 'b') continue
    const report = event.args.frame_reporter
    if (report.state !== 'STATE_PRESENTED_ALL') continue
    assert.equal(typeof report.has_missing_content, 'boolean')
    const frames = report.has_missing_content ? incomplete : presented
    frames.add(report.layer_tree_host_id + '/' + report.frame_sequence)
  }
  assert(new Set(requested.map(key)).size === requested.length &&
    requested.length === damage.length && damage.length === swaps.length, 'Incomplete display trace')
  assert.equal(new Set(requested.map(e => e.args.layerTreeId)).size, 1, 'Ambiguous compositor source')
  const shown = new Map()
  for (const [i, request] of requested.entries()) {
    const k = key(request)
    if (incomplete.has(k) && !presented.has(k)) console.log(label, 'missing tiles at tick', i)
    if (damage[i] && draws.has(k) && presented.has(k)) shown.set(i, swaps[i])
  }
  if (label !== 'control') {
    for (let i = Math.min(...shown.keys())+1; i < Math.max(...shown.keys()); i++) {
      if (shown.has(i)) continue
      const k = key(requested[i])
      console.log(label, 'incomplete tick', i, 'damage/draw/presented', damage[i], draws.has(k), presented.has(k))
    }
  }
  return shown
}

export function tickIndex(ticks, time) {
  let lo = 0, hi = ticks.length
  while (lo < hi) {
    const i = (lo+hi) >>> 1
    if (ticks[i] > time) hi = i
    else lo = i+1
  }
  return lo-1
}

function frames({events,ticks,damage}) {
  const marks = {}, main = new Map()
  for (const event of events) {
    const i = tickIndex(ticks, event.ts)
    if (event.name.startsWith('reference-')) marks[event.name.slice('reference-'.length)] = i
    if (event.name === 'BeginMainThreadFrame') main.set(i, event.tid)
  }
  // Real dispatch times locate renderer tasks even if delivery is delayed.
  const spans = new Map()
  for (const e of events) {
    const i = tickIndex(ticks, e.ts)
    if (e.tid === main.get(i) && e.tdur > 0) {
      if (!spans.has(i)) spans.set(i,[])
      spans.get(i).push([e.tts,e.tts+e.tdur])
    }
  }
  const cpu = new Map([...spans].map(([i, rows]) => [i, work(rows)]))
  const lag = ticks.map((t,i) => (t-ticks[0])/1000-i*PERIOD)
  const peak = Math.max(...lag)
  console.log('Peak driver delay', fixed(peak), 'ms at tick', lag.indexOf(peak))
  for (const [i,value] of cpu) {
    if (value <= PERIOD) continue
    const tasks = events.filter(e => e.tid === main.get(i) && e.tdur && tickIndex(ticks,e.ts) === i)
      .map(e => [e.tdur/1000,e.name]).sort((a,b) => b[0]-a[0])
    console.log('Overrun at tick',i,'dispatch delay',fixed(lag[i]),'ms, longest inclusive tasks',tasks.slice(0,4))
  }
  return {marks, shown: presentations(events,damage,'Phone'), cpu}
}

function assess(name, poses, {marks, shown, cpu}) {
  const a = marks[name+'-start'], b = marks[name+'-end']
  assert(b-a+1 === poses.length && poses.length > 3, [name,a,b,poses.length].join(' '))
  const press = marks[name+'-press']
  if (name === 'open' || name === 'reopen') assert(press === a-1 && shown.has(press), name+' no press frame')
  const ticks = poses.map((_,i) => a+i)
  const missed = ticks.filter(i => !shown.has(i)).map(i => i-a)
  assert(missed.length === 0, name+' missing presentations '+missed)
  const first = poses.findIndex(x => x !== poses[0])
  assert(first > 0 && first <= 2, name+' first movement '+first)
  const costs = (press == null ? ticks : [press,...ticks]).map(i => cpu.get(i))
  assert(costs.every(t => Number.isFinite(t) && t>0), name+' missing CPU time')
  const wall = differences(ticks.map(i => shown.get(i))).map(x => x/1000)
  assert(wall.every(t => t>0), name+' unordered swaps')
  const peak = Math.max(...costs)
  require(peak <= PERIOD, [name,'over-budget main thread',peak,costs.indexOf(peak)])
  continuity(name, poses)
  console.log(name,ticks.length,'presented, motion',first,'ticks, render CPU peak',fixed(peak),
    'ms, swap wall peak',fixed(Math.max(...wall)),'ms')
}

function continuity(name, poses) {
  assert(poses.every(Number.isFinite) && poses[0] !== poses.at(-1), name+' invalid pose')
  const progress = poses.map(x => (x-poses[0])/(poses.at(-1)-poses[0]))
  if (name === 'launch' || name === 'pick') {
    const limit = name === 'launch' ? 1.5/(progress.length-1) : .18
    for (let i=1;i<progress.length;i++) {
      const x = progress[i-1], y = progress[i]
      assert(y >= x && (x === 0 || x === 1 || y>x), name+' stalled or reversed '+[x,y])
      assert(y-x <= limit, name+' jump '+[x,y])
    }
    return
  }
  const speeds = differences(progress).map(delta => delta*(poses.length-1))
  assert(speeds.every(v => 0<v && v<2), name+' stall, reversal or jump '+speeds)
  assert(Math.max(speeds[0],speeds.at(-1)) < 1, name+' abrupt endpoint '+speeds)
  assert(differences(speeds).every(d => Math.abs(d)<1), name+' jerk '+speeds)
}

function painted(name, images) {
  assert(images.length>1 && images.every(Boolean), name+' missing capture')
  for (let i=1; i<images.length; i++) assert(images[i] !== images[i-1], name+' repeated image '+(i-1))
}

async function inspectAction(key, series, data, images) {
  const a = data.marks[key+'-start'], b = data.marks[key+'-end']
  const checks = {presentation: () => assess(key, series, data)}
  if (key !== 'pick') checks.pixels = () => painted(key, images.slice(a,b+1))
  if (key === 'open' || key === 'reopen') checks.press = () => painted(key+' press', images.slice(a-2,a))
  await runAll(Object.keys(checks), name => checks[name]())
}

async function checkReceipts() {
  const args = {layerTreeId:7, frameSeqId:12}
  const report = {layer_tree_host_id:7,frame_sequence:12,state:'STATE_PRESENTED_ALL',has_missing_content:false}
  const receipt = changes => ({name:'PipelineReporter',ph:'b',args:{frame_reporter:{...report,...changes}}})
  const display = [{name:'BeginFrame',args},{name:'Display::FrameDisplayed',ts:15}]
  const draw = {name:'DrawFrame',args}
  assert.deepEqual(presentations([...display,draw,receipt()],[true]),new Map([[0,15]]))
  assert.equal(presentations([...display,receipt()],[true]).size,0)
  for (const change of [{layer_tree_host_id:6},{frame_sequence:13},{has_missing_content:true},{state:'STATE_NO_UPDATE_DESIRED'}])
    assert.equal(presentations([...display,draw,receipt(change)],[true]).size,0)
  // Neither a missing receipt nor a repeated image may mask the other.
  const data = {marks:{'launch-start':0,'launch-end':3},shown:new Map([[0,1],[1,2],[3,4]])}
  const images = ['pad','rising','rising','reading']
  await assert.rejects(inspectAction('launch',[0,1,2,3],data,images), e => {
    assert.deepEqual(e.errors.map(x => x.cause.message), ['launch missing presentations 2','launch repeated image 1'])
    return true
  })
  assert.throws(() => painted('launch',images), /launch repeated image 1/)
  assert.equal(work([[10,110],[50,60],[10,70],[170,180],[90,120]]),.12)
}

export async function reference(origin) {
  const {launch} = await import('./driver.mjs')
  await checkReceipts()
  await runAll(['mondrian','bifrost'], async mode => {
    // Keep one frame in flight only on this controlled clock.
    const browser = await launch('chromium', {args:['--enable-begin-frame-control',
      '--disable-main-frame-before-activation','--run-all-compositor-stages-before-draw']})
    try {
      const page = await browser.newPage({viewport:{width:390,height:664},isMobile:true,
        hasTouch:true,reducedMotion:'no-preference'})
      const errors = []
      page.on('pageerror', e => errors.push(e))
      await page.goto(origin+'#frontier='+mode)
      await page.locator('.begin').waitFor({state:'attached'})
      await page.evaluate('document.fonts.ready')
      console.log('Controlled compositor',mode,HZ,'Hz')
      const trip = await record(page)
      assert.deepEqual(errors,[])
      const data = frames(trip)
      await measurements(() => runAll(ACTIONS, key => inspectAction(key,trip.poses[key],data,trip.images)))
    } finally {
      await browser.close()
    }
  })
}

if (import.meta.main) {
  const {withSite} = await import('./driver.mjs')
  await withSite(reference)
}
