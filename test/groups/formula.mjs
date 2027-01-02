import { byId, initialPoint } from '../../dist/space.js'
import { expressions } from '../../dist/formula.js'
import assert from 'node:assert/strict'
import { isDeepStrictEqual } from 'node:util'
import { loadCube } from '../playwright.mjs'
import { openOperations, setMotion, sampleMotion } from '../drawing.mjs'

async function checkDisclosures({ newPage }, url) {
  const page = await newPage({ viewport: { width: 402, height: 681 }, reducedMotion: 'reduce' })
  await page.goto(url)
  await page.locator('#vertices .chosen').waitFor()
  for (const [w, h] of [
    [402, 681],
    [568, 320],
    [320, 568],
    [768, 1024],
    [1440, 960],
  ]) {
    await page.setViewportSize({ width: w, height: h })
    await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
    if (await page.locator('#operations.compact').count()) {
      await page.locator('#sheetHandle').press('ArrowUp')
      await page.locator('#sheetHandle').press('ArrowUp')
    }
    const buttons = page.locator('#inspector .copy:visible')
    const positions = await buttons.evaluateAll((els) =>
      els.map((e) => {
        const r = e.getBoundingClientRect(),
          icon = e.querySelector('svg').getBoundingClientRect()
        return [r.right, icon.left + icon.width / 2]
      }),
    )
    assert(
      positions.length === 3 &&
        positions[0]
          .map((_, i) => positions.map((p) => p[i]))
          .every((xs) => Math.max(...xs) - Math.min(...xs) < 0.2),
      JSON.stringify([w, h, positions]),
    )
    const references = page.locator('#study summary', { hasText: 'References' })
    await references.press('Enter')
    // Apply cites its laws and pairing. Provider links stay with the definitions.
    const links = references.locator('..').getByRole('link')
    assert(
      (await links.count()) === 3 && !(await links.filter({ hasText: 'Haddock' }).count()),
      JSON.stringify([w, h]),
    )
    assert(
      await references.evaluate((s) => {
        const style = getComputedStyle(s)
        const focus =
          s.getBoundingClientRect().bottom + parseFloat(style.outlineWidth) + parseFloat(style.outlineOffset)
        return focus <= s.parentElement.querySelector('a').getBoundingClientRect().top
      }),
      JSON.stringify([w, h]),
    )
    const work = 'Applicative programming with effects'
    const credit = 'Conor McBride & Ross Paterson (2008), Section 7'
    const href = 'https://doi.org/10.1017/S0956796807006326'
    const paper = page.getByRole('link', { name: work })
    assert(
      isDeepStrictEqual(await paper.getAttribute('href'), href) && (await paper.textContent()).includes(credit),
      JSON.stringify(work),
    )
    // A long source title can wrap. Keep its link marker with the last word.
    assert(
      await paper.evaluate((a) => {
        const title = document.createRange()
        title.selectNodeContents(a.firstChild)
        const last = Array.from(title.getClientRects()).at(-1)
        const marker = a.lastElementChild.getBoundingClientRect()
        return marker.top < last.bottom && last.top < marker.bottom && a.scrollWidth <= a.clientWidth + 1
      }),
      JSON.stringify([work, w, h]),
    )
    await references.press('Space')
  }
  async function marker(summary) {
    return await summary.evaluate((s) => {
      const icon = getComputedStyle(s, '::before')
      return [
        s.parentElement.open,
        getComputedStyle(s).listStyleType,
        Math.sign(new DOMMatrix(icon.transform).b),
        parseFloat(icon.transitionDuration),
      ]
    })
  }
  async function exercise(detail) {
    const summary = detail.locator(':scope > summary')
    const label = await summary.textContent()
    assert.deepEqual(await marker(summary), [false, 'none', -1, 0], JSON.stringify(label))
    await summary.press('Enter')
    assert.deepEqual(await marker(summary), [true, 'none', 1, 0], JSON.stringify(label))
    // A nested summary accepts keyboard input only while its parent is open.
    for (const child of await detail.locator(':scope > div > details').all()) {
      await exercise(child)
    }
    await summary.press('Space')
    assert.deepEqual(await marker(summary), [false, 'none', -1, 0], JSON.stringify(label))
  }
  for (const detail of await page.locator('#study > details, #study > .signature > details').all()) {
    await exercise(detail)
  }
  for (const code of await page.locator('#study summary code').all()) {
    assert.deepEqual(
      await code.evaluate((e) => getComputedStyle(e).userSelect || getComputedStyle(e).webkitUserSelect),
      'text',
    )
  }
  await setMotion(page, false)
  const summary = page.locator('#study summary').first()
  // The application updates the sheet duration in its own media change listener.
  await page.waitForFunction(
    () =>
      parseFloat(getComputedStyle(document.querySelector('#study summary'), '::before').transitionDuration) > 0,
  )
  await summary.click()
  await summary.press('Enter')
  await page.evaluate('Promise.allSettled(document.getAnimations().map(a=>a.finished))')
  assert.deepEqual((await marker(summary)).slice(0, 3), [false, 'none', -1])
  await page.close()
  console.log('Aligned copies and reversible native keyboard disclosures passed')
}

