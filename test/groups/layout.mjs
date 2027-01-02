import assert from 'node:assert/strict'
import { isDeepStrictEqual } from 'node:util'
import { openOperations } from '../drawing.mjs'

async function checkBreakpoints(page) {
  await openOperations(page, 'resize')
  await page.locator('[data-axis="0"][data-value=Sum]').click()
  const drawing = page.locator('#drawing')
  await drawing.press('ArrowRight')
  await drawing.press('+')
  async function state() {
    return await page.evaluate(() =>
      ['pose', 'zoom']
        .map((k) => document.querySelector('#drawing').dataset[k])
        .concat(document.querySelector('#vertices .chosen').textContent, location.hash),
    )
  }
  const fixed = await state()
  assert(fixed[2] === 'Alt' && Number(fixed[1]) > 1)
  const cases = [
    [1024, 1023, 'side'],
    [1024, 1024, 'side'],
    [1024, 1025, 'side'],
    [900, 900, 'side'],
    [820, 900, 'side'],
    [819, 900, 'stack'],
    [768, 1024, 'stack'],
    [820, 900, 'side'],
    [900, 548, 'side'],
    [900, 547, 'compact'],
    [874, 402, 'compact'],
    [756, 352, 'compact'],
    [559, 340, 'compact'],
    [512, 402, 'compact'],
    [511, 402, 'stack'],
    [402, 874, 'stack'],
    [1440, 900, 'side'],
  ]
  for (const [w, h, expected] of cases) {
    await page.setViewportSize({ width: w, height: h })
    await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
    const mode = await page.evaluate(() => {
      const box = (s) => document.querySelector(s).getBoundingClientRect()
      const stage = box('#space'),
        selectors = box('#square')
      if (
        document.documentElement.scrollHeight > innerHeight + 1 ||
        stage.right > innerWidth + 0.1 ||
        stage.bottom > innerHeight + 0.1
      )
        return 'overflow'
      if (!box('#sheetHandle').height) return stage.width >= 480 && selectors.width >= 340 ? 'side' : 'cramped'
      return selectors.top >= stage.bottom - 0.1 ? 'stack' : 'compact'
    })
    assert(isDeepStrictEqual(mode, expected) && isDeepStrictEqual(await state(), fixed))
  }
  console.log('Sidebar, stacked controls and short-window sheet keep the same selection, orbit and zoom')
}

async function checkPartialOverlap(page) {
  await openOperations(page, 'compass-fade')
  await page.locator('.current .dial').click()
  await page.locator('[data-axis="3"][data-value=Sum]').click()
  // Isolate this pair. At narrow widths a second name can enter the
  // clearance zone just as SumApply fades, keeping the compass dim.
  const labels = page.locator('#view-labels')
  await labels.selectOption('Selected', { force: true })
  for (const [w, h] of [
    [402, 681],
    [375, 667],
    [320, 568],
  ]) {
    await page.setViewportSize({ width: w, height: h })
    await page.locator('#drawing').press('Home')
    await page.mouse.move(Math.floor(w / 2), 165)
    await page.mouse.down()
    const samples = []
    for (const dy of [108, 112, 116, 120, 112]) {
      await page.mouse.move(Math.floor(w / 2), 165 + dy)
      samples.push(
        await page.evaluate(async () => {
          await new Promise(requestAnimationFrame)
          const name = document.querySelector('#vertices .chosen')
          const tip = document.querySelector('#gizmo [data-dim="1"][data-sign="1"] span:last-child')
          if (name.textContent !== 'SumApply' || tip.textContent !== 'Dom.\nDual') throw Error('wrong labels')
          const a = name.getBoundingClientRect(),
            b = tip.getBoundingClientRect()
          return [
            +getComputedStyle(name).opacity,
            +getComputedStyle(tip).opacity,
            Math.min(a.right, b.right) - Math.max(a.left, b.left),
            Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top),
          ]
        }),
      )
    }
    await page.mouse.up()
    // Font metrics affect coverage. At 112px the tip should still
    // yield as much as at 108px, despite the cube name fading.
    const [ink, low, dx, dy] = samples[1]
    assert(dx > 6 && dy > 6 && 0.4 < ink && ink < 0.65 && samples[0][0] > 0.7, JSON.stringify([w, h, samples]))
    assert(Math.abs(low - samples[0][1]) < 0.03 && low < 0.3, JSON.stringify([w, h, samples]))
    // Recover gradually, then retrace the fade on reversal.
    assert(
      low < samples[2][1] && samples[2][1] < samples[3][1] && samples[3][1] > 0.65,
      JSON.stringify([w, h, samples]),
    )
    assert(Math.abs(samples[4][1] - low) < 0.01, JSON.stringify([w, h, samples]))
  }
  await labels.selectOption('All', { force: true })
}

