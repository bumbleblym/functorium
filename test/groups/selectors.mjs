import assert from 'node:assert/strict'
import { isDeepStrictEqual } from 'node:util'
import { freshDocument } from '../checks.mjs'
import { openOperations, setMotion } from '../drawing.mjs'

async function checkSwitches(page) {
  await openOperations(page, 'switches', [320, 568], false)
  // Probe the actual clip paths at the join. At every sample each point
  // belongs to exactly one caption, even with two unequal word lengths.
  assert(
    await page.evaluate(() => {
      return [...document.querySelectorAll('#selectors .current .binary,#selectors .tensors .binary')].every(
        (g) => {
          const labels = [...g.querySelectorAll('button > span')]
          const box = g.getBoundingClientRect(),
            x = box.x + box.width / 2,
            y = box.y + box.height / 2
          const old = g.style.getPropertyValue('--position')
          const edge = Math.min(...labels.map((l) => l.getBoundingClientRect().width / 2)) - 1
          for (const l of labels) l.style.pointerEvents = 'auto'
          try {
            for (const p of [0.4, 0.5, 0.6]) {
              g.style.setProperty('--position', p)
              for (const d of [-edge, -2, 2, edge]) {
                const hit = document.elementsFromPoint(x + d, y).filter((el) => labels.includes(el))
                if (hit.length !== 1 || (p === 0.5 && hit[0] !== labels[Number(d < 0)])) return false
              }
            }
            return true
          } finally {
            g.style.setProperty('--position', old)
            for (const l of labels) l.style.removeProperty('pointer-events')
          }
        },
      )
    }),
  )
  let group, name
  for (const selector of ['#projectionPicker', ".tensors [data-dim='0']", ".current [data-dim='1']"]) {
    group = page.locator(selector)
    const button = group.locator('button[aria-pressed=false]')
    name = await button.getAttribute('aria-label')
    const box = await button.boundingBox()
    const [x, y] = [box.x + box.width / 2, box.y + box.height / 2]
    await page.mouse.move(x, y)
    await page.mouse.down()
    await page.waitForFunction(
      (s) => {
        const p = +document.querySelector(s).style.getPropertyValue('--position')
        return p > 0 && p < 1
      },
      selector,
      { timeout: 2000 },
    )
    assert.deepEqual(await button.getAttribute('aria-label'), name)
    await page.mouse.move(x + box.width, y)
    await page.mouse.move(x, y)
    await page.mouse.up()
    assert.deepEqual(await button.getAttribute('aria-label'), name)
  }
  // Let the real pointer cancellation finish before changing media.
  await page.waitForFunction(
    () => document.querySelector('#projectionPicker').style.getPropertyValue('--position') === '0',
    { timeout: 2000 },
  )
  assert.deepEqual(await page.locator('#operations').getAttribute('data-sheet'), 'collapsed')
  await setMotion(page, true)
  for (const [width, height, short] of [
    [320, 568, true],
    [402, 681, true],
    [402, 874, true],
    [568, 320, true],
    [1024, 768, true],
    [1366, 900, false],
    [1440, 960, false],
    [1800, 900, false],
  ]) {
    await page.setViewportSize({ width, height })
    await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
    async function tracks() {
      return page.locator('#selectors .current .choice,#selectors .tensors .choice').evaluateAll((els) =>
        els.map((e) => {
          const r = e.getBoundingClientRect()
          return [r.x, r.width]
        }),
      )
    }
    const layout = await tracks()
    assert.deepEqual(layout.slice(0, 2), layout.slice(2), JSON.stringify([width, layout]))
    for (const word of ['Covariant', 'Contravariant']) {
      const variance = page.locator(`.current [data-value=${word}]`)
      await variance.click()
      const suffix = variance.locator('.suffix')
      assert.notDeepEqual(await suffix.isVisible(), short, JSON.stringify([width, word]))
      assert(await suffix.evaluate((s) => getComputedStyle(s).backgroundColor === 'rgba(0, 0, 0, 0)'))
      assert.deepEqual(await tracks(), layout)
      assert(
        await variance.evaluate((b) => {
          const r = b.getBoundingClientRect(),
            text = b.querySelector('span').getBoundingClientRect()
          return Math.min(text.left - r.left, r.right - text.right) >= 3
        }),
        JSON.stringify([width, word]),
      )
    }
    for (let _ = 0; _ < 2; _++) {
      await page.locator('.current .dial').click()
      assert.deepEqual(await tracks(), layout)
    }
    for (const selector of ['#projectionPicker', '.current .choice', ".tensors [data-dim='3']"]) {
      group = page.locator(selector).first()
      const selected = group.locator('button[aria-pressed=true]')
      name = await selected.getAttribute('aria-label')
      const label = await selected
        .locator(selector === '#projectionPicker' ? 'svg' : ':scope > span')
        .boundingBox()
      // The selected label can stay selected even when an overlay eats
      // the click. Listen on the actual button, after capture handlers.
      const probe = await selected.evaluateHandle((button) => {
        let hits = 0
        const record = (event) => {
          if (event.isTrusted) hits++
        }
        button.addEventListener('click', record)
        return {
          read() {
            const n = hits
            hits = 0
            return n
          },
          stop() {
            button.removeEventListener('click', record)
          },
        }
      })

      async function clickLabel(fraction) {
        await page.mouse.click(label.x + label.width * fraction, label.y + label.height / 2)
        assert.deepEqual(
          await selected.getAttribute('aria-label'),
          name,
          JSON.stringify([width, name, fraction]),
        )
        return probe.evaluate((p) => p.read())
      }

      if (width === 320 && selector === '#projectionPicker') {
        const blocker = await page.evaluateHandle(() => {
          const cover = document.body.appendChild(document.createElement('div'))
          cover.style.cssText = 'position:fixed;inset:0;z-index:2147483647;pointer-events:auto'
          return cover
        })
        try {
          assert.deepEqual(await clickLabel(0.5), 0, 'control failed to block the selected button')
        } finally {
          await blocker.evaluate((cover) => cover.remove())
          await blocker.dispose()
        }
      }
      for (const fraction of [0.03, 0.5, 0.97]) {
        assert.deepEqual(
          await clickLabel(fraction),
          1,
          JSON.stringify(['missed selected button', width, name, fraction]),
        )
      }
      await probe.evaluate((p) => p.stop())
      await probe.dispose()
    }
    assert((await page.locator('#operations').getAttribute('data-sheet')) === 'collapsed' || width > 1000)
  }
  console.log('Switch hit areas, responsive captions, cancellation and complementary wipes passed')
}

