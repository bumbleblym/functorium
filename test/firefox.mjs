// Phone-width Firefox WebRender draws and content thread CPU budgets.
import assert from 'node:assert/strict'
import { mkdtempDisposableSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { launch, withSite } from './driver.mjs'
import { capture, trip } from './mobile.mjs'
import { frameTarget, measurements, runAll, sum, mean, fixed, accumulated } from './timing.mjs'
import { Outliers, verify } from './outliers.mjs'
import { LAUNCH_DEADLINE_MS, deadline, frameMean, frameP90, frameWork, motionSamples } from './performance.mjs'
import { measure, pageThread } from './webprocess.mjs'
import { intervals } from './display.mjs'

// Only RenderThread draws for this window count. Neither scene updates
// nor refresh notifications establish a draw.
const draw = /D\/RenderThread RenderThread::UpdateAndRender\(\) aWindowId (\d+) aRender 1$/
const lines = file => readFileSync(file,'utf8').split('\n')
function draws(lines, start, elapsed) {
  const frames = [], windows = new Set()
  for (const line of lines) {
    const match = draw.exec(line)
    if (!match) continue
    // Firefox logs UTC times to microseconds. Date truncates at milliseconds.
    const stamp = Date.parse(line.slice(0,23).replace(' ','T')+'Z') + Number(line.slice(23,26))/1000
    assert(Number.isFinite(stamp),'invalid Firefox timestamp '+line)
    const offset = stamp-start
    if (offset >= 0 && offset <= elapsed) {
      windows.add(match[1])
      frames.push(offset)
    }
  }
  assert.equal(windows.size,1,'missing or mixed Firefox windows')
  return intervals(frames,elapsed)
}

function rendererClock(log) {
  // The content process can descend through a forkserver. Use the PID
  // that actually reports these draws.
  const parents = new Set()
  for (const line of lines(log)) {
    const match = draw.test(line) && /\[Parent (\d+): Renderer\]/.exec(line)
    if (match) parents.add(match[1])
  }
  assert.equal(parents.size,1,'missing or mixed Firefox renderers')
  const tasks = '/proc/'+[...parents][0]+'/task'
  const clocks = []
  for (const tid of readdirSync(tasks)) {
    try {
      if (readFileSync(join(tasks,tid,'comm'),'utf8').trim() === 'Renderer')
        clocks.push(join(tasks,tid,'schedstat'))
    } catch (error) {
      if (!['ENOENT','ESRCH'].includes(error.code)) throw error
    }
  }
  assert.equal(clocks.length,1,'expected one Firefox renderer thread')
  return clocks[0]
}

function budget(name, trace, observations) {
  const native = name !== 'pick'
  const callbacks = trace.gaps, delivery = trace.display
  assert(callbacks.length && callbacks.every(g => Number.isFinite(g) && g>0),name+' bad callback trace')
  frameWork(name,trace.cpu,callbacks.length)
  assert(delivery.length >= 3 && Math.abs(sum(delivery)-sum(callbacks)) < .001,name+' partial Firefox trace')
  const minimum = {launch:60,pick:5}[name] ?? 14
  motionSamples(name,trace.poses,callbacks.length-1,minimum,native)
  if (native) {
    assert(trace.firstChange && trace.motion>0,name+' stationary craft')
    frameTarget(delivery.length-1 >= minimum,[name,'too few Firefox draws',delivery.length-1,minimum])
  }
  if (name === 'launch') deadline(name+' elapsed',sum(delivery),LAUNCH_DEADLINE_MS)
  const clocks = [[name+' draw',delivery]]
  if (!native) clocks.push([name+' callback',callbacks])
  for (const [label,gaps] of clocks) {
    for (const [i,end] of accumulated(gaps).entries()) {
      observations.frame(label,gaps,i,60)
      const cruise = name !== 'launch' && 2<=i && i<gaps.length-2
      observations.watch(label,end-gaps[i]/2,gaps[i],native ? 45 : 30,!native || cruise ? 30 : 45)
    }
    frameP90(label,gaps,25)
    frameMean(label,gaps,21)
  }
}

async function journey(url,mode) {
  await verify('Firefox '+mode, async () => {
    // Confirmation includes startup and a cold cache. Synchronous
    // RenderThread logging remains in memory on every measured visit.
    using mesa = mkdtempDisposableSync(join(tmpdir(),'mesa-'))
    using xdg = mkdtempDisposableSync(join(tmpdir(),'xdg-'))
    using logs = mkdtempDisposableSync('/dev/shm/renderer-')
    const log = join(logs.path,'draws')
    const browser = await launch('firefox',{env:{...process.env,
      MESA_SHADER_CACHE_DIR:mesa.path, XDG_CACHE_HOME:xdg.path,
      MOZ_LOG:'sync,timestamp,RenderThread:5',MOZ_LOG_FILE:log}})
    let actions
    try {
      actions = await visit(browser,url,mode,log+'.moz_log')
    } finally {
      await browser.close()
    }
    const observations = new Outliers()
    await runAll(Object.keys(actions), name => budget(name,actions[name],observations))
    return observations
  })
}

function checkDrawClock() {
  function record(ms, window=1, render=1) {
    return '1970-01-01 00:00:00.'+String(ms).padStart(3,'0')+'000 UTC - [Parent 1: Renderer]: '+
      'D/RenderThread RenderThread::UpdateAndRender() aWindowId '+window+' aRender '+render
  }
  const lines = [record(1),record(17),record(23,1,0),record(81),record(114)]
  assert.deepEqual(draws(lines,3,100),[14,64,22])
  assert.throws(() => draws([...lines,record(98,2)],3,100),/mixed Firefox windows/)
  assert.throws(() => draws(lines.slice(0,3),3,100),/missing buffer submissions/)
  using tmp = mkdtempDisposableSync(join(tmpdir(),'draws-'))
  const log = join(tmp.path,'draws')
  writeFileSync(log,record(1)+'\n'+record(2).replace('Parent 1','Parent 2'))
  assert.throws(() => rendererClock(log),/mixed Firefox renderers/)
}

async function visit(browser,url,mode,log) {
  // Firefox retains its own UA. It supports touch, but no isMobile emulation.
  const page = await browser.newPage({viewport:{width:390,height:664},deviceScaleFactor:2,
    hasTouch:true,reducedMotion:'no-preference'})
  const errors = []
  page.on('pageerror',e => errors.push(e))
  await page.goto(url+'#frontier='+mode)
  await page.locator('.begin').waitFor()
  await page.evaluate('document.fonts.ready')
  const thread = pageThread('Web Content')
  let renderer
  async function sample(name,selector) {
    const idle = name === 'idle'
    if (!idle) renderer ??= rendererClock(log)
    const trace = await measure(thread,async () => {
      const result = await capture(page,selector)
      if (!idle) result.display = draws(lines(log),result.start,sum(result.gaps))
      return result
    },{renderer})
    const label = 'Firefox '+mode+' '+name
    if (!idle) {
      const peak = trace.display.indexOf(Math.max(...trace.display))
      const [cpu,wait,work,delay] = trace.drawCosts[peak]
      console.log(label,'longest draw interval',fixed(trace.display[peak])+'ms page CPU/wait',
        fixed(cpu)+'/'+fixed(wait)+'ms, renderer CPU/wait',fixed(work)+'/'+fixed(delay)+'ms')
      console.log(label,'WebRender intervals ms',trace.display.map(fixed).join(','),
        'peak CPU',fixed(Math.max(...trace.cpu))+'ms, peak runnable wait',fixed(Math.max(...trace.wait))+'ms')
    }
    const gaps = trace.gaps
    console.log(label,'callbacks='+gaps.length,'poses='+trace.poses,'first='+gaps[0]+'ms',
      'peak='+Math.max(...gaps)+'ms mean='+fixed(mean(gaps))+'ms movement_ms='+trace.motion,
      'first_change='+trace.firstChange,'gaps='+gaps)
    return trace
  }
  const actions = await trip(sample,false)
  assert.deepEqual(errors,[])
  assert.equal(await page.locator('#destinations [aria-current=true]').getAttribute('data-stop'),'2')
  assert.equal(await page.locator('.position').getAttribute('aria-expanded'),'false')
  return actions
}

checkDrawClock()
await withSite(url => measurements(() => runAll(['mondrian','bifrost'], mode => journey(url,mode))))
console.log('Firefox motion budgets complete')
console.log('Budget finished firefox motion')
