import { publication } from '../public-reference.mjs'
import assert from 'node:assert/strict'
import { isDeepStrictEqual } from 'node:util'
import { freshDocument } from '../checks.mjs'
import { decode } from '../pixels.mjs'
import { pixelDelta } from '../strokes.mjs'

const data = publication()

async function checkArrowheads(page) {
  // Compare the painted triangle's centre with the last part of the shaft.
  // Sample both diagonals, the two long bent paths and the vertical join.
  // SVG orient="auto" can be present even when every head points right.
  const heads = await page.evaluate(() => {
    const arms = ['Contravariant', 'Functor']
    return [
      ...arms.map((id) => ['Invariant', id]),
      ...['Contravariant', 'Witherable', 'AffineShape'].map((id) => [id, 'Phantom']),
    ].map(([a, b]) => {
      const wire = document.querySelector(`.wire[data-a="${a}"][data-b="${b}"]`)
      const length = wire.getTotalLength(),
        matrix = wire.getScreenCTM()
      const at = (d) => wire.getPointAtLength(length - d).matrixTransform(matrix)
      const tip = at(0),
        centre = at(5)
      return [a, b, tip.x, tip.y, centre.x, centre.y, Math.hypot(matrix.a, matrix.b)]
    })
  })
  async function capture() {
    return decode(await page.screenshot({ scale: 'css' }))
  }

  const arrows = await capture()
  const hide = await page.addStyleTag({ content: '#wires .wire { marker-end: none !important }' })
  const delta = pixelDelta(arrows, await capture())
  await hide.evaluate((el) => el.remove())
  for (const [a, b, x, y, cx, cy, scale] of heads) {
    // The triangle's centroid lies five graph units behind its endpoint.
    // Stay inside the gap to neighbouring markers.
    const radius = Math.round(9 * scale)
    let weight = 0,
      dx = 0,
      dy = 0
    for (let i = Math.trunc(x) - radius; i < Math.trunc(x) + radius + 1; i++) {
      for (let j = Math.trunc(y) - radius; j < Math.trunc(y) + radius + 1; j++) {
        if ((i + 0.5 - x) ** 2 + (j + 0.5 - y) ** 2 > radius ** 2) {
          continue
        }
        const ink = delta.getpixel([i, j])
        weight += ink
        dx += ink * (i + 0.5 - cx)
        dy += ink * (j + 0.5 - cy)
      }
    }
    assert(
      weight && dx ** 2 + dy ** 2 < (1.5 * scale * weight) ** 2,
      JSON.stringify([a, b, x, y, dx, dy, weight]),
    )
  }
}

