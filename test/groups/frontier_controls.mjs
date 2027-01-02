import assert from 'node:assert/strict'
import { freshDocument } from '../checks.mjs'
import {
  proofSearch,
  checkPicker,
  checkSurface,
  frontierPage,
  checkLevelTitle,
  leaveGantry,
  checkFilterColour,
  legendGroups,
} from './frontier.mjs'

// Keep the watchdog scoped to one gesture sequence on the shared page.
export default async function frontierControls({ newPage, url, engine, run }) {
  const [corners, globe, search, header] = {
    chromium: [55, 15, 15, 15],
    firefox: [80, 20, 20, 30],
    webkit: [105, 35, 35, 25],
  }[engine]
  let page
  try {
    await run(
      'corners',
      async () => {
        page = await frontierPage(newPage)
        await page.emulateMedia({ colorScheme: 'dark' })
        await checkCorners(page, url)
      },
      corners,
    )
    await run('mobile_globe', () => checkMobileGlobe(page, url), globe)
    await run('flight_search', () => checkFlightSearch(page, url), search)
    await run('wheel_header', () => checkWheelHeader(page, url), header)
  } finally {
    await page?.close()
  }
}

async function checkFlightSearch(page, url) {
  // On a phone opening the keyboard can remove several screens of
  // landing heights, clamping the old scrollTop to the launch pad.
  async function keyboard(shown) {
    await page.setViewportSize({ width: 390, height: shown ? 410 : 720 })
    await page.evaluate(() => new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r))))
  }

  const { term, owner } = proofSearch()
  let mode, search
  async function flying(index) {
    assert(await search.evaluate((e) => document.activeElement === e))
    assert(await page.locator('.begin').isHidden())
    assert(await page.locator('.position').isVisible())
    assert((await page.locator('#destinations [aria-current=true]').getAttribute('data-stop')) === String(index))
    if (mode === 'bifrost') {
      assert(await page.locator('.planet').isHidden())
      assert((await page.locator(`[data-star="${index}"][aria-current=step]`).count()) === 1)
    }
  }

  async function landing(index) {
    await flying(index)
    assert(
      await page
        .locator(`[data-stage="${index}"]`)
        .evaluate(
          (s) =>
            Math.abs(
              s.getBoundingClientRect().bottom - document.querySelector('.stations').getBoundingClientRect().bottom,
            ) < 2,
        ),
    )
  }

  for (mode of ['bifrost', 'mondrian']) {
    await keyboard(false)
    await freshDocument(page, url + `?keyboard=${mode}#frontier=${mode}`)
    await page.locator('.begin').click()
    search = page.getByLabel('Search findings')
    await search.click()
    await keyboard(true)
    await landing(0)
    if (mode === 'bifrost') {
      // A rounded scroll position can leave a native scroll
      // animation just inside its range despite the inline pose
      // already having reached the landing. Visit both offsets.
      assert(
        await page.evaluate(async () => {
          const root = document.querySelector('#frontier')
          const panel = root.querySelector('.stations')
          const base = root.scrollHeight - root.clientHeight - panel.offsetHeight
          const planet = document.querySelector('.planet')
          for (const delta of [1, 0]) {
            root.scrollTop = base + delta
            await new Promise((done) => repaint(() => repaint(done)))
            const style = getComputedStyle(planet)
            if (Math.abs(root.scrollTop - base - delta) > 0.5 || style.visibility !== 'hidden' || +style.opacity !== 0)
              return false
          }
          return true
        }),
        'A rounded first landing revealed the planet',
      )
      await landing(0)
    }
    await page.keyboard.press('Escape')
    await keyboard(false)
    await page.locator('.position').click()
    await page.locator('#destinations [data-stop="3"]').click()
    await page.locator('.wheelConfirm').click()
    await page.keyboard.press('/')
    await keyboard(true)
    await landing(3)
    await search.fill('no-such-finding')
    await landing(3)
    const clear = page.locator('[data-stage="3"] [data-clear]')
    assert(
      await clear.evaluate((e) => {
        const b = e.getBoundingClientRect()
        return document.elementFromPoint(b.x + b.width / 2, b.y + b.height / 2) === e
      }),
    )
    await clear.click()
    assert((await search.inputValue()) === '')
    await landing(3)
    await search.fill(term)
    const hit = page.locator('#frontier article')
    assert((await hit.count()) === 1 && (await hit.getAttribute('data-finding')) === owner)
    assert(
      await hit.evaluate(
        (e) =>
          Math.abs(e.getBoundingClientRect().top - document.querySelector('.stations').getBoundingClientRect().top) < 2,
      ),
    )
    assert(await page.locator('.begin').isHidden())
    await search.fill(term + '-miss')
    assert(!(await hit.count()) && (await page.locator('.position').isVisible()))
    await page.keyboard.press('Escape')
    assert((await search.inputValue()) === '')
    await landing(3)
    await keyboard(false)
    await landing(3)
    await page.keyboard.press('Escape')
    assert(await search.evaluate((e) => document.activeElement !== e))
  }
  // No reading guard may survive a shortcut or a history change.
  const picker = page.locator('.position')
  for (const [key, field] of [
    ['/', search],
    ['Control+k', page.locator('#q')],
  ]) {
    await picker.click()
    await checkPicker(page)
    await page.keyboard.press(key)
    assert(await field.evaluate((e) => document.activeElement === e))
    assert(!(await page.locator('.stopWheel').count()))
    await page.keyboard.press('Escape')
  }
  await picker.click()
  await checkPicker(page)
  await page.evaluate(() => (location.hash = '#frontier=bifrost'))
  await page.locator('.bifrost .begin').click()
  await picker.waitFor()
  assert(!(await page.locator('.stopWheel').count()))
}