async function checkOverlaps(page) {
  await openOperations(page, 'overlap')
  await page.mouse.move(1, 1)
  for (const [w, h] of [
    [402, 681],
    [756, 352],
  ]) {
    await page.setViewportSize({ width: w, height: h })
    await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
    const result = await page.evaluate(() => {
      const $ = (s) => document.querySelector(s),
        all = (s) => [...document.querySelectorAll(s)]
      const key = (k) => $('#drawing').dispatchEvent(new KeyboardEvent('keydown', { key: k, cancelable: true }))
      const turn = (i, j) => {
        key('Home')
        for (let n = 0; n < j; n++) key('ArrowUp')
        for (let n = 0; n < i; n++) key('ArrowRight')
      }
      const opacity = (el) => +getComputedStyle(el).opacity
      const chart = (c) => {
        if ($('#chartPicker').dataset.system !== c) $('.current .dial').click()
      }
      const select = (pr, tensor, c) => {
        $('[data-projection=' + pr + ']').click()
        $('[data-axis="3"][data-value=' + tensor + ']').click()
        chart(c)
      }
      // Deliberately overlap the actual boxes. A pass must come from
      // contrast, never from moving a name out of the test region.
      const check = (i, j, name, other) => {
        turn(i, j)
        const find = (text) =>
          all('#vertices button,#gizmo button span:last-child').find((el) => el.textContent === text)
        const a = find(name),
          b = find(other)
        const first = a.getBoundingClientRect(),
          second = b.getBoundingClientRect()
        const dx = Math.min(first.right, second.right) - Math.max(first.left, second.left)
        const dy = Math.min(first.bottom, second.bottom) - Math.max(first.top, second.top)
        const near = b.closest('#gizmo') || +a.style.zIndex > +b.style.zIndex ? a : b
        const far = near === a ? b : a
        // A centre-plane name now has about 82% contrast, while
        // the compass must still yield to its full measured box.
        const minimum = far.closest('#gizmo') ? 0.82 : 0.95
        if (dx < 12 || dy < 7 || opacity(near) < minimum || opacity(far) > 0.08)
          return [name, other, dx, dy, opacity(near), opacity(far)]
      }
      let error
      if (innerWidth === 402) {
        select('nested', 'Sum', 'operational')
        error = check(32, 6, 'SumUndecide', 'SumDivise')
      } else {
        select('cube', 'Sum', 'operational')
        error = check(20, 1, 'SumUndecide', 'SumAlt')
        select('cube', 'Sum', 'categorical')
        error ||= check(0, 5, 'SumUndivise', 'Cod.\nId')
      }
      if (error) return error
      for (const pr of ['nested', 'cube'])
        for (const tensor of ['Product', 'Sum'])
          for (const c of ['operational', 'categorical']) {
            select(pr, tensor, c)
            key('Home')
            const state = () =>
              all('#vertices button:not([hidden]),#gizmo button span:last-child').map((el) => [
                el.style.transform,
                opacity(el),
              ])
            const initial = JSON.stringify(state())
            for (let n = 0; n < 35; n++) {
              key('ArrowRight')
              if (!state().every(([, a]) => a >= 0 && a <= 1)) return 'invalid alpha'
            }
            key('Home')
            if (initial !== JSON.stringify(state())) return 'history-dependent name'
          }
    })
    assert(result == null, JSON.stringify([w, h, result]))
  }
  console.log('Nonadjacent names, compass priority and repeatable full turns passed')
}

