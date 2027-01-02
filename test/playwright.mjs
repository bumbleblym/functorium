// Each group gets its own process, loopback origin, driver and browser.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { launch, withSite } from './driver.mjs'
import { quantities } from './authored.mjs'

const engine = process.argv[2]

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

export async function suite(check, group = 'coordinates') {
  const errors = []
  const clean = () => assert.deepEqual(errors, [])
  const requests = new Set()
  const audit = readFileSync(new URL('counts.mjs', import.meta.url), 'utf8')
    .replace('/*authored*/[]', () => quantities('dist'))
  const transform = (path, body) => path.endsWith('.html') ?
    body.toString().replace('<head>', () => '<head><script type="module">' + audit + '</script>') : body
  await withSite(async url => {
    const browser = await launch(engine)
    let probed = false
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
      await page.addInitScript(strict => { globalThis.strictCounts = strict }, group === 'counts')
      return page
    }
    async function run(name, action, seconds = 120) {
      const label = [engine,group,name].join('/')
      console.log('Start', label)
      const timer = setTimeout(() => { console.error('Hung case', label); process.exit(1) }, seconds*1000)
      try {
        await action()
        clean()
        console.log('Passed', label)
      } catch (cause) {
        throw new Error('Failed ' + label, {cause})
      } finally {
        clearTimeout(timer)
      }
    }
    try {
      await check({ newPage, url, engine, run })
      assert(probed, 'No page visited')
    } finally {
      await browser.close()
    }
    clean()
  }, {requests, transform, errors})
  return requests
}
