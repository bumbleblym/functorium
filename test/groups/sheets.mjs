import assert from 'node:assert/strict'
import { isDeepStrictEqual } from 'node:util'
import { reject } from '../checks.mjs'
import { loadCube } from '../playwright.mjs'
import { openOperations, setMotion, sampleMotion } from '../drawing.mjs'

async function checkSheet(page) {
  async function state() {
    return page.locator('#operations').getAttribute('data-sheet')
  }

  async function geometry() {
    return await page
      .locator('#drawing')
      .evaluate((el) => [
        el.getBoundingClientRect().toJSON(),
        el.dataset.radius,
        el.dataset.pose,
        el.dataset.zoom,
      ])
  }

  async function dismiss() {
    await page.keyboard.press('Escape')
    assert.deepEqual(await state(), 'collapsed')
  }

  async function elevation() {
    return await page.locator('#sheet').evaluate((el) => {
      const css = getComputedStyle(el)
      return [parseFloat(css.borderTopLeftRadius), css.boxShadow, css.borderTopColor]
    })
  }

  async function sweep(x, y, top) {
    const gap = top - (await page.locator('#selectors').evaluate((el) => el.getBoundingClientRect().bottom))
    const operation = await page.locator('#sheet.operation').count()
    const [samples, arrows] = [[], []]
    for (const travel of [0, gap + 12, gap + 28, gap + 60, gap + 12, 0]) {
      await page.mouse.move(x, y - travel)
      samples.push(await elevation())
      if (operation) {
        arrows.push(
          await page
            .locator('#formulaArrow')
            .evaluate(
              (el) => el.getBoundingClientRect().top - el.closest('#sheet').getBoundingClientRect().top,
            ),
        )
      }
    }
    assert(
      0 === samples[0][0] &&
        samples[0][0] < samples[1][0] &&
        samples[1][0] < samples[2][0] &&
        samples[2][0] < samples[3][0],
      JSON.stringify(samples),
    )
    assert(
      new Set(samples.map((s) => s[1])).size === 4 &&
        isDeepStrictEqual(samples.slice(0, 2), samples.slice(4, 6).reverse()),
      JSON.stringify(samples),
    )
    assert(arrows.every((a) => Math.abs(a - arrows[0]) < 0.1))
    return samples
  }

  for (const [width, height] of [
    [320, 568],
    [568, 320],
    [844, 390],
    [390, 752],
  ]) {
    await page.setViewportSize({ width, height })
    await page.locator('#operations.compact').waitFor()
    await page.locator('#sheetHandle').waitFor()
    await page.evaluate('new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))')
    const before = await geometry()
    assert(
      await page.evaluate(
        () =>
          document.documentElement.scrollHeight <= innerHeight &&
          ['.spaceToolbar', '#square', '#chartPicker', '#sheetHandle'].every((s) => {
            const b = document.querySelector(s).getBoundingClientRect()
            return b.top >= 0 && b.bottom <= innerHeight + 1 && b.right <= innerWidth + 1
          }),
      ),
    )
    const resting = width === 844 ? 'preview' : 'collapsed'
    assert.deepEqual(await state(), resting)
    const beforeName = await page.locator('#structureName').textContent()
    const row = await page.locator('#chartPicker').boundingBox()
    const system = async () => await page.locator('#chartPicker').getAttribute('data-system')
    for (const direction of [1, -1]) {
      const original = await system()
      const [x, y] = [row.x + row.width / 2, row.y + row.height / 2]
      await page.mouse.move(x, y)
      await page.mouse.down()
      await page.mouse.move(x + 2, y + direction * 56, { steps: 5 })
      await page.mouse.up()
      assert(
        !isDeepStrictEqual(await system(), original) &&
          isDeepStrictEqual(await geometry(), before) &&
          isDeepStrictEqual(await state(), resting),
      )
      assert.deepEqual(await page.locator('#structureName').textContent(), beforeName)
    }
    if (resting === 'collapsed') {
      await page.locator('#sheetHandle').tap()
    }
    assert((await state()) === 'preview' && isDeepStrictEqual(await geometry(), before))
    const preview = await elevation()
    await page.locator('#sheetHandle').press('ArrowUp')
    assert((await state()) === 'expanded' && isDeepStrictEqual(await geometry(), before))
    const full = await elevation()
    if (width === 568) {
      assert(0 < preview[0] && preview[0] < full[0])
    }
    await page.locator('#sheetHandle').press('ArrowDown')
    assert.deepEqual(await state(), 'preview')
    const handle = await page.locator('#sheetHandle').boundingBox()
    const [x, y] = [handle.x + 60, handle.y + 15]
    await page.mouse.move(x, y)
    await page.mouse.down()
    const surface = await page.locator('#sheet').boundingBox()
    let inspector
    if (resting === 'preview') {
      inspector = await sweep(x, y, surface.y)
      assert.deepEqual(await geometry(), before)
    }
    await page.mouse.move(x, y + 56, { steps: 6 })
    const moved = await page.locator('#sheet').boundingBox()
    assert(isDeepStrictEqual(moved.height, surface.height) && Math.abs(moved.y - surface.y - 56) < 2)
    await page.mouse.up()
    assert((await state()) === 'collapsed' && isDeepStrictEqual(await geometry(), before))
    const flat = await elevation()
    await page.locator('#viewToggle').tap()
    assert((await state()) === 'half' && isDeepStrictEqual(await geometry(), before))
    assert(await page.locator('#sheet #viewPanel').isVisible())
    if (width > height) {
      assert(flat[0] === 0 && isDeepStrictEqual(await elevation(), flat))
      await page.locator('#viewGroups summary').first().tap()
      assert.deepEqual(await elevation(), preview)
      await page.locator('#sheetHandle').press('ArrowUp')
      assert(isDeepStrictEqual(await elevation(), full) && isDeepStrictEqual(await geometry(), before))
      if (resting === 'preview') {
        await page.locator('#sheetHandle').press('ArrowDown')
        await page.mouse.move(x, y)
        await page.mouse.down()
        assert.deepEqual(await sweep(x, y, surface.y), inspector)
        await page.mouse.up()
      }
    }
    await dismiss()
    assert.deepEqual(await page.evaluate('document.activeElement.id'), 'viewToggle')
    const target = page.locator('#selectors [data-axis="3"][aria-pressed=false]')
    await target.press('Enter')
    assert((await state()) === 'collapsed' && isDeepStrictEqual(await geometry(), before))
    assert.deepEqual(
      await page.locator('#sheetHandle').textContent(),
      await page.locator('#structureName').textContent(),
    )
    await page.locator('#vertices .chosen').press('Enter')
    assert((await state()) === 'preview' && isDeepStrictEqual(await geometry(), before))
    await dismiss()
    assert(await page.evaluate('document.activeElement.matches("#vertices .chosen")'))
    const edge = page.locator('#geometry .hit[tabindex="0"]').first()
    await edge.press('Enter')
    assert((await state()) === 'half' && (await page.locator('#comparison').isVisible()))
    if (width > height) {
      assert.deepEqual(await elevation(), flat)
    }
    await dismiss()
    assert(await page.evaluate('document.activeElement.matches(".hit")'))
    await page.locator('#sheetHandle').tap()
    await page.locator('#sheetHandle').press('ArrowUp')
    await page.locator('#comparison [data-exit]').click()
    assert.deepEqual(await state(), 'collapsed')
  }
  console.log('Fixed geometry, swipe, keyboard and shared sheet passed')

  // Exercise interruptions using the actual animation clock.
  await setMotion(page, false)
  await page.evaluate(() => {
    const change = (i) =>
      document.querySelector('#selectors [data-axis="' + i + '"][aria-pressed=false]').click()
    change(0)
    change(1)
    change(2)
  })
  assert.deepEqual(await state(), 'collapsed')
  await page.locator('#drawing:not(.moving)').waitFor()
  assert.deepEqual(await state(), 'collapsed')
  await page.evaluate(() => {
    for (let i = 0; i < 3; i++) document.querySelector('#vertices button:not([hidden]):not(.chosen)').click()
  })
  assert.deepEqual(await state(), 'collapsed')
  await page.locator('#drawing:not(.moving)').waitFor()
  assert.deepEqual(await state(), 'preview')
  assert.deepEqual(
    await page.locator('#sheetHandle').textContent(),
    await page.locator('#structureName').textContent(),
  )
  await dismiss()
  await page.evaluate(() => {
    document.querySelector('#vertices button:not([hidden]):not(.chosen)').click()
    document.querySelector('#drawing').dispatchEvent(new WheelEvent('wheel', { deltaY: 10 }))
  })
  await page.locator('#drawing:not(.moving)').waitFor()
  assert.deepEqual(await state(), 'collapsed')
  console.log('Latest selection and camera cancellation passed')
}

