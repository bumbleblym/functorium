// Mobile WebKit at native device density. Keep cold and warm visits separate.
import assert from 'node:assert/strict'
import { availableParallelism, arch } from 'node:os'
import { mkdtempDisposableSync, readFileSync } from 'node:fs'
import { Outliers, REFRESH_MS, recurring, any, verify } from './outliers.mjs'
import { measurements, frameTarget, runAll, fixed, sum, mean, accumulated } from './timing.mjs'
import { HANDOFF_INTERVALS, LAUNCH_DEADLINE_MS, completeLaunch, deadline,
  frameMean, frameP90, frameWork, motionSamples, oneScreen, p90 } from './performance.mjs'
import { accounting, costs, measure, nativeCosts, pageThread } from './webprocess.mjs'
import { Display, controls as displayControls } from './display.mjs'

// Decode only after the last frame. Keep coincident clock observations in order.
const PATH = `({zoom,initial,frames})=>{
  const origin=new DOMMatrixReadOnly(initial)
  const point=m=>[Math.hypot(m.a,m.b),m.e,m.f]
  const path=[point(origin)]
  let motion=null, firstChange=null, previous=0
  for(let i=0;i<frames.length;i++){
    const [elapsed,transform]=frames[i], m=new DOMMatrixReadOnly(transform)
    const p=point(m)
    if(elapsed!==previous)path.push(p)
    previous=elapsed
    if(zoom){
      if(Math.abs(p[0]-path[0][0])>.0001)firstChange??=i+1
      if(Math.hypot(m.e-origin.e,m.f-origin.f)>.5)motion??=elapsed
    }else if(Math.abs(m.a-origin.a)>.000001){
      firstChange??=i+1
      motion??=elapsed
    }
  }
  return {motion,firstChange,path}
}`

export const TRACE = `async selector=>{
  const q=s=>document.querySelector(s), panel=q('.stations'), menu=q('#destinations')
  let tick
  const frame=()=>new Promise(resolve=>requestAnimationFrame(t=>{tick=t;resolve(performance.now())}))
  const turning=()=>menu.classList.contains('turning')
  const moving=()=>panel.classList.contains('moving')
  const subject=q(selector==='.begin'?'.launchScene':
    selector?.startsWith('#destinations')?'.wheelSky svg':'.wheelVessel')
  const button=selector && q(selector)
  const zoom=selector && subject.matches('.wheelVessel')
  const dock=selector==='.begin' && q('.findDock'), phases={}
  // Computed styles are live. Reuse the handle, reading the transform
  // at every refresh without forcing any additional geometry reads.
  let style
  const pose=()=>(style??=(zoom||dock?getComputedStyle(subject):subject.style)).transform
  const departure=dock && getComputedStyle(button)
  const arrival=dock && getComputedStyle(q('.findingStream .landing .arrival'))
  const frames=[], camera=dock && pose()
  const start=await frame(), epoch=Date.now(), firstTick=tick
  // Opening writes the camera's current pose before playback. Returning
  // starts at the selected close-up. Neither needs a synchronous reflow.
  const from=zoom && subject.style.transform
  if(selector)button.click()
  const initial=selector==='.position'?subject.style.transform:from
  if(zoom && !initial)throw Error('Missing initial transform: '+selector)
  const handler=performance.now()-start
  if(selector && !moving() && !turning())throw Error('No motion for '+selector)
  let previous=start, advances=0
  do{
    const now=await frame()
    if(now!==previous)advances++
    previous=now
    if(now-start>4000)throw Error('Did not settle: '+selector)
    if(dock){
      if(phases.departed===undefined && departure.visibility==='hidden')phases.departed=now-start
      if(panel.classList.contains('flying'))phases.flights??=now-start
      if(phases.reading===undefined && +arrival.opacity>0)
        phases.reading=Math.max(0,advances-1)
      if(!dock.inert)phases.controls??=now-start
    }
    frames.push([now-start,pose(),tick])
  }while(selector?moving()||turning():advances<24)
  let end, callbacks=frames.length
  do{end=await frame();callbacks++}while(end===previous)
  // Project one raw trace after handoff. Two callbacks at the same
  // timestamp still reach PATH but only one earns a gap and a pose.
  const gaps=[], ticks=[firstTick], poses=new Set()
  let last=0
  for(const [elapsed,transform,stamp] of frames){
    if(elapsed===last)continue
    gaps.push(elapsed-last)
    ticks.push(stamp)
    poses.add(transform)
    last=elapsed
  }
  gaps.push(end-previous)
  ticks.push(tick)
  const result=zoom||dock?(${PATH})({zoom,initial:camera||initial,frames}):
    {motion:null,firstChange:null,path:null}
  return {start:epoch,gaps,handler,...result,phases,ticks,
          poses:poses.size,coincident:callbacks-gaps.length}
}`