async function checkWheelHeader(page, url) {
  await page.setViewportSize({ width: 390, height: 720 })
  const picker = page.locator('.position')
  const menu = page.locator('#destinations')
  async function openWheel() {
    await picker.click()
    await checkPicker(page)
  }

  async function dismissed() {
    assert(!(await page.locator('.stopWheel').count()))
    assert(await page.locator('#frontier').evaluate((e) => e.style.overflowY !== 'hidden'))
  }

  function sky() {
    return page.locator('.wheelSky').evaluate((s) => getComputedStyle(s).backgroundColor)
  }

  await freshDocument(page, url + '?wheel=header#frontier=mondrian')
  for (const mode of ['mondrian', 'bifrost']) {
    await page.locator(`.${mode} .begin`).click()
    await openWheel()
    await page.keyboard.press('ArrowUp')
    const preview = await menu.getAttribute('aria-activedescendant')
    const before = await sky()
    await page.locator('#theme').click()
    assert((await sky()) !== before && (await page.locator('html.light').count()), [mode, 'theme blocked by wheel'])
    assert((await menu.getAttribute('aria-activedescendant')) === preview)
    await page.locator('#theme').press('Enter')
    assert((await sky()) === before && (await page.locator('.stopWheel').count()))
    // WebKit can leave the page itself focused after a header click.
    // Cancel from each focus destination without committing the preview.
    const location = await picker.textContent()
    for (const focus of ['#theme', '.findTabs [aria-current=page]', 'body']) {
      await page.keyboard.press('ArrowUp')
      if (focus === 'body') {
        await menu.blur()
      } else {
        await page.locator(focus).focus()
      }
      assert(await page.locator(focus).evaluate((e) => document.activeElement === e))
      await page.keyboard.press('Escape')
      await dismissed()
      assert((await picker.evaluate((e) => document.activeElement === e)) && (await picker.textContent()) === location)
      await openWheel()
    }
    await page.locator('#theme').focus()
    // Focus in the header must not leave the keyboard shortcut bound
    // to a covered control.
    await page.keyboard.press('/')
    assert(await page.locator('.findSearch input').evaluate((e) => document.activeElement === e))
    await dismissed()
    await page.keyboard.press('Escape')
    for (const [button, dialog] of [
      ['#searchBtn', '#q'],
      ['#guide', '#modal.info .modalBody'],
    ]) {
      await openWheel()
      await page.locator(button).click()
      await page.locator(dialog).waitFor()
      await dismissed()
      await page.keyboard.press('Escape')
    }
    await openWheel()
    if (mode === 'mondrian') {
      for (const [tab, view] of [
        ['#toOperations', '#operations'],
        ['#toOrion', '#explore'],
        ['#toGemini', '#gemini'],
      ]) {
        await page.locator(tab).click()
        await page.locator(view).waitFor()
        await dismissed()
        // A hidden reader gets a final zero-size resize. Allow
        // delivery before remounting so page errors reach the test.
        await page.evaluate(() => new Promise((resolve) => repaint(() => repaint(resolve))))
        await page.locator('#toFrontier').click()
        await page.locator('.mondrian .begin').click()
        await openWheel()
      }
      // Filters belong to the hidden pill while the wheel is open.
      const status = page.getByLabel('Status', { exact: true })
      assert(await status.isHidden())
      await page.keyboard.press('Escape')
      await dismissed()
      await status.selectOption('Checked')
      assert((await status.inputValue()) === 'Checked')
      await openWheel()
      await page.locator('.findTabs a[href="#frontier=bifrost"]').click()
      await page.locator('.bifrost .begin').waitFor()
    } else {
      await page.locator('#toOrion').click()
      await page.locator('#explore').waitFor()
    }
    await dismissed()
  }
}

