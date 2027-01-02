import { fields } from '../../dist/settings.js'
import assert from 'node:assert/strict'
import { isDeepStrictEqual } from 'node:util'
import { loadCube } from '../playwright.mjs'
import { setMotion } from '../drawing.mjs'
import { checkWires } from '../strokes.mjs'

async function checkClearance(page) {
  // Use actual SVG endpoints and path lengths, including strokes that
  // span more than one marker plane. Hit paths stay corner to corner.
  const result = await page.evaluate(() => {
    const $ = (s) => document.querySelector(s),
      all = (s) => [...document.querySelectorAll(s)]
    const set = (id, value) => {
      const input = $('#view-' + id)
      input.value = value
      input.dispatchEvent(new Event('input', { bubbles: true }))
    }
    const hits = all('#geometry .hit')
    for (const projection of ['cube', 'nested']) {
      $('[data-projection=' + projection + ']').click()
      for (const diameter of [2, 6, 16]) {
        set('radius', diameter)
        for (const axis of [3, 2, 0, 1]) {
          $('#selectors [data-axis="' + axis + '"][aria-pressed=false]').click()
          const dot = $('circle.selected'),
            id = dot.dataset.point,
            radius = +dot.getAttribute('r')
          const gap = radius + 1.75
          let count = 0
          for (const [i, hit] of hits.entries()) {
            if (hit.tabIndex !== 0) continue
            const full = hit.getTotalLength()
            const incident = hit.dataset.edge.split('~').includes(id)
            const parts = all('.cubeEdge[data-wire="' + i + '"]')
            const ink = parts.reduce((sum, p) => sum + p.getTotalLength(), 0)
            const expected = incident ? Math.max(0, full - gap) : full
            if (Math.abs(ink - expected) > 0.002) return [id, hit.dataset.edge, ink, expected]
            if (!incident) continue
            count++
            const dist = (p) => Math.hypot(p.x - dot.cx.baseVal.value, p.y - dot.cy.baseVal.value)
            if (Math.min(dist(hit.getPointAtLength(0)), dist(hit.getPointAtLength(full))) > 0.002)
              return 'shortened hit path'
            for (const path of parts) {
              const length = path.getTotalLength()
              if (!length) continue
              const at = path.getPointAtLength(0),
                origin = hit.getPointAtLength(0)
              if (Math.min(dist(at), dist(path.getPointAtLength(length))) < gap - 0.002)
                return 'wrong end trimmed'
              if (
                getComputedStyle(path).strokeDasharray !== 'none' &&
                Math.abs(
                  parseFloat(path.style.strokeDashoffset) + Math.hypot(at.x - origin.x, at.y - origin.y),
                ) > 0.002
              )
                return 'shifted dash phase'
            }
          }
          if (count !== (projection === 'nested' ? 4 : 3)) return [projection, count]
        }
      }
    }
    $('#viewRestore').click()
    $('[data-projection=cube]').click()
  })
  assert(result == null, JSON.stringify(result))
  console.log('Selected vertex clearance, dashed intervals and full hit paths passed')
}

async function checkCubeWires(page) {
  await checkWires(page, 'cube', 12)
}