async function checkBranches({ newPage }, url) {
  // Navigate one plane, retaining independent filter, camera and focus state.
  const version = data.packages.semialign
  const [major, minor] = version.split('.').map(Number)
  const splitZip = major > 1 || (major === 1 && minor >= 4)
  const page = await newPage({ reducedMotion: 'reduce' })
  page.setDefaultTimeout(5000)
  for (const [w, h] of [
    [320, 568],
    [402, 874],
    [844, 390],
    [1440, 900],
  ]) {
    await page.setViewportSize({ width: w, height: h })
    await page.emulateMedia({ colorScheme: [320, 1440].includes(w) ? 'dark' : 'light' })
    await freshDocument(page, url + `?branches=${w}#orion=functor`)
    await page.locator('#branch').waitFor()
    await page.evaluate('document.fonts.ready')
    const nodes = page.locator('#nodes .node')
    assert.deepEqual(
      await nodes.count(),
      Object.values(data.atlas.parallel.subjects).filter((n) => n === 1).length,
    )
    assert(!(await page.locator('.node[aria-pressed=true]').count()))
    assert.deepEqual(await page.locator('.node[data-slot="Applicative"]:not(.offstage)').count(), 1)
    if (w === 320) {
      assert(
        await page.evaluate(() => {
          const hidden = new Set([...document.querySelectorAll('.node.offstage')].map((n) => n.dataset.slot))
          const crossing = [...document.querySelectorAll('.wire')].filter(
            (p) => hidden.has(p.dataset.a) !== hidden.has(p.dataset.b),
          )
          return crossing.length > 0 && crossing.every((p) => +getComputedStyle(p).opacity > 0)
        }),
      )
    }
    async function camera() {
      return page.locator('#plane').evaluate((el) => el.style.transform)
    }

    async function toolbar() {
      return await page.evaluate(() => {
        const bounds = [...document.querySelector('.orionBar').children]
          .filter((el) => el.getClientRects().length)
          .map((el) => el.getBoundingClientRect())
        return bounds.every(
          (r, i) =>
            (!i || r.left >= bounds[i - 1].right) &&
            r.right <= document.querySelector('#canvas').getBoundingClientRect().right + 1,
        )
      })
    }

    assert(await toolbar(), JSON.stringify([w, 'toolbar']))
    // Inspect the expanded surface, including the longest page hint.
    for (const menu of ['page', 'branch', 'libraries']) {
      const trigger = page.locator('#' + menu)
      if (!(await trigger.isVisible())) {
        continue
      }
      await trigger.click()
      assert(
        await trigger.evaluate((el) => {
          const menu = el.nextElementSibling,
            r = menu.getBoundingClientRect()
          const area = document.querySelector('#canvas').getBoundingClientRect()
          return (
            r.left >= area.left &&
            r.right <= area.right + 1 &&
            r.bottom <= area.bottom &&
            menu.scrollWidth <= menu.clientWidth + 1
          )
        }),
        JSON.stringify([w, menu]),
      )
      await page.keyboard.press('Escape')
    }
    const original = await camera()
    await page.locator('#libraries').click()
    await page.locator('[data-package="semialign"]').uncheck()
    await page.keyboard.press('Escape')
    assert((await toolbar()) && isDeepStrictEqual(original, await camera()), JSON.stringify([w, 'filter']))
    assert(await page.locator('[data-slot="Zip"]').isDisabled())
    assert(await page.locator('[data-slot="Key.Zip"]').isEnabled())
    await page.locator('#branch').click()
    await page.locator('[data-branch="Composition"]').click()
    assert.deepEqual(await page.locator('[data-slot="MonadFix"][data-family=member]').count(), 1)
    assert.deepEqual(await page.locator('[data-slot="Alternative"][data-family=prerequisite]').count(), 1)
    await page.locator('#branch').click()
    await page.locator('[data-branch="Pairing"]').click()
    assert(!isDeepStrictEqual(await camera(), original) && (await page.locator('#branchMenu').isHidden()))
    assert(await page.locator('#branch').evaluate((el) => el === document.activeElement))
    assert.deepEqual(await page.locator('#details h1 .subject').textContent(), 'Class hierarchy')
    await page.locator('[data-slot="Key.Zip"]').click()
    assert.deepEqual(await page.locator('.node[aria-pressed=true]:not(.offstage)').count(), 1)
    const link = await page.locator('#details .crumb a').getAttribute('href')
    assert(link.includes('/keys-') && link.endsWith('Data-Key.html#t:Zip'), JSON.stringify(link))
    if (w <= 780) {
      await page.keyboard.press('Escape')
    }
    await page.locator('#fit').click()
    assert.deepEqual(await page.locator('.node.offstage').count(), 0)
    const overview = await camera()
    await page.locator('#searchBtn').click()
    await page.locator('#q').fill('RepeatWithIndex')
    await page.locator('#q').press('Enter')
    assert.deepEqual(await page.locator('#details h1 .subject').textContent(), 'RepeatWithIndex')
    assert.deepEqual(await page.locator('.wire.dep').count(), splitZip ? 11 : 10)
    assert(await page.locator('[data-slot="Zip"]').isEnabled())
    assert.deepEqual(await camera(), overview, JSON.stringify([w, 'search moved Orion']))
    if (w <= 780) {
      await page.keyboard.press('Escape')
    }
    await page.locator('#percent').click()
    assert.notDeepEqual(await camera(), overview)
    assert.deepEqual(await page.locator('[data-slot="RepeatWithIndex"]:not(.offstage)').count(), 1)
    assert(
      await nodes.evaluateAll((nodes) =>
        nodes.every((el) => el.scrollWidth <= el.clientWidth + 1 && el.scrollHeight <= el.clientHeight + 1),
      ),
      JSON.stringify(w),
    )
    assert(await page.evaluate('!localStorage.length && !sessionStorage.length'))
  }
  await page.close()
}