const READING_POSE = `  const pose=()=>({
    hull:q('.cab,.ship').getScreenCTM().e,
    planet:q('.planet').getScreenCTM().e,
    camera:new DOMMatrixReadOnly(getComputedStyle(q('.launchScene')).transform).a,
    landing:q('.landing').getBoundingClientRect().bottom,
    sky:q('.starlight').getBoundingClientRect().top
  })
  const capture=()=>({...pose(), ink:+getComputedStyle(q('.arrival')).opacity})
`

const INDEPENDENT = `async ()=>{
  const q=s=>document.querySelector(s), native=window.requestAnimationFrame
  const frame=()=>new Promise(resolve=>native.call(window,resolve))
  ${READING_POSE}
  await frame()
  const poses=[pose()], reveal=[]
  window.requestAnimationFrame=()=>0
  try{
    q('.begin').click()
    const start=await frame()
    let now=start
    while(now-start<550){
      now=await frame()
      poses.push(pose())
    }
    while(q('.stations').classList.contains('moving')){
      if((await frame())-start>3000)throw Error('Launch requires application callbacks')
      const p=capture()
      if(p.ink>0 && p.ink<1)reveal.push(p)
    }
  }finally{
    window.requestAnimationFrame=native
  }
  return {poses,reveal}
}`

const RETURN = `async ()=>{
  const q=s=>document.querySelector(s), root=q('#frontier')
  const frame=()=>new Promise(requestAnimationFrame)
  const base=root.scrollHeight-root.clientHeight, h=q('.stations').clientHeight
  root.scrollTop=base-h
  await frame()
  const block=e=>e.stopImmediatePropagation()
  root.addEventListener('scroll',block,true)
  const poses=[]
  try{
    for(let i=18;i>=0;i--){
      root.scrollTop=base-h*i/20
      await frame()
      poses.push({
        x:q('.ship,.cab').getScreenCTM().e,
        ground:q('.planet').getScreenCTM().e,
        sky:q('.starlight').getBoundingClientRect().top,
        reading:q('.landing').getBoundingClientRect().bottom,
        ink:+getComputedStyle(q('.arrival')).opacity
      })
    }
  }finally{root.removeEventListener('scroll',block,true)}
  return poses
}`

const PRESS = `async ()=>{
  const picker=document.querySelector('.position')
  const {x,y,width,height}=picker.getBoundingClientRect()
  const fire=type=>picker.dispatchEvent(new PointerEvent(type,{
    pointerType:'touch',pointerId:1,isPrimary:true,button:0,bubbles:true,
    clientX:x+width/2,clientY:y+height/2
  }))
  const opacity=()=>+getComputedStyle(picker,'::after').opacity
  const frame=()=>new Promise(r=>requestAnimationFrame(()=>r(performance.now())))
  const before=opacity()
  const start=await frame()
  fire('pointerdown')
  const down=opacity(), response=performance.now()-start
  const callback=(await frame())-start
  const held=opacity()
  fire('pointercancel')
  return {response,callback,opacity:[before,down,held,opacity()],open:picker.getAttribute('aria-expanded')}
}`

