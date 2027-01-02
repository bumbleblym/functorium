import { charts, initialPoint, pairFor } from '../../dist/space.js'
import assert from 'node:assert/strict'
import { isDeepStrictEqual } from 'node:util'
import { setMotion } from '../drawing.mjs'

async function checkInspection({ newPage }, url) {
  // Camera movement changes projected paths but never the inspected pair.
  const page = await newPage({
    viewport: { width: 1440, height: 960 },
    hasTouch: true,
    reducedMotion: 'reduce',
  })
  await page.goto(url)
  const [first, second] = [0, 1].map(
    (axis) => pairFor(initialPoint, charts.operational.flip(initialPoint, axis)).id,
  )
  const hit = (pair) => page.locator(`.hit[data-edge="${pair}"]`)
  await hit(first).waitFor({ state: 'attached' })
  async function midpoint(pair) {
    return await hit(pair).evaluate((e) => {
      const p = e.getPointAtLength(e.getTotalLength() / 2).matrixTransform(e.getScreenCTM())
      return [p.x, p.y]
    })
  }
  async function check(pair, dimension, inspected = true) {
    const result = await page.evaluate(
      ([pair, dim, inspected]) => {
        const all = (s) => [...document.querySelectorAll(s)]
        const ids = (s, k) =>
          all(s)
            .map((e) => e.dataset[k])
            .sort()
            .join('~')
        const wires = all('#geometry .hit'),
          i = wires.findIndex((e) => e.dataset.edge === pair)
        const accent = getComputedStyle(document.querySelector('circle.paired')).fill
        const parts = all('.cubeEdge.inspected')
        const pressed = inspected ? pair : ''
        if (
          !parts.length ||
          parts.some(
            (p) =>
              +p.dataset.wire !== i ||
              getComputedStyle(p).stroke !== accent ||
              +getComputedStyle(p).opacity === 0,
          )
        )
          return 'wire ' + parts.map((p) => wires[p.dataset.wire].dataset.edge)
        if (
          ids('circle.paired', 'point') !== pair ||
          ids('#vertices .paired', 'point') !== pair ||
          all('#vertices .paired').some((e) => getComputedStyle(e).color !== accent)
        )
          return 'endpoints'
        if (ids('#selectors .choice.inspected', 'dim') !== String(dim)) return 'selector'
        if (
          ids('.hit[aria-pressed=true]', 'edge') !== pressed ||
          ids('#comparison [data-endpoint]', 'endpoint') !== pressed ||
          (new URLSearchParams(location.hash.slice(1)).get('edge') || '') !== pressed
        )
          return 'selection'
      },
      [pair, dimension, inspected],
    )
    assert(result == null, JSON.stringify(result))
  }

  await page.mouse.move(...(await midpoint(first)))
  await check(first, 0, false)
  await page.mouse.click(...(await midpoint(first)))
  await check(first, 0)
  const route = page.url()
  const drawing = page.locator('#drawing')
  const pose = await drawing.getAttribute('data-pose')
  let [x, y] = await midpoint(second)
  await page.mouse.move(x, y)
  await page.mouse.down()
  for (const [dx, dy] of [
    [35, 10],
    [130, -55],
    [-45, 60],
  ]) {
    await page.mouse.move(x + dx, y + dy, { steps: 4 })
    await check(first, 0)
  }
  await page.mouse.up()
  await page.waitForFunction((p) => document.querySelector('#drawing').dataset.pose !== p, pose)
  await page.mouse.wheel(0, -80)
  await page.waitForFunction("+document.querySelector('#drawing').dataset.zoom>1")
  await check(first, 0)
  assert.deepEqual(page.url(), route)
  await page.locator('#cameraReset').click()
  await page.mouse.move(...(await midpoint(second)))
  await check(first, 0)
  await page.mouse.click(...(await midpoint(second)))
  await check(second, 1)
  await hit(first).press('Enter')
  await check(first, 0)
  await page.touchscreen.tap(...(await midpoint(second)))
  await check(second, 1)
  await page.locator('#comparison [data-exit]').click()
  await page.mouse.move(...(await midpoint(first)))
  await check(first, 0, false)
  await page.mouse.wheel(0, -10)
  await page.waitForFunction("+document.querySelector('#drawing').dataset.zoom>1")
  assert(!(await page.locator('.cubeEdge.inspected,.choice.inspected,.paired').count()))

  // Drive the camera with the browser clock paused between frames. A
  // pointer on the moving wire cannot start or leave behind a preview.
  await setMotion(page, false)
  await page.clock.install({ time: new Date(1000000000000) })
  await page.clock.pauseAt(new Date(1000000001000))
  ;[x, y] = await midpoint(first)
  await page.mouse.move(x, y)
  await page.mouse.down()
  await page.mouse.move(x + 35, y - 15)
  await page.mouse.up()
  await page.clock.runFor(32)
  const released = await drawing.getAttribute('data-pose')
  await page.clock.runFor(64)
  assert.deepEqual(await drawing.getAttribute('data-pose'), released)
  await page.locator('#cameraReset').evaluate((b) => b.click())
  await page.clock.runFor(32)
  const start = await drawing.getAttribute('data-pose')
  await page.mouse.move(...(await midpoint(second)))
  assert(!(await page.locator('.cubeEdge.inspected').count()))
  await page.clock.runFor(64)
  assert.notDeepEqual(await drawing.getAttribute('data-pose'), start)
  // Hover again late in the 240 ms reset, while the wire still moves.
  await page.clock.runFor(96)
  const approaching = await drawing.getAttribute('data-pose')
  await page.mouse.move(...(await midpoint(first)))
  assert(!(await page.locator('.cubeEdge.inspected').count()))
  await page.clock.runFor(104)
  const settled = await drawing.getAttribute('data-pose')
  assert.notDeepEqual(settled, approaching)
  await page.clock.runFor(160)
  assert.deepEqual(await drawing.getAttribute('data-pose'), settled)
  assert(!(await page.locator('.cubeEdge.inspected,.choice.inspected,.paired').count()))
  await page.mouse.move(...(await midpoint(second)))
  await check(second, 1, false)
  await page.close()
  console.log('Inspected wire, endpoints, coordinate and route survive camera movement')
}