async function checkCompass(page) {
  // Sweep both charts through signed axis stops and complete turns.
  const { min, max, value } = fields.compassSize
  for (const [w, h, size] of [
    [1440, 900, min],
    [1440, 900, max],
    [1920, 1200, value],
    [402, 874, value],
    [402, 874, max],
    [874, 402, value],
    [402, 681, min],
    [402, 681, value],
    [402, 681, max],
    [320, 568, value],
    [375, 667, value],
    [568, 320, max],
    [568, 320, min],
    [756, 352, value],
    [844, 390, value],
    [1440, 1032, value],
    [1920, 1477, max],
    [2560, 1440, value],
    [2560, 720, min],
    [900, 900, value],
    [1024, 1024, max],
  ]) {
    await page.setViewportSize({ width: w, height: h })
    await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
    await page.waitForFunction(([w, h]) => innerWidth === w && innerHeight === h, [w, h])
    const result = await page.evaluate(
      ([size, normal]) => {
        const $ = (s) => document.querySelector(s)
        const g = $('#gizmo'),
          stage = $('#space'),
          drawing = $('#drawing')
        const box = (e) => e.getBoundingClientRect()
        const set = $('#view-compassSize')
        const rect = JSON.stringify(box(drawing))
        set.value = size
        set.dispatchEvent(new Event('input', { bubbles: true }))
        const fixed = JSON.stringify(box(g))
        const tips = [...g.querySelectorAll('button')]
        const key = (key) => g.dispatchEvent(new KeyboardEvent('keydown', { key, cancelable: true }))
        const bounds = box(stage),
          canvas = box(drawing)
        if (
          Math.abs(canvas.left + canvas.right - bounds.left - bounds.right) > 0.1 ||
          Math.abs(canvas.top + canvas.bottom - bounds.top - bounds.bottom) > 0.1
        )
          return 'off-centre drawing'
        const widgets = [...document.querySelectorAll('.slicePicker,#projectionPicker,.cameraTools')].map(box)
        const near = (a, b) => Math.abs(a - b) < 0.08
        const x = box(g).left + box(g).width / 2,
          y = box(g).top + box(g).height / 2
        const { width, height } = bounds
        const left = x - bounds.left,
          bottom = bounds.bottom - y
        const reference = width === 402 && innerHeight === 681
        const radius = drawing.dataset.radius
        if (size === normal) {
          for (const b of drawing.querySelectorAll('#vertices button:not([hidden])')) {
            const r = box(b)
            for (const tip of tips) {
              const t = box(tip.lastElementChild)
              if (r.left < t.right && r.right > t.left && r.top < t.bottom && r.bottom > t.top)
                return ['compass at home', b.textContent, tip.title]
            }
          }
        }
        // A preview must leave room for the labels, and the
        // unzoomed diagram should still occupy a useful part of it.
        if (size === normal) {
          const xs = [...drawing.querySelectorAll('circle[data-point]')]
            .filter((dot) => +dot.style.opacity > 0)
            .map((dot) => +dot.getAttribute('cx'))
          const usable = (points) => Math.max(...points) - Math.min(...points) >= Math.min(width, height) * 0.25
          if (!usable(xs) || usable(xs.map(() => xs[0]))) return ['collapsed diagram', width, height, xs]
        }
        const arm = (b) => {
          const r = box(b.firstElementChild)
          return Math.hypot(r.left + r.width / 2 - x, r.top + r.height / 2 - y)
        }
        const spelling = () => tips.map((b) => b.lastElementChild.textContent)
        let previous
        for (let pass = 0; pass < 2; pass++) {
          const names = spelling(),
            actual = names.join()
          const distinct = (items) =>
            items.length === tips.length && items.every((s) => s.trim()) && new Set(items).size === items.length
          if (!distinct(names) || distinct(names.map(() => names[0])) || !distinct(tips.map((b) => b.title)))
            return ['ambiguous compass', actual]
          for (const [i, b] of tips.entries()) {
            const label = b.lastElementChild,
              style = getComputedStyle(label)
            const lines = names[i].split('\n').length
            if (style.textAlign !== 'center' || !near(box(label).height, lines * parseFloat(style.lineHeight)))
              return ['line layout', actual, box(label), style.lineHeight]
            if (
              b.getAttribute('aria-label') !== 'Align with ' + b.title ||
              !names[i].split('\n').every((word) => b.title.includes(word.replace(/\.$/, ''))) ||
              /\b(Dom|Cod|Co|Contra)\b/.test(b.title)
            )
              return 'short accessible name'
          }
          const inspect = () => {
            if (JSON.stringify(box(g)) !== fixed || JSON.stringify(box(drawing)) !== rect)
              throw Error('view moved')
            if (spelling().join() !== actual) throw Error('legend changed during rotation')
            if (drawing.dataset.radius !== radius && $('[data-projection=cube]').ariaPressed === 'true')
              throw Error('scale changed')
            for (const d of drawing.querySelectorAll('circle[data-point]')) {
              if (+d.style.opacity === 0) continue
              const x = d.cx.baseVal.value,
                y = d.cy.baseVal.value
              if (Math.min(x, y, canvas.width - x, canvas.height - y) < d.r.baseVal.value)
                throw Error('clipped dot ' + d.dataset.point)
            }
            const readable = []
            for (const b of drawing.querySelectorAll('#vertices button:not([hidden])')) {
              const r = box(b)
              if (+getComputedStyle(b).opacity >= 0.4) readable.push(r)
              if (
                Math.min(
                  r.left - canvas.left,
                  canvas.right - r.right,
                  r.top - canvas.top,
                  canvas.bottom - r.bottom,
                ) < 1
              )
                throw Error('clipped operation ' + b.textContent)
              if (widgets.some((t) => t.bottom > r.top && t.left < r.right && t.right > r.left))
                throw Error('toolbar overlap ' + b.textContent)
            }
            for (const b of tips) {
              const r = box(b.lastElementChild)
              if (
                +getComputedStyle(b.lastElementChild).opacity > 0.01 &&
                readable.some(
                  (t) => r.left < t.right && r.right > t.left && r.top < t.bottom && r.bottom > t.top,
                )
              )
                throw Error('compass touches operation ' + b.title)
              const tip = box(b.firstElementChild),
                tx = tip.left + tip.width / 2,
                ty = tip.top + tip.height / 2
              if (tx < x - 8 && Math.abs(ty - y) < 0.1 && r.right > tx - 1.8)
                throw Error('arm overlaps ' + b.title)
              if (
                Math.min(
                  r.left - bounds.left,
                  bounds.right - r.right,
                  r.top - bounds.top,
                  bounds.bottom - r.bottom,
                ) < (Math.min(width, height) >= 680 ? 15.5 : 5.95)
              )
                throw Error('clipped ' + b.title + ' ' + JSON.stringify([bounds, size, r]))
            }
          }
          const lengths = [0, 0, 0]
          for (const tip of tips) {
            tip.click()
            inspect()
            for (const b of tips) {
              const i = +b.dataset.dim
              if (i === +tip.dataset.dim) {
                if (!near(arm(b), 0)) return 'misaligned axis'
              } else {
                if (lengths[i] && !near(lengths[i], arm(b))) return 'arm resized'
                lengths[i] = arm(b)
              }
            }
          }
          if (!lengths.every((v) => v > 0) || !near(lengths[1], lengths[2]) || lengths[0] < lengths[1])
            return ['arm proportions', lengths]
          if (previous && previous.some((n, i) => !near(lengths[i], n))) return 'chart resized arms'
          previous = lengths
          for (const [direction, steps] of [
            ['ArrowRight', 36],
            ['ArrowUp', 21],
            ['ArrowDown', 21],
            [']', 36],
          ]) {
            for (let i = 0; i < steps; i++) {
              key(direction)
              inspect()
            }
          }
          key('Home')
          // Exercise both projections and tensors at the reference size.
          // Repeating them at every size exhausts WebKit's history quota.
          if (reference && size === normal) {
            for (const selector of [
              '[data-projection=nested]',
              '[data-axis="3"][data-value=Sum]',
              '[data-projection=cube]',
              '[data-axis="3"][data-value=Product]',
            ]) {
              $(selector).click()
              inspect()
            }
          }
          $('.current .dial').click()
        }
        if (left >= width / 2 || bottom >= height / 2) return ['insets', left, bottom]
        return null
      },
      [size, value],
    )
    assert(result == null, JSON.stringify([w, h, size, result]))
  }
  await page.setViewportSize({ width: 1440, height: 960 })
  await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
  console.log('Proportional compass, multiline names, fixed centre and rotation bounds passed')
}

