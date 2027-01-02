import { storageKey } from '../../dist/settings.js'
import assert from 'node:assert/strict'
import { isDeepStrictEqual } from 'node:util'
import { freshDocument } from '../checks.mjs'
import { setMotion } from '../drawing.mjs'

async function checkAdjustments({ newPage }, url) {
  const page = await newPage({ hasTouch: true, reducedMotion: 'reduce' })
  await page.goto(url)
  await page.locator('#vertices .chosen').waitFor()
  async function snapshot() {
    return await page.evaluate(() => {
      const $ = (s) => document.querySelector(s),
        rect = (s) => $(s).getBoundingClientRect()
      const drawing = $('#drawing')
      return [
        rect('#space'),
        rect('#gizmo'),
        drawing.dataset.pose,
        drawing.dataset.zoom,
        $('#vertices .chosen').dataset.point,
        location.hash,
      ]
    })
  }
  function group(text) {
    return page.locator('#viewGroups summary').and(page.getByText(text, { exact: true }))
  }
  const panel = page.locator('#viewPanel')
  for (const [i, [w, h]] of [
    [320, 568],
    [402, 681],
    [568, 320],
    [756, 352],
    [402, 874],
  ].entries()) {
    await page.setViewportSize({ width: w, height: h })
    await page.emulateMedia({ colorScheme: i % 2 ? 'dark' : 'light' })
    await page.locator('#operations.compact').waitFor()
    await page.locator(i % 2 ? '[data-projection=nested]' : '[data-projection=cube]').tap()
    await page.locator('#drawing').press('ArrowRight')
    await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
    const before = await snapshot()
    await page.locator('#viewToggle').tap()
    if ([320, 402].includes(w)) {
      assert(
        await panel.evaluate((el) => {
          const boxes = [...el.querySelectorAll('details:not([hidden]) summary')].map((e) =>
            e.getBoundingClientRect(),
          )
          const bottom = el.querySelector('footer').getBoundingClientRect().bottom
          return (
            boxes.length >= 7 &&
            Math.abs(innerHeight - bottom - parseFloat(getComputedStyle(el).paddingBottom)) < 1 &&
            !el.closest('#sheet').matches('.moreAbove,.moreBelow') &&
            boxes[0].top === boxes[1].top &&
            boxes[1].left >= boxes[0].right &&
            boxes.every((b) => b.height >= 42 && b.bottom <= innerHeight) &&
            el.scrollHeight <= el.clientHeight + 1 &&
            el.scrollWidth <= el.clientWidth
          )
        }),
      )
    }
    await group('Faces').tap()
    assert.deepEqual(await page.locator('#operations').getAttribute('data-sheet'), 'preview')
    const stage = before[0]
    const sheet = await page.locator('#sheet').boundingBox()
    assert(w < h ? Math.abs(sheet.y - stage.bottom) < 0.5 : sheet.x >= stage.right - 0.5)
    assert.deepEqual(await page.locator('#viewGroups details:visible').count(), 1)
    const slider = page.locator('#view-faceOpacity')
    const b = await slider.boundingBox()
    assert(b.height >= 40 && b.y + b.height <= h)
    const old = await slider.inputValue()
    await page.touchscreen.tap(b.x + b.width * (Math.trunc(old) > 50 ? 0.32 : 0.72), b.y + 7)
    assert(!isDeepStrictEqual(await slider.inputValue(), old) && isDeepStrictEqual(await snapshot(), before))
    assert.deepEqual(await page.locator('#sheet').boundingBox(), sheet)
    assert(
      await page.evaluate(() => {
        const value = +document.querySelector('#view-faceOpacity').value
        return (
          JSON.parse(localStorage['functorium.view.v1']).settings.faceOpacity === value &&
          [...document.querySelectorAll('#skeleton polygon')].some(
            (p) => p.style.display !== 'none' && Math.abs(+p.style.fillOpacity - value / 100) < 0.001,
          )
        )
      }),
    )
    await page.locator('#viewBack').tap()
    assert(await group('Faces').evaluate((el) => document.activeElement === el))
    await group('Motion').press('Enter')
    const animations = page.locator('#view-transitions')
    await animations.selectOption('On')
    assert(await page.locator('#view-speed').isVisible())
    await animations.selectOption('System')
    await page.locator('#viewBack').tap()
    await group('Vertices & edges').press('Enter')
    const overflowing = await panel.evaluate((el) => el.scrollHeight > el.clientHeight + 1)
    if (overflowing) {
      await page.locator('#sheet.moreBelow:not(.moreAbove)').waitFor()
      await panel.evaluate((el) => (el.scrollTop = el.scrollHeight))
      await page.locator('#sheet.moreAbove:not(.moreBelow)').waitFor()
    }
    const previewScroll = await panel.evaluate((el) => el.scrollTop)
    assert(isDeepStrictEqual(previewScroll > 0, overflowing) && isDeepStrictEqual(await snapshot(), before))
    await page.locator('#sheetHandle').press('ArrowUp')
    assert.deepEqual(await page.locator('#operations').getAttribute('data-sheet'), 'expanded')
    assert(await page.locator('#viewRestore').isVisible())
    await page.locator('#sheetHandle').press('ArrowDown')
    assert((await page.locator('#viewBack').isVisible()) && isDeepStrictEqual(await snapshot(), before))
    assert(Math.abs((await panel.evaluate((el) => el.scrollTop)) - previewScroll) < 1)
    if (w === 402) {
      for (const [x, y] of [
        [844, 390],
        [402, 681],
      ]) {
        await page.setViewportSize({ width: x, height: y })
        await page.waitForFunction((stack) => document.querySelector('#square').inert === stack, x < y)
        assert(await page.locator('#viewBack').isVisible())
        assert.deepEqual(await page.locator('#sheetHandle').textContent(), 'Vertices & edges')
      }
    }
    await page.keyboard.press('Escape')
    assert.deepEqual(await page.evaluate('document.activeElement.id'), 'viewToggle')
  }
  await page.close()
  console.log('Single-group preview, live sliders, scrolling, expansion and return passed')
}