async function checkOrbitFeedback({ newPage }, url) {
  const page = await newPage({ viewport: { width: 402, height: 681 }, reducedMotion: 'no-preference' })
  await page.clock.install({ time: new Date(1000000000000) })
  await page.clock.pauseAt(new Date(1000000001000))
  await page.goto(url)
  await page.clock.runFor(160)
  async function ink() {
    return await page.evaluate(() => {
      const css = (s) => getComputedStyle(document.querySelector(s))
      return [
        +css('.chartPill').opacity,
        +css('.cameraTools').opacity,
        css('#gizmo button').color,
        css('circle.selected').fill,
      ]
    })
  }
  const resting = await ink()
  await page.mouse.move(30, 190)
  await page.mouse.down()
  await page.mouse.move(55, 210)
  await page.clock.runFor(64)
  const mid = await ink()
  await page.clock.runFor(96)
  const active = await ink()
  assert(
    0.8 < active[0] &&
      isDeepStrictEqual(active[0], active[1]) &&
      active[1] < mid[0] &&
      mid[0] < resting[0] &&
      resting[0] === 1,
    JSON.stringify([resting, mid, active]),
  )
  assert(!isDeepStrictEqual(active[2], resting[2]) && isDeepStrictEqual(active[3], resting[3]))
  await page.mouse.move(70, 225)
  await page.clock.runFor(256)
  assert.deepEqual(await ink(), active)
  await page.mouse.up()
  await page.clock.runFor(80)
  const [releasing] = await ink()
  assert(active[0] < releasing && releasing < 1)
  await page.clock.runFor(128)
  assert.deepEqual(await ink(), resting)
  // A drag through nested names must not leave native selection ink.
  for (const selector of [
    '#cameraReset',
    '.current .dial',
    '[data-axis="3"][data-value=Sum]',
    '[data-projection=nested]',
  ]) {
    await page.evaluate((s) => document.querySelector(s).click(), selector)
    await page.clock.runFor(512)
  }
  await page.mouse.move(23, 170)
  await page.mouse.down()
  await page.mouse.move(80, 200)
  await page.clock.runFor(68)
  await page.mouse.move(120, 242)
  await page.clock.runFor(150)
  await page.mouse.up()
  assert.deepEqual(await page.evaluate('getSelection().toString()'), '')
  await page.close()
  console.log('Sustained camera gesture and reversible toolbar and compass contrast passed')
}