async function checkHierarchy({ newPage }, url) {
  // Switch layers without moving, remounting or losing the selected class.
  const page = await newPage({ reducedMotion: 'reduce' })
  page.setDefaultTimeout(5000)
  for (const [w, h] of [
    [390, 844],
    [1440, 900],
  ]) {
    await page.setViewportSize({ width: w, height: h })
    await freshDocument(page, url + `?layers=${w}#orion=functor`)
    const current = page.locator('#layerPicker [data-layer=current]')
    const proposed = page.locator('#layerPicker [data-layer=proposed]')
    await current.waitFor()
    await page.evaluate('document.fonts.ready')
    assert.deepEqual(await current.getAttribute('aria-pressed'), 'true')
    assert(!(await page.locator('.node[data-slot=Branch]').count()))
    await page.evaluate(() => {
      window.path = document.querySelector('.wire[data-a=Functor][data-b=Apply]')
      window.routes = [...document.querySelectorAll('#wires [data-a]')].map((el) => [el, el.getAttribute('d')])
      window.camera = document.querySelector('#plane').style.transform
      window.positions = [...document.querySelectorAll('#nodes [data-slot]')].map((n) => [
        n,
        n.style.left,
        n.style.top,
      ])
      window.slot = document.querySelector('[data-slot=Apply]')
    })
    await proposed.focus()
    await page.keyboard.press('Enter')
    assert(page.url().includes('layer=proposed'))
    assert(
      await page.evaluate(
        () =>
          window.path &&
          window.path === document.querySelector('.dormant[data-a=Functor][data-b=Apply]') &&
          document.querySelector('.wire[data-a=Functor][data-b=Product]') &&
          document.querySelector('.wire[data-a=Product][data-b=Apply]') &&
          document.querySelector('.wire[data-a=Invariant][data-b=Functor]') &&
          window.routes.length &&
          window.routes.every(([el, d]) => el.isConnected && d === el.getAttribute('d')) &&
          window.camera === document.querySelector('#plane').style.transform &&
          window.positions.every(([el, x, y]) => el.isConnected && el.style.left === x && el.style.top === y) &&
          window.slot === document.querySelector('.node[data-slot=Apply]'),
      ),
    )
    assert(
      await page.evaluate(() => {
        const x = (name) => {
          const el = document.querySelector(`.node[data-slot="${name}"]:not(.offstage)`)
          const rect = el.getBoundingClientRect()
          return rect.left + rect.width / 2
        }
        const axis = x('Invariant')
        const frame = document.querySelector('#canvas').getBoundingClientRect()
        return (
          Math.abs(axis - frame.left - frame.width / 2) < 1 &&
          Math.abs(x('Functor') + x('Contravariant') - 2 * axis) < 2 &&
          Math.abs(x('Phantom') - axis) < 1 &&
          !document.querySelector('.node[data-slot="EmptyShape"]')
        )
      }),
      JSON.stringify([w, 'outer diamond']),
    )
    await checkArrowheads(page)
    assert.deepEqual(await page.locator('.node[data-slot=TotalLookup]').count(), 1)
    assert.deepEqual(await page.locator('.node[data-slot=Indexable]').count(), 1)
    for (const [a, b] of [
      ['Semialign', 'Union'],
      ['Union', 'Align'],
    ]) {
      assert.deepEqual(await page.locator(`.wire[data-a=${a}][data-b=${b}]`).count(), 1)
    }
    assert.deepEqual(
      await page.locator('.wire[data-a=Apply][data-b=Applicative]').getAttribute('data-level'),
      'ByType',
    )
    assert(!(await page.locator('.wire[data-a=Functor][data-b=Applicative]').count()))
    // A tensor layer belongs to the cube. A vertex click must not
    // dispatch another navigation or change the hierarchy preference.
    await page.locator('#toOperations').click()
    const before = await page.evaluate('history.length')
    await page
      .locator('#vertices button:not(.chosen)[data-layer]')
      .first()
      .evaluate((el) => el.click())
    assert.deepEqual(await page.evaluate('history.length'), before + 1)
    await page.locator('#toOrion').click()
    assert.deepEqual(await proposed.getAttribute('aria-pressed'), 'true')
    await page.locator('#branch').click()
    await page.locator('#branchMenu [data-branch="Choice"]').click()
    await page.locator('.node[data-slot=Branch]:not(.offstage)').click()
    assert((await page.locator('.proposalList').textContent()).includes('left distribution'))
    if (w < 500) {
      await page.keyboard.press('Escape')
    }
    await current.click()
    assert(page.url().includes('selected=Branch') && !page.url().includes('layer='))
    assert(!(await page.locator('.node[data-slot=Branch]').count()))
    await page.goBack()
    await page.locator('.node[data-slot=Branch][aria-pressed=true]').waitFor()
    assert(page.url().includes('layer=proposed'))
    await page.keyboard.press('/')
    await page.locator('#q').fill('R ∧ A')
    await page.keyboard.press('Enter')
    await page.locator('.node[data-slot=ZipAssociative][aria-pressed=true]').waitFor()
    assert((await page.locator('.proposalList').textContent()).includes('R ∧ A'))
    assert(await page.evaluate('document.documentElement.scrollWidth <= innerWidth'))
    await freshDocument(page, url + `?mixed=${w}#orion=functor&layer=proposed&selected=ComonadApply`)
    const proposal = page.locator('.proposal').filter({ hasText: 'ComonadApply would require Apply' })
    await proposal.locator('.modelResult').first().waitFor()
    assert(!(await proposal.locator(':scope > summary').innerText()).includes('Checked'))
    // A stable model under the same rules is not a change of policy.
    assert(!(await proposal.locator(':scope > summary').innerText()).includes('Rule change'))
    assert((await proposal.locator(':scope > summary').innerText()).includes('By laws'))
    assert.deepEqual(
      await page.evaluate(async () => (await import('./data.js')).catalogue.hierarchy.projection.ruleChanges),
      {},
    )
    assert(!(await proposal.locator(':scope > summary').innerText()).includes('Counterexample'))
    for (const [name, role] of [
      ['Store (Applicative)', 'Contrast'],
      ['Env', 'Witness'],
    ]) {
      const model = proposal.locator('.modelResult').filter({ has: page.getByText(name, { exact: true }) })
      assert((await model.isVisible()) && (await model.locator('strong').innerText()) === 'Checked')
      assert(
        (await model.innerText()).includes(role) && (await model.innerText()).includes('supports the proposal'),
      )
      assert((await model.locator('small').innerText()).startsWith('The test covers '))
    }
    assert(await page.evaluate('document.documentElement.scrollWidth <= innerWidth'))
    const slot = page.locator('.slotLaws')
    assert((await slot.innerText()).includes('p <.> q') && !(await slot.innerText()).includes('<@>'))
    await slot.locator('[data-go=ComonadZip]').click()
    await slot.locator('[data-go=ComonadApply]').waitFor()
    assert((await slot.innerText()).includes('zipApply p q'))
    assert((await page.locator('.proposalList').innerText()).includes('NonEmpty'))
    const domain = page.locator('.modelResult .domain').first()
    await domain.locator('summary').click()
    assert((await domain.innerText()).includes('False') && (await domain.innerText()).includes('True'))
    await freshDocument(page, url + `?shape=${w}#orion=functor&layer=proposed&selected=SingletonShape`)
    const pairing = page.locator('.adjunction')
    await pairing.waitFor()
    assert((await slot.innerText()).includes('Functor g') && !(await slot.innerText()).includes('Applicative'))
    assert((await pairing.innerText()).includes('f a ≅ (S, a)'))
    await pairing.locator('[data-go=Representable]').click()
    await page.locator(".detailBody[aria-label='Details for Representable'] .adjunction").waitFor()
    assert((await pairing.innerText()).includes('a → (S → b)'))
    assert(await page.evaluate('document.documentElement.scrollWidth <= innerWidth'))
    await freshDocument(page, url + `?constant=${w}#orion=functor&layer=proposed&selected=Phantom`)
    const details = page.locator('.proposalList')
    await details.waitFor()
    assert.deepEqual(await details.locator('.proposalParents [data-go]').count(), 3)
    const code = await details.locator('.snippet pre').innerText()
    for (const signature of [
      'Getter s a = forall f. (Contravariant f, Functor f)',
      'Fold s a = forall f. (Contravariant f, Applicative f)',
    ]) {
      assert(code.trim().split(/\s+/).join(' ').includes(signature))
    }
    assert(code.includes('phantom (k (get s))') && code.includes('phantom (traverse_ k xs)'))
    assert((await details.locator('[data-copy]').getAttribute('data-copy')).includes(code))
    assert(await page.evaluate('document.documentElement.scrollWidth <= innerWidth'))
    assert.deepEqual(await details.getByText('Vacuous', { exact: true }).count(), 2)
    assert((await details.getByText('Checked', { exact: true }).count()) >= 1)
    await details.locator('[data-operation="shape/phantom"]').click()
    await page.locator('#tableView .operationFocus').waitFor()
    assert((await page.locator('#tableView .operationFocus').textContent()).includes('phantom'))
    assert(!(await page.locator('#vertices button, #viewGroups input').count()))
    await page.locator('#slice').selectOption('cube')
    const nested = page.locator('#projectionPicker [data-projection=nested]')
    await nested.click()
    assert.deepEqual(await nested.getAttribute('aria-pressed'), 'true')
    await freshDocument(page, url + `?withdraw=${w}#orion=functor&layer=proposed&selected=MonadZip`)
    await page.locator('.node.retiring[data-slot=MonadZip]').waitFor()
    assert((await page.locator('.proposalList').textContent()).includes('Parallel comprehensions'))
    if (w < 500) {
      await page.keyboard.press('Escape')
    }
    await current.click()
    assert(await page.locator('.node[data-slot=MonadZip][aria-pressed=true]:not(.retiring)').count())
    // A direct Orion visit needs neither the cube geometry nor its editor.
    assert(!(await page.locator('#vertices button, #viewGroups input').count()))
    await page.locator('#toOperations').click()
    await page.locator('#vertices .chosen').waitFor()
    assert(await page.locator('#viewGroups input').count())
    // A hidden resize must reach the cube before paint. Returning via
    // the tab must not synchronously measure the camera or stage too.
    await page.locator('#toGemini').click()
    const phone = w > 500
    await page.setViewportSize(phone ? { width: 390, height: 844 } : { width: 1440, height: 900 })
    assert(
      await page.evaluate(async (phone) => {
        const frame = () => new Promise(requestAnimationFrame)
        await frame()
        await frame()
        const root = document.getElementById('operations')
        const targets = ['space', 'drawing'].map((id) => document.getElementById(id))
        let reads = 0
        for (const node of targets) {
          const rect = node.getBoundingClientRect.bind(node)
          node.getBoundingClientRect = () => {
            reads++
            return rect()
          }
        }
        document.getElementById('toOperations').click()
        const synchronous = reads
        await frame()
        await frame()
        return (
          !synchronous &&
          reads > 0 &&
          root.classList.contains('compact') === phone &&
          root.querySelector('#vertices .chosen').getBoundingClientRect().width > 0
        )
      }, phone),
    )
  }
  await page.close()
}