const REVEAL = `()=>{
  const q=s=>document.querySelector(s)
  ${READING_POSE}
  const flight=document.getAnimations().filter(a=>a.id==='departure')
  const start=flight.map(a=>a.currentTime)
  const arrival=q('.arrival'), old=arrival.style.cssText
  const normal=[], hidden=[]
  try {
    for(let t=0;t<flight[0].effect.getTiming().duration;t+=1000/60){
      flight.forEach(a=>a.currentTime=t)
      const p=capture()
      if(p.ink<=0 || p.ink>=1)continue
      normal.push(p)
      arrival.style.setProperty('opacity', '0', 'important')
      hidden.push(capture())
      arrival.style.cssText=old
    }
  } finally {
    arrival.style.cssText=old
    flight.forEach((a,i)=>a.currentTime=start[i])
  }
  return [normal,hidden]
}`

const COINCIDENCE = `async gaps=>{
  const request=window.requestAnimationFrame
  const now=performance.now
  let tick=0, timeline=0
  window.requestAnimationFrame=f=>{tick+=gaps.shift()??16;f(timeline+=17)}
  performance.now=()=>tick
  try{return await (${TRACE})(null)}
  finally{window.requestAnimationFrame=request;performance.now=now}
}`

const inject = `async selector=>{
  const begin=performance.now()
  let fired=false
  function stall(){
    const ready=selector==='.begin'?+getComputedStyle(document.querySelector('.arrival')).opacity>0:
      performance.now()-begin>190
    if(!ready)return requestAnimationFrame(stall)
    const until=performance.now()+60
    while(performance.now()<until){}
    fired=true
  }
  requestAnimationFrame(stall)
  const trace=await (${TRACE})(selector)
  if(!fired)throw Error('Control missed the moving frame')
  return trace
}`

const STALL = `() => document.querySelector('.position').addEventListener('click', ()=>{
  const until=performance.now()+225
  while(performance.now()<until){}
}, {capture:true, once:true})`

// Browser scripts are self-contained. Insert only JSON-encoded test inputs.
function evaluate(page, script, arg) {
  return page.evaluate('('+script+')('+(arg === undefined ? '' : JSON.stringify(arg))+')')
}
export const capture = (page, selector) => evaluate(page,TRACE,selector)

function independent(poses) {
  for (const p of poses) assert(Math.abs(p.hull-p.planet)<1,'separated from pad '+JSON.stringify(p))
  let moving = 0
  for (let i=1;i<poses.length;i++) {
    const a = poses[i-1], b = poses[i]
    if (b.camera>a.camera && b.landing>a.landing && b.sky>a.sky && b.hull<a.hull && b.planet<a.planet)
      moving++
  }
  assert(moving>=4,'launch waits for application frame callbacks '+moving)
}

function reading(reveal, controlled = false) {
  // Real callbacks can skip part of the fade. Still require joint movement
  // with the application's animation callbacks suspended.
  if (!controlled)
    measurements(() => frameTarget(reveal.length>=4,['sparse live reading reveal',reveal.length]))
  assert(reveal.length >= (controlled ? 4 : 2), 'missing reading transition '+JSON.stringify(reveal))
  for (let i=1; i<reveal.length; i++) {
    const a = reveal[i-1], b = reveal[i]
    assert(b.ink>a.ink && b.landing>a.landing, 'stalled text '+JSON.stringify([a,b]))
    assert(b.planet<a.planet && b.hull<a.hull, 'stalled pan '+JSON.stringify([a,b]))
  }
}

function returning(poses) {
  assert(poses.length === 19 && poses[0].ink>.7 && poses.at(-1).ink === 0, JSON.stringify(poses))
  for (let i=1;i<poses.length;i++) {
    const a = poses[i-1], b = poses[i]
    assert(a.x<b.x && a.ground<b.ground,'stalled camera '+i)
    assert(a.sky>b.sky && a.reading>b.reading,'stalled reading '+i)
    if (a.ink>0) assert(0<a.ink-b.ink && a.ink-b.ink<.29,'reading jump '+i)
  }
}

function feedback(data, observations) {
  assert.deepEqual(data.opacity,[0,1,1,0])
  assert.equal(data.open,'false')
  assert(data.response <= data.callback && data.callback > 0)
  observations.once('press','response',data.response,16,0)
  observations.once('press','callback',data.callback,50,0)
  observations.watch('press',data.callback/2,data.callback,45,45)
}