async function checkAxisFeedback({ newPage }, url) {
  const page = await newPage({
    viewport: { width: 1280, height: 820 },
    hasTouch: true,
    reducedMotion: 'reduce',
  })
  await page.goto(url)
  await page.locator('#vertices .chosen').waitFor()
  async function colours(selector) {
    return await page.locator(selector).evaluateAll((els) =>
      els.map((e) => {
        const s = getComputedStyle(e)
        return e.tagName === 'I' ? s.backgroundColor : s.color
      }),
    )
  }
  const compass = '#gizmo button,#gizmo i'
  const controls = '#selectors .binary :is(.ic,button>span)'
  let tips
  for (const system of Object.keys(charts)) {
    if (system === 'categorical') {
      await page.locator('#theme').click()
      await page.locator('.current .dial').click()
    }
    await page.mouse.move(2, 2)
    let fields
    ;[tips, fields] = [await colours(compass), await colours(controls)]
    for (let i = 0; i < 3; i++) {
      for (const [j, sign] of [-1, 1].entries()) {
        const field = page.locator(`[data-axis="${i}"]`).nth(j)
        await field.hover()
        assert.deepEqual(await colours(compass), tips, JSON.stringify([system, i, sign]))
        const tip = page.locator(`#gizmo [data-dim="${i}"][data-sign="${sign}"]`)
        await tip.locator('span:first-child').hover({ force: true })
        assert.deepEqual(await colours(controls), fields, JSON.stringify([system, i, sign]))
      }
    }
    await page.locator('[data-axis="1"]').first().press('Tab')
    assert.deepEqual(await colours(compass), tips)
  }
  // Sample both the immediate and decaying portions of a selection pulse.
  await page.mouse.move(2, 2)
  await setMotion(page, false)
  await page.clock.install({ time: new Date(1000000000000) })
  await page.clock.pauseAt(new Date(1000000001000))
  await page.evaluate(() => document.querySelector('[data-axis="1"][aria-pressed=false]').click())
  for (const duration of [32, 160, 256]) {
    await page.clock.runFor(duration)
    assert.deepEqual(await colours(compass), tips)
  }
  await page.close()
  console.log('Independent compass and selector feedback passed')
}

