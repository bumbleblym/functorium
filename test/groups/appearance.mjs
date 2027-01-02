import assert from 'node:assert/strict'
import audit from '../accessibility.mjs'
import { reject } from '../checks.mjs'
import { decode } from '../pixels.mjs'
import { luminanceDifference } from '../strokes.mjs'

async function checkPolarisPrint(page) {
  // Count page objects in Chromium’s PDF, including a forced second sheet.
  async function sheets(size) {
    return ((await page.pdf({ format: size })).toString('latin1').match(/\/Type\s*\/Page\b/g) ?? []).length
  }

  await page.emulateMedia({ media: 'print' })
  try {
    assert(
      await page
        .locator('main section :is(h2,h3,h4,p,pre):not(.breadcrumb,.index)')
        .evaluateAll((blocks) => blocks.length && blocks.every((b) => b.getClientRects().length)),
    )
    for (const size of ['A4', 'Letter']) {
      const count = await sheets(size)
      assert.deepEqual(count, 1, `Polaris spans ${count} ${size} sheets`)
    }
    const split = await page.addStyleTag({ content: 'main section section:last-child {break-before:page}' })
    assert((await sheets('Letter')) > 1, 'Missed a forced page break')
    await split.evaluate((style) => style.remove())
  } finally {
    await page.emulateMedia({ media: 'screen' })
  }
}