async function checkProviders({ newPage }, url) {
  const cases = [
    [320, 568, 'id-product.id-product', 'Apply', 'Key.Zip'],
    [402, 874, 'id-sum.id-product', 'Alt', 'Alternative'],
    [402, 874, 'dual-sum.id-product', 'Decide', 'Decidable'],
    [402, 874, 'dual-sum.dual-product', 'Filterable', 'Filterable'],
    [402, 681, 'id-sum.id-sum', 'Functor', 'MonadZip'],
    [320, 568, 'dual-product.id-sum', 'Contravariant', 'Contravariant'],
    [844, 390, 'dual-product.dual-product', 'Functor', 'Functor'],
    [1440, 960, 'dual-product.dual-product', 'Functor', 'Unzip'],
  ]
  // Each URL loads a fresh document at its requested size. Reuse the
  // process and immutable module cache within this read-only matrix.
  let page = await newPage({ reducedMotion: 'reduce' })
  for (const [i, [w, h, point, primary, destination]] of cases.entries()) {
    await page.setViewportSize({ width: w, height: h })
    await loadCube(page, url + `?provider=${i}#operations=` + point)
    assert.deepEqual(await page.locator('#vertices .chosen').getAttribute('data-point'), point)
    if (await page.locator('#operations.compact').count()) {
      await page.locator('#sheetHandle').press('ArrowUp')
      await page.locator('#sheetHandle').press('ArrowUp')
    }
    let link = page.locator('#classLink button')
    assert(
      isDeepStrictEqual(await link.getAttribute('data-go'), primary) &&
        (await link.getAttribute('aria-label')).includes(primary),
    )
    const title = await page.locator('#structureName').textContent()
    assert.equal(title, byId.get(point).className)
    assert.deepEqual(await link.textContent(), isDeepStrictEqual(primary, title) ? 'Haskell class' : primary)
    const operation = page.locator('#study .signature').first()
    await operation.locator('summary').first().press('Enter')
    const links = operation.locator('.providers button')
    const ids = await links.evaluateAll((els) => els.map((e) => e.dataset.go))
    assert(
      isDeepStrictEqual(ids[0], primary) &&
        ids.includes(destination) &&
        isDeepStrictEqual(new Set(ids).size, ids.length),
    )
    assert.deepEqual(ids, byId.get(point).providers)
    const canonical = ['Functor', 'Contravariant'].includes(primary)
    assert.deepEqual(await operation.locator('.providers.canonical button').count(), Number(canonical))
    if (['id-sum.id-sum', 'dual-product.dual-product'].includes(point)) {
      assert.deepEqual(ids, ['Functor', 'MonadZip', 'Unzip'], JSON.stringify(ids))
      assert(await operation.getByRole('heading', { name: 'Coinciding by law' }).isVisible())
      assert.deepEqual(
        await operation.locator('dt button').evaluateAll((els) => els.map((e) => e.dataset.go)),
        ids.slice(1),
      )
      assert.deepEqual(await operation.locator('dd code').allTextContents(), ['munzip', 'unzip, unzipWith'])
    } else {
      assert(!(await operation.locator('dl.providers').count()))
    }
    assert(
      await links.evaluateAll((els) =>
        els.every((e) => {
          const p = e.parentElement.getBoundingClientRect(),
            r = e.getBoundingClientRect()
          return (
            r.left >= p.left - 1 &&
            r.right <= p.right + 1 &&
            r.height >= 24 &&
            e.getAttribute('aria-label').includes(e.dataset.go)
          )
        }),
      ),
      JSON.stringify([w, ids]),
    )
    const definitions = operation.locator('summary', { hasText: 'Definitions and examples' })
    await definitions.press('Enter')
    assert.deepEqual(await operation.locator('details details h4').allTextContents(), ids)
    const sources = await operation.locator('details details .studyRefs a').allTextContents()
    assert.deepEqual(
      sources.map((label) => label.split(' · ')[0]),
      ids,
    )
    await definitions.press('Space')
    if (!isDeepStrictEqual(primary, destination)) {
      link = operation.locator(`button[data-go="${destination}"]`)
    }
    await link.press('Enter')
    assert.deepEqual(await page.locator('#details h1 .subject').textContent(), destination)
    assert(!(await page.locator('#details').getByText('Compatibility', { exact: true }).count()))
    assert.deepEqual(await page.locator('.node[aria-pressed=true]').getAttribute('data-node'), destination)
    assert(await page.evaluate('!localStorage.length && !sessionStorage.length'))
  }
  await page.close()
  // A new set of providers must not shift the open unit to a different section.
  page = await newPage({ viewport: { width: 1440, height: 960 }, reducedMotion: 'reduce' })
  await page.goto(url + '#operations=' + initialPoint.id)
  const unit = page.locator('#study .signature').last()
  await unit.locator('summary').first().press('Enter')
  assert(await unit.locator('[data-go="Repeat"]').isVisible())
  await page.locator('#selectors [data-axis="0"][data-value="Sum"]').click()
  await page.locator('#selectors [data-axis="2"][data-value="Oplax"]').click()
  await page.locator('#selectors [data-axis="3"][data-value="Sum"]').click()
  assert.deepEqual(await page.locator('#structureName').textContent(), 'SumUnalt')
  assert.deepEqual(await page.locator('#classLink').textContent(), 'open question')
  const counit = unit.locator('[data-go="Comonad"]')
  assert(await counit.isVisible())
  await counit.press('Enter')
  assert.deepEqual(await page.locator('#details h1 .subject').textContent(), 'Comonad')
  await page.close()
  console.log('Operation and unit providers open the corresponding class in Orion')
}

