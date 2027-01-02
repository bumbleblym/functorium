import { charts, initialPoint } from '../../dist/space.js'
import { storageKey } from '../../dist/settings.js'
import assert from 'node:assert/strict'
import { isDeepStrictEqual } from 'node:util'
import { loadCube } from '../playwright.mjs'
import { checkWires } from '../strokes.mjs'

async function checkNestedWires(page) {
  await checkWires(page, 'nested', 32)
}

async function checkNested(page) {
  const tensor = (name) => page.locator(`#selectors [data-axis="3"][data-value="${name}"]`)
  const active = page.locator('#vertices .chosen')
  for (const chart of Object.keys(charts)) {
    if (!isDeepStrictEqual(await page.locator('#chartPicker').getAttribute('data-system'), chart)) {
      await page.locator('.current .dial').click()
    }
    let positions = null
    for (const op of [charts[chart].flip(initialPoint, 3), initialPoint]) {
      const layer = op.codomain.tensor,
        expected = op.className
      await tensor(layer).click()
      assert((await active.count()) === 1 && isDeepStrictEqual(await active.textContent(), expected))
      assert.deepEqual(await page.locator('#skeleton circle.selected').count(), 1)
      await page.mouse.move(2, 2)
      const geometry = await page.evaluate((layer) => {
        const dots = [...document.querySelectorAll('#skeleton circle[data-layer]')]
        const labels = [...document.querySelectorAll('#vertices button')]
        const inactive = (el) => el.dataset.layer !== layer
        return {
          xy: dots.map((d) => [d.cx.baseVal.value, d.cy.baseVal.value]),
          muted: dots.filter(inactive).map((d) => +getComputedStyle(d).opacity),
          names: labels.filter(inactive).map((b) => +getComputedStyle(b).opacity),
          faces: [...document.querySelectorAll('#skeleton polygon')]
            .filter((p) => p.style.display !== 'none')
            .map((p) => +p.style.fillOpacity),
        }
      }, layer)
      assert(
        geometry.muted.length === 8 &&
          geometry.muted.every((x) => 0 < x && x < 1) &&
          isDeepStrictEqual(geometry.names, Array(8).fill(0)),
        JSON.stringify(geometry),
      )
      assert(
        geometry.faces.filter((a) => 0 < a && a < Math.max(...geometry.muted)).length >= 3,
        JSON.stringify(geometry),
      )
      if (positions != null) {
        assert.deepEqual(geometry.xy, positions)
      }
      positions = geometry.xy
      const before = page.url()
      for (const value of ['Product', 'Sum']) {
        await tensor(value).hover()
        await page.mouse.down()
        await page.locator('#vertices .counterpart').waitFor()
        assert(isDeepStrictEqual(page.url(), before) && isDeepStrictEqual(await active.textContent(), expected))
        assert.deepEqual(await page.locator('#vertices button:not(.unnamed)').count(), 16)
        await page.mouse.up()
        assert((await page.locator('.counterpart').count()) === 0 && isDeepStrictEqual(page.url(), before))
      }
      const opposite = tensor(layer === 'Sum' ? 'Product' : 'Sum')
      await page.mouse.move(2, 2)
      await opposite.hover()
      const preview = page.locator('#vertices .active')
      assert.notDeepEqual(
        await preview.evaluate((el) => getComputedStyle(el).color),
        await active.evaluate((el) => getComputedStyle(el).color),
      )
      await page.mouse.down()
      const rect = await opposite.boundingBox()
      await page.mouse.move(rect.x + 5, rect.y + 8)
      await page.mouse.up()
      assert.deepEqual(page.url(), before)
    }
  }
  console.log('Nested layer taps, previews, holds and drag cancellation passed')
}