async function checkSettingsCamera({ newPage }, url) {
  const page = await newPage({ hasTouch: true, reducedMotion: 'reduce' })
  const [drawing, panel] = [page.locator('#drawing'), page.locator('#viewPanel')]
  async function state() {
    return await panel.evaluate((panel) => {
      const $ = (s) => document.querySelector(s)
      let opacity = 1
      for (let e = panel; e; e = e.parentElement) opacity *= +getComputedStyle(e).opacity
      return {
        hidden: panel.hidden,
        scroll: panel.scrollTop,
        opacity,
        sheet: $('#operations').dataset.sheet,
        groups: [...panel.querySelectorAll('details')].map((d) => [d.open, d.className]),
        sensitivity: $('#view-sensitivity').value,
        expanded: $('#viewToggle').ariaExpanded,
        hash: location.hash,
      }
    })
  }
  async function camera() {
    return drawing.evaluate(async (d) => {
      await new Promise(requestAnimationFrame)
      return [d.dataset.pose, d.dataset.zoom]
    })
  }
  async function centre(selector) {
    return await page
      .locator(selector)
      .first()
      .evaluate((el) => {
        const r = el.getBoundingClientRect()
        return [r.left + r.width / 2, r.top + r.height / 2]
      })
  }
  for (const [w, h] of [
    [402, 681],
    [874, 402],
    [1440, 900],
  ]) {
    await page.setViewportSize({ width: w, height: h })
    await page.goto(
      url +
        `?settings=${w}` +
        (w === 402 ? '#operations=id-sum.dual-sum&projection=nested&system=categorical' : ''),
    )
    await page.locator('#vertices .chosen').waitFor()
    const compact = await page.locator('#operations.compact').count()
    await page.locator('#viewToggle').tap()
    if (!compact) {
      await panel.evaluate((p) => p.querySelectorAll('details').forEach((d) => (d.open = true)))
    } else {
      await page
        .locator('#viewGroups summary')
        .and(page.getByText('Camera', { exact: true }))
        .tap()
    }
    const slider = page.locator('#view-sensitivity')
    await slider.press('ArrowRight')
    await panel.evaluate((p) => (p.scrollTop = p.scrollHeight))
    const before = await state()
    assert(!before.hidden && before.opacity === 1 && before.expanded === 'true', JSON.stringify(before))
    assert(Math.abs(before.scroll - (await panel.evaluate((p) => p.scrollHeight - p.clientHeight))) <= 1)
    const r = await drawing.boundingBox()
    const empty = [r.x + 16, r.y + 64]
    for (const target of [
      null,
      '.spaceToolbar',
      '#vertices .chosen',
      '#skeleton circle.selected',
      '#geometry .hit[tabindex="0"]',
      '#gizmo button span:first-child',
    ]) {
      await drawing.press('Home')
      const pose = (await camera())[0]
      let x, y
      if (target === '.spaceToolbar') {
        const left = await page.locator('.chartDock').boundingBox()
        const right = await page.locator('.cameraTools').boundingBox()
        x = (left.x + left.width + right.x) / 2
        y = (await centre(target))[1]
        assert(left.x + left.width < x && x < right.x)
      } else {
        ;[x, y] = target ? await centre(target) : empty
      }
      await page.mouse.move(x, y)
      await page.mouse.down()
      assert.deepEqual(await state(), before, JSON.stringify([w, target, 'press']))
      await page.mouse.move(x + 34, y - 20, { steps: 3 })
      assert(
        !isDeepStrictEqual((await camera())[0], pose) && isDeepStrictEqual(await state(), before),
        JSON.stringify([w, target, 'drag']),
      )
      await page.mouse.up()
      assert.deepEqual(await state(), before)
    }
    await page.mouse.move(...empty)
    for (const held of [false, true]) {
      const zoom = (await camera())[1]
      if (held) {
        await page.mouse.down()
      }
      await page.mouse.wheel(0, -120)
      await page.waitForFunction((z) => document.querySelector('#drawing').dataset.zoom !== z, zoom)
      if (held) {
        await page.mouse.up()
      }
      assert.deepEqual(await state(), before)
    }
    // A pinch can start on different surfaces. A compatibility click
    // after the last release must not dismiss settings or activate a dot.
    const zoom = (await camera())[1]
    await drawing.evaluate((d) => {
      const vertex = d.querySelector('circle.selected')
      const send = (el, type, id, x) =>
        el.dispatchEvent(
          new PointerEvent(type, {
            pointerId: id,
            pointerType: 'touch',
            bubbles: true,
            clientX: x,
            clientY: 200,
          }),
        )
      send(d, 'pointerdown', 1, 40)
      send(vertex, 'pointerdown', 2, 140)
      send(vertex, 'pointermove', 2, 190)
      send(d, 'pointerup', 1, 40)
      send(vertex, 'pointerup', 2, 190)
      vertex.dispatchEvent(new MouseEvent('click', { bubbles: true, detail: 1 }))
      send(d, 'pointerdown', 3, 80)
      send(d, 'pointercancel', 3, 80)
    })
    assert(Number((await camera())[1]) > Number(zoom) && isDeepStrictEqual(await state(), before))
    await page.touchscreen.tap(...empty)
    await panel.waitFor({ state: 'hidden' })
    await page.locator('#viewToggle').tap()
    await page.locator('#viewClose').tap()
    assert(await panel.isHidden())
  }
  await page.close()
  console.log('Camera gestures, settings continuity and outside taps passed')
}

