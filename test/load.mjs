// Keep one independent 1.6 Mbit/s link per phone. Concurrent responses
// on the same link consume the same byte queue, including module preloads.
import assert from 'node:assert/strict'
import { readFileSync, readdirSync } from 'node:fs'
import { gzipSync } from 'node:zlib'
import { setTimeout as sleep } from 'node:timers/promises'
import { pathToFileURL } from 'node:url'
import { chrome, deadline, post } from './chrome.mjs'
import { withSite, types } from './server.mjs'
import { measurements, require } from './timing.mjs'
import engines from './engines.json' with { type: 'json' }

const views = {
  Atlas: ['#atlas', '#vertices .chosen'],
  Table: ['#slice=base', '#sliceContent tr[data-row] code'],
  Orion: ['#orion=functor', '#nodes .node:not(.offstage)'],
  Gemini: ['#gemini=1', '#gemini .contrast'],
  Mondrian: ['#frontier=mondrian', '.mondrian .launchTitle p'],
  Bifrost: ['#frontier=bifrost', '.bifrost .launchTitle p'],
  Errata: ['#frontier=errata', '.errata article[data-finding] h2'],
}
const frontier = name => views[name][0].startsWith('#frontier=')
const rate = 1_600_000 / 8 / 1000, latency = 60, block = 8192
export const limitBytes = 615_000
const margin = 500, sharedMs = 700
// Cold profiles from 39c9d9a through 2e3c3fc. Keep transfer, first byte
// and first paint after transfer independent of the total navigation limit.
const webkitPost = {Atlas:700, Table:150, Orion:250, Gemini:200, Mondrian:1000, Bifrost:750, Errata:450}

function profile(engine, name) {
  const [download, after] = frontier(name) ? (engine === 'firefox' ? [2600,150] : [2450,400]) : [2200,100]
  return [download, engine === 'webkit' ? webkitPost[name] : after]
}

export function schedule(engine) {
  // Overlap independent transfers but keep each first-byte window clear
  // of the preceding phones' paints.
  const paints = []
  let start = 0, finish = 0
  return Object.keys(views).map(name => {
    const [download, after] = profile(engine,name)
    start = Math.max(start, finish + Math.max(margin,600-after) - download)
    for (const [paint,release] of paints)
      if (start < release && start+sharedMs > paint) start = release
    const phone = {name, delay:start, arrived:Promise.withResolvers(), report:Promise.withResolvers()}
    finish = start+download+after
    paints.push([start+download,finish+margin])
    start += 500
    return phone
  })
}

export function check(engine, name, report, bytes, files) {
  assert(!report.error, name+' '+report.error)
  assert.equal(files.has('frontier.json'),frontier(name))
  assert(!files.has('catalogue.json'), 'Loaded full publication')
  assert(files.has('views.json'), 'Content reported before cold catalogue transfer')
  assert(0 < bytes && bytes <= limitBytes, 'Invalid compressed bytes '+bytes)
  const {shared,download,visible,elapsed} = report
  assert(0 < shared && shared <= download && download <= visible && visible <= elapsed &&
    Number.isFinite(elapsed), 'Inconsistent load trace '+JSON.stringify(report))
  assert(elapsed >= bytes/rate-2, 'Missing network time')
  const [transfer,after] = profile(engine,name)
  require(shared <= sharedMs, [name,'navigation to views.json first byte (ms)',shared,sharedMs])
  require(elapsed <= transfer+after+margin,[name,'navigation to content (ms)',elapsed,transfer+after+margin])
  require(elapsed-download <= after+margin,[name,'views.json receipt to content (ms)',elapsed-download,after+margin])
}

async function until(time) {
  // setTimeout truncates fractional delays. Never release a block early.
  for (let left; (left=time-performance.now()) > 0;) await sleep(Math.ceil(left))
}

export async function release(phones, start, end) {
  for (const p of phones)
    await deadline(p.arrived.promise, end-performance.now(), p.name+' load driver at /start')
  start.resolve(performance.now())
}

export async function arrive(phone, start, wait = until) {
  phone.arrived.resolve()
  await wait((await start.promise) + phone.delay)
}

function serve(phone, start, files) {
  const html = readFileSync('test/load.html','utf8').replace('VIEW',JSON.stringify(views[phone.name]))
  let bytes = 0, free = 0
  const completed = new Set()
  return async (req, res, path) => {
    if (path === 'start') {
      await arrive(phone,start)
      res.writeHead(204).end()
    } else if (path === 'report' && req.method === 'POST') {
      const report = JSON.parse(await post(req))
      phone.report.resolve([report,bytes,new Set(completed)])
      res.writeHead(204).end()
    } else if (path === 'driver.html') {
      res.writeHead(200,{'Content-Type':'text/html'}).end(html)
    } else {
      const body = files.get(path)
      assert(body, 'Unknown cold request '+path)
      await sleep(latency)
      res.writeHead(200,{'Content-Type':types[path.split('.').at(-1)] ?? 'application/octet-stream',
        'Content-Length':body.length,'Content-Encoding':'gzip'})
      res.flushHeaders()
      for (let offset=0; offset<body.length; offset+=block) {
        const chunk = body.subarray(offset,offset+block)
        bytes += chunk.length
        free = Math.max(free,performance.now()) + chunk.length/rate
        await until(free)
        res.write(chunk)
      }
      completed.add(path)
      res.end()
    }
    return true
  }
}

export function checkDrivers(pw) {
  const available = Object.keys(pw).filter(k => typeof pw[k]?.launch === 'function' &&
    typeof pw[k].executablePath === 'function')
  assert(available.length)
  assert.deepEqual(available.sort(),Object.keys(engines).filter(k => k !== 'chrome').sort())
  assert(available.every(k => engines[k]), 'Missing motion probe')
}

async function load(engine) {
  assert(Object.hasOwn(engines,engine), engine)
  const files = new Map(readdirSync('dist').map(file => [file,gzipSync(readFileSync('dist/'+file),{level:5})]))
  const phones = schedule(engine)
  assert.deepEqual(phones.map(p=>p.name),Object.keys(views))
  const start = Promise.withResolvers()
  async function sample() {
    const end = performance.now()+20000
    await release(phones,start,end)
    const results = await Promise.allSettled(phones.map(async ({name,report}) => {
      const data = await deadline(report.promise, end-performance.now(), name+' report')
      const [{elapsed,shared,download,visible},bytes] = data
      console.log(engine,name,{elapsed,bytes,firstByte:shared,transfer:download-shared,
        render:visible-download,refresh:elapsed-visible})
      check(engine,name,...data)
    }))
    const failures = results.filter(r => r.status === 'rejected').map(r => r.reason)
    if (failures.length) throw new AggregateError(failures,engine+' load failures')
  }
  // Keep every origin open until the last phone has reported.
  async function visit(urls) {
    const phone = phones[urls.length]
    if (phone) return withSite(url => visit([...urls,url+'driver.html']),{handle:serve(phone,start,files)})
    if (engine === 'chrome') return chrome(urls, sample, 45, ['--window-size=500,1000'])
    const {playwright, launch} = await import('./driver.mjs')
    checkDrivers(playwright)
    const browser = await launch(engine)
    try {
      for (const url of urls) {
        const page = await browser.newPage({viewport:{width:500,height:1000}})
        await page.goto(url,{waitUntil:'domcontentloaded'})
      }
      await sample()
    } finally {
      await browser.close()
    }
  }
  await measurements(() => visit([]))
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  await load(process.argv[2])
  console.log('Budget finished',process.argv[2],'load')
}