async function checkStage(page) {
  await openOperations(page, 'stage')
  let header = null
  for (const [w, h] of [
    [320, 568],
    [568, 320],
    [402, 681],
    [402, 699],
    [402, 700],
    [402, 874],
    [756, 352],
    [874, 402],
    [768, 1024],
    [900, 900],
    [1024, 768],
    [1024, 1023],
    [1024, 1024],
    [1440, 900],
    [1440, 1032],
    [1920, 1080],
    [1920, 1477],
    [2560, 1440],
  ]) {
    await page.setViewportSize({ width: w, height: h })
    await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
    const info = await page.evaluate(() => {
      const box = (e) => e.getBoundingClientRect()
      const nav = [...document.querySelectorAll('.top nav button')]
      const top = box(document.querySelector('.top'))
      const header = ['.brand', 'nav', '.actions'].map((s) => box(document.querySelector(s)))
      const stage = box(document.querySelector('#space'))
      const canvas = box(document.querySelector('#drawing'))
      const error = (message) => ({ error: message })
      if (document.querySelector('#operations.stacked')) {
        const toolbar = box(document.querySelector('.spaceToolbar'))
        const controls = box(document.querySelector('#selectors'))
        if (Math.abs(toolbar.left - controls.left) > 0.2 || Math.abs(toolbar.right - controls.right) > 0.2)
          return error('toolbar gutters')
      }
      if (
        header.some(
          (r, i) =>
            r.left < (i ? header[i - 1].right : 0) ||
            r.right > innerWidth + 0.1 ||
            Math.abs(r.top + r.bottom - top.top - top.bottom) > 1.1,
        )
      )
        return error('header overlap')
      if (
        nav.map((b) => b.id).join() !== 'toOperations,toOrion,toGemini,toFrontier' ||
        nav.map((b) => b.textContent.trim()).join() !== 'Atlas,Orion,Gemini,Frontier' ||
        nav.some(
          (b) =>
            !b.textContent.trim() ||
            b.scrollWidth > b.clientWidth + 1 ||
            (innerWidth <= 780 &&
              (parseFloat(getComputedStyle(b).fontSize) < 11 || box(b.querySelector('svg')).width < 18)),
        )
      )
        return error('navigation')
      const frontier = nav.at(-1).querySelector('svg')
      const [horizon, star] = [...frontier.querySelectorAll('path')].map((p) => p.getBBox())
      if (
        !star ||
        horizon.width < 18 ||
        star.height < 10 ||
        star.y + star.height > horizon.y ||
        Math.abs(star.x + star.width / 2 - 12) > 0.1
      )
        return error('Frontier rising star')
      if (
        Math.abs(canvas.left + canvas.right - stage.left - stage.right) > 0.1 ||
        Math.abs(canvas.top + canvas.bottom - stage.top - stage.bottom) > 0.1 ||
        document.documentElement.scrollHeight > innerHeight + 1
      )
        return error('stage')
      const tools = [...document.querySelectorAll('.spaceToolbar > *')].map(box)
      if (tools.some((b, i) => b.left < (i ? tools[i - 1].right : stage.left) || b.right > stage.right))
        return error('toolbar overlap')
      return {
        header: header.concat(nav.map(box)).map((r) => [r.x, r.y, r.width, r.height]),
        x: Math.round((tools[0].right + tools[1].left) / 2),
        top: stage.top + 3,
        bottom: stage.bottom - 5,
      }
    })
    assert(!Object.hasOwn(info, 'error'), JSON.stringify([w, h, info]))
    if (w === 402) {
      if (header) {
        assert.deepEqual(header, info.header, JSON.stringify([h, header, info]))
      }
      header = info.header
    }
    if (![320, 402, 756, 1920].includes(w) || [699, 700].includes(h)) {
      continue
    }
    const drawing = page.locator('#drawing')
    const reset = page.locator('#cameraReset')
    assert((await reset.locator('svg').count()) === 1 && (await reset.textContent()) === 'Reset')
    await page.mouse.move(0, 0)
    assert(await reset.evaluate((b) => b.classList.contains('home') && +getComputedStyle(b).opacity < 1))
    await drawing.press('+')
    assert(await reset.evaluate((b) => !b.classList.contains('home') && +getComputedStyle(b).opacity === 1))
    await drawing.press('0')
    const before = await drawing.getAttribute('data-pose')
    const radius = await drawing.getAttribute('data-radius')
    for (const y of [info.top, info.top + 18, info.bottom]) {
      const x = info.x
      await page.mouse.move(x, y)
      await page.mouse.down()
      await page.mouse.move(x + 25, y, { steps: 3 })
      await page.mouse.up()
      await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
      assert.notDeepEqual(await drawing.getAttribute('data-pose'), before, JSON.stringify([w, h, x, y]))
      assert.deepEqual(await drawing.getAttribute('data-radius'), radius)
      assert(await reset.evaluate((b) => !b.classList.contains('home')))
      await reset.click()
      assert(await reset.evaluate((b) => b.classList.contains('home')))
      assert.deepEqual(await drawing.getAttribute('data-pose'), before)
    }
    assert.deepEqual(
      await page.locator('#operations').getAttribute('data-sheet'),
      w === 756 ? 'preview' : 'collapsed',
    )
  }
  console.log('Compact navigation, stable browser-chrome resizing and full-stage orbit passed')
}