async function checkSheetClearance({ newPage }, url) {
  const page = await newPage({ viewport: { width: 402, height: 874 }, reducedMotion: 'reduce' })
  await page.goto(url)
  await page.locator('#vertices .chosen').waitFor()
  await page.evaluate('document.fonts.ready')
  // Read actual text and surface bounds independently of the projected boxes.
  async function sample() {
    return await page.evaluate(() => {
      const $ = (s) => document.querySelector(s),
        box = (e) => e.getBoundingClientRect()
      const sheet = box($('#sheet')),
        stage = box($('#space')),
        drawing = $('#drawing')
      const overlap = sheet.left < stage.right - 0.1 && sheet.top < stage.bottom - 0.1
      const labels = [
        ...document.querySelectorAll('#vertices button:not([hidden]),#gizmo button span:last-child'),
      ]
      const ink = {}
      for (const el of labels) {
        const b = box(el),
          gap = sheet.top - b.bottom,
          css = getComputedStyle(el)
        const alpha = +css.opacity,
          base = +css.getPropertyValue('--visibility')
        ink[el.textContent] = alpha
        if (overlap && gap <= 0) {
          if (alpha !== 0) throw Error('Cut label ' + el.textContent + ' ' + gap)
          if (document.elementsFromPoint(b.x + b.width / 2, b.top + 1).includes(el))
            throw Error('Invisible hit ' + el.textContent)
        } else if ((!overlap || gap >= 7) && Math.abs(alpha - base) > 0.001)
          throw Error('Unobstructed label ' + el.textContent + ' ' + gap)
      }
      return {
        ink,
        top: sheet.top,
        frame: [
          drawing.dataset.pose,
          drawing.dataset.zoom,
          drawing.dataset.radius,
          ...labels.map((el) => [box(el).x, box(el).y]),
        ],
      }
    })
  }
  const handle = page.locator('#sheetHandle')
  for (const [projection, theme] of [
    ['cube', 'light'],
    ['nested', 'dark'],
  ]) {
    await page.emulateMedia({ colorScheme: theme })
    await page.locator(`[data-projection=${projection}]`).click()
    await page.locator('#viewToggle').click()
    for (const [w, h] of [
      [402, 874],
      [402, 681],
      [568, 320],
      [1440, 900],
      [402, 681],
    ]) {
      await page.setViewportSize({ width: w, height: h })
      await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
      await sample()
    }
    await page.locator('#viewClose').click()
    // Drag the operation inspector from its flush preview across both kinds
    // of label and back. The projected positions must not follow the sheet.
    await handle.click()
    const start = await sample()
    const b = await handle.boundingBox()
    const [x, y] = [b.x + 70, b.y + 18]
    await page.mouse.move(x, y)
    await page.mouse.down()
    for (const target of ['#gizmo [data-dim="0"][data-sign="1"] span:last-child', '#vertices .chosen']) {
      const [name, bottom] = await page
        .locator(target)
        .evaluate((e) => [e.textContent, e.getBoundingClientRect().bottom])
      const amounts = []
      for (const gap of [10, 5, 3, 0, 3, 5, 10]) {
        await page.mouse.move(x, y + bottom - start.top + gap)
        const s = await sample()
        assert.deepEqual(s.frame, start.frame)
        amounts.push(s.ink[name])
      }
      assert(
        isDeepStrictEqual(amounts, amounts.toReversed()) &&
          amounts[0] > amounts[1] &&
          amounts[1] > amounts[2] &&
          amounts[2] > amounts[3] &&
          amounts[3] === 0,
        JSON.stringify([name, amounts]),
      )
    }
    await page.mouse.up()
    await page.keyboard.press('Escape')
  }
  // Freeze a real snap, interrupt it with the close action and check that
  // both frames use their current edge, even though the destination changed.
  await setMotion(page, false)
  // A live MediaQueryList can change before its listener updates the sheet.
  // Establish the painted starting style before triggering either snap.
  await page.waitForFunction(
    () => {
      const sheet = document.querySelector('#sheet'),
        css = getComputedStyle(sheet)
      return (
        document.querySelector('#operations').dataset.sheet === 'collapsed' &&
        css.transitionProperty === '--opening' &&
        parseFloat(css.transitionDuration) > 0 &&
        +css.getPropertyValue('--opening') === 0
      )
    },
    { timeout: 5000 },
  )
  async function midway(button, fraction) {
    await page.evaluate(
      ([button, fraction]) => {
        document.getElementById(button).click()
        const sheet = document.querySelector('#sheet')
        const a = sheet.getAnimations().find((t) => t.transitionProperty === '--opening')
        if (!a)
          throw Error(
            'Missing --opening transition after ' +
              button +
              ', duration ' +
              getComputedStyle(sheet).transitionDuration,
          )
        a.pause()
        a.currentTime = a.effect.getTiming().duration * fraction
      },
      [button, fraction],
    )
    await page.evaluate('new Promise(r=>requestAnimationFrame(r))')
    return sample()
  }
  const rest = await sample()
  const opening = await midway('viewToggle', 0.8)
  const closing = await midway('viewClose', 0.2)
  assert(
    opening.top < closing.top &&
      closing.top < rest.top &&
      isDeepStrictEqual(opening.frame, closing.frame) &&
      isDeepStrictEqual(closing.frame, rest.frame),
  )
  await page.close()
  console.log('Live sheet clearance, label hits, resizing and interrupted motion passed')
}

