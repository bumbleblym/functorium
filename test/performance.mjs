// Chromium on the packaged site. Keep live and controlled runs outside the worker pool.
import assert from 'node:assert/strict'
import { Outliers, REFRESH_MS, SEVERE_MS, verify } from './outliers.mjs'
import { frameTarget, require, measurements, runAll, sum, mean, fixed, differences } from './timing.mjs'
import { reference, trace, tickIndex, work } from './smoothness.mjs'

export const LAUNCH_DEADLINE_MS = 1600
export const HANDOFF_INTERVALS = 4

export function oneScreen(page) {
  return page.evaluate(async () => {
    const height = document.querySelector('.stations').clientHeight
    return (await import('./stations.js')).duration(height,height)
  })
}

export function completeLaunch(elapsed, expected) {
  // One refresh allows for clock alignment. Charge any extra time
  // to the independent responsiveness budget.
  assert(elapsed >= expected - REFRESH_MS, 'Incomplete launch (ms) '+[elapsed,expected])
}

export function deadline(label, elapsed, limit) {
  assert(Number.isFinite(elapsed) && elapsed>0, label+' elapsed '+elapsed)
  require(elapsed <= limit, label+' '+fixed(elapsed)+' ms exceeds '+limit+' ms')
  return fixed(elapsed)
}

export function p90(samples) {
  return samples.toSorted((a,b) => a-b)[Math.ceil(.9*samples.length)-1]
}

export function frameP90(label, gaps, limit) {
  checkScreenIntervals(label,gaps)
  assert(gaps.every(t => t>0), label+' invalid gaps '+gaps)
  const value = p90(gaps)
  frameTarget(value <= limit, label+' p90 '+fixed(value)+' ms exceeds '+limit+' ms')
  return fixed(value)
}

export function frameMean(label, gaps, limit) {
  const value = mean(gaps)
  frameTarget(value <= limit, label+' mean gap '+fixed(value)+' ms exceeds '+limit+' ms')
}

export function motionSamples(label, poses, available, minimum, native = false) {
  // Slow observations still need distinct poses at each available sample.
  assert(Number.isInteger(poses) && Math.max(2,Math.min(minimum,available)) <= poses && poses <= available,
    label+' missing motion '+[poses,available,minimum])
  if (!native) frameTarget(poses >= minimum, [label,'too few measured poses',poses,minimum])
}

function drawCount(label, draws, dropped, minimum) {
  assert(draws.length >= 2 && draws.length+dropped >= minimum,
    label+' incomplete draw evidence '+[draws.length,dropped])
  frameTarget(draws.length >= minimum,[label,'too few draws',draws.length,minimum])
}

export function wheelBudget(label, start, draws, end, observations, dropped = 0) {
  const times = [start,...draws,end]
  drawCount(label,draws,dropped,12)
  const gaps = differences(times).map(gap => gap / 1000)
  if (observations) {
    for (const [i,gap] of gaps.entries()) {
      observations.frame(label,gaps,i,60)
      observations.watch(label,(times[i]-start)/1000+gap/2,gap)
    }
  }
  return frameP90(label,gaps,35)
}

// Check the spanning frame and three more draws after each transition.
// Preserve draw indices: two marks may reveal the very same delayed frame.
function transitionGap(label, draws, mark, observations) {
  const first = draws.findIndex(t => t >= mark) - 1
  const stop = first + HANDOFF_INTERVALS
  assert(first >= 0 && stop < draws.length, label+' transition outside trace')
  const gaps = differences(draws).map(gap => gap/1000)
  for (let i=first; i<stop; i++) observations.frame(label,gaps,i,30)
  return fixed(Math.max(...gaps.slice(first,stop)))
}

function checkScreenIntervals(label, intervals) {
  assert(intervals.length && intervals.every(t => Number.isFinite(t) && t >= 0), label+' '+intervals)
  const peak = Math.max(...intervals)
  require(peak < SEVERE_MS, [label,'severe wall stall',peak])
}

function launchHitches(label, intervals, observations) {
  let elapsed = 0
  const late = []
  for (const gap of intervals) {
    if (gap >= 30) {
      late.push(elapsed+gap/2)
      observations.watch(label, late.at(-1), gap)
    }
    elapsed += gap
  }
  console.log(label,'peak gap',fixed(Math.max(...intervals)),'ms, at least 30 ms at',late.map(Math.round),'ms')
}