async function checkSwitchSpring({ newPage }, url) {
  // A delayed first frame can cover the entire spring. Use an isolated
  // page so the native pointer and slide checks keep the browser clock.
  const page = await newPage({
    viewport: { width: 320, height: 568 },
    hasTouch: true,
    reducedMotion: 'no-preference',
  })
  await page.clock.install({ time: new Date(1000000000000) })
  await page.clock.pauseAt(new Date(1000000001000))
  try {
    await freshDocument(page, url + '?spring')
    await page.evaluate('document.fonts.ready')
    await page.clock.runFor(64)
    const group = page.locator('#projectionPicker')

    async function toggle() {
      await group.evaluate((g) => g.querySelector('[aria-pressed=false]').click())
    }

    async function sample() {
      return await group.evaluate((g) => ({
        position: Number.parseFloat(g.style.getPropertyValue('--position')),
        geometry: [g, ...g.querySelectorAll('svg,span')].map((n) => n.getBoundingClientRect().toJSON()),
        opacity: [...g.querySelectorAll('svg')].map((s) => +getComputedStyle(s).opacity),
        sheet: document.querySelector('#operations').dataset.sheet,
      }))
    }

    const initial = await sample()
    assert(initial.position === 0 && initial.opacity.length === 2, JSON.stringify(initial))

    async function position() {
      const state = await sample()
      assert.deepEqual(state.geometry, initial.geometry, JSON.stringify(state))
      assert(state.opacity.length === 2 && Math.min(...state.opacity) > 0, JSON.stringify(state))
      return state.position
    }

    await toggle()
    await page.clock.runFor(16)
    const first = await position()
    await page.clock.runFor(16)
    const mid = await position()
    assert(0 < first && first < mid && mid < 1, JSON.stringify([first, mid]))
    await toggle()
    assert.deepEqual(await position(), mid)
    for (let _ = 0; _ < 90; _++) {
      await page.clock.runFor(16)
      if ((await position()) === 0) {
        break
      }
    }
    assert((await position()) === 0 && (await sample()).sheet === 'collapsed')

    // Also exercise the original slow-frame case in both directions.
    for (const endpoint of [1, 0]) {
      await toggle()
      await page.clock.fastForward(240)
      assert(isDeepStrictEqual(await position(), endpoint) && (await sample()).sheet === 'collapsed')
    }
  } finally {
    await page.close()
  }
}