async function checkMobileGlobe(page, url) {
  // Simulate the safe areas and the hard clip WebKit can impose on
  // fixed descendants of the journey's scrollport on iPhone.
  for (const [w, h, insets] of [
    [390, 664, '47px 0 34px'],
    [844, 320, '0 47px 21px'],
  ]) {
    await page.setViewportSize({ width: w, height: h })
    await freshDocument(page, url + `?insets=${w}#frontier=mondrian`)
    await page.addStyleTag({ content: 'body{padding:' + insets + '}.stations{clip-path:inset(0)}' })
    for (const mode of ['mondrian', 'bifrost']) {
      if (mode === 'bifrost') {
        await page.locator('.findTabs a[href="#frontier=bifrost"]').click()
      }
      await page.locator('.' + mode + ' .begin').waitFor()
      await checkFlightAtWidth(page)
      for (const fraction of mode === 'mondrian' ? [0, 0.25, 0.5, 0.75, 1] : [0, 0.25, 0.5]) {
        await page.locator('#frontier').evaluate(async (root, t) => {
          root.scrollTop = root.scrollHeight - root.clientHeight - t * root.querySelector('.stations').offsetHeight
          await new Promise(repaint)
        }, fraction)
        await checkSurface(page, w, h)
      }
      if (mode === 'mondrian') {
        // Probe just the lower cable. Its line must end at the surface,
        // even though its layout box extends through the whole rail.
        const probe = await page.addStyleTag({ content: '.cable::after{pointer-events:auto}' })
        assert(
          await page.locator('.cable').evaluate((cable) => {
            const { x, y } = new DOMPoint().matrixTransform(document.querySelector('.planet').getScreenCTM())
            const hit = (dy) => document.elementsFromPoint(x, y + dy).includes(cable)
            return hit(-8) && !hit(8)
          }),
        )
        await probe.evaluate((e) => e.remove())
      }
      assert(await page.locator('.planet').evaluate((e) => getComputedStyle(e).pointerEvents === 'none'))
    }
    await page.locator('#toOperations').click()
    await page.locator('.planet').waitFor({ state: 'hidden' })
  }
}