async function checkTipTargets(page) {
  // Exercise the largest compass even when this test runs by itself.
  await page.locator('#view-compassSize').evaluate((el) => {
    el.value = el.max
    el.dispatchEvent(new Event('input', { bubbles: true }))
  })
  await page.setViewportSize({ width: 402, height: 681 })
  const drawing = page.locator('#drawing')
  const pose = async () => await drawing.getAttribute('data-pose')
  const tips = page.locator('#gizmo button')
  async function centre(el) {
    const r = await el.boundingBox()
    return [r.x + r.width / 2, r.y + r.height / 2]
  }
  let label
  for (let i = 0; i < 6; i++) {
    const button = tips.nth(i)
    await button.press('Enter')
    const expected = await pose()
    await drawing.press('Home')
    // Let the new home hit regions reach the compositor before touch
    // input. A synthesized click may arrive after touchscreen.tap returns.
    await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
    label = button.locator('span:last-child')
    assert(
      await label.evaluate((el) => {
        const r = el.getBoundingClientRect()
        return document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2) === el
      }),
      JSON.stringify(i),
    )
    await page.touchscreen.tap(...(await centre(label)))
    await page.waitForFunction((pose) => document.querySelector('#drawing').dataset.pose === pose, expected, {
      timeout: 2500,
    })
    await drawing.press('Home')
    await page.mouse.click(...(await centre(button.locator('span:first-child'))))
    assert.deepEqual(await pose(), expected)
  }
  for (const [w, h] of [
    [402, 681],
    [402, 874],
    [756, 352],
    [320, 568],
  ]) {
    await page.setViewportSize({ width: w, height: h })
    await drawing.press('Home')
    for (let _ = 0; _ < 6; _++) {
      await page.keyboard.press('ArrowRight')
    }
    label = tips.nth(3).locator('span:last-child')
    assert.deepEqual(await label.textContent(), 'Contra')
    assert(
      await label.evaluate((e) => {
        const r = e.getBoundingClientRect()
        return document.elementFromPoint(r.x + r.width / 2, r.y + r.height / 2) === e
      }),
      JSON.stringify(['Contra obscured', w, h]),
    )
    await page.touchscreen.tap(...(await centre(label)))
    assert.deepEqual(await pose(), '0.70711,0.00000,-0.70711,0.00000')
  }
  await drawing.press('Home')
  await page.setViewportSize({ width: 1440, height: 960 })
  await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
  console.log('Mouse, keyboard, touch and Contra over the Sum hit target passed')
}