async function checkSmallControls(page) {
  await openOperations(page, 'small', [568, 320])
  await page.locator('[data-projection=nested]').tap()
  for (const chart of ['operational', 'categorical']) {
    if (!isDeepStrictEqual(await page.locator('#chartPicker').getAttribute('data-system'), chart)) {
      await page.locator('.current .dial').tap()
    }
    for (let axis = 0; axis < 4; axis++) {
      for (const side of [1, 0]) {
        const inactive = page.locator(`[data-axis="${axis}"][aria-pressed=false]`)
        const label = await inactive.getAttribute('aria-label')
        const rect = await inactive.boundingBox()
        assert(rect.width >= 24 && rect.height >= 38, JSON.stringify(rect))
        const x = rect.x + (side ? rect.width - 2 : 2)
        await page.touchscreen.tap(x, rect.y + rect.height / 2)
        const selected = page.locator(`[data-axis="${axis}"][aria-pressed=true]`)
        assert.deepEqual(await selected.getAttribute('aria-label'), label)
        assert.deepEqual(await page.locator('#operations').getAttribute('data-sheet'), 'collapsed')
      }
    }
  }
  await page.locator('.current .dial').tap()
  await page.setViewportSize({ width: 390, height: 844 })
  await page.locator('[data-axis="3"][data-value=Sum]').tap()
  await page.mouse.move(1, 1)
  await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
  function name(s) {
    return page.getByText(s, { exact: true }).and(page.locator('#vertices button'))
  }
  async function alpha(el) {
    return el.evaluate((el) => +getComputedStyle(el).opacity)
  }
  const [near, rear] = [name('SumAlt'), name('SumUnalt')]
  const rearOpacity = await alpha(rear)
  const nearOpacity = await alpha(near)
  assert(0.6 < rearOpacity && rearOpacity < nearOpacity && nearOpacity > 0.9)
  const position = await rear.boundingBox()
  await rear.focus()
  assert.deepEqual(await rear.boundingBox(), position)
  assert.deepEqual(await page.locator('#operations').getAttribute('data-sheet'), 'collapsed')
  await rear.blur()
  for (const [width, height] of [
    [320, 568],
    [402, 681],
    [756, 352],
  ]) {
    await page.setViewportSize({ width, height })
    for (const chart of ['operational', 'categorical']) {
      if (!isDeepStrictEqual(await page.locator('#chartPicker').getAttribute('data-system'), chart)) {
        await page.locator('.current .dial').tap()
      }
      await page.mouse.move(1, 1)
      await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
      // At home the four near names occupy separate boxes in either chart.
      assert(
        await page.evaluate(() => {
          const dots = [...document.querySelectorAll('#skeleton circle[data-layer=Sum]')]
          const near = dots.filter((dot) => +dot.style.getPropertyValue('--depth') > 0)
          const names = near.map((dot) =>
            document.querySelector('#vertices [data-point="' + dot.dataset.point + '"]'),
          )
          if (names.length !== 4 || names.some((el) => +getComputedStyle(el).opacity < 0.82)) return false
          const boxes = names.map((el) => el.getBoundingClientRect())
          return boxes.every((a) =>
            boxes.every(
              (b) =>
                a === b || a.bottom <= b.top || b.bottom <= a.top || a.right <= b.left || b.right <= a.left,
            ),
          )
        }),
        JSON.stringify([width, height, chart]),
      )
    }
  }
  console.log('Landscape touch edges and inner label depth contrast passed')
}

export default async function (context) {
  const { newPage, url, run } = context
  let page
  try {
    await run('breakpoints', async () => {
      page = await newPage({
        baseURL: url,
        viewport: { width: 1440, height: 960 },
        hasTouch: true,
        reducedMotion: 'reduce',
      })
      await checkBreakpoints(page)
    })
    await run('partial_overlap', async () => {
      await checkPartialOverlap(page)
    })
    await run('overlaps', async () => {
      await checkOverlaps(page)
    })
    await run('stage', async () => {
      await checkStage(page)
    })
    await run('small_controls', async () => {
      await checkSmallControls(page)
    })
  } finally {
    await page?.close()
  }
}