function wall(label, gaps, observations, display = true) {
  const action = display ? label+' display' : label
  const opening = label === 'open' || label === 'reopen'
  const zoom = opening || label === 'confirm' || label === 'cancel'
  let elapsed = 0
  for (const [i,gap] of gaps.entries()) {
    observations.frame(action,gaps,i,80)
    if (opening && i === 0) observations.frame(action,gaps,i,55,'tap to first buffer')
    // Classify endpoints on the delivery clock, independently of callback lag.
    const cruising = zoom && i >= 2 && i < gaps.length-2
    const midpoint = elapsed+gap/2
    if (cruising) observations.frame(action,gaps,i,59,'moving gap')
    observations.watch(action,midpoint,gap,45,cruising ? 30 : 45)
    if (zoom && i) observations.watch(action+' consecutive gaps',elapsed,Math.min(gaps[i-1],gap))
    if ((cruising && gaps[i-1]<30 && gap>=30) || gap >= (cruising ? 45 : 60))
      observations.warn(action,midpoint)
    elapsed += gap
  }
}

export function budget(label, data, observations = new Outliers(true)) {
  const callbacks = data.gaps
  assert(callbacks.length && callbacks.every(g => Number.isFinite(g) && g>0),label+' bad callback trace')
  frameWork(label,data.cpu,callbacks.length)
  const delivered = data.display
  assert(delivered?.length >= 3,label+' missing display trace')
  const elapsed = sum(delivered)
  assert(Math.abs(elapsed-sum(callbacks))<.001,label+' partial display trace')
  wall(label,delivered,observations)
  // A buffer submitted before the handler returned cannot establish the tap response.
  if (['open','reopen'].includes(label) && delivered[0] < data.handler) {
    const times = accumulated(delivered.slice(0,-1))
    const index = times.findIndex(t => t>=data.handler)
    assert(index >= 0,label+' no post-handler submission')
    observations.once(label+' display','tap to first post-handler buffer',times[index],55,index)
  }
  const available = callbacks.length-1
  if (label === 'pick') {
    // Preview scrolling is driven by JS.
    wall(label,callbacks,observations,false)
    motionSamples(label,data.poses,available,3)
    frameTarget(callbacks.length>=4,[label,'too few measured frames',callbacks.length])
    frameMean(label,callbacks,50)
    deadline(label+' elapsed',elapsed,600)
    return
  }
  const launch = label === 'launch'
  motionSamples(label,data.poses,available,launch ? 24 : 8,true)
  assert(data.motion>0 && data.firstChange,label+' stationary craft '+JSON.stringify(data))
  const frames = launch ? Math.ceil(elapsed/(2*REFRESH_MS)) : 12
  frameTarget(delivered.length-1>=frames,[label,'too few submitted frames',delivered.length-1,frames])
  if (launch) {
    completeLaunch(elapsed,data.oneScreen)
    const crossing = data.phases.reading
    assert(Number.isInteger(crossing) && crossing>=0 && crossing<available,'missing reading crossing')
    const at = sum(callbacks.slice(0,crossing+1))
    const index = accumulated(delivered).findIndex(t => t>=at)
    assert(index>=0 && index+HANDOFF_INTERVALS<=delivered.length,'incomplete reading crossing')
    for (let i=index; i<index+HANDOFF_INTERVALS; i++)
      observations.frame(label+' display',delivered,i,75,'reading reveal')
  } else frameMean(label+' display',delivered,35)
  deadline(label+' elapsed',elapsed,launch ? LAUNCH_DEADLINE_MS : 900)
}

export async function trip(sample, cold) {
  await sample('idle',null)
  const actions = {
    launch: await sample('launch','.begin'),
    open: await sample('open','.position'),
    pick: await sample('pick','#destinations [data-stop="2"]'),
    confirm: await sample('confirm','.wheelConfirm'),
  }
  if (!cold) {
    actions.reopen = await sample('reopen','.position')
    actions.cancel = await sample('cancel','.wheelCancel')
  }
  return actions
}

async function checkTrip(sample, cold, observations) {
  const actions = await trip(sample,cold)
  // Pool only the two directions of one warm visit.
  const directions = cold ? {} : {
    ascent: [actions.launch],
    opening: [actions.open,actions.reopen],
    closing: [actions.confirm,actions.cancel],
  }
  await runAll([...Object.keys(actions),...Object.keys(directions)], name => {
    if (name in actions) budget(name,actions[name],observations)
    else frameP90(name+' display',directions[name].flatMap(t => t.display),50)
  })
}

