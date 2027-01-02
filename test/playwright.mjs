// Each group gets its own process, loopback origin, driver and browser.
import assert from 'node:assert/strict'
import { readFileSync, readdirSync } from 'node:fs'
import { createServer } from 'node:http'
import { once } from 'node:events'
import { quantities } from './authored.mjs'

const engine = process.argv[2]
const playwright = await import(process.env.FUNCTORIUM_DRIVER + '/index.mjs')
const types = { html: 'text/html', js: 'text/javascript', json: 'application/json',
  css: 'text/css', svg: 'image/svg+xml' }

function site(errors, requests) {
  const audit = readFileSync(new URL('counts.mjs', import.meta.url), 'utf8')
    .replace('/*authored*/[]', () => quantities('dist'))
  return createServer((req, res) => {
    const path = new URL(req.url, 'http://localhost').pathname.slice(1) || 'index.html'
    try {
      if (!/^[\w.-]+$/.test(path)) throw Error('Invalid asset ' + path)
      requests.add(path)
      let body = readFileSync('dist/' + path)
      const ext = path.split('.').at(-1)
      if (ext === 'html') body = body.toString().replace('<head>', () => '<head><script type="module">' + audit + '</script>')
      res.setHeader('Content-Type', types[ext] + '; charset=utf-8')
      res.end(body)
    } catch (error) {
      errors.push(error)
      res.writeHead(404).end()
    }
  })
}

export async function loadCube(page, url) {
  const response = await page.goto(url)
  assert(response?.ok(), url)
  await page.locator('#vertices .chosen').waitFor()
  await page.evaluate(() => document.fonts.ready.then(() => true))
}

export async function cases(values, check) {
  const failures = []
  for (const value of values) {
    const label = [engine, process.argv[1], value].join(' ')
    // A hung evaluate has no Playwright timeout. Bound even teardown.
    const timer = setTimeout(() => { console.error('Hung case', label); process.exit(1) }, 120_000)
    try {
      await check(value)
      console.log('Passed', label)
    } catch (cause) {
      failures.push(new Error(label, { cause }))
    } finally {
      clearTimeout(timer)
    }
  }
  if (failures.length) throw new AggregateError(failures, 'Browser checks failed')
}

export async function suite(check) {
  const errors = []
  const clean = () => assert.deepEqual(errors, [])
  const requests = new Set()
  const server = site(errors, requests)
  server.listen(0, '127.0.0.1')
  await once(server, 'listening')
  let browser, probed = false
  try {
    const url = 'http://127.0.0.1:' + server.address().port + '/'
    browser = await playwright[engine].launch()
    async function newPage(options) {
      const page = await browser.newPage({ reducedMotion: 'reduce', ...options })
      page.on('pageerror', error => errors.push(error.message))
      if (!probed) {
        const fault = page.waitForEvent('pageerror', { timeout: 5000 })
        await page.evaluate(() => { setTimeout(() => { throw Error('uncaught browser control') }) })
        await fault
        assert.throws(clean, assert.AssertionError)
        assert.equal(errors.length, 1)
        assert.match(errors[0], /uncaught browser control/)
        errors.pop()
        probed = true
      }
      page.on('console', msg => { if (msg.text().startsWith('Count audit: ')) errors.push(msg.text()) })
      return page
    }
    await check({ newPage, url, engine })
    assert(probed, 'No page visited')
  } finally {
    server.close()
    await browser?.close()
  }
  clean()
  if (process.env.FUNCTORIUM_CHECK_INPUTS)
    assert.deepEqual([...requests].sort(), readdirSync('dist').sort(), 'Unused or undeclared browser input')
}