async function checkNestedLegibility({ newPage }, url) {
  const page = await newPage({ viewport: { width: 402, height: 681 }, reducedMotion: 'reduce' })
  await page.goto(url + '#operations=id-sum.dual-sum&projection=nested')
  const selected = page.locator('#vertices .chosen')
  await selected.waitFor()
  assert.deepEqual(await selected.textContent(), 'SumUndecide')
  const inner = page.locator('#view-inner')
  async function resize(w, h) {
    await page.setViewportSize({ width: w, height: h })
    await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
  }
  async function setField(name, value) {
    await page.locator('#view-' + name).evaluate((el, v) => {
      el.value = v
      el.dispatchEvent(new Event('input', { bubbles: true }))
    }, value)
  }
  async function saved() {
    return page.evaluate((key) => JSON.parse(localStorage.getItem(key))?.settings ?? {}, storageKey)
  }
  const scale = Math.trunc(await inner.inputValue())
  for (const theme of ['light', 'dark']) {
    await page.emulateMedia({ colorScheme: theme })
    for (const [w, h] of [
      [402, 681],
      [402, 874],
      [320, 568],
      [568, 320],
      [756, 352],
      [844, 390],
      [874, 402],
      [768, 1024],
      [1440, 960],
    ]) {
      await resize(w, h)
      for (const chart of Object.keys(charts)) {
        if (!isDeepStrictEqual(await page.locator('#chartPicker').getAttribute('data-system'), chart)) {
          await page.locator('.current .dial').click()
        }
        await page.mouse.move(1, 1)
        const result = await page.evaluate(() => {
          const labels = [...document.querySelectorAll('#vertices button')]
          const ink = (b) => +getComputedStyle(b).opacity
          const active = labels.filter((b) => b.dataset.layer === 'Sum')
          const dots = [...document.querySelectorAll('circle[data-point]')].filter((d) => ink(d) > 0.6)
          const gap = (b) => {
            const r = b.getBoundingClientRect()
            return Math.min(
              ...dots
                .filter((d) => +d.parentNode.style.zIndex > +b.style.zIndex)
                .map((d) => {
                  const t = d.getBoundingClientRect(),
                    x = t.left + t.width / 2,
                    y = t.top + t.height / 2
                  return (
                    Math.hypot(Math.max(0, r.left - x, x - r.right), Math.max(0, r.top - y, y - r.bottom)) -
                    d.r.baseVal.value
                  )
                }),
              100,
            )
          }
          return [
            active.map((b) => [ink(b), gap(b)]),
            labels.filter((b) => b.dataset.layer === 'Product').map(ink),
            ink(document.querySelector('#vertices .chosen')),
          ]
        })
        const [active, inactive, chosen] = result
        const clear = active.filter(([a, gap]) => gap >= 3).map(([a, gap]) => a)
        assert(
          active.length === 8 && clear.length >= 7 && isDeepStrictEqual(inactive, Array(8).fill(0)),
          JSON.stringify([theme, w, h, chart, result]),
        )
        assert(
          Math.min(...clear) > (w > h && h < 500 ? 0.48 : 0.5),
          JSON.stringify([theme, w, h, chart, result]),
        )
        assert(
          active.filter(([a, gap]) => gap < 0).every(([a, gap]) => a < 0.01),
          JSON.stringify([theme, w, h, chart, result]),
        )
        assert.deepEqual(chosen, 1, JSON.stringify([theme, w, h, chart, result]))
        if (w > h && h < 500 && chart === 'operational') {
          // At home the rear name should clear the two foreground
          // uprights and their sloping bottom edge, even unselected.
          const bounds = await page.evaluate(() => {
            const dots = (layer) =>
              [...document.querySelectorAll('#vertices [data-layer=' + layer + ']')].map((b) =>
                document.querySelector('circle[data-point="' + b.dataset.point + '"]'),
              )
            const span = (layer) => {
              const xs = dots(layer).map((d) => d.cx.baseVal.value)
              return Math.max(...xs) - Math.min(...xs)
            }
            const [left, right] = ['SumApply', 'SumDivise'].map((name) =>
              dots('Sum').find(
                (d) =>
                  document.querySelector('#vertices [data-point="' + d.dataset.point + '"]').textContent ===
                  name,
              ),
            )
            const r = [...document.querySelectorAll('#vertices button')]
              .find((b) => b.textContent === 'SumUndivise')
              .getBoundingClientRect()
            const origin = document.querySelector('#drawing').getBoundingClientRect()
            return [
              span('Product'),
              span('Sum'),
              r.left - origin.x - left.cx.baseVal.value,
              right.cx.baseVal.value + origin.x - r.right,
              right.cy.baseVal.value + origin.y - r.bottom,
            ]
          })
          assert(Math.min(...bounds.slice(2)) >= -1.5, JSON.stringify([w, h, bounds]))
          if (w === 844) {
            assert(bounds[0] > 175 && bounds[1] > 120, JSON.stringify(bounds))
          }
        }
      }
    }
  }
  const wide = Math.trunc(await inner.inputValue())
  assert(wide < scale, JSON.stringify([wide, scale]))
  await setField('radius', 8)
  assert(!Object.hasOwn(await saved(), 'inner'))
  await resize(402, 681)
  assert.deepEqual(Math.trunc(await inner.inputValue()), scale)
  for (const key of ['ArrowRight', '+', 'Home']) {
    await page.locator('#drawing').press(key)
    assert.deepEqual(Math.trunc(await inner.inputValue()), scale)
  }
  // A real nearer point can still hide the selected name end-on.
  await page.locator('#gizmo [data-dim="2"][data-sign="-1"]').press('Enter')
  assert.deepEqual(await selected.evaluate((e) => +getComputedStyle(e).opacity), 0)
  await page.locator('#drawing').press('Home')
  await setField('inner', wide)
  await setField('labelSize', 'Large')
  assert.deepEqual((await saved()).inner, wide)
  await page.reload()
  await selected.waitFor()
  await resize(320, 568)
  assert.deepEqual(Math.trunc(await inner.inputValue()), wide)
  await page.locator('#viewRestore').evaluate((b) => b.click())
  assert(!Object.hasOwn(await saved(), 'inner') && Math.trunc(await inner.inputValue()) > wide)
  await page.close()
  console.log('Nested label contrast, selected occlusion and responsive scale persistence passed')
}