async function runVisits(screen, check) {
  const journeys = ['mondrian','bifrost']
  const cold = journeys.map(mode => [['cold',mode]])
  const warm = ['keyframes','warm'].flatMap(stage => journeys.map(mode => [stage,mode]))

  async function fresh(visit) {
    // A context alone shares GPU resources. Start a new browser with
    // private disk caches and fixed software raster concurrency, leaving
    // all LLVM shader optimisation and compilation inside the interval.
    using mesa = mkdtempDisposableSync('/dev/shm/mesa-')
    using xdg = mkdtempDisposableSync('/dev/shm/xdg-')
    return await screen.launch({...process.env,
      MESA_SHADER_CACHE_DIR:mesa.path, XDG_CACHE_HOME:xdg.path,
      WEBKIT_LAYERS_TILE_SIZE:'768x768', GALLIVM_PERF:'', LP_NUM_THREADS:'4',
      WEBKIT_SKIA_CPU_PAINTING_THREADS:'4'}, visit)
  }
  await runAll([...cold,warm], visits => fresh(browser => runAll(visits,async ([stage,mode]) => {
    if (stage === 'keyframes') return check(browser,stage,mode)
    const previous = {}, repeated = {}
    const confirm = (scale=3) => {
      const repeat = other => check(other,stage,mode,true,scale)
      return stage === 'cold' ? fresh(repeat) : repeat(browser)
    }
    await verify(stage+' '+mode,async () => {
      const obs = Object.keys(previous).length ? await confirm() : await check(browser,stage,mode)
      // Keep both original midpoints as independent anchors.
      for (const [first,second] of [[previous,obs.confirmations],[obs.confirmations,previous]]) {
        for (const [action,times] of Object.entries(recurring(first,second))) {
          if (times.length) (repeated[action] ??= []).push(...times)
        }
      }
      for (const action of obs.measured) (previous[action] ??= []).push(...(obs.confirmations[action] ?? []))
      return obs
    })
    if (any(repeated)) {
      // A 1x comparison cannot suppress an existing 3x warning.
      const probe = await confirm(1)
      assert.deepEqual(probe.measured,new Set(Object.keys(previous)))
      const common = recurring(repeated,probe.confirmations)
      console.log(stage,mode,'3x repeats',repeated,'also at 1x',common)
      frameTarget(!any(common),[stage,mode,'cross-density stall',common])
    }
  })))
}

async function checkClocks() {
  await displayControls()
  assert.deepEqual(accounting('23 (web ) page) S '+'0 '.repeat(10)+'12 8 2 3',
    'cpu 10 20 30 40 50 60 70 4 16 17',250),[80,16])
  assert.deepEqual(costs([[0,0,0],[10,4,2],[70,64,2],[90,64,6]],5,[5,60,10]),[[2,1],[60,0],[0,2]])
  // Charge a delayed buffer from its actual submission boundaries,
  // even when those fall between callbacks.
  assert.deepEqual(nativeCosts({start:0,gaps:[10,30],display:[5,35]},
    [[0,0,0],[10,4,2],[40,10,4]],[[0,0,0],[40,80,0]]),[[[2,1],[10,0]],[[8,3],[70,0]]])
}

async function keyframes(page, url, mode) {
  const { wheelClock } = await import('./journey.mjs')
  const { decode } = await import('./pixels.mjs')
  const errors = []
  page.on('pageerror', e => errors.push(e))
  await page.clock.install()
  await page.goto(url+'#frontier='+mode)
  await page.locator('.begin').waitFor()
  await page.evaluate('document.fonts.ready')
  await page.clock.pauseAt(await page.evaluate('Date.now()+2000'))
  const step = await wheelClock(page)
  async function poses(selector, deltas) {
    await page.locator(selector).evaluate(b => b.click())
    if (selector === '.begin') {
      const [normal,hidden] = await evaluate(page,REVEAL)
      reading(normal,true)
      assert.throws(() => reading(hidden,true),/stalled text/)
    }
    let previous
    for (const elapsed of deltas) {
      await step(elapsed)
      const {data} = decode(await page.screenshot({scale:'css'}))
      // Ignore alpha-only changes, as on a fully composited RGB screen.
      for (let i=3; i<data.length; i+=4) data[i] = 255
      if (previous) assert(!previous.equals(data),'WebKit repeated the same painted pose')
      previous = data
    }
  }
  await poses('.begin',[720,320,400])
  await poses('.position',[16,195,450])
  await poses('#destinations [data-stop="2"]',[100,180])
  await poses('.wheelConfirm',[120,400])
  assert.equal(await page.locator('#destinations [aria-current=true]').getAttribute('data-stop'),'2')
  assert.deepEqual(errors,[])
  console.log('WebKit painted launch, wheel, selection and return',mode)
}