async function checkAppearance({ newPage }, url) {
  let page = await newPage({ colorScheme: 'light', reducedMotion: 'reduce' })
  await page.addInitScript(`{
      window.addEventListener('load',()=>{
        window.initialCube=document.querySelector('#vertices .chosen')?.dataset.point
      }, {once:true})
      const observer = new MutationObserver(() => {
        if (!document.querySelector('link[rel=stylesheet]')) return
        window.initialLight = document.documentElement.classList.contains('light')
        observer.disconnect()
      })
      observer.observe(document, {childList:true,subtree:true})
    }`)

  async function check(light, override = null, initial = false) {
    await page.locator('#vertices .chosen').waitFor()
    await page.waitForFunction(
      (light) =>
        document.documentElement.classList.contains('light') === light &&
        document.querySelector('#space').classList.contains('bright') === light,
      light,
    )
    if (initial) {
      assert.deepEqual(await page.evaluate('initialLight'), light)
    }
    assert.deepEqual(await page.evaluate("localStorage.getItem('functorium.theme')"), override)
  }

  async function faces(percent) {
    assert.deepEqual(await page.locator('#view-faceOpacity').inputValue(), String(percent))
    const result = await page.locator('#skeleton polygon').evaluateAll((els) => {
      const visible = els.map((e) => getComputedStyle(e)).filter((s) => s.display !== 'none')
      return [visible.map((s) => +s.fillOpacity), new Set(visible.map((s) => s.fill)).size]
    })
    if (percent) {
      assert.deepEqual(result, [Array(3).fill(percent / 100), 1], JSON.stringify(result))
    } else {
      assert(
        result[0].every((value) => value === 0),
        JSON.stringify(result),
      )
    }
  }

  // A direct reading needs the shared catalogue but no Atlas camera or
  // Orion layout. Exercise the reverse of the pending Frontier race too.
  const reading = await newPage({ reducedMotion: 'no-preference' })
  // Capture the first render in the load handler itself. Waiting for a
  // locator after navigation would hide a late initial module import.
  await reading.addInitScript(`window.addEventListener('load',()=>{
      window.initialReading=document.querySelector('.mondrian .begin')?.textContent
    }, {once:true})`)
  const requested = []
  reading.on('request', (request) => requested.push(request.url()))
  await reading.goto(url + '#frontier=mondrian')
  assert(await reading.evaluate('window.initialReading'), 'Missing reading at window load')
  assert.deepEqual(requested.filter((value) => value === new URL('views.json', url).href).length, 1)
  assert.deepEqual(requested.filter((value) => value === new URL('findings.css', url).href).length, 1)
  const drawings = ['operations.js', 'orion.json', 'articles.js', 'atlas.js']
  for (const path of drawings) {
    assert(!requested.includes(new URL(path, url).href), JSON.stringify(['eager drawing on Frontier', path]))
  }
  assert(
    await reading.evaluate(async () => {
      const { navigate } = await import('./app.js')
      const loading = navigate('#atlas')
      await navigate('#frontier=errata')
      await loading
      return (
        !!document.querySelector('#frontier:not([hidden]) .errata article') &&
        document.querySelector('#operations').hidden
      )
    }),
    'A late drawing replaced the reading',
  )
  await reading.locator('#toOperations').click()
  await reading.locator('#vertices .chosen').waitFor()
  await reading.locator('#toOrion').click()
  await reading.locator('#nodes .node:not(.offstage)').first().waitFor()
  for (const path of drawings) {
    assert.deepEqual(
      requested.filter((value) => value === new URL(path, url).href).length,
      1,
      JSON.stringify(path),
    )
  }
  // Network caching alone leaves thousands of elements to parse and
  // lay out again. Follow the same route back and check actual node identity.
  assert(
    await reading.evaluate(async () => {
      const { navigate } = await import('./app.js')
      const root = document.querySelector('#frontier')
      await navigate('#frontier=mondrian')
      const cards = [...root.querySelectorAll('article')]
      const station = root.querySelector('.stations')
      const sky = document.querySelector('.planetCamera')
      const detail = root.querySelector('article details')
      detail.open = true
      await navigate('#orion=functor')
      await navigate('#frontier=mondrian')
      return (
        cards.length &&
        cards.every((node) => root.contains(node)) &&
        root.contains(station) &&
        sky.isConnected &&
        detail.open
      )
    }),
    'Returning from Orion rebuilt the journey',
  )
  for (const path of ['elevator.js', 'frontier.json', 'findings.css']) {
    assert.deepEqual(
      requested.filter((value) => value === new URL(path, url).href).length,
      1,
      JSON.stringify(['reloaded reading', path]),
    )
  }
  await reading.close()
  // Discover the large JSON module with the document. A generic fetch
  // preload can start a second transfer when the module graph reaches it.
  let requests = []
  page.on('request', (request) => requests.push(request.url()))
  await page.goto(url)
  assert(await page.evaluate('window.initialCube'), 'Missing cube at window load')
  await check(true, null, true)
  const catalogue = new URL('views.json', url).href
  assert.deepEqual(requests.filter((value) => value === catalogue).length, 1, JSON.stringify(requests))
  for (const path of ['catalogue.json', 'elevator.js', 'frontier.json', 'findings.css']) {
    assert(!requests.includes(new URL(path, url).href), JSON.stringify(['eager data on Atlas', path]))
  }
  // Return to the atlas in the same turn as the first Frontier request.
  // Even a cached import resolves later and must respect the new route.
  assert(
    await page.evaluate(async () => {
      const { navigate } = await import('./app.js')
      const reading = document.querySelector('#frontier')
      const loading = navigate('#frontier=mondrian')
      if (!reading.matches('[aria-busy=true]')) throw Error('No cold Frontier request')
      if (document.querySelector('#operations').hidden) throw Error('Blank view during transfer')
      navigate('#atlas')
      await loading
      return (
        reading.hidden &&
        !reading.matches('[aria-busy]') &&
        !reading.querySelector('.stations') &&
        !document.querySelector('#operations').hidden
      )
    }),
    'A late Frontier response replaced the current route',
  )
  assert.deepEqual(requests.filter((value) => value === new URL('findings.css', url).href).length, 1)
  const opacity = page.locator('#view-faceOpacity')
  const light = Math.trunc(await opacity.inputValue())
  await faces(light)
  await page.emulateMedia({ colorScheme: 'dark' })
  await check(false)
  const dark = Math.trunc(await opacity.inputValue())
  await faces(dark)
  assert(0 < light && light < dark && dark < 100, JSON.stringify([light, dark]))
  const faded = await page.addStyleTag({ content: '#skeleton polygon{fill-opacity:0!important}' })
  await reject(faces, dark)
  await faded.evaluate((e) => e.remove())
  await page.locator('#theme').click()
  await check(true, 'light')
  await page.reload()
  await check(true, 'light', true)
  await page.emulateMedia({ colorScheme: 'light' })
  await page.emulateMedia({ colorScheme: 'dark' })
  await check(true, 'light')
  await page.locator('#theme').click()
  await check(false)
  await page.emulateMedia({ colorScheme: 'light' })
  await check(true)
  await page.locator('#theme').click()
  await page.reload()
  await check(false, 'dark', true)
  await page.locator('#theme').click()
  await check(true)
  // An unrelated value at this unscoped key must survive a reload.
  await page.evaluate("localStorage.setItem('light','other')")
  await page.reload()
  await page.locator('#vertices .chosen').waitFor()
  assert.deepEqual(await page.evaluate("localStorage.getItem('light')"), 'other')
  await page.evaluate("localStorage.setItem('light','false')")
  await page.reload()
  await check(true, null, true)
  await page.emulateMedia({ colorScheme: 'dark' })
  await check(false)
  assert.deepEqual(await page.evaluate("localStorage.getItem('light')"), 'false')
  await page.evaluate("localStorage.setItem('light','true')")
  await page.reload()
  await check(false, null, true)
  assert.deepEqual(await page.evaluate("localStorage.getItem('light')"), 'true')
  await page.locator('#theme').click()
  await check(true, 'light')
  await faces(light)
  await page.locator('[data-axis="3"][data-value=Sum]').click()
  // The Sum tint must leave the active theme and adaptive fill intact.
  await page.waitForSelector('#space.bright')
  await faces(light)
  await page.locator('#theme').click()
  await page.waitForSelector('#space:not(.bright)')
  await faces(dark)
  // Changing another setting must not pin the theme-dependent default.
  await page.reload()
  await page.locator('#vertices .chosen').waitFor()
  await page.locator('#theme').click()
  await faces(light)
  for (const percent of [0, 1, 50, 99, 100, dark]) {
    await page.locator('#view-faceOpacity').evaluate((e, v) => {
      e.value = v
      e.dispatchEvent(new Event('input', { bubbles: true }))
    }, percent)
    await faces(percent)
  }
  await page.reload()
  await page.locator('#vertices .chosen').waitFor()
  await faces(dark)
  await page.locator('#viewRestore').evaluate((b) => b.click())
  await faces(light)
  await page.locator('#theme').click()
  await faces(dark)
  await page.addInitScript(`Object.defineProperty(window,'localStorage',{
      get(){throw new DOMException('Blocked','SecurityError')}
    })`)
  await page.reload()
  await page.locator('#vertices .chosen').waitFor()
  assert(!(await page.evaluate('initialLight')))
  await page.locator('#theme').click()
  await page.waitForSelector('html.light #space.bright')
  await page.close()
  // Keyboard intent can begin the transfer, but must never navigate.
  // Use a new context so a cached stylesheet cannot mask a request.
  page = await newPage({ reducedMotion: 'reduce' })
  requests = []
  page.on('request', (request) => requests.push(request.url()))
  await page.goto(url)
  const request = page.waitForRequest(new URL('frontier.json', url).href, { timeout: 5000 })
  await page.locator('#toFrontier').focus()
  await request
  assert(await page.locator('#vertices .chosen').isVisible())
  await page.locator('#toFrontier').press('Enter')
  await page.locator('.mondrian .begin').waitFor()
  for (const path of ['elevator.js', 'frontier.json', 'findings.css']) {
    assert.deepEqual(
      requests.filter((value) => value === new URL(path, url).href).length,
      1,
      JSON.stringify(['intent transfers', path, requests]),
    )
  }
  assert(
    await page.evaluate(() => {
      const start = (file) => performance.getEntriesByName(new URL(file, location).href)[0].startTime
      return start('frontier.json') <= start('findings.js')
    }),
    'Reading transfer waited for the renderer imports',
  )
  await page.close()
  console.log('System appearance, overrides, tint and blocked storage passed')
}