// Elapsed and on-CPU milliseconds between ticks of the same thread.
export function frameIntervals(events, kind, start, end) {
  const previous = new Map(), intervals = []
  const frames = events.filter(e => e.name === kind && start <= e.ts && e.ts <= end)
  for (const frame of frames.sort((a,b) => a.ts-b.ts)) {
    const thread = frame.pid+'/'+frame.tid
    const before = previous.get(thread)
    previous.set(thread,frame)
    if (!before) continue
    const cpu = frame.tts == null || before.tts == null ? null : (frame.tts-before.tts)/1000
    intervals.push([(before.ts-start)/1000,(frame.ts-before.ts)/1000,cpu])
  }
  return intervals
}

export function frameWork(label, times, count = times.length) {
  assert.equal(times.length,count,label+' incomplete work trace')
  assert(times.length && times.every(t => Number.isFinite(t) && t >= 0), label+' invalid CPU work '+times)
  const peak = Math.max(...times)
  require(peak<30,[label,'stalled thread',peak,times.indexOf(peak)])
}

// Use the same inclusive rendering events as the controlled compositor.
// Include the frame containing the input mark.
function rendering(events, start, end, label) {
  const ticks = events.filter(e => e.name === 'BeginMainThreadFrame').sort((a,b) => a.ts-b.ts)
  assert.equal(new Set(ticks.map(e => e.pid+'/'+e.tid)).size,1,'Ambiguous renderer clock')
  const {pid,tid} = ticks[0]
  const spans = ticks.map(() => []), times = ticks.map(t => t.ts)
  const tasks = events.filter(e => e.pid === pid && e.tid === tid && e.tdur > 0)
  for (const event of tasks) {
    const i = tickIndex(times,event.ts)
    if (i >= 0) spans[i].push([event.tts,event.tts+event.tdur])
  }
  const first = Math.max(0,tickIndex(times,start))
  const cpu = spans.slice(first,tickIndex(times,end)+1).map(work)
  if (label && Math.max(...cpu) >= 30) {
    const target = first+cpu.indexOf(Math.max(...cpu))
    console.log(label,'stalled renderer, longest inclusive tasks (CPU ms)',
      tasks.filter(e => tickIndex(times,e.ts) === target).map(e => [e.tdur/1000,e.name ?? 'unknown'])
        .sort((a,b) => b[0]-a[0]).slice(0,4))
  }
  return cpu
}

function reportFrames(label, events, start, end) {
  for (const kind of ['BeginMainThreadFrame','DrawFrame']) {
    const intervals = frameIntervals(events,kind,start,end)
    const peak = Math.max(...intervals.map(row => row[1]))
    for (const [at,gap,cpu] of intervals) {
      if (gap > 30 || gap === peak)
        console.log(label,kind,'at',fixed(at),'ms, wall',fixed(gap),'ms, thread CPU',
          cpu == null ? 'unavailable' : fixed(cpu)+' ms')
    }
  }
}

