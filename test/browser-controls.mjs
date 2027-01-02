import "./worker-controls.mjs"
// The case deadlines are calibrated against independent hosted visits.
import assert from 'node:assert/strict'
import { readFileSync, readdirSync } from 'node:fs'
import { live } from './live.mjs'
import { arrive, check, checkDrivers, limitBytes, release, schedule } from './load.mjs'
import { sandbox } from './sandbox.mjs'
import { withSite, checkRequests } from './server.mjs'
import { measurements } from './timing.mjs'
import { groups, playwright } from './browsers.mjs'
import controls from './groups/frontier_controls.mjs'
import './motion-controls.mjs'

const samples = {
  "webkit": {
    "53154397905": [63.4, 19.9, 17.2, 13.8],
    "53159665500": [40.2, 11.9, 8.9, 8.8],
    "53162661599": [54.0, 16.4, 14.2, 13.1],
    "53168992373": [39.3, 12.1, 8.8, 9.2],
    "53180556815": [40.4, 12.6, 10.1, 10.3],
    "53181480089": [50.2, 14.9, 12.7, 11.5]
  },
  "firefox": {
    "53154397905": [39.4, 8.1, 8.6, 10.0],
    "53159665500": [55.2, 11.5, 12.7, 16.0],
    "53162661599": [47.7, 9.4, 10.8, 15.1],
    "53164866765": [41.2, 8.2, 9.3, 10.6],
    "53165639688": [44.9, 9.4, 10.2, 12.4],
    "53180556815": [39.9, 7.9, 8.6, 10.9],
    "53181480089": [50.0, 9.2, 11.0, 12.9]
  },
  "chromium": {
    "53154397905": [33.6, 7.3, 7.2, 7.9],
    "53159665500": [27.9, 6.4, 5.9, 6.6],
    "53162661599": [31.8, 7.3, 7.5, 7.8],
    "53168992373": [22.4, 5.0, 4.2, 5.1],
    "53180556815": [32.6, 7.3, 6.9, 7.8],
    "53181480089": [28.3, 6.0, 5.8, 6.1]
  }
}
for (const [engine,runs] of Object.entries(samples)) {
  const times = Object.values(runs)
  assert(times.length >= 6)
  const cases = []
  await controls({engine,run(name, action, limit) {
    const values = times.map(row => row[cases.length])
    const slow = Math.max(...values)+.05, fast = Math.min(...values)-.05
    assert(limit%5 === 0 && (limit-5)/slow < slow/fast && slow/fast <= limit/slow)
    cases.push(name)
  }})
  assert.deepEqual(cases,['corners','mobile_globe','flight_search','wheel_header'])
}

// The group registry must cover every entry module, and no helpers.
const entries = readdirSync('test/groups').filter(file => {
  const source = readFileSync('test/groups/'+file,'utf8')
  return /export default /.test(source)
}).map(file => file.replace(/\.mjs$/, ''))
assert.deepEqual(entries.sort(),groups.toSorted())

// A restricted server rejects even a file that is present on disk if
// the group did not declare a request for it. Check the converse too.
process.env.FUNCTORIUM_REQUESTS = '["index.html"]'
await assert.rejects(withSite(async origin => {
  assert.equal((await fetch(origin+'style.css')).status,404)
}), error => error.errors.some(e => e.message.includes('Undeclared request')))
assert.throws(() => checkRequests(new Set()), /Request set changed/)
delete process.env.FUNCTORIUM_REQUESTS

assert.equal(sandbox().chromiumSandbox, true)
assert.throws(() => sandbox({chromiumSandbox:false}), /sandbox/)
assert.throws(() => sandbox({args:['--no-sandbox']}), /sandbox/)
const fake = Object.fromEntries(playwright.map(name => [name,{launch(){},executablePath(){}}]))
checkDrivers(fake)
assert.throws(() => checkDrivers({...fake,unknown:fake.webkit}))
for (const engine of playwright) assert.throws(() => checkDrivers({...fake,[engine]:{}}))

const pair = schedule('chrome').slice(0,2)
const start = Promise.withResolvers()
pair[0].arrived.resolve()
await assert.rejects(release(pair,start,0), /Table/)
assert.equal(await Promise.race([start.promise,Promise.resolve('pending')]),'pending')
pair[1].arrived.resolve()
await release(pair,start,0)
for (const phone of pair)
  await arrive(phone,start,async at => assert.equal(at,(await start.promise)+phone.delay))

const trace = {shared:300,download:2100,visible:2150,elapsed:2200}
const delivered = new Set(['views.json'])
const verify = (change={},bytes=400000,files=delivered) => check('chrome','Atlas',{...trace,...change},bytes,files)
verify()
assert.throws(() => verify({},limitBytes+1), /compressed bytes/)
assert.throws(() => verify({},400000,new Set()), /catalogue transfer/)
assert.throws(() => verify({elapsed:Infinity}), /load trace/)
assert.throws(() => verify({},500000), /network time/)
assert.throws(() => verify({shared:1200,elapsed:9000}), /first byte/)
assert.throws(() => check('firefox','Errata',{shared:972,download:2600,visible:2700,elapsed:2714},
  480301,new Set(['views.json','frontier.json'])), /first byte/)
assert.throws(() => verify({elapsed:2799}), /receipt to content/)
assert.throws(() => verify({elapsed:2801}), /navigation to content/)
assert.throws(() => measurements(() => verify({shared:1200}), false), /first byte/)
for (const engine of [...playwright,'chrome']) {
  const expected = engine === 'chrome' ? ['load'] : ['motion','load']
  for (const fail of [[], ...expected.map(x => [x]), expected]) {
    const visits = []
    const probe = live(engine, task => {
      visits.push(task.name)
      return {status:fail.includes(task.name) ? 7 : 0}
    })
    if (fail.length) await assert.rejects(probe, e => e.errors.length === fail.length)
    else await probe
    assert.deepEqual(visits, expected)
  }
}
console.log('Verified group inventory, request boundaries, deadlines, sandbox and live load controls')