async function checkSlide(page) {
  await openOperations(page, 'slide', [390, 844], false)
  async function settle() {
    await page.locator('#drawing:not(.moving)').waitFor({ timeout: 4500 })
  }
  async function offset() {
    return page.locator('.current').evaluate((e) => +e.style.getPropertyValue('--offset'))
  }
  async function tapTip(kind) {
    const box = await page.locator(kind === 'peek' ? '.dial.peek' : '.current .dial').boundingBox()
    await page.touchscreen.tap(box.x + box.width / 2, box.y + box.height / 2)
  }
  async function chart() {
    return page.locator('#chartPicker').getAttribute('data-system')
  }
  async function pose() {
    return page.locator('#drawing').evaluate((e) => [e.dataset.pose, e.dataset.zoom, e.dataset.radius])
  }
  const before = await pose()
  assert.deepEqual(await page.locator('#chartPicker .chart').count(), 2)
  // A real tap should change only that bit, never the angle or sheet.
  for (const expected of ['Divise', 'Apply']) {
    await page.locator('.current [data-axis="1"][aria-pressed=false]').tap()
    await settle()
    assert.deepEqual(await page.locator('#structureName').textContent(), expected)
    const actual = [await offset(), await chart(), await pose()]
    assert.deepEqual(actual, [0, 'operational', before], JSON.stringify([expected, before, actual]))
    assert.deepEqual(await page.locator('#operations').getAttribute('data-sheet'), 'collapsed')
  }
  await tapTip('peek')
  await settle()
  assert((await offset()) === 0 && (await chart()) === 'categorical')
  await tapTip('dial')
  await settle()
  assert((await offset()) === 0 && (await chart()) === 'operational')
  // On an Oplax point the first field selects opposite ends in the
  // two charts. Check the highlight alongside the values in flight.
  await setMotion(page, true)
  await page.locator('.current [data-value=Oplax]').click()
  await setMotion(page, false)
  const tensor = await page.locator('.tensors').boundingBox()
  const track = await page.locator('.current .choice').first().boundingBox()
  const [x, y] = [Math.round(track.x + track.width / 2), Math.round(track.y + track.height / 2)]
  await page.mouse.move(x, y)
  await page.mouse.down()
  // Calibrate the drag against a small measured movement, then
  // exercise both sides of the midpoint, including repeated turns.
  await page.mouse.move(x, y - 10)
  await page.waitForFunction(() => +document.querySelector('.current').style.getPropertyValue('--offset') !== 0)
  const pitch = Math.round(10 / Math.abs(await offset()))
  assert(20 < pitch && pitch < track.width * 2, JSON.stringify([pitch, track]))
  const half = Math.round(pitch / 2)
  const drags = [6, Math.round(0.4 * pitch), half - 1, half, half + 1, Math.round(0.75 * pitch), pitch]
  for (const dy of drags
    .concat([Math.round(1.25 * pitch), 2 * pitch, 3 * pitch, 4 * pitch, pitch, 6])
    .map((d) => -d)
    .concat([0])
    .concat(drags)
    .concat([2 * pitch, pitch, half, 0])) {
    await page.mouse.move(x, y + dy, { steps: 2 })
    await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
    const result = await page.locator('#chartPicker').evaluate(
      (el, [dy, pitch]) => {
        const spacing = parseFloat(getComputedStyle(el).getPropertyValue('--step'))
        const all = (s) => [...el.querySelectorAll(s)]
        const box = (e) => e.getBoundingClientRect()
        const centre = (e) => box(e).top + box(e).height / 2
        const active = el.querySelector('.current')
        const field = active.querySelector('.choice')
        const step = -Math.sign(dy) * Math.round(Math.abs(dy) / pitch)
        const distance = Math.abs(-dy / pitch - step)
        if ((el.dataset.system === 'categorical') !== !!(step % 2)) return 'chart'
        if (getComputedStyle(el).perspective !== 'none') return 'perspective'
        const text = [field.querySelector('svg'), field.querySelector('[aria-pressed=true] > span')]
        const neutral = getComputedStyle(document.querySelector('.tensors .rowLabel')).color
        const dials = all('.dial')
        for (const dial of dials) {
          const offset = +dial.closest('.chart').style.getPropertyValue('--offset')
          const style = getComputedStyle(dial)
          const y = centre(dial)
          const top = centre(field) - spacing
          const icon = box(dial.querySelector('svg')),
            word = box(dial.querySelector('span'))
          if (Math.abs((icon.left + word.right) / 2 - box(el).left - box(dial.parentNode).width / 2) > 1)
            return 'chart centre'
          if (
            y < top - 0.15 ||
            y > centre(field) + 0.15 ||
            !box(dial).height ||
            style.color !== neutral ||
            getComputedStyle(dial.querySelector('svg')).color !== neutral
          )
            return ['chart name', offset, box(dial).height, y, centre(field), style.color, neutral]
          if (!distance && !(offset ? +style.opacity > 0 && +style.opacity < 1 : +style.opacity === 1))
            return 'rest opacity'
        }
        if (distance === 0.5 && dials.filter((d) => +getComputedStyle(d).opacity > 0).length !== 1)
          return 'rear ink at crossing'
        // At the crossing only the label following the drag is in front.
        if (Math.abs(dy) === pitch / 2) {
          const front = dials.find((d) => +getComputedStyle(d).opacity > 0)
          const name = dy > 0 ? 'Categorical' : 'Operational'
          if (front.ariaLabel !== name || front.closest('.chart').style.zIndex !== '1')
            return ['backwards wheel', dy, front.ariaLabel]
        }
        if (text.some((e) => Math.abs(centre(e) - centre(field) - spacing * (dy / pitch + step)) > 0.6))
          return 'tracking'
        const heads = all('.headings').filter((h) => box(h).height && +getComputedStyle(h).opacity > 0)
        const strength = +getComputedStyle(el.querySelector('.domains')).opacity
        if (all('.domains').length !== 1 || heads.length !== (strength === 0 ? 0 : step % 2 ? 1 : 2))
          return 'duplicated headings'
        if (
          (!distance && strength !== 1) ||
          (distance === 0.5 && strength !== 0) ||
          (distance > 0 && distance < 0.25 && !(strength > 0 && strength < 1))
        )
          return 'heading fade'
        for (const h of heads) {
          if (
            Math.abs(+getComputedStyle(h).opacity - strength) > 0.01 ||
            getComputedStyle(h).transform !== 'none'
          )
            return 'heading fade'
          for (const [i, span] of [...h.children].entries()) {
            const r = box(active.querySelectorAll('.choice')[i])
            if (
              Math.abs(box(span).left + box(span).right - r.left - r.right) > 0.1 ||
              Math.abs(centre(span) - centre(h)) > box(h).height / 2
            )
              return 'heading position'
          }
          if (h.classList.contains('mapping') || step % 2) {
            if (box(h).bottom > box(field).top + 0.5) return 'top heading'
          } else if (box(h).top < box(field).bottom - 0.5) return 'bottom heading'
        }
        const ctx = document.createElement('canvas').getContext('2d', { willReadFrequently: true })
        const rgb = (color) => {
          ctx.fillStyle = color
          ctx.fillRect(0, 0, 1, 1)
          return ctx.getImageData(0, 0, 1, 1).data
        }
        const palette = getComputedStyle(el)
        const mid = rgb(palette.getPropertyValue('--mid'))
        const accent = rgb(palette.getPropertyValue('--accent'))
        for (const row of all('.chart')) {
          const away = +row.style.getPropertyValue('--away')
          for (const b of row.querySelectorAll('button[data-index]')) {
            if (Math.abs(+getComputedStyle(b).opacity - (1 - away)) > 0.01) return 'value fade'
            for (const part of [b.querySelector('svg'), b.querySelector('span')]) {
              const caption = part.matches('span')
              const target = caption ? rgb(palette.getPropertyValue('--text')) : accent
              const weight = row === active && (caption || b.ariaPressed === 'true') ? strength : 0
              const color = rgb(getComputedStyle(part).color)
              if (color.some((c, i) => Math.abs(c - mid[i] - (target[i] - mid[i]) * weight) > 2))
                return ['accent', b.title, weight, Array.from(color), Array.from(mid), Array.from(accent)]
            }
          }
        }
        const ink = getComputedStyle(field, '::before')
        const shift = Math.abs(dy) % (2 * pitch)
        const t = Math.min(shift, 2 * pitch - shift) / pitch
        // The initial press spring may still be relaxing while dragging.
        const [op, cat] = all('[data-dim="1"]').map((g) => +g.style.getPropertyValue('--position'))
        const progress = (1 - t) * op + t * cat
        if (Math.abs(progress - t) > 0.071) return 'unexpected press excursion'
        const probe = document.createElement('div')
        probe.style.cssText = 'position:absolute;width:calc(100px * ' + ink.getPropertyValue('--thumb') + ')'
        document.body.append(probe)
        const fraction = box(probe).width / 100
        probe.remove()
        if (!ink.clipPath.startsWith('inset') || Math.abs(fraction - progress) > 0.01)
          return ['highlight', ink.clipPath, progress, fraction]
        return null
      },
      [dy, pitch],
    )
    assert(result == null, JSON.stringify([dy, result]))
    assert.deepEqual(await page.locator('.current .choice').first().boundingBox(), track)
    assert.deepEqual(await page.locator('.tensors').boundingBox(), tensor)
  }
  await page.mouse.up()
  await settle()
  assert(
    (await page.locator('#structureName').textContent()) === 'Unapply' &&
      isDeepStrictEqual(await pose(), before),
  )
  assert.deepEqual(await page.locator('#operations').getAttribute('data-sheet'), 'collapsed')
  // Speed affects the tangent, never the side of the midpoint we settle on.
  for (const pause of [0, 110]) {
    for (const dy of [6, half - 1, half, half + 1, 2 * pitch].flatMap((d) => [-1, 1].map((sign) => sign * d))) {
      const previous = await chart()
      await page.mouse.move(x, y)
      await page.mouse.down()
      await page.mouse.move(x, y + dy)
      if (pause) {
        await page.waitForTimeout(pause)
      }
      await page.mouse.up()
      await settle()
      assert(
        (await offset()) === 0 &&
          isDeepStrictEqual(
            !isDeepStrictEqual(await chart(), previous),
            pitch / 2 <= Math.abs(dy) && Math.abs(dy) < 1.5 * pitch,
          ),
      )
    }
  }
  const picker = page.locator('#chartPicker')
  for (const cause of ['pointercancel', 'lostpointercapture']) {
    await picker.evaluate((el) =>
      el.addEventListener('pointerdown', (e) => (el.captured = e.pointerId), { once: true }),
    )
    await page.mouse.move(x, y)
    await page.mouse.down()
    await page.mouse.move(x, y - half - 6, { steps: 3 })
    await picker.evaluate((el, type) => {
      const pointerId = el.captured
      if (type === 'pointercancel') el.dispatchEvent(new PointerEvent(type, { pointerId }))
      else el.releasePointerCapture(pointerId)
    }, cause)
    await page.mouse.move(x, y - 1)
    await page.mouse.up()
    await settle()
    assert(
      (await offset()) === 0 &&
        isDeepStrictEqual(await chart(), cause === 'pointercancel' ? 'categorical' : 'operational'),
    )
    assert(!(await picker.evaluate((el) => el.classList.contains('dragging'))))
  }
  await page.locator('.current .dial').press('ArrowDown')
  await page.waitForFunction("document.querySelector('#drawing').classList.contains('moving')")
  await page.keyboard.press('ArrowUp')
  await settle()
  assert((await offset()) === 0 && (await chart()) === 'operational')
  await page.mouse.move(x, y)
  await page.mouse.wheel(0, 100)
  await page.waitForFunction("document.querySelector('.current').dataset.chart === 'categorical'")
  await settle()
  assert((await offset()) === 0 && (await chart()) === 'categorical')
  await setMotion(page, true)
  async function scroll(deltas) {
    await page.locator('#chartPicker').evaluate((el, values) => {
      // A burst is one input stream. Construct all its events before
      // dispatch so a busy frame cannot insert a gesture-ending pause.
      const stream = values.map(
        (deltaY) => new WheelEvent('wheel', { deltaY, cancelable: true, bubbles: true }),
      )
      for (const event of stream) el.dispatchEvent(event)
    }, deltas)
  }
  // One large trackpad flick, followed immediately by a fresh impulse
  // and a deliberate reversal. Each contributes exactly one step.
  await scroll([-6, -38, -136, -118, -98, -70, -42, -18, -4, -1])
  assert((await offset()) === 0 && (await chart()) === 'operational')
  await scroll([-12, -91, -65, -22, -5])
  assert((await offset()) === 0 && (await chart()) === 'categorical')
  await scroll([3, 24, 109, 91, 62, 30, 3])
  const final = [await offset(), await chart(), await pose()]
  assert.deepEqual(final, [0, 'operational', before], JSON.stringify([final, before]))
  for (const key of ['ArrowDown', 'ArrowUp']) {
    for (let i = 0; i < 6; i++) {
      await page.locator('.current .dial').press(key)
      assert.deepEqual(await chart(), i % 2 ? 'operational' : 'categorical')
      assert.deepEqual(await pose(), before)
    }
  }
  assert.deepEqual(await page.locator('#operations').getAttribute('data-sheet'), 'collapsed')
  console.log('Flat slide, stationary tracks, heading fades, wheel and repeated gestures passed')
}

export default async function (context) {
  const { newPage, url, run } = context
  let page
  try {
    await run('switches', async () => {
      page = await newPage({
        baseURL: url,
        viewport: { width: 1440, height: 960 },
        hasTouch: true,
        reducedMotion: 'reduce',
      })
      await checkSwitches(page)
    })
    await run('switch_spring', async () => {
      await checkSwitchSpring(context, url)
    })
    await run('slide', async () => {
      await checkSlide(page)
    })
  } finally {
    await page?.close()
  }
}