async function checkAccessibility({ newPage, engine }, url) {
  const failures = []
  for (const [width, height] of [
    [390, 844],
    [1440, 900],
  ]) {
    for (const theme of ['light', 'dark']) {
      const page = await newPage({ viewport: { width, height }, reducedMotion: 'reduce', colorScheme: theme })
      try {
        await page.goto(url)
        await page.locator('#vertices .chosen').waitFor()
        const issues = await page.evaluate(audit)
        await page.locator('#toFrontier').click()
        if (theme === 'dark') {
          await page.locator('.findTabs [href="#frontier=bifrost"]').click()
          await page.locator('.bifrost .begin').click()
          await page.locator('.position').click()
          await page.locator('#destinations [data-stop]').filter({ hasText: 'Polaris' }).click()
          await page.locator('.wheelConfirm').click()
          await page.locator('[data-milestone="polaris"] .introduced a').click()
        } else {
          await page.locator('.findHead .frontierReading').click()
        }
        await page.waitForURL(new URL('polaris.html', url).href)
        assert.deepEqual((await page.locator('.subtitle').innerText()).toLowerCase(), 'philosophy')
        issues.push(...(await page.evaluate(audit)))
        if (engine === 'chromium' && width === 1440 && theme === 'dark') {
          await checkPolarisPrint(page)
        }
        await page.locator('#structure > .index a').last().click()
        assert(
          await page.evaluate(
            "location.hash && document.querySelector(':target').getBoundingClientRect().top < 40",
          ),
        )
        assert(await page.evaluate('document.documentElement.scrollWidth <= innerWidth'))
        await page.locator(':target > .breadcrumb a').first().click()
        assert(await page.locator(':target > .index').isVisible())
        await page.locator('a[href="./#frontier=mondrian"]').click()
        await page.locator('.mondrian .begin').waitFor()
        await page.goto(new URL('licences.html', url).href)
        issues.push(...(await page.evaluate(audit)))
        failures.push(...issues.map((issue) => `${width}px ${theme}: ${issue}`))
      } finally {
        await page.close()
      }
    }
  }
  assert(
    !failures.length,
    JSON.stringify(
      failures.join(`
`),
    ),
  )
  console.log('Checked target sizes, hit areas and text contrast across pages in both themes')
}

