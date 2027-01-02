import { checkRequests } from './server.mjs'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { chrome, post } from './chrome.mjs'
import { withSite } from './server.mjs'

const full = ['1440x900', '1024x768', '660x850', '390x844', '320x568', '568x320']
const sizes = process.argv.length > 2 ? process.argv.slice(2) : full
const requests = new Set()
const windows = []
const ready = Promise.withResolvers()
const done = Promise.withResolvers()
const workers = sizes.map(async size => {
  assert.match(size, /^[1-9]\d*x[1-9]\d*$/)
  const report = Promise.withResolvers()
  await withSite(async url => {
    windows.push(url + '__test.html?viewport=' + size)
    if (windows.length === sizes.length) ready.resolve()
    const result = await Promise.race([report.promise, done.promise])
    assert.equal(result, 'OK', size + ' ' + result)
    console.log('Passed Chrome', size)
  }, { requests, async handle(req, res, path) {
    if (path === '__test.html') {
      res.setHeader('Content-Type', 'text/html; charset=utf-8')
      res.end(readFileSync('test/browser.html'))
    } else if (path === '__result' && req.method === 'POST') {
      const body = await post(req)
      res.writeHead(204).end()
      report.resolve(body)
    } else return false
    return true
  }})
})
const reports = Promise.allSettled(workers)
await Promise.race([ready.promise, ...workers])
try {
  await chrome(windows, async () => {
    const failures = (await reports).filter(r => r.status === 'rejected').map(r => r.reason)
    if (failures.length) throw new AggregateError(failures, 'Chrome workers')
  }, 120)
} finally {
  done.resolve('No report')
}
checkRequests(requests)
console.log('Harness finished chrome native')