async function compositor(page, mode) {
  const capture = await trace(page)
  let events
  async function finish() {
    events = await capture.finish()
    const marks = Object.fromEntries(events.filter(e => e.name.startsWith('flight-')).map(e => [e.name,e.ts]))
    for (const [name,start] of Object.entries(marks)) {
      if (!name.endsWith('-start')) continue
      const prefix = name.slice(0,-6), end = marks[prefix+'-end']
      if (end != null) reportFrames(mode+' '+prefix.slice(7),events,start,end)
    }
    return marks
  }
  let result
  try {
    result = await page.evaluate(journey)
  } catch (error) {
    // Preserve the trace even if the trajectory assertion failed after the phase.
    try { await finish() } catch (cause) {
      throw new AggregateError([error,cause], 'Journey and compositor trace failed')
    }
    throw error
  }
  const marks = await finish()
  const {preview,poses,...phases} = result
  assert.deepEqual(Object.keys(poses).sort(),Object.keys(phases).sort(),mode+' missing position samples')
  for (const [phase,times] of Object.entries(phases)) {
    // The last travel callback records removal, so has no hull to sample.
    const available = times.length - (phase === 'travel' ? preview.length+1 : 0)
    motionSamples(mode+' '+phase,poses[phase],available,32,['launch','travel'].includes(phase))
  }
  const observations = new Outliers()
  const native = ['launch','wheel-open','wheel-close']
  if (phases.scenery) native.push('scenery')
  const bounds = phase => ['-start','-end'].map(s => marks['flight-'+phase+s])
  for (const phase of native) {
    const [start,end] = bounds(phase)
    const label = mode+' '+phase
    const cpu = rendering(events,start,end,label)
    console.log(label,'render CPU peak',fixed(Math.max(...cpu)),'ms')
    frameWork(label+' renderer',cpu)
    frameWork(label+' compositor',frameIntervals(events,'DrawFrame',start,end).map(row => row[2]))
  }
  const losses = (a,b) => events.filter(e => e.name === 'DroppedFrame' && a<=e.ts && e.ts<=b).length
  for (const phase of Object.keys(phases)) {
    const [a,b] = bounds(phase)
    const draws = events.filter(e => e.name === 'DrawFrame' && a<=e.ts && e.ts<=b)
      .map(e => e.ts).sort((x,y) => x-y)
    const gaps = differences(draws).map(t => t/1000)
    const dropped = losses(a,b)
    drawCount(mode+' '+phase,draws,dropped,25)
    const whole = [(draws[0]-a)/1000,...gaps,(b-draws.at(-1))/1000]
    checkScreenIntervals(mode+' '+phase+' draw',whole)
    if (phase === 'launch') {
      deadline(mode+' launch elapsed',sum(whole),LAUNCH_DEADLINE_MS)
      launchHitches(mode+' draw',whole,observations)
      completeLaunch((b-a)/1000,await oneScreen(page))
    }
    if (phase === 'travel') deadline(mode+' selector elapsed',sum(whole),3000)
    console.log(mode,phase,'draw p90',frameP90(mode+' '+phase+' draw',gaps,35),'ms dropped',dropped)
    if (phase === 'travel') {
      // Separate the native zooms from the preview's scripted scroll.
      for (const direction of ['open','close']) {
        const [start,end] = bounds('wheel-'+direction)
        assert(a<=start && start<end && end<=b)
        const inside = draws.filter(t => start<t && t<end)
        const label = mode+' wheel '+direction
        console.log(label,'draw p90',wheelBudget(label,start,inside,end,observations,losses(start,end)),'ms')
      }
    }
    if (phase === 'launch') {
      let previous = a
      for (const event of ['departure','reading','controls','selector']) {
        const mark = marks['flight-'+event]
        assert(previous < mark && mark < b, mode+' out of order '+event+' (µs) '+JSON.stringify({previous, mark, end:b}))
        // Availability and ink can share the reveal mark.
        if (event !== 'controls') previous = mark
        console.log(mode,event,'peak draw gap',transitionGap('transition',draws,mark,observations),'ms')
      }
    }
  }
  callbackBudget(mode,'preview',preview)
  for (const phase of ['lift','scenery','parallax']) assert.equal(phase in phases,mode==='mondrian')
  for (const [phase,samples] of Object.entries(phases)) callbackBudget(mode,phase,samples)
  return observations
}

function callbackBudget(mode, phase, samples) {
  const label = mode+' '+phase+' callback'
  assert(samples.length && samples.every(t => Number.isFinite(t) && t>0), label+' '+samples)
  if (['launch','travel','scenery'].includes(phase))
    console.log(label,'diagnostic p90',fixed(p90(samples)),'ms, peak',fixed(Math.max(...samples)),'ms')
  else console.log(label,'p90',frameP90(label,samples,35),'ms')
}