async function checkFeedback({ newPage }, url) {
  let page = await newPage({
    viewport: { width: 1440, height: 960 },
    hasTouch: true,
    reducedMotion: 'reduce',
    colorScheme: 'light',
  })
  await page.goto(url)
  await page.locator('#vertices .chosen').waitFor()
  const [alt, rear] = ['id-sum.id-product', 'id-product.dual-product']
  async function read(point) {
    return await page.evaluate((id) => {
      const dot = document.querySelector('circle[data-point="' + id + '"]')
      const name = document.querySelector('#vertices [data-point="' + id + '"]')
      const d = getComputedStyle(dot),
        b = getComputedStyle(name)
      return {
        r: dot.r.baseVal.value,
        hit: dot.r.baseVal.value + parseFloat(d.strokeWidth) / 2,
        fill: d.fill,
        color: b.color,
        ink: +b.opacity,
        opacity: +d.opacity,
        position: name.style.transform,
        selected: document.querySelector('circle.selected').r.baseVal.value,
        accent: getComputedStyle(document.querySelector('#vertices .chosen')).color,
      }
    }, point)
  }
  async function move(selector) {
    const b = await page.locator(selector).boundingBox()
    await page.mouse.move(b.x + b.width / 2, b.y + b.height / 2)
  }
  async function field(key, value) {
    await page.locator('#view-' + key).evaluate((e, x) => {
      e.value = x
      e.dispatchEvent(new Event('input', { bubbles: true }))
    }, value)
  }
  let over, rest
  for (const projection of ['cube', 'nested']) {
    await page.locator('[data-projection=' + projection + ']').click()
    for (const chart of Object.keys(charts)) {
      if (!isDeepStrictEqual(await page.locator('#chartPicker').getAttribute('data-system'), chart)) {
        await page.locator('.current .dial').click()
      }
      for (let _ = 0; _ < 2; _++) {
        await page.locator('#theme').click()
        rest = await read(alt)
        assert(0 < rest.r && rest.r < rest.selected)
        assert(rest.hit >= 12 - 0.001)
        await move('circle[data-point="' + alt + '"]')
        over = await read(alt)
        function emphasis(r) {
          assert(
            rest.r < r.r && r.r < r.selected && isDeepStrictEqual(r.selected, rest.selected),
            JSON.stringify(r),
          )
        }
        emphasis(over)
        assert(!isDeepStrictEqual(over.fill, rest.fill) && ![rest.color, rest.accent].includes(over.color))
        assert(isDeepStrictEqual(over.position, rest.position) && Math.abs(over.hit - rest.hit) < 0.001)
        await page.mouse.move(1, 1)
        await move('#vertices [data-point="' + alt + '"]')
        assert.deepEqual(await read(alt), over, JSON.stringify(['label', projection, chart]))
        await move('[data-axis="0"][data-value=Sum]')
        assert.deepEqual(await read(alt), over, JSON.stringify(['selector', projection, chart]))
        await page.mouse.move(1, 1)
        assert.deepEqual(await read(alt), rest)
        const original = await read(rear)
        await move('circle[data-point="' + rear + '"]')
        assert((await read(rear)).ink === 1 && original.ink < 1)
        await page.mouse.move(1, 1)
      }
    }
  }
  await field('radius', 12)
  await page.keyboard.press('Tab')
  const label = page.locator('#vertices [data-point="' + alt + '"]')
  await label.focus()
  const enlarged = await read(alt)
  assert(over.r < enlarged.r && enlarged.r < enlarged.selected && enlarged.selected > over.selected)
  await label.press('ArrowLeft')
  const afterKey = await read(alt)
  assert(rest.r < afterKey.r && afterKey.r < enlarged.r)
  await page.locator('#cameraReset').click()
  await page.locator('[data-axis="0"][data-value=Product]').press('Tab')
  assert.deepEqual(await page.evaluate('document.activeElement.dataset.value'), 'Sum')
  assert.deepEqual((await read(alt)).r, enlarged.r)
  await page.dispatchEvent('#drawing', 'pointercancel')
  const afterCancel = await read(alt)
  assert(rest.r < afterCancel.r && afterCancel.r < enlarged.r)
  await page.locator('[data-axis="0"][data-value=Sum]').tap()
  assert(
    (await page.locator('#vertices .active').count()) === 0 &&
      isDeepStrictEqual((await read(alt)).r, enlarged.selected),
  )
  // Looking down from Sum, the Product selector previews Apply behind
  // Alt. Even full feedback must respect the end-on occlusion.
  await page.locator('[data-projection=cube]').click()
  await page.locator('#gizmo button[data-dim="0"][data-sign="1"]').press('Enter')
  await move('[data-axis="0"][data-value=Product]')
  const hidden = await read('id-product.id-product')
  assert(
    isDeepStrictEqual(hidden.r, enlarged.r) && hidden.ink === 0 && (await read(alt)).ink === 1,
    JSON.stringify(hidden),
  )
  await page.close()

  // Sample the shared frame clock at normal and half speed. The native
  // pointer event is the same for the nested inactive layer and rear dots.
  page = await newPage({ viewport: { width: 1440, height: 960 }, reducedMotion: 'no-preference' })
  await page.clock.install({ time: new Date(1000000000000) })
  await page.clock.pauseAt(new Date(1000000001000))
  await page.goto(url)
  await page.clock.runFor(64)
  for (const speed of [1, 0.5]) {
    await field('speed', speed)
    rest = await read(rear)
    await move('circle[data-point="' + rear + '"]')
    await page.clock.runFor(Math.trunc(64 / speed))
    const mid = await read(rear)
    await page.clock.runFor(Math.trunc(80 / speed))
    const end = await read(rear)
    assert(rest.r < mid.r && mid.r < end.r && end.r < end.selected, JSON.stringify([rest, mid, end]))
    assert(rest.ink < mid.ink && mid.ink < end.ink && end.ink === 1)
    assert(['color', 'fill'].every((key) => ![rest[key], end[key]].includes(mid[key])))
    assert(Math.abs(rest.hit - mid.hit) < 0.001 && Math.abs(rest.hit - end.hit) < 0.001)
    assert(isDeepStrictEqual(rest.position, mid.position) && isDeepStrictEqual(mid.position, end.position))
    await page.mouse.move(2, 2)
    await page.clock.runFor(Math.trunc(64 / speed))
    const returning = await read(rear)
    assert(rest.r < returning.r && returning.r < end.r)
    await page.clock.runFor(Math.trunc(80 / speed))
    assert.deepEqual(await read(rear), rest)
  }
  await page.close()
  console.log('Linked dot, label and selector feedback, keyboard, touch and animation passed')
}

export default async function (context) {
  const { url, run } = context
  await run('inspection', async () => {
    await checkInspection(context, url)
  })
  await run('orbit_feedback', async () => {
    await checkOrbitFeedback(context, url)
  })
  await run('axis_feedback', async () => {
    await checkAxisFeedback(context, url)
  })
  await run('feedback', async () => {
    await checkFeedback(context, url)
  })
}