async function checkDesktopEditor({ newPage }, url) {
  const page = await newPage({
    viewport: { width: 1024, height: 768 },
    hasTouch: true,
    reducedMotion: 'reduce',
  })
  await page.goto(url)
  await page.locator('#vertices .chosen').waitFor()
  const panel = page.locator('#viewPanel')
  const inspector = page.locator('#inspector')
  const drawing = page.locator('#drawing')
  const trigger = page.locator('#viewToggle')
  async function framing() {
    return drawing.evaluate((d) => [
      d.getBoundingClientRect(),
      d.dataset.pose,
      d.dataset.zoom,
      d.dataset.radius,
    ])
  }
  async function scroll(el) {
    return el.evaluate((e) => e.scrollTop)
  }
  async function groups() {
    return panel.locator('details').evaluateAll((els) => els.map((e) => e.open))
  }
  async function captions() {
    return await panel
      .locator('details:not([hidden])')
      .evaluateAll((groups) =>
        groups.map((g) => [
          g.querySelector('summary').textContent,
          ...[...g.querySelectorAll('div:not([hidden]) label')].map((l) => l.textContent),
        ]),
      )
  }
  await page.locator('#study summary').first().press('Enter')
  await inspector.evaluate((e) => (e.scrollTop = 64))
  const initial = await scroll(inspector)
  assert(initial > 0)
  const before = await framing()
  await trigger.tap()
  assert(
    (await inspector.isHidden()) && (await panel.isVisible()) && isDeepStrictEqual(await framing(), before),
  )
  assert(
    (await panel.boundingBox()).y >=
      (await page.locator('#selectors').evaluate((e) => e.getBoundingClientRect().bottom)),
  )
  await panel.evaluate((p) => p.querySelectorAll('details').forEach((d) => (d.open = true)))
  await panel.evaluate((e) => (e.scrollTop = 95))
  const offset = await scroll(panel)
  assert(offset > 0)
  const opened = await groups()
  const desktop = await captions()
  await page.locator('#viewClose').tap()
  assert(
    isDeepStrictEqual(await scroll(inspector), initial) &&
      (await page
        .locator('#study details')
        .first()
        .evaluate((d) => d.open)),
  )
  await trigger.press('Enter')
  assert(isDeepStrictEqual(await scroll(panel), offset) && isDeepStrictEqual(await groups(), opened))
  for (const control of [
    '[data-axis="0"][data-value="Sum"]',
    '.current .dial',
    '[data-projection=nested]',
    '#theme',
    '[data-projection=cube]',
  ]) {
    await page.locator(control).tap()
    assert(
      (await panel.isVisible()) &&
        isDeepStrictEqual(await scroll(panel), offset) &&
        isDeepStrictEqual(await groups(), opened),
      JSON.stringify(control),
    )
    assert(!(await page.locator('#square').evaluate((e) => e.inert)))
  }
  assert.deepEqual(await framing(), before)
  await drawing.press('ArrowLeft')
  await drawing.press('+')
  const changed = await framing()
  assert(
    !isDeepStrictEqual(changed.slice(1, 3), before.slice(1, 3)) &&
      isDeepStrictEqual(await scroll(panel), offset),
  )
  await page.locator('#view-faceOpacity').press('ArrowRight')
  const val = await page.locator('#view-faceOpacity').inputValue()
  for (const [width, height] of [
    [402, 681],
    [844, 390],
    [1024, 768],
  ]) {
    await page.setViewportSize({ width, height })
    await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
    assert((await panel.isVisible()) && (await page.locator('#view-faceOpacity').isVisible()))
    assert.deepEqual(await captions(), desktop)
    assert.deepEqual(await page.locator('#view-faceOpacity').inputValue(), val)
  }
  assert(isDeepStrictEqual(await groups(), opened) && isDeepStrictEqual(await framing(), changed))
  await page.keyboard.press('Escape')
  assert((await panel.isHidden()) && (await inspector.isVisible()) && (await scroll(inspector)) === 0)
  assert(
    isDeepStrictEqual(
      await page.locator('#structureName').textContent(),
      await page.locator('#vertices .chosen').textContent(),
    ) && (await page.locator('#vertices .chosen').textContent()) === 'Alt',
  )
  assert(
    await page
      .locator('#study details')
      .first()
      .evaluate((d) => d.open),
  )
  assert(await trigger.evaluate((b) => b === document.activeElement))
  await page.close()
  console.log('Desktop editor, selector changes, independent scroll, focus and responsive handoff passed')
}