const journey = async ()=>{
  const find=s=>document.querySelector(s)
  const panel=find('.stations'), root=find('#frontier'),mode=find('.mondrian')?'mondrian':'bifrost'
  const next=()=>new Promise(done=>requestAnimationFrame(()=>done(performance.now())))
  await next()
  await next()
  const probe=journeyProbe()
  const stages=[...root.querySelectorAll('[data-stage]')]
  const first=stages[0].querySelector('.landing'), dock=find('.findDock'), title=find('.launchTitle')
  const pad=first.getBoundingClientRect().bottom, stop=panel.getBoundingClientRect().bottom
  const destination=stages.at(-1).dataset.stage
  const preview=[], poses={}
  async function sample(button,phase){
    const choosing=phase==='travel'
    let picked=false,confirmed=false
    let departing=true, selector=false, reading=false, controls=false
    const positions=new Set(), times=[], ramp=[]
    const start=root.scrollTop
    const star=find('.present .meteor'), band=find('.present .skyBand')
    const step=phase==='parallax'?panel.clientHeight/96:0
    let then=await next()
    performance.mark('flight-'+phase+'-start')
    if(choosing)performance.mark('flight-wheel-open-start')
    if(button)button.click()
    do {
      if(phase==='lift')root.scrollTop=start-panel.clientHeight*(times.length+1)/96
      if(step)root.scrollTop-=step
      const now=await next()
      if(picked&&!confirmed)preview.push(now-then)
      times.push(now-then)
      then=now
      probe.requireStream()
      if(phase==='launch'){
        // The reading moves on a native transform. Native scroll
        // takes over at the landing, with the same displacement.
        ramp.push(first.getBoundingClientRect().bottom-pad)
        // Observe the changes themselves. Their time depends on
        // the real scroll geometry and the frames the browser ran.
        if(departing&&getComputedStyle(title).visibility==='hidden'){
          departing=false
          performance.mark('flight-departure')
        }
        if(!selector){
          const ink=+getComputedStyle(find('.position')).opacity
          if(ink!==+getComputedStyle(find('.findSearch')).opacity)
            throw Error('Layers and Search revealed separately')
          if(ink>0){
            selector=true
            performance.mark('flight-selector')
          }
        }
        if(!reading&&+getComputedStyle(first.querySelector('.arrival')).opacity>0){
          reading=true
          performance.mark('flight-reading')
        }
        if(!controls&&!dock.inert){
          controls=true
          performance.mark('flight-controls')
        }
      }
      if(choosing){
        const hull=find('.wheelCraft')
        if(!hull){
          performance.mark('flight-wheel-close-end')
          break
        }
        if(!picked||confirmed)positions.add(hull.getScreenCTM().a)
        if(!confirmed&&root.scrollTop!==start)throw Error('A preview moved the reading')
        if(!panel.classList.contains('moving')){
          const menu=find('#destinations')
          if(!picked){
            performance.mark('flight-wheel-open-end')
            menu.querySelector('[data-stop="'+destination+'"]').click()
            picked=true
          }else if(!menu.classList.contains('turning')){
            if(menu.querySelector('[aria-selected=true]').dataset.stop!==destination)
              throw Error('The preview missed the last stop')
            confirmed=true
            performance.mark('flight-wheel-close-start')
            find('.wheelConfirm').click()
          }
        }
      }else if(phase==='launch')positions.add(ramp.at(-1))
      else positions.add(button||phase==='lift'?root.scrollTop:step?band.getBoundingClientRect().y:star.getBoundingClientRect().x)
    } while(choosing?times.length<240:button?panel.classList.contains('moving'):times.length<48)
    if(choosing&&(!confirmed||find('.stopWheel')))
      throw Error('The selector did not settle')
    performance.mark('flight-'+phase+'-end')
    if(ramp.length){
      // Compare distance with elapsed time, independently of refresh rate.
      const total=times.reduce((a,b)=>a+b), distance=ramp.at(-1)
      if(Math.abs(pad+distance-stop)>2 || Math.abs(start-root.scrollTop-distance)>2)
        throw Error('The reading did not hand off to native scroll at the first landing')
      let elapsed=0, takeoff=false, approach=false
      for(const [i,ms] of times.entries()){
        const t=(elapsed+=ms)/total, p=ramp[i]/distance
        if(t>.10 && t<.21 && p<t*.72)takeoff=true
        if(t>.79 && t<.90 && 1-p<(1-t)*.72)approach=true
      }
      if(!takeoff || !approach)
        throw Error('Abrupt departure or arrival '+JSON.stringify({total,distance,takeoff,approach,times,ramp}))
    }
    poses[phase]=positions.size
    return times
  }
  const launch=await sample(find('.begin'),'launch')
  const lift=find('.cab')?await sample(null,'lift'):null
  if(dock.inert||!find('.position').checkVisibility({visibilityProperty:true,opacityProperty:true}))
    throw Error('Failed to reach the first stop')
  const travel=await sample(find('.position'),'travel')
  if(destination!==find('#destinations [aria-current=true]').dataset.stop)
    throw Error('Did not reach the last stop')
  if(!find('.scenery'))return {launch,travel,preview,poses}
  const scenery=await sample(null,'scenery')
  return {launch,lift,travel,preview,poses,scenery,parallax:await sample(null,'parallax')}
}