async function checkPoles(page) {
  // Measure the actual foreground and rear squares before and after eversion.
  const drawing = page.locator('#drawing')
  const radius = await drawing.getAttribute('data-radius')
  for (const [sign, layer] of [
    [1, 'Sum'],
    [-1, 'Product'],
  ]) {
    await page.locator(`#gizmo button[data-dim="0"][data-sign="${sign}"]`).evaluate((b) => b.click())
    const pose = await drawing.getAttribute('data-pose')
    await setMotion(page, false)
    await page.locator(`[data-axis="3"][data-value="${layer}"]`).click()
    await page.locator('#drawing:not(.moving)').waitFor()
    assert(
      isDeepStrictEqual(await drawing.getAttribute('data-pose'), pose) &&
        isDeepStrictEqual(await drawing.getAttribute('data-radius'), radius),
    )
    const widths = await page.locator(`#skeleton circle[data-layer="${layer}"]`).evaluateAll((dots) =>
      [1, -1].map((side) => {
        const xs = dots
          .filter((d) => side * Number(d.style.getPropertyValue('--depth')) > 0)
          .map((d) => d.cx.baseVal.value)
        return xs.length === 4 ? Math.max(...xs) - Math.min(...xs) : 0
      }),
    )
    assert(widths[0] > widths[1] && widths[1] > 0, JSON.stringify([sign, layer, widths]))
    await setMotion(page, true)
    await page.locator('.current .dial').click()
  }
  await page.locator('#cameraReset').click()
  console.log('Polar perspective and eversion in both coordinate systems passed')
}

export default async function (context) {
  const { newPage, url, run } = context
  let page
  try {
    await run('clearance', async () => {
      page = await newPage({
        baseURL: url,
        viewport: { width: 1440, height: 960 },
        hasTouch: true,
        reducedMotion: 'reduce',
      })
      await loadCube(page, url)
      await checkClearance(page)
    })
    await run('cube_wires', async () => {
      await checkCubeWires(page)
    })
    await run('compass', async () => {
      await checkCompass(page)
    })
    await run('tip_targets', async () => {
      await checkTipTargets(page)
    })
    await run('poles', async () => {
      await checkPoles(page)
    })
  } finally {
    await page?.close()
  }
}