async function checkOverrides({ newPage }, url) {
  const page = await newPage({
    viewport: { width: 1024, height: 768 },
    hasTouch: true,
    reducedMotion: 'reduce',
    colorScheme: 'light',
  })
  await page.goto(url + '#operations=id-sum.dual-sum&projection=nested')
  await page.locator('#vertices .chosen').waitFor()
  const desktop = Math.trunc(await page.locator('#view-inner').inputValue())
  const light = await page.locator('output[for=view-faceOpacity]').textContent()
  await page.locator('#theme').click()
  const dark = await page.locator('output[for=view-faceOpacity]').textContent()
  assert.notDeepEqual(light, dark)
  await page.locator('#theme').click()
  // Use an actual v1 record independent of today's defaults and serializer.
  // Explicit adaptive values remain fixed even at their old defaults.
  await page.evaluate(() =>
    localStorage.setItem(
      'functorium.view.v1',
      JSON.stringify({
        version: 1,
        settings: { faceOpacity: 18, inner: 46, thickness: 2.5, shading: 0 },
      }),
    ),
  )
  await page.reload()
  await page.locator('#viewToggle').tap()
  await page.evaluate(() =>
    Object.defineProperty(navigator, 'clipboard', { value: { writeText: (t) => (window.copied = t) } }),
  )
  function reset(key) {
    return page.locator('[data-reset="' + key + '"]')
  }
  async function output(key) {
    return page.locator('output[for=view-' + key + ']').textContent()
  }
  async function saved() {
    return page.evaluate((key) => JSON.parse(localStorage.getItem(key))?.settings ?? {}, storageKey)
  }
  assert((await output('faceOpacity')) === '18%' && (await output('inner')) === '46%')
  assert.deepEqual(await output('shading'), '0%')
  assert.deepEqual(await page.locator('#viewGroups .modified').count(), 3)
  await page
    .locator('#viewGroups summary')
    .and(page.getByText('Faces', { exact: true }))
    .tap()
  await reset('faceOpacity').press('Enter')
  assert(
    isDeepStrictEqual(await output('faceOpacity'), light) &&
      isDeepStrictEqual(await saved(), { thickness: 2.5, inner: 46 }),
  )
  assert.deepEqual(await page.evaluate('document.activeElement.id'), 'view-faceOpacity')
  await page.locator('#theme').tap()
  assert(isDeepStrictEqual(await output('faceOpacity'), dark) && (await reset('faceOpacity').isHidden()))
  await page.getByText('Nested cubes', { exact: true }).and(page.locator('#viewGroups summary')).tap()
  await reset('inner').tap()
  assert.deepEqual(await saved(), { thickness: 2.5 })
  await page.setViewportSize({ width: 402, height: 681 })
  await page.locator('#operations.compact').waitFor()
  if (!(await page.locator('#view-inner').isVisible())) {
    await page
      .locator('#viewGroups summary')
      .and(page.getByText('Nested cubes', { exact: true }))
      .tap()
  }
  await page.waitForFunction(
    (desktop) => Number(document.querySelector('#view-inner').value) > desktop,
    desktop,
  )
  const val = Math.trunc(await page.locator('#view-inner').inputValue())
  assert.deepEqual(await output('inner'), `Auto · ${val}%`)
  await page.locator('#view-inner').press('ArrowRight')
  await page.locator('#view-inner').press('ArrowLeft')
  assert(
    isDeepStrictEqual(await saved(), { thickness: 2.5, inner: val }) && (await output('inner')) === `${val}%`,
  )
  await page.setViewportSize({ width: 1440, height: 960 })
  await page.locator('#operations:not(.compact)').waitFor()
  await page.locator('#viewCopy').click()
  const exported = await page.evaluate('JSON.parse(window.copied)')
  assert(exported.version === 1 && isDeepStrictEqual(exported.settings.inner, val))
  assert(!Object.hasOwn(exported.settings, 'faceOpacity') && !Object.hasOwn(exported.settings, 'pose'))
  assert(
    ![...new Set(['inertia', 'eversion', 'background', 'vertexStyle', 'offset'])].some((key) =>
      Object.keys(exported.settings).includes(key),
    ),
  )
  await page.locator('#viewRestore').click()
  assert(isDeepStrictEqual(await saved(), {}) && (await output('inner')) === `Auto · ${desktop}%`)
  await page.locator('#viewPaste').click()
  await page.locator('#viewJSON').fill(await page.evaluate('window.copied'))
  await page.locator('#viewApply').click()
  assert.deepEqual(await saved(), { thickness: 2.5, inner: val })
  await page.reload()
  await page.locator('#vertices .chosen').waitFor()
  assert((await output('inner')) === `${val}%` && isDeepStrictEqual(await output('faceOpacity'), dark))
  await page.close()
  console.log('Current preferences, per-field restore, adaptive values and portable exports passed')
}