const frames = async pan=>{
  const frame=()=>new Promise(r=>requestAnimationFrame(()=>r(performance.now())))
  const canvas=document.querySelector('#canvas'), plane=document.querySelector('#plane')
  const positions=new Set(), times=[], work=[], viewNames=new Set()
  const views=['#toGemini','#toOperations','#toOrion']
  let start=await frame()
  for(let i=0;i<48;i++){
    if(pan){
      canvas.dispatchEvent(new PointerEvent('pointermove',{pointerId:1,buttons:1,
        clientX:350+Math.sin(i/8)*100,clientY:375+Math.sin(i/5)*100}))
      positions.add(plane.style.transform)
    } else {
      const view=document.querySelector(views[i%views.length])
      view.click()
      if(view.getAttribute('aria-current')!=='true')throw Error('Inactive view '+view.id)
      viewNames.add(view.id)
    }
    work.push(performance.now()-start)
    const end=await frame()
    times.push(end-start)
    start=end
  }
  if(pan ? positions.size<40 : viewNames.size!==3) throw Error('No camera or view changes')
  return [times,work]
}

async function checkBudget(browser, url) {
  const {JOURNEY} = await import('./journey.mjs')
  const errors = []
  let page
  for (const [name,path,ready] of [['Atlas','#atlas','#vertices .chosen'],
    ['Gemini','#gemini=1','#gemini .cSection'],['Orion','#orion=functor','#nodes .node']]) {
    page = await browser.newPage({viewport:{width:1280,height:800}})
    page.on('pageerror', error => errors.push(error))
    await page.addInitScript(() => {
      window.painted = new Promise(done => addEventListener('load', () =>
        requestAnimationFrame(() => requestAnimationFrame(() => done(performance.now())))))
    })
    await page.goto(url+path)
    const load = await page.evaluate('window.painted')
    assert(await page.locator(ready).first().isVisible(),name)
    console.log(name,'navigation through paint',deadline(name,load,1500),'ms')
    if (name !== 'Orion') await page.close()
  }
  await page.click('#layerPicker [data-layer=proposed]')
  await page.click('#in')
  await page.mouse.move(350,375)
  await page.mouse.down()
  for (const [label,pan,limit] of [['pan',true,35],['switch',false,50]]) {
    const [times,handlers] = await page.evaluate(frames,pan)
    if (pan) await page.mouse.up()
    const slow = times.indexOf(Math.max(...times))
    console.log(label,'peak frame',fixed(times[slow]),'ms, handler in that frame',
      fixed(handlers[slow]),'ms, handler p90',fixed(p90(handlers)),'ms')
    console.log(label,'frame p90',frameP90(label,times,limit),'ms')
  }
  await page.close()
  for (const mode of ['mondrian','bifrost']) {
    await verify(mode+' journey', async () => {
      const page = await browser.newPage({viewport:{width:1280,height:820},reducedMotion:'no-preference'})
      try {
        page.on('pageerror', error => errors.push(error))
        await page.goto(url+'#frontier='+mode)
        await page.locator('.begin').waitFor()
        await page.evaluate(JOURNEY)
        return await compositor(page,mode)
      } finally {
        await page.close()
      }
    })
  }
  assert.deepEqual(errors,[])
}

function checkRenderAccounting() {
  // Include nested work once and retain the first and last rendering tasks.
  const tick = (ts,name='BeginMainThreadFrame',tdur=0) => ({ts,tts:ts,tdur,name,pid:1,tid:2})
  const events = [tick(0),tick(1,'FireAnimationFrame',30000),tick(12,'Layout',700),
    tick(50000),tick(51000,'Paint',60000)]
  assert.deepEqual(rendering(events,10,52000),[30,60])
}

if (import.meta.main) {
  const {launch,withSite} = await import('./driver.mjs')
  await withSite(origin => runAll(['desktop','phone'], async group => {
    if (group === 'phone') return reference(origin)
    checkRenderAccounting()
    const browser = await launch('chromium')
    try {
      console.log('Chromium budget',browser.version(),'pid='+process.pid)
      await measurements(() => checkBudget(browser,origin))
    } finally {
      await browser.close()
    }
  }))
  console.log('Budget finished chromium motion')
}