async function checkTitle({ newPage, engine }, url) {
  const page = await newPage({
    viewport: { width: 402, height: 681 },
    reducedMotion: 'no-preference',
    colorScheme: 'dark',
  })
  await page.goto(url)
  await page.locator('#vertices .chosen').waitFor()
  const handle = page.locator('#sheetHandle')
  await page.evaluate('document.fonts.ready')
  await page.evaluate('Promise.all(document.getAnimations().map(a=>a.finished))')
  async function sample() {
    return await page.evaluate(() => {
      const $ = (s) => document.querySelector(s),
        box = (s) => $(s).getBoundingClientRect()
      const name = box('#structureName'),
        sheet = box('#sheet'),
        css = getComputedStyle($('#structureName'))
      return [
        parseFloat(css.fontSize),
        name.left,
        name.top - sheet.top,
        innerHeight - sheet.top,
        box('#meaning').top - sheet.top,
        +getComputedStyle($('#sheetHandle span')).opacity,
        box('#drawing').toJSON(),
        box('#formulaArrow').x,
        box('#formulaArrow').y - sheet.y,
        parseFloat(getComputedStyle($('#formula')).fontSize),
      ]
    })
  }
  // A heading can look separated while its grid item covers the formula.
  // Check the two boxes even in a focused sheet run, before opening it.
  async function clearsEquation() {
    assert(
      await page.evaluate(
        () =>
          document.querySelector('#structureName').getBoundingClientRect().right + 3 <=
          document.querySelector('#equation').getBoundingClientRect().left,
      ),
    )
  }
  await clearsEquation()
  const name = page.locator('#structureName')
  await name.evaluate((el) => (el.style.justifySelf = 'stretch'))
  await reject(clearsEquation)
  await name.evaluate((el) => el.style.removeProperty('justify-self'))
  await clearsEquation()
  const first = await sample()
  const travel =
    (await page.evaluate("innerHeight-document.querySelector('#space').getBoundingClientRect().bottom")) -
    first[3]
  assert(first[0] > 0 && first[5] === 0 && (await handle.textContent()) === 'Apply', JSON.stringify(first))
  function expanding(samples) {
    // One heading follows the sheet on the way up and back down.
    assert(
      samples
        .slice(1)
        .map((b, i) => [samples[i], b])
        .every(([a, b]) => a[0] < b[0] && a[2] < b[2]),
      JSON.stringify(samples),
    )
  }
  const drag = [first]
  if (page.context().browser().browserType().name() === 'chromium') {
    const session = await page.context().newCDPSession(page)
    const obj = (
      await session.send('Runtime.evaluate', { expression: "document.getElementById('sheetHandle')" })
    ).result
    const node = (await session.send('Accessibility.getPartialAXTree', { objectId: obj.objectId })).nodes[0]
    assert(node.name.value === 'Apply' && node.description.value === 'F a × F b → F (a × b)')
    await session.detach()
  }
  const b = await handle.boundingBox()
  const [x, y] = [b.x + 80, b.y + 18]
  await page.mouse.move(x, y)
  await page.mouse.down()
  let s
  for (const dy of [24, 65, 113, 65, 24]) {
    await page.mouse.move(x, y - dy)
    s = await sample()
    drag.push(s)
    assert(Math.abs(s[1] - first[1]) < 0.2 && first[2] < s[2] && s[2] < s[4], JSON.stringify(s))
    assert(
      Math.abs(s[4] - first[4]) < 0.2 && isDeepStrictEqual(s.slice(5, 7), first.slice(5, 7)),
      JSON.stringify(s),
    )
    assert(s[7] <= first[7] + 0.2 && s[8] > first[8] && first[9] <= s[9], JSON.stringify(s))
  }
  expanding(drag.slice(0, 4))
  expanding(drag.slice(3).reverse())
  await page.mouse.move(x, y)
  await page.mouse.up()
  await page.keyboard.press('Escape')
  await page.evaluate('Promise.all(document.getAnimations().map(a=>a.finished))')
  // Sample the native sheet transition without relying on wall-clock sleeps.
  async function midway(button) {
    await page.evaluate((button) => {
      document.getElementById(button).click()
      for (const a of document.querySelector('#sheet').getAnimations()) {
        a.pause()
        a.currentTime = a.effect.getTiming().duration * 0.4
      }
    }, button)
    const s = await sample()
    const t = (s[3] - first[3]) / travel
    assert(
      0 < t && t < 1 && Math.abs(s[4] - first[4]) < 0.2 && isDeepStrictEqual(s.slice(5, 7), first.slice(5, 7)),
      JSON.stringify(s),
    )
    return s
  }
  const opened = await midway('sheetHandle')
  const closed = await midway('sheetClose')
  expanding([first, closed, opened])
  assert(
    first[8] < closed[8] && closed[8] < opened[8] && first[7] >= closed[7] && closed[7] > opened[7],
    JSON.stringify([closed, opened]),
  )
  await page.evaluate('document.getAnimations().forEach(a=>a.finish())')
  assert(Math.abs((await sample())[0] - first[0]) < 0.01)
  await handle.press('Enter')
  await page.evaluate('Promise.all(document.getAnimations().map(a=>a.finished))')
  assert(
    (await sample())[0] > opened[0] &&
      (await page
        .getByRole('heading', { name: 'Apply pairs results from both inputs.', exact: true })
        .count()) === 1,
  )
  assert((await handle.getAttribute('aria-description')) == null)
  assert.deepEqual((await page.locator('#formula').ariaSnapshot()).split('F a × F b → F (a × b)').length - 1, 1)
  assert.deepEqual(
    await page.locator('#structureName').evaluate((el) => {
      const selection = getSelection()
      selection.selectAllChildren(el)
      return selection.toString()
    }),
    'Apply',
  )
  await page.close()
  console.log('One native heading follows sheet travel, reversals and interrupted snaps')
}