async function checkOrionFrame({ newPage }, url) {
  // Expose only the trailing strip of a node on each side. Click that strip.
  const page = await newPage({ viewport: { width: 390, height: 790 }, reducedMotion: 'reduce' })
  page.setDefaultTimeout(5000)
  await page.goto(url + '#orion=functor')
  const target = page.locator('.node[data-slot="Applicative"]')
  const canvas = page.locator('#canvas')
  await target.waitFor()
  const canvasBox = await canvas.boundingBox()
  let [left, y] = [canvasBox.x, canvasBox.y]
  const right = left + canvasBox.width
  const [top, bottom] = await canvas.evaluate((e) => {
    const r = e.getBoundingClientRect(),
      inset = (s) => parseFloat(e.style.getPropertyValue('--frame-' + s))
    return [r.top + inset('top'), r.bottom - inset('bottom')]
  })
  for (const [axis, edge, sign] of [
    ['x', left, 1],
    ['x', right, -1],
    ['y', top, 1],
    ['y', bottom, -1],
  ]) {
    await freshDocument(page, url + `?frame=${axis}${sign}#orion=functor`)
    await target.waitFor()
    let px, py
    for (const strip of [-5, 8]) {
      const rect = await target.locator('span').first().boundingBox()
      const size = rect[axis === 'x' ? 'width' : 'height']
      let delta = edge + sign * (strip - size / 2) - (rect[axis] + size / 2)
      // Pan with a real pointer, starting well inside the frame.
      const [x0, y0] = [(right + left) / 2, (top + bottom) / 2]
      while (Math.abs(delta) > 1) {
        const step = Math.max(-120, Math.min(120, delta))
        await page.mouse.move(x0, y0)
        await page.mouse.down()
        await page.mouse.move(x0 + (axis === 'x' ? step : 0), y0 + (axis === 'y' ? step : 0))
        await page.mouse.up()
        delta -= step
      }
      const box = await target.locator('span').first().boundingBox()
      let x
      ;[x, y] = [box.x + box.width / 2, box.y + box.height / 2]
      ;[px, py] = axis === 'x' ? [edge + sign * 4, y] : [x, edge + sign * 4]
      const state = await target.evaluate(
        (n, [x, y]) => [
          n.classList.contains('offstage'),
          +getComputedStyle(n).opacity,
          n.contains(document.elementFromPoint(x, y)),
        ],
        [px, py],
      )
      assert.deepEqual(
        state,
        strip < 0 ? [true, 0, false] : [false, 1, true],
        JSON.stringify([axis, edge, strip, state, box]),
      )
    }
    await page.mouse.click(px, py)
    await page.waitForURL(new RegExp('selected=Applicative'))
  }
  await page.close()
}

export default async function (context) {
  const { url, run } = context
  await run('branches', async () => {
    await checkBranches(context, url)
  })
  await run('hierarchy', async () => {
    await checkHierarchy(context, url)
  })
  await run('orion_frame', async () => {
    await checkOrionFrame(context, url)
  })
}