async function checkHalos({ newPage }, url) {
  // Remove wires and glyph fill. The halo alone should reproduce the
  // translucent surface underneath it, even for the active inner cube.
  const page = await newPage({ viewport: { width: 402, height: 681 }, reducedMotion: 'reduce' })
  await page.goto(url)
  await page.locator('#vertices .chosen').waitFor()
  await page.addStyleTag({
    content: `
      #skeleton :is(.cubeEdge,circle) {visibility:hidden}
      #vertices button {color:transparent!important}
    `,
  })
  for (const theme of ['light', 'dark']) {
    await page.emulateMedia({ colorScheme: theme })
    await page.waitForFunction(
      (light) => document.documentElement.classList.contains('light') === light,
      theme === 'light',
    )
    for (const [projection, tensor, op] of [
      ['cube', 'Product', 'Alt'],
      ['nested', 'Sum', 'SumAlt'],
    ]) {
      await page.locator(`[data-projection=${projection}]`).click()
      await page.locator(`[data-axis="3"][data-value=${tensor}]`).click()
      await page.mouse.move(1, 1)
      const label = page.getByText(op, { exact: true }).and(page.locator('#vertices button'))
      const clip = await label.boundingBox()
      async function image() {
        return decode(await page.screenshot({ clip }))
      }
      const reference = await image()
      const hide = await page.addStyleTag({ content: '.halo{visibility:hidden}' })
      const surface = await image()
      await hide.evaluate((s) => s.remove())
      const flat = await page.addStyleTag({ content: '.halo:not(:first-of-type){visibility:hidden}' })
      const canvas = await image()
      await flat.evaluate((s) => s.remove())
      const diff = (im) => luminanceDifference(surface, im)
      assert(diff(reference) < diff(canvas) * 0.35, JSON.stringify([theme, op, diff(reference), diff(canvas)]))
    }
  }
  await page.close()
  console.log('Surface-matched glyph strokes passed in both themes and projections')
}

export default async function (context) {
  const { url, run } = context
  await run('appearance', async () => {
    await checkAppearance(context, url)
  })
  await run('accessibility', async () => {
    await checkAccessibility(context, url)
  })
  await run('halos', async () => {
    await checkHalos(context, url)
  })
}