async function checkPreview(page) {
  await page.clock.install()
  const sizes = [
    [320, 568],
    [375, 667],
    [402, 681],
    [402, 699],
    [402, 700],
    [402, 874],
    [568, 320],
    [756, 352],
    [874, 402],
    [768, 1024],
  ]
  for (const [i, [w, h]] of sizes.entries()) {
    // Each visit writes 16 shared URLs. Stay under WebKit's history limit.
    if (i % 4 === 0) {
      await openOperations(page, `preview=${i}`, [w, h])
      await page.locator('[data-projection=nested]').click()
    } else {
      await page.setViewportSize({ width: w, height: h })
    }
    await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
    // Playwright's animation clock can advance two synthetic frames
    // before WebKit delivers the native ResizeObserver callback. Check
    // the measured stop, independent of the sheet state under test.
    await page.waitForFunction(
      ([width, height]) => {
        const el = (id) => document.getElementById(id)
        const stop = Number(el('sheet').style.getPropertyValue('--full-stop'))
        const expected = el('operations').getBoundingClientRect().height - el('sheetBar').offsetHeight - 1
        return innerWidth === width && innerHeight === height && Math.abs(stop - expected) < 0.1
      },
      [w, h],
      { timeout: 5000 },
    )
    if (
      [
        [756, 352],
        [874, 402],
      ].some((v) => isDeepStrictEqual(v, [w, h]))
    ) {
      assert.deepEqual(
        await page.locator('#operations').getAttribute('data-sheet'),
        'preview',
        JSON.stringify([w, h]),
      )
      assert(
        (await page.locator('#sheet').boundingBox()).y >=
          (await page.locator('#selectors').evaluate((e) => e.getBoundingClientRect().bottom)),
      )
    } else {
      await page.locator('#sheetHandle').tap()
    }
    // Changing a node from the open summary must not collapse the surface.
    let result = await page.evaluate(() => {
      const $ = (s) => document.querySelector(s),
        rect = (s) => $(s).getBoundingClientRect()
      const stage = rect('#space'),
        sheet = rect('#sheet')
      const pose = () => JSON.stringify([rect('#drawing'), rect('#gizmo'), $('#drawing').dataset.pose])
      const fixed = pose()
      if (innerHeight > innerWidth ? Math.abs(sheet.top - stage.bottom) > 0.2 : sheet.left < stage.right - 0.2)
        return ['stage', stage, sheet]
      if (getComputedStyle($('#sheetHandle span')).opacity != '0' || rect('#study').height)
        return 'extra content'
      const seen = new Set()
      const arrow = rect('#formulaArrow')
      for (const b of document.querySelectorAll('#vertices button:not([hidden])')) {
        b.click()
        if (
          $('#operations').dataset.sheet !== 'preview' ||
          sheet.top !== rect('#sheet').top ||
          fixed !== pose()
        )
          return 'reopened'
        const name = $('#structureName').textContent
        seen.add(name)
        const pos = rect('#formulaArrow')
        if (Math.abs(arrow.left - pos.left) > 0.2 || Math.abs(arrow.top - pos.top) > 0.2)
          return [name, 'arrow moved', arrow, pos]
        if ($('#copyFormula').dataset.copy !== $('#equation').textContent) return 'copy'
        const gap = rect('#copyFormula svg').left - rect('#equation').right
        if (
          gap < 8 ||
          Math.abs(rect('#copyFormula').right - rect('#derived').right) > 0.2 ||
          Math.abs(rect('#meaning').left - rect('#equation').left) > 0.2
        )
          return [name, 'formula alignment', gap]
        if (rect('#equation').bottom + 26.5 > innerHeight) return [name, 'orbit clearance']
        for (const s of ['#structureName', '#classLink', '#meaning', '#equation']) {
          const r = rect(s)
          if (
            r.top < sheet.top ||
            r.bottom > innerHeight ||
            r.left < sheet.left ||
            r.right > sheet.right ||
            $(s).scrollWidth > $(s).clientWidth + 1
          )
            return [name, s, r]
        }
      }
      return seen.size
    })
    assert.deepEqual(result, 16, JSON.stringify([w, h, result]))
    if (
      [
        [320, 568],
        [568, 320],
        [402, 681],
      ].some((v) => isDeepStrictEqual(v, [w, h]))
    ) {
      // Follow a full exchange inside the clip of the open summary.
      await page.locator('#vertices [data-point="id-product.id-product"]').evaluate((b) => b.click())
      result = await sampleMotion(page, async () => {
        const $ = (s) => document.querySelector(s)
        const bounds = (s) => $(s).getBoundingClientRect()
        const deadline = performance.now() + 10000
        const frame = () => {
          if (performance.now() > deadline) throw Error('Summary motion did not settle')
          return new Promise(requestAnimationFrame)
        }
        const set = (key, value) => {
          const input = $('#view-' + key)
          input.value = value
          input.dispatchEvent(new Event('input', { bubbles: true }))
        }
        // Exercise real motion without racing a change of media query.
        // Leave enough samples near the peak even on loaded runners.
        set('transitions', 'On')
        set('speed', 0.5)
        await frame()
        await frame()
        const start = bounds('#formulaArrow')
        $('#vertices [data-point="dual-sum.dual-product"]').click()
        let peak = 0,
          frames = 0,
          clearance = Infinity
        do {
          await frame()
          frames++
          const b = bounds('.expression.outer'),
            arrow = bounds('#formulaArrow')
          const floor = Math.min(innerHeight, bounds('#inspector').bottom)
          if (Math.abs(arrow.x - start.x) > 0.2 || Math.abs(arrow.y - start.y) > 0.2)
            return ['arrow moved', start, arrow]
          clearance = Math.min(clearance, floor - b.bottom)
          peak = Math.max(peak, b.bottom - bounds('#equation').bottom)
        } while ($('#drawing').classList.contains('moving'))
        set('speed', 1)
        set('transitions', 'System')
        if (clearance < 2) return ['orbit clearance', clearance]
        if (peak <= 18) return ['missed crossing', peak, frames]
        if ($('#operations').dataset.sheet !== 'preview') return 'closed preview'
      })
      assert(result == null, JSON.stringify([w, h, result]))
    }
    if (w === 402 && h === 681) {
      await page.locator('#vertices [data-point="id-product.id-product"]').evaluate((b) => b.click())
      await page.evaluate(() => {
        window.stops = []
        new MutationObserver((records) => window.stops.push(...records.map((r) => r.oldValue))).observe(
          document.querySelector('#operations'),
          {
            attributeFilter: ['data-sheet'],
            attributeOldValue: true,
          },
        )
      })
      for (const name of ['Alt', 'Apply']) {
        await page.getByText(name, { exact: true }).and(page.locator('#vertices button')).tap()
        assert.deepEqual(await page.locator('#structureName').textContent(), name)
        assert.deepEqual(await page.locator('#operations').getAttribute('data-sheet'), 'preview')
      }
      assert(await page.evaluate('stops.every(s=>s==="preview")'))
    }
    await page.locator('#sheetClose').tap()
    await page.locator('[data-axis="3"][aria-pressed=false]').tap()
    assert.deepEqual(await page.locator('#operations').getAttribute('data-sheet'), 'collapsed')
  }
  console.log('Stable operation previews and unclipped summaries across phone and tablet sizes passed')
}

export default async function (context) {
  const { newPage, url, run } = context
  let page
  try {
    await run('sheet', async () => {
      page = await newPage({
        baseURL: url,
        viewport: { width: 1440, height: 960 },
        hasTouch: true,
        reducedMotion: 'reduce',
      })
      await loadCube(page, url)
      await checkSheet(page)
    })
    await run('sheet_clearance', async () => {
      await checkSheetClearance(context, url)
    })
    await run('title', async () => {
      await checkTitle(context, url)
    })
    await run('preview', async () => {
      await checkPreview(page)
    })
  } finally {
    await page?.close()
  }
}