async function clockControl(page) {
  // Translation alone cannot establish zoom. A scale change can share
  // the very same timestamp without earning a new pose.
  const decode = changed => evaluate(page,PATH,{zoom:true,initial:'scale(1)',
    frames:[[17,'translateX(2px)'],[17,changed],[36,'translateX(3px)']]})
  const moved = await decode('scale(2)')
  assert.deepEqual([moved.motion,moved.firstChange,moved.path.length],[17,2,3])
  assert.equal((await decode('translateX(2px)')).firstChange,null)
  const replay = [33,21,18,0,16,16,16,201,0,...Array(20).fill(16)]
  const result = await evaluate(page,COINCIDENCE,[0,...replay])
  assert.equal(result.coincident,2)
  assert.deepEqual(result.gaps,replay.filter(Boolean).slice(0,25))
  assert.equal(result.ticks.length,26)
  assert.equal(result.ticks[4]-result.ticks[3],34)
  assert.equal(result.ticks[7]-result.ticks[6],17)
  assert.throws(() => wall('pick',result.gaps,new Outliers(true),false),/worst gap/)
}

async function liveControls(page, thread) {
  // Charge a blocked click before its first callback, and a single
  // blocked refresh during both the reading reveal and the zoom.
  await evaluate(page,STALL)
  const slow = await measure(thread, () => capture(page,'.position'))
  assert(slow.gaps[0]>=225 && slow.handler>=225,'Control missed the blocked click')
  assert.throws(() => frameWork('open',slow.cpu,slow.gaps.length),/stalled thread/)
  await page.reload()
  await page.locator('.begin').waitFor()
  await page.evaluate('document.fonts.ready')
  const flight = await evaluate(page,INDEPENDENT)
  independent(flight.poses)
  reading(flight.reveal)
  returning(await evaluate(page,RETURN))
  await clockControl(page)
  for (const [action,selector] of [['launch','.begin'],['open','.position']]) {
    const blocked = await measure(thread,() => evaluate(page,inject,selector))
    assert(Math.max(...blocked.gaps)>=60,'Control missed the moving frame')
    assert.throws(() => frameWork(action,blocked.cpu,blocked.gaps.length),/stalled thread/)
  }
}

function motionReport(data) {
  // Keep both callback wall time and rAF timestamps for each highlighted
  // interval. Neither stands in for the native buffer delivery clock.
  const {gaps,ticks,path} = data
  assert(ticks.length === gaps.length+1 && path.length === gaps.length,'Incomplete motion trace')
  const lines = []
  for (const [i,gap] of gaps.entries()) {
    if (i>=3 && Math.max(gap,gaps[i-1])<30) continue
    const p = path[i+1]
    const point = p ? p[0].toFixed(5)+'@('+p[1].toFixed(2)+','+p[2].toFixed(2)+')' : 'handoff'
    lines.push([i,fixed(gap)+'/'+fixed(ticks[i+1]-ticks[i]),point,
      fixed(data.cpu[i])+'/'+fixed(data.wait[i])+'/~'+Math.round(data.work[i])].join(' '))
  }
  return lines.join(' | ')
}