async function checkViewDependencies({ newPage }, url) {
  const page = await newPage({ viewport: { width: 402, height: 681 }, reducedMotion: 'reduce', hasTouch: true })
  await page.goto(url)
  await page.locator('#vertices .chosen').waitFor()
  await page.locator('#viewToggle').tap()
  await page.locator('#sheetHandle').press('ArrowUp')
  const panel = page.locator('#viewPanel')
  await panel.evaluate((p) => p.querySelectorAll('details').forEach((d) => (d.open = true)))
  const field = (key) => page.locator('#view-' + key)
  async function hidden(...keys) {
    for (const key of keys) {
      assert((await field(key).isHidden()) && (await field(key).isDisabled()), JSON.stringify(key))
    }
  }
  async function motion(on) {
    await page.waitForFunction((on) => document.querySelector('#view-speed').disabled !== on, on)
    for (const name of ['speed', 'propagation']) {
      assert(
        isDeepStrictEqual(await field(name).isEnabled(), on) &&
          isDeepStrictEqual(await field(name).isVisible(), on),
        JSON.stringify(name),
      )
    }
  }
  await motion(false)
  assert.deepEqual(await field('transitions').locator(':checked').textContent(), 'System · Off')
  await field('transitions').selectOption('On')
  await motion(true)
  await field('speed').press('ArrowLeft')
  assert.deepEqual(await field('speed').getAttribute('aria-valuetext'), '0.75×')
  await field('propagation').uncheck()
  await field('transitions').selectOption('System')
  await motion(false)
  await setMotion(page, false)
  await motion(true)
  assert(!(await field('propagation').isChecked()) && (await field('speed').inputValue()) === '0.75')
  await field('transitions').selectOption('Off')
  await setMotion(page, true)
  await setMotion(page, false)
  await motion(false)
  await field('transitions').selectOption('System')
  await motion(true)
  await field('speed').focus()
  await setMotion(page, true)
  await motion(false)
  assert(await field('transitions').evaluate((el) => document.activeElement === el))
  await setMotion(page, false)
  await motion(true)
  await field('propagation').focus()
  await setMotion(page, true)
  await motion(false)
  assert(await field('accent').evaluate((el) => document.activeElement === el))
  await setMotion(page, false)
  await motion(true)
  await hidden('light')
  await field('shading').press('ArrowRight')
  await field('light').selectOption('Below')
  await field('faceOpacity').press('Home')
  await hidden('shading', 'light')
  await page.locator('[data-reset=faceOpacity]').tap()
  assert((await field('shading').inputValue()) === '1' && (await field('light').inputValue()) === 'Below')
  await page.locator('[data-reset=shading]').tap()
  await hidden('light')
  await field('shading').press('ArrowRight')
  assert((await field('light').isVisible()) && (await field('light').inputValue()) === 'Below')
  await field('labels').selectOption('None')
  await hidden('labelSize', 'rearOpacity')
  await field('labels').selectOption('Selected')
  await hidden('rearOpacity')
  assert(await field('labelSize').isVisible())
  await field('hiddenOpacity').press('ArrowRight')
  await field('hiddenEdges').selectOption('Hidden')
  await hidden('hiddenOpacity')
  await field('hiddenEdges').selectOption('Dashed')
  assert.deepEqual(await field('hiddenOpacity').getAttribute('aria-valuetext'), '66%')
  assert.deepEqual(await field('compass').locator(':checked').textContent(), 'Auto · Short')
  await field('compass').selectOption('Full')
  assert((await page.locator('#gizmo').textContent()).includes('Contravariant'))
  await field('compass').selectOption('Hidden')
  await hidden('compassSize')
  await page.locator('[data-reset=compass]').tap()
  assert(await field('compassSize').isVisible())
  await page.locator('#viewRestore').click()
  assert.deepEqual(await panel.locator('.modified').count(), 0)
  await page.locator('#viewClose').click()
  // Interrupt a real turn by switching the system to reduced motion.
  assert(
    await page.evaluate(() => {
      document.querySelector('[data-axis="3"][data-value=Sum]').click()
      return document.querySelector('#drawing').classList.contains('moving')
    }),
  )
  await setMotion(page, true)
  await page.locator('#drawing:not(.moving)').waitFor()
  assert.deepEqual(await page.locator('#vertices .chosen').textContent(), 'SumApply')
  assert.deepEqual(await page.locator('#equation').textContent(), 'F a + F b → F (a × b)')
  await page.close()
  console.log('Effective motion, interruption, lighting, labels, compass and inactive overrides passed')
}