async function checkFrontierSelectors(page, mode, width) {
  // Measure the actual hit targets, in visual order, independently
  // of DOM order. A common bounding box can hide a misplaced selector.
  const names = {
    mondrian: ['Module key', 'Status', 'Jump to level'],
    bifrost: ['Jump to milestone'],
    errata: ['Status'],
  }
  const issue = await page.locator('.stops').evaluate((pill, names) => {
    const rect = (e) => e.getBoundingClientRect()
    const targets = [...pill.querySelectorAll('button,select')]
      .filter((e) => rect(e).width && !e.closest('#destinations'))
      .sort((a, b) => rect(a).top - rect(b).top)
    if (targets.length !== names.length) return 'wrong number of segments'
    const outer = rect(pill)
    let start = outer.top
    const shapes = new Set()
    for (const [i, target] of targets.entries()) {
      const b = rect(target),
        x = b.left + b.width / 2,
        y = b.top + b.height / 2
      const segment = target.closest('.findFilter') ?? target
      const icon = segment.querySelector('svg.ic[aria-hidden=true]')
      if (!icon || target.getAttribute('aria-label') !== names[i] || target.disabled)
        return 'missing or misplaced ' + names[i]
      if (
        Math.abs(b.width - b.height) > 1 ||
        b.width < 32 ||
        Math.abs(start - b.top) > 1 ||
        Math.abs(outer.left - b.left) > 1 ||
        Math.abs(outer.right - b.right) > 1 ||
        !target.contains(document.elementFromPoint(x, y))
      )
        return 'misaligned or blocked ' + names[i]
      const ink = rect(icon)
      if (
        ink.width < 14 ||
        ink.height < 14 ||
        icon.getBBox().height <= 0 ||
        Math.abs(ink.x + ink.width / 2 - x) > 1 ||
        Math.abs(ink.y + ink.height / 2 - y) > 1 ||
        +getComputedStyle(icon).opacity === 0 ||
        getComputedStyle(icon).visibility !== 'visible'
      )
        return 'hidden or off-centre icon for ' + names[i]
      shapes.add(icon.innerHTML)
      if (target.matches('select')) {
        if (+getComputedStyle(target).opacity !== 0) return 'visible native Status field'
      } else {
        // Preserve the current stop as the accessible description only.
        const text = target.querySelector('#currentStop')
        if (text && rect(text).width > 1 && getComputedStyle(text).clipPath === 'none') return 'visible stop text'
        if ([...target.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim()))
          return 'visible label for ' + names[i]
      }
      start = b.bottom
    }
    if (shapes.size !== names.length) return 'duplicate glyph'
    if (Math.abs(start - outer.bottom) > 1) return 'gap below bottom control'
  }, names[mode])
  assert(!issue, [width, mode, issue])
  if (mode !== 'errata') {
    assert(
      await page.locator('.position').evaluate((button) => {
        const name = document.getElementById(button.getAttribute('aria-describedby'))
        return (
          button.getAttribute('aria-haspopup') === 'dialog' &&
          name?.textContent.trim() &&
          document
            .getElementById(button.getAttribute('aria-controls'))
            ?.contains(document.querySelector('#destinations'))
        )
      }),
      [width, mode, 'current stop must be announced'],
    )
  }
}

async function checkFlightAtWidth(page) {
  await page.emulateMedia({ reducedMotion: 'no-preference' })
  try {
    await page.evaluate(() => journeyProbe().scan())
  } finally {
    await page.emulateMedia({ reducedMotion: 'reduce' })
  }
}