async function checkTransparentLayers(page) {
  // Hit-test both hidden layers, then inspect their operations with the keyboard.
  await page.mouse.move(2, 2)
  await page.evaluate(() => {
    for (const [key, value] of [
      ['inactive', 100],
      ['bridges', 'Hidden'],
    ]) {
      const field = document.querySelector('#view-' + key)
      field.value = value
      field.dispatchEvent(new Event('input', { bubbles: true }))
    }
  })
  for (const [active, inactive] of [
    ['Sum', 'Product'],
    ['Product', 'Sum'],
  ]) {
    await page.locator(`#selectors [data-axis="3"][data-value="${active}"]`).click()
    await page.mouse.move(2, 2)
    const dots = page.locator(`#skeleton circle[data-layer="${inactive}"]`)
    assert(
      (await dots.count()) === 8 &&
        (await dots.evaluateAll((dots) =>
          dots.every((dot) => {
            const r = dot.getBoundingClientRect()
            const stack = document.elementsFromPoint(r.left + r.width / 2, r.top + r.height / 2)
            const label = document.querySelector('#vertices [data-point="' + dot.dataset.point + '"]')
            return (
              getComputedStyle(dot).opacity === '0' &&
              !stack.includes(dot) &&
              getComputedStyle(dot).pointerEvents === 'none' &&
              getComputedStyle(label).pointerEvents === 'none' &&
              label.tabIndex === 0
            )
          }),
        )),
    )
    // The 12 inactive wires and 8 bridges still support keyboard comparisons.
    assert.deepEqual(
      await page
        .locator('#geometry .hit[tabindex="0"]')
        .evaluateAll((hits) => hits.filter((h) => getComputedStyle(h).pointerEvents === 'none').length),
      20,
    )
    const label = page.locator(`#vertices [data-layer="${inactive}"]`).first()
    await label.focus()
    assert(await label.evaluate((el) => document.activeElement === el && +getComputedStyle(el).opacity > 0))
    await label.blur()
  }
  await page.locator('#viewRestore').evaluate((button) => button.click())
  console.log('Transparent layers exclude pointer hits and retain keyboard inspection')
}

export default async function (context) {
  const { newPage, url, run } = context
  let page
  try {
    await run('nested_wires', async () => {
      page = await newPage({
        baseURL: url,
        viewport: { width: 1440, height: 960 },
        hasTouch: true,
        reducedMotion: 'reduce',
      })
      await loadCube(page, url)
      await checkNestedWires(page)
    })
    await run('nested', async () => {
      await checkNested(page)
    })
    await run('nested_legibility', async () => {
      await checkNestedLegibility(context, url)
    })
    await run('transparent_layers', async () => {
      await checkTransparentLayers(page)
    })
  } finally {
    await page?.close()
  }
}