async function checkFormula(page) {
  await page.clock.install()
  await openOperations(page, 'formula')
  await page.locator('[data-projection=nested]').click()
  await page.locator('[data-axis="0"][data-value="Sum"]').click()
  const formula = expressions(byId.get('id-sum.id-product')).join(' → ')
  assert.deepEqual((await page.locator('#formula').ariaSnapshot()).split(formula).length - 1, 1)
  const box = await page.locator('#equation').boundingBox()
  const [x, y] = [box.x, box.y + box.height / 2]
  await page.mouse.move(x + 0.3, y)
  await page.mouse.down()
  await page.mouse.move(x + box.width - 0.5, y, { steps: 8 })
  await page.mouse.up()
  assert.deepEqual(await page.evaluate('getSelection().toString()'), formula)
  if (page.context().browser().browserType().name() === 'chromium') {
    await page.bringToFront()
    await page.context().grantPermissions(['clipboard-read', 'clipboard-write'])
    await page.keyboard.press('Control+c')
    await page.waitForFunction(async (text) => (await navigator.clipboard.readText()) === text, formula)
    await page.evaluate("navigator.clipboard.writeText('')")
    await page.getByRole('button', { name: 'Copy formula' }).click()
    assert.deepEqual(await page.evaluate('navigator.clipboard.readText()'), formula)
    await page.context().clearPermissions()
  }
  await page.evaluate('getSelection().removeAllRanges()')
  await setMotion(page, false)
  let result = await sampleMotion(page, async () => {
    const $ = (s) => document.querySelector(s)
    const choose = (name) =>
      [...document.querySelectorAll('#vertices button')].find((b) => b.textContent === name).click()
    const deadline = performance.now() + 15000
    const tick = () => {
      if (performance.now() > deadline) throw Error('Formula motion did not settle')
      return new Promise(requestAnimationFrame)
    }
    const pos = () => JSON.stringify($('#formulaArrow').getBoundingClientRect())
    const arrow = pos()
    const [a, b] = document.querySelectorAll('#formulaMotion .expression')
    const turn = (e) => parseFloat(e.querySelector('svg').style.transform.slice(7))
    const matrix = (e) => new DOMMatrix(getComputedStyle(e).transform)
    const initial = [turn(a), turn(b)]
    const bounds = (e) => e.getBoundingClientRect()
    const gap = bounds($('#copyFormula svg')).left - bounds($('#equation')).right
    if (
      gap < 8 ||
      Math.abs(bounds($('#copyFormula')).right - bounds($('#derived')).right) > 0.2 ||
      Math.abs(bounds($('#meaning')).left - bounds($('#equation')).left) > 0.2
    )
      return 'formula alignment'
    for (const name of ['Decide', 'Alt']) {
      choose(name)
      await tick()
      if (turn(a) !== initial[0] || turn(b) !== initial[1] || matrix(a).m42) return 'variance'
    }
    for (const [name, front, back, index] of [
      ['SumUnapply', a, b, 1],
      ['Alt', b, a, 2],
    ]) {
      const target = name === 'Alt' ? 'F a × F b → F (a + b)' : 'F (a × b) → F a + F b'
      choose(name)
      let crossing = false
      do {
        await tick()
        if (
          $('#copyFormula').dataset.copy !== target ||
          $('#equation').textContent !== target ||
          pos() !== arrow ||
          $('#formulaArrow').textContent !== '→'
        )
          return 'destination or layout'
        const frontMatrix = matrix(front)
        if (frontMatrix.m11 > 1 && matrix(back).m11 < 1 && back.style.opacity === '0') crossing = true
        if (Math.abs(frontMatrix.m41) < 18 && frontMatrix.m42 < 21) return 'arrow clearance'
        if (bounds(front).bottom > bounds($('#study')).top + 0.5) return 'operation clearance'
      } while ($('#drawing').classList.contains('moving'))
      if (
        !crossing ||
        matrix(front).m41 <= 0 ||
        matrix(back).m41 >= 0 ||
        turn(a) !== initial[0] + 45 * index ||
        turn(b) !== initial[1] + 45 * index
      )
        return 'orbit ' + name
    }
    choose('SumUnapply')
    while (matrix(a).m11 === 1 && $('#drawing').classList.contains('moving')) await tick()
    const before = a.style.transform
    choose('Alt')
    if (before !== a.style.transform) return 'interruption'
    while ($('#drawing').classList.contains('moving')) await tick()
    if (pos() !== arrow || matrix(a).m11 !== 1 || matrix(a).m41 >= 0 || turn(b) !== initial[1] + 180)
      return 'settled'
  })
  assert(!result, JSON.stringify(result))
  // Also let an uninterrupted exchange settle on the running clock.
  await page
    .getByText('SumUnapply', { exact: true })
    .and(page.locator('#vertices button'))
    .evaluate((e) => e.click())
  await page.locator('#drawing:not(.moving)').waitFor({ timeout: 4500 })
  assert.deepEqual(
    await page.locator('#equation').textContent(),
    expressions(byId.get('dual-product.dual-sum')).join(' → '),
  )
  await setMotion(page, true)
  for (const [w, h] of [
    [900, 900],
    [1024, 1023],
    [1024, 1024],
    [1440, 900],
    [1440, 1032],
    [1920, 1080],
    [1920, 1477],
    [2560, 1440],
  ]) {
    await page.setViewportSize({ width: w, height: h })
    await page.locator('#theme').click()
    result = await page.evaluate(() => {
      const $ = (s) => document.querySelector(s)
      const box = (s) => $(s).getBoundingClientRect()
      const layout = () =>
        JSON.stringify(['#formula', '#formulaArrow', '#copyFormula', '#study'].map((s) => [box(s).x, box(s).y]))
      const start = layout()
      for (const name of ['Apply', 'Alt', 'SumUndecide', 'SumUnapply']) {
        const b = [...document.querySelectorAll('#vertices button')].find((b) => b.textContent === name)
        b.click()
        const gap = box('#copyFormula svg').left - box('#equation').right
        if (
          gap < 8 ||
          layout() !== start ||
          box('#meaning').left !== box('#formula').left ||
          ['#copyType', '#copyUnit'].some((s) => Math.abs(box(s).right - box('#copyFormula').right) > 0.2)
        )
          return [name, gap, box('#formula')]
      }
    })
    assert(!result, JSON.stringify([w, h, result]))
  }
  console.log('Native equation, rotating tensors, interrupted orbit and fixed arrow passed')
}

export default async function (context) {
  const { newPage, url, run } = context
  let page
  try {
    await run('disclosures', async () => {
      await checkDisclosures(context, url)
    })
    await run('providers', async () => {
      await checkProviders(context, url)
    })
    await run('formula', async () => {
      page = await newPage({
        baseURL: url,
        viewport: { width: 1440, height: 960 },
        hasTouch: true,
        reducedMotion: 'reduce',
      })
      await checkFormula(page)
    })
  } finally {
    await page?.close()
  }
}