async function visit(page, url, mode, stage, repeat, scale, screen) {
  const cold = stage === 'cold'
  if (repeat) stage = (scale === 3 ? 'replay ' : 'density check ')+stage
  const errors = []
  page.on('pageerror',e => errors.push(e))
  await page.goto(url+'#frontier='+mode)
  await page.locator('.begin').waitFor()
  await page.evaluate('document.fonts.ready')
  assert.equal(await page.evaluate('devicePixelRatio'),scale)
  console.log('WebKit',stage,mode,page.viewportSize(),'DPR',scale)
  const expected = await oneScreen(page)
  const thread = pageThread()

  async function sample(name, selector) {
    const label = [stage,mode,name].join(' ')
    const trace = await measure(thread, () => capture(page,selector),
      {delivery:name === 'idle' ? undefined : row => screen.report(label,row)})
    if (name !== 'idle') {
      const buffers = trace.display
      for (const i of new Set([0,buffers.indexOf(Math.max(...buffers))])) {
        const [[cpu,wait],[work,steal]] = trace.nativeCosts[i]
        console.log(label,'WPE interval',i,fixed(buffers[i])+'ms, page CPU',fixed(cpu)+'ms, runnable wait',
          fixed(wait)+'ms, whole web process ~'+Math.round(work)+' CPU ms, machine steal ~'+Math.round(steal)+' CPU ms')
      }
    }
    const {gaps,cpu,wait} = trace
    const peak = gaps.indexOf(Math.max(...gaps))
    if (name === 'launch') {
      trace.oneScreen = expected
      const phases = {...trace.phases}
      if ('reading' in phases) phases.reading = sum(gaps.slice(0,phases.reading+1))
      console.log(label,'phases in ms',phases,'peak interval',sum(gaps.slice(0,peak)),'to',sum(gaps.slice(0,peak+1)))
    }
    console.log(label,'web thread CPU peak',fixed(Math.max(...cpu))+'ms at',cpu.indexOf(Math.max(...cpu)),
      'slowest callback',peak,'CPU',fixed(cpu[peak])+'ms, runnable wait',fixed(wait[peak])+'ms, whole web process ~'+
      Math.round(trace.work[peak])+' CPU ms, machine steal ~'+Math.round(trace.steal[peak])+' CPU ms')
    console.log(label,'callbacks='+gaps.length,'poses='+trace.poses,'coincident='+trace.coincident,
      'handler='+trace.handler+'ms first='+gaps[0]+'ms motion='+trace.motion+'ms zoomTick='+trace.firstChange,
      'mean='+fixed(mean(gaps))+'ms p90='+p90(gaps)+'ms peak='+Math.max(...gaps)+'ms gaps='+gaps,'epochMs='+trace.start)
    if (name !== 'idle' && name !== 'pick')
      console.log(label,'callback wall/rAF ms scale@(x,y) CPU/wait/process ms',motionReport(trace))
    return trace
  }
  const observations = new Outliers()
  await checkTrip(sample,cold,observations)
  assert.equal(await page.locator('#destinations [aria-current=true]').getAttribute('data-stop'),'2')
  assert.equal(await page.locator('.position').getAttribute('aria-expanded'),'false')
  const press = await evaluate(page,PRESS)
  console.log(stage,mode,'press',press)
  feedback(press,observations)
  if (!cold && !repeat) await measurements(() => liveControls(page,thread),false)
  assert.deepEqual(errors,[])
  return observations
}

if (import.meta.main) {
  await checkClocks()
  const {playwright,launch,withSite} = await import('./driver.mjs')
  const models = new Set([...readFileSync('/proc/cpuinfo','utf8').matchAll(/^model name\s*:\s*(.+)$/gm)].map(m => m[1]))
  console.log('WebKit host',models.size ? [...models].sort() : arch(),availableParallelism(),'available CPUs')
  const screen = new Display(playwright.webkit.executablePath(),launch)
  await withSite(url => measurements(() => runVisits(screen,async (browser,stage,mode,repeat=false,scale=3) => {
    const page = await browser.newPage({...playwright.devices['iPhone 13'],deviceScaleFactor:scale,reducedMotion:'no-preference'})
    try {
      if (stage === 'keyframes') return await keyframes(page,url,mode)
      return await visit(page,url,mode,stage,repeat,scale,screen)
    } finally {
      await page.close()
    }
  })))
  console.log('Mobile WebKit budgets complete')
  console.log('Budget finished webkit motion')
}