async function checkCorners(page, url) {
  let w, h
  async function bottomAnchor(mode) {
    // Compare the actual bottom controls across views and check
    // that the whole pill stays clear of the reading column.
    const corner = await page.evaluate((mode) => {
      const box = (s) => document.querySelector(s).getBoundingClientRect()
      const s = box('.findSearch'),
        style = getComputedStyle(document.body)
      const right = innerWidth - parseFloat(style.paddingRight) - s.right
      const bottom = innerHeight - parseFloat(style.paddingBottom) - s.bottom
      const left = parseFloat(style.paddingLeft) + right
      const p = box(mode === 'errata' ? '.findFilter select' : '.position'),
        pill = box('.stops')
      if (
        right < 0 ||
        right > 16 ||
        bottom < 0 ||
        bottom > 10 ||
        Math.abs(p.left - left) > 1 ||
        p.top !== s.top ||
        p.bottom !== s.bottom ||
        pill.bottom !== p.bottom ||
        pill.right >= s.left
      )
        return false
      if (
        mode !== 'errata' &&
        (pill.width > box('.vehicle').width ||
          pill.right > box('.vehicle').right ||
          pill.right > box('.findingStream').left)
      )
        return false
      return [p.left, p.top, s.right, s.bottom]
    }, mode)
    assert(corner, [w, h, mode, 'bottom anchor'])
    return corner
  }

  async function checkMilestone() {
    // A ring on the outside of a bend can reach the edge of the map.
    // Protect the whole road, even when a different planet is in view.
    assert(
      await page.locator('.bifrost').evaluate((body) => {
        const rail = body.querySelector('.starMap').getBoundingClientRect()
        const sky = body.getBoundingClientRect()
        const text = body.querySelectorAll('.landing h2,.nearby,.nextStop,.findingCards article')
        return (
          text.length &&
          [...text].every((el) => {
            const r = el.getBoundingClientRect()
            return !r.width || (r.left - rail.right >= 11.99 && sky.right - r.right >= 11.99)
          })
        )
      }),
      [w, h, 'Bifrost reading too close to road or screen edge'],
    )
    const gaps = await page.evaluate(() => {
      const box = (s) => document.querySelector(s).getBoundingClientRect()
      const margin = parseFloat(getComputedStyle(document.querySelector('.nextStop')).scrollMarginBottom)
      const bottom = box('.nextStop').bottom
      return [
        box('.landing header').top - box('.findHead').bottom,
        box('.findSearch').top - bottom,
        box('#frontier').bottom + 1 - bottom - margin,
      ]
    })
    assert(Math.min(...gaps) >= 0, [w, h, 'milestone hidden behind controls', gaps])
  }

  // A populated, unfocused search must leave the selector clear.
  // The wheel takes their place until the reader commits or cancels.
  for ([w, h] of [
    [320, 568],
    [390, 664],
    [568, 320],
    [851, 700],
    [1280, 820],
    [1728, 900],
  ]) {
    await page.setViewportSize({ width: w, height: h })
    await freshDocument(page, url + `?corners=${w}#frontier=mondrian`)
    if (w === 320) {
      // Check the navigation and filter under wider system fonts too.
      await page.addStyleTag({ content: '.findHead,.findFilter {font-family:"DejaVu Sans",sans-serif}' })
    }
    const positions = []
    for (const mode of ['mondrian', 'bifrost']) {
      if (mode === 'bifrost') {
        await page.locator('.findTabs a[href="#frontier=bifrost"]').click()
        await page.locator('.bifrost .begin').waitFor()
      }
      await page.locator('.begin').waitFor()
      assert(
        (await page.locator('.findSearch').isHidden()) &&
          !(await page.locator('.openKey:visible,.findFilter:visible').count()),
      )
      if (mode === 'mondrian' && w === 320) {
        assert(
          await page.evaluate(async () => {
            const root = document.querySelector('#frontier')
            const h = document.querySelector('.stations').offsetHeight
            const base = root.scrollHeight - root.clientHeight
            const widgets = ['.openKey', '.findFilter', '.position', '.findSearch'].map((s) =>
              document.querySelector(s),
            )
            const origins = widgets.map((el) => el.getBoundingClientRect())
            const at = async (i) => {
              root.scrollTop = base - (i * h) / 20
              await new Promise(repaint)
              for (const [j, el] of widgets.entries()) {
                const r = el.getBoundingClientRect(),
                  o = origins[j]
                if (r.top !== o.top || r.left !== o.left || r.height !== o.height || r.width !== o.width)
                  throw Error('Control moved during ascent')
              }
              const alpha = widgets.map((el) => +getComputedStyle(el).opacity)
              if (!alpha.every((a) => a === alpha[0])) throw Error('Controls faded separately')
              return alpha[0]
            }
            const up = [],
              back = []
            for (let i = 0; i <= 20; i++) up.push(await at(i))
            for (let i = 20; i >= 0; i--) back[i] = await at(i)
            return (
              up[0] === 0 &&
              up.at(-1) === 1 &&
              new Set(up).size > 2 &&
              up.every((y, i) => y === back[i] && (!i || y >= up[i - 1]))
            )
          }),
          'Pill and Search must fade together without moving during ascent or return',
        )
      }
      await checkFlightAtWidth(page)
      // Inspect the reduced-motion jump in the click task itself.
      // Waiting for the next paint can miss a stale scroll timeline.
      if (w === 390) {
        assert(
          await page.locator('.begin').evaluate((b) => {
            b.click()
            const at = (s) => +getComputedStyle(document.querySelector(s)).opacity
            return at('.landing') === 1 && at('.launchTitle') === 0
          }),
          [mode, 'instant jump still showing the pad'],
        )
      } else {
        await page.locator('.begin').click()
      }
      if (mode === 'mondrian') {
        await leaveGantry(page)
      }
      assert((await page.getByLabel('Status', { exact: true }).count()) === Number(mode === 'mondrian'))
      assert(await page.locator('.findingMeta span').count())
      const search = page.getByLabel('Search findings')
      const selector = page.locator('.position')
      await selector.waitFor()
      await checkFrontierSelectors(page, mode, w)
      const corners = await bottomAnchor(mode)
      positions.push(corners)
      if (mode === 'mondrian') {
        await checkLevelTitle(page.locator('[data-stage="0"]'))
        assert(
          await page.evaluate(() => {
            const box = (s) => document.querySelector(s).getBoundingClientRect()
            const station = box('[data-stage="0"] .levelStation'),
              sky = box('.stations')
            const tabs = box('.findTabs'),
              reading = box('.frontierReading')
            return (
              reading.left >= tabs.right &&
              reading.right <= innerWidth &&
              reading.top < tabs.bottom &&
              station.top >= sky.top &&
              station.bottom <= sky.bottom
            )
          }),
          [w, h, 'header wrapped or station clipped'],
        )
      } else {
        await checkMilestone()
      }
      // A link beneath the old reserved strip must still be visible
      // and hittable in the gap between the floating buttons.
      assert(
        await page.locator('#frontier').evaluate((root) => {
          const rect = (el) => el.getBoundingClientRect()
          const link = root.querySelector('.findingMeta a')
          const s = rect(root.querySelector('.findSearch'))
          const y = s.top + s.height / 2,
            before = root.scrollTop
          root.scrollTop += rect(link).top + rect(link).height / 2 - y
          const b = rect(link),
            x = b.left + b.width / 2
          const hit = y > b.top && y < b.bottom && x < s.left && link.contains(document.elementFromPoint(x, y))
          root.scrollTop = before
          return hit
        }),
        [mode, w, 'text clipped or blocked between controls'],
      )
      assert(await page.locator('.findSearch svg').isVisible())
      const small = await search.boundingBox()
      assert(Math.abs(small.width - small.height) < 2)
      await search.click()
      assert((await search.boundingBox()).width > small.width * 2)
      await search.evaluate((e) => e.blur())
      assert.deepEqual(await search.boundingBox(), small)
      if ([320, 568].includes(w)) {
        // Scrub the real opening and closing animations. The glass
        // rolls with the leading edge, with no cut when the available
        // width is shorter than the full field.
        await page.emulateMedia({ reducedMotion: 'no-preference' })
        assert(
          await search.evaluate((input) => {
            const button = input.parentNode,
              lens = button.querySelector('svg')
            function pose() {
              const box = button.getBoundingClientRect(),
                icon = lens.getBoundingClientRect()
              const matrix = new DOMMatrix(getComputedStyle(lens).transform)
              return {
                x: box.left,
                right: box.right,
                centre: icon.left + icon.width / 2,
                radius: box.height / 2,
                cos: matrix.a,
                sin: matrix.b,
                ink: +getComputedStyle(input).opacity,
              }
            }
            function roll(direction) {
              const frames = [pose()]
              if (direction < 0) input.focus()
              else input.blur()
              const effects = [button, lens, input].map((el) => el.getAnimations()[0])
              if (!effects.every(Boolean)) return false
              for (const a of effects) a.pause()
              const duration = effects[0].effect.getTiming().duration
              for (const t of [0.25, 0.5, 0.75, 1]) {
                for (const a of effects) a.currentTime = t * duration
                frames.push(pose())
              }
              for (const a of effects) a.finish()
              const from = frames[0],
                span = frames.at(-1).x - from.x
              if (direction < 0 && (frames[1].ink > 0 || frames.at(-1).ink < 1)) return false
              if (direction > 0 && (frames[0].ink < 1 || frames[2].ink > 0)) return false
              return frames.every((b, i) => {
                const angle = (direction * 2 * Math.PI * (b.x - from.x)) / span
                return (
                  Math.abs(b.right - from.right) < 1 &&
                  Math.abs(b.centre - b.x - b.radius) < 1 &&
                  (!i || direction * (b.x - frames[i - 1].x) > 1) &&
                  Math.abs(b.cos - Math.cos(angle)) < 0.05 &&
                  Math.abs(b.sin - Math.sin(angle)) < 0.05
                )
              })
            }
            return roll(-1) && roll(1)
          }),
          [mode, w, 'search unroll and return'],
        )
        await page.emulateMedia({ reducedMotion: 'reduce' })
      }
      await page.keyboard.press('/')
      assert(await search.evaluate((e) => e === document.activeElement && !e.value))
      await search.fill('a')
      await selector.waitFor()
      await checkFrontierSelectors(page, mode, w)
      await search.evaluate((e) => e.blur())
      const box = await page.evaluate(() => {
        const box = (s) => document.querySelector(s).getBoundingClientRect()
        const p = box('.stops'),
          s = box('.findSearch'),
          r = box('#frontier')
        const bottom = box('.position')
        const frame = box('.launchFrame'),
          sky = box('.stations')
        if (['top', 'bottom', 'left', 'right'].some((side) => Math.abs(frame[side] - sky[side]) > 1)) return false
        return (
          s.width > 2 * s.height &&
          p.right < s.left &&
          p.left >= 0 &&
          s.right <= innerWidth &&
          bottom.top === s.top &&
          p.bottom === s.bottom &&
          p.bottom <= innerHeight &&
          p.bottom <= r.bottom + 1 &&
          s.bottom <= r.bottom + 1 && [p.left, bottom.top, s.right, s.bottom]
        )
      })
      assert(box && box.length === corners.length && box.every((x, i) => Math.abs(x - corners[i]) < 1), [
        w,
        mode,
        box,
        corners,
      ])
      await selector.click()
      await checkPicker(page)
      await page.keyboard.press('Escape')
      assert((await selector.isVisible()) && (await search.inputValue()) === 'a')
      if (mode === 'mondrian') {
        const guide = page.locator('.openKey')
        assert((await guide.getAttribute('aria-label')) === 'Module key' && (await guide.isEnabled()))
        await guide.click()
        assert(
          await page.evaluate(() => {
            const box = (s) => document.querySelector(s).getBoundingClientRect()
            const a = box('.openKey'),
              b = box('.position'),
              f = box('.findFilter'),
              k = box('.moduleKey')
            const left = box('.moduleLegend section'),
              right = box('.moduleLegend section:last-child')
            const key = document.querySelector('.moduleKey')
            key.scrollTop = key.scrollHeight
            const close = box('.moduleKey button')
            const last = box('.moduleLegend section:first-child ul:last-child li:last-child')
            const hit = document.elementFromPoint(close.x + close.width / 2, close.y + close.height / 2)
            return (
              key.querySelector('button').contains(hit) &&
              close.top >= k.top &&
              close.bottom <= last.top &&
              last.bottom <= k.bottom &&
              Math.abs(a.bottom - f.top) < 2 &&
              Math.abs(f.bottom - b.top) < 2 &&
              a.left === b.left &&
              b.bottom <= innerHeight &&
              k.bottom <= a.top &&
              k.top >= box('.findHead').bottom - 1 &&
              left.right <= right.left &&
              getComputedStyle(document.querySelector('.findBody')).visibility === 'hidden'
            )
          }),
          w,
        )
        await legendGroups(page)
        await page.keyboard.press('Escape')
        await selector.click()
        await page.locator('#destinations [data-end]').click()
        await page.locator('.wheelConfirm').click()
        assert(
          await page.locator('.starQuestion').evaluate((q) => {
            const cab = document.querySelector('.cab').getBoundingClientRect()
            const stars = q.getBoundingClientRect()
            const node = [...document.querySelectorAll('.skyNode')].at(-1).getBoundingClientRect()
            const controls = document.querySelector('.stops').getBoundingClientRect()
            return (stars.left >= cab.right || stars.bottom <= cab.top) && node.bottom < controls.top
          }),
          [w, h, 'question, module or selector over dock'],
        )
        if (w === 390) {
          assert(
            (await page.locator('.starQuestion').boundingBox()).width ===
              (await page.locator('.stations').boundingBox()).width,
          )
        }
        if (h === 320) {
          // Scrolling the hit target away from the floating row
          // used to move the camera when tapping a question.
          const title = await page.locator('.questionTitle').textContent()
          await page.locator('.starQuestion').click()
          assert((await page.locator('.questionTitle').textContent()) !== title)
          assert(await page.locator('#frontier').evaluate((e) => e.scrollTop === 0))
        }
      }
    }
    await page.locator('.findTabs [href="#frontier=errata"]').click()
    await page.locator('.errata').waitFor()
    await checkFrontierSelectors(page, 'errata', w)
    positions.push(await bottomAnchor('errata'))
    assert.deepEqual(positions[0], positions[1], [w, positions])
    assert.deepEqual(positions[1], positions[2], [w, positions])
    if (w === 390) {
      const status = page.getByLabel('Status', { exact: true })
      await status.selectOption({ index: 1 })
      await checkFilterColour(page, true)
      await status.selectOption({ index: 0 })
      await checkFilterColour(page, false)
    }
    if (w === 320) {
      // A wider system font adds a line to Foundry on some runners.
      await freshDocument(page, url + '?wide-type#frontier=bifrost')
      await page.addStyleTag({ content: '.bifrost {font-family:"DejaVu Sans",sans-serif;letter-spacing:.5px}' })
      await page.locator('.begin').click()
      await checkMilestone()
      // Keep the source arrow on the line containing the revision.
      assert(
        await page
          .locator('.landing .findingSource')
          .first()
          .evaluate((link) => {
            const run = link.firstChild,
              range = document.createRange()
            const arrow = run.data.indexOf('↗')
            range.setStart(run, run.data.slice(0, arrow).trimEnd().length - 1)
            range.setEnd(run, arrow + 1)
            return range.getBoundingClientRect().height < 1.5 * parseFloat(getComputedStyle(link).lineHeight)
          }),
      )
    }
  }
}