async function checkSettingSamples({ newPage }, url) {
  const page = await newPage({ hasTouch: true, reducedMotion: 'reduce', colorScheme: 'dark' })
  for (const [w, h, projection] of [
    [402, 874, 'cube'],
    [568, 320, 'nested'],
    [1440, 900, 'cube'],
  ]) {
    await page.setViewportSize({ width: w, height: h })
    await page.emulateMedia({ reducedMotion: 'reduce' })
    await freshDocument(
      page,
      url + `?sample=${w}#operations=dual-sum.id-product&system=categorical&projection=` + projection,
    )
    await page.locator('#vertices .chosen').waitFor()
    await page.locator('#drawing').press('ArrowLeft')
    await page.locator('#drawing').press('+')
    await page.locator('#viewToggle').tap()
    async function group(name) {
      await page
        .locator('#viewGroups summary')
        .and(page.getByText(name, { exact: true }))
        .tap()
    }
    async function state() {
      return await page.evaluate(() => {
        const $ = (s) => document.querySelector(s),
          d = $('#drawing')
        return [
          location.href,
          history.length,
          d.dataset.pose,
          d.dataset.zoom,
          d.dataset.radius,
          $('#structureName').textContent,
          $('#equation').textContent,
          [...document.querySelectorAll('[data-axis][aria-pressed=true]')].map((b) => b.dataset.value),
          $('#vertices [aria-pressed=true]').dataset.point,
        ]
      })
    }
    async function active() {
      return await page.evaluate(() =>
        [...document.querySelectorAll('#vertices button')]
          .filter((e) => !e.hidden && +getComputedStyle(e).opacity > 0.2)
          .map((e) => e.dataset.layer),
      )
    }
    await group('Faces')
    const before = await state()
    const preview = page.locator('#previewSum')
    await preview.tap()
    assert(
      (await preview.getAttribute('aria-pressed')) === 'true' &&
        isDeepStrictEqual(new Set(await active()), new Set(['Sum'])),
    )
    assert(
      isDeepStrictEqual(await state(), before) &&
        (await page.evaluate((key) => localStorage.getItem(key), storageKey)) == null,
    )
    assert((await page.locator('#space.bright').count()) === 0 && isDeepStrictEqual(await state(), before))
    const original = await page.locator('#view-shading').inputValue()
    await page.locator('#view-shading').press('ArrowRight')
    assert(
      (await page.locator('#view-light').isVisible()) &&
        isDeepStrictEqual(new Set(await active()), new Set(['Sum'])),
    )
    await page.locator('[data-reset=shading]').tap()
    assert(
      isDeepStrictEqual(await page.locator('#view-shading').inputValue(), original) &&
        isDeepStrictEqual(await state(), before),
    )
    await preview.press('Enter')
    assert(
      isDeepStrictEqual(new Set(await active()), new Set(['Product'])) &&
        isDeepStrictEqual(await state(), before),
    )
    await preview.tap()
    if (w < 1000) {
      await page.locator('#viewBack').tap()
    } else {
      await group('Faces')
      // Desktop disclosures close before the queued toggle ends the preview.
      await page.locator('#previewSum[aria-pressed=false]').waitFor({ state: 'attached' })
    }
    assert(
      isDeepStrictEqual(new Set(await active()), new Set(['Product'])) &&
        isDeepStrictEqual(await state(), before),
    )
    if (w < 1000) {
      await page.locator('#sheetHandle').press('ArrowUp')
    }
    await group('Selection')
    assert.deepEqual(await state(), before)
    if (await page.locator('#operations.stacked').count()) {
      assert.deepEqual(await active(), [])
    }
    const trace = page.locator('#replayTrace')
    const turn = page.locator('#replayEversion')
    assert((await trace.isHidden()) && (await turn.evaluate((b) => b.hidden)))
    await setMotion(page, false)
    await trace.waitFor()
    await trace.tap()
    await page.locator('.lights g').first().waitFor({ state: 'attached' })
    assert.deepEqual(await state(), before)
    if (w < 1000) {
      assert(await page.locator('#viewBack').isVisible())
      await page.waitForFunction(
        () =>
          document.querySelector('#sheet').getBoundingClientRect().top >=
            document.querySelector('#space').getBoundingClientRect().bottom - 1 ||
          !document.querySelector('#operations.stacked'),
      )
    }
    await page.locator('#drawing:not(.moving)').waitFor()
    assert((await page.locator('.lights g').count()) === 0 && isDeepStrictEqual(await state(), before))
    if (projection === 'cube') {
      if (w < 1000) {
        await page.locator('#viewBack').tap()
      }
      await group('Motion')
      await turn.press('Enter')
      await page.locator('#drawing.everting').waitFor()
      await page.waitForFunction("document.querySelector('#vertices .chosen').dataset.layer==='Sum'")
      assert.deepEqual(await state(), before)
      await page.locator('#drawing:not(.moving)').waitFor()
      assert(
        isDeepStrictEqual(new Set(await active()), new Set(['Product'])) &&
          isDeepStrictEqual(await state(), before),
      )
      await turn.tap()
      await page.locator('#drawing.everting').waitFor()
      await setMotion(page, true)
      await turn.waitFor({ state: 'hidden' })
    } else {
      assert(await turn.evaluate((b) => b.hidden))
      await trace.tap()
      await page.locator('#viewClose').tap()
    }
    assert(
      isDeepStrictEqual(new Set(await active()), new Set(['Product'])) &&
        isDeepStrictEqual(await state(), before) &&
        (await page.locator('.lights g').count()) === 0,
    )
    assert((await page.evaluate((key) => localStorage.getItem(key), storageKey)) == null)
    assert(await page.evaluate('!localStorage.length && !sessionStorage.length'))
  }
  await page.close()
  console.log('Sum preview, trace and eversion preserve route, history, selection and camera')
}

export default async function (context) {
  const { url, run } = context
  await run('adjustments', async () => {
    await checkAdjustments(context, url)
  })
  await run('settings_camera', async () => {
    await checkSettingsCamera(context, url)
  })
  await run('desktop_editor', async () => {
    await checkDesktopEditor(context, url)
  })
  await run('overrides', async () => {
    await checkOverrides(context, url)
  })
  await run('view_dependencies', async () => {
    await checkViewDependencies(context, url)
  })
  await run('setting_samples', async () => {
    await checkSettingSamples(context, url)
  })
}
