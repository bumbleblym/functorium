import assert from 'node:assert/strict'
import { floors, kindLabel, statuses } from '../../dist/elevator.js'
import { inventory, levelKinds } from '../../dist/findings.js'
import { JOURNEY } from '../journey.mjs'
import { ordered } from '../checks.mjs'
import { decode } from '../pixels.mjs'

// This probe searches the proof text of a child. Follow the child to
// its owner through the reader's inventory, independently of search.
export function proofSearch(term = 'xyxzx') {
  const hits = inventory().flatMap((owner) =>
    owner.children
      .filter((child) => child.lines.some((line) => line.includes(term)))
      .map((child) => ({ term, owner: owner.id, child: child.id })),
  )
  assert.equal(hits.length, 1, 'Expected one matching child proof')
  return hits[0]
}

// Changes in luminance after taking away one painted layer. The
// screenshots can be compared only at the same size and position.
export function difference(before, after) {
  assert.equal(before.width, after.width)
  assert.equal(before.height, after.height)
  const delta = (offset) => Math.abs(before.data[offset] - after.data[offset])
  return Array.from({ length: before.width * before.height }, (_, i) => {
    const offset = 4 * i
    return (19595 * delta(offset) + 38470 * delta(offset + 1) + 7471 * delta(offset + 2) + 32768) >> 16
  })
}

export async function checkSurface(page, w, h) {
  // Real ink must reach the viewport edges even outside the scrollport
  // and the reserved dock. A large but clipped SVG would pass a box test.
  async function strip() {
    return decode(await page.screenshot({ clip: { x: 0, y: h - 6, width: w, height: 6 }, scale: 'css' }))
  }

  const planet = page.locator('.planet')
  assert(
    await planet.evaluate((e) => {
      // Project the limb onto the far edge of the screen. There must
      // be a visible arc and room for surface ink beneath it, even
      // when the camera has panned off centre.
      const limb = e.querySelector(':scope > circle:last-of-type')
      function curved() {
        const { a, d, e: x, f: y } = limb.getScreenCTM()
        const r = limb.r.baseVal.value
        const across = Math.max(x, innerWidth - x) / (r * a)
        const drop = r * d * (1 - Math.sqrt(1 - across * across))
        return drop >= 6 && y + drop <= innerHeight - 6
      }
      if (!curved()) return false
      // Same texture, but stretch the globe until its horizon is flat.
      const view = e.viewBox.baseVal
      const { width, x } = view
      try {
        view.width = width / 8
        view.x = x / 8
        return !curved()
      } finally {
        view.width = width
        view.x = x
      }
    }),
    'Expected a curved horizon above the bottom of the screen',
  )
  const shown = await strip()
  await planet.evaluate((e) => (e.style.visibility = 'hidden'))
  const delta = difference(shown, await strip())
  await planet.evaluate((e) => e.style.removeProperty('visibility'))
  for (const left of [0, Math.floor(w / 2), w - 6]) {
    for (let y = 0; y < 6; ++y) {
      const start = y * w + left
      assert(Math.min(...delta.slice(start, start + 6)) > 3, [w, h, left, 'clipped planet'])
    }
  }
}

export async function checkPicker(page) {
  await page.waitForFunction(() => document.querySelector('.stopWheel') && !document.querySelector('.stations.moving'))
  assert((await page.locator('.position').getAttribute('aria-expanded')) === 'true')
  assert((await page.locator('.position').isHidden()) && (await page.locator('.findSearch').isHidden()))
  assert(!(await page.locator('.openKey:visible,.findFilter:visible').count()))
  assert(
    await page.locator('#destinations').evaluate((menu) => {
      const box = (s) => document.querySelector(s).getBoundingClientRect()
      const stops = [...menu.querySelectorAll('[data-stop]')]
      const selected = menu.querySelector('[aria-selected=true]')
      const sky = box('.stations'),
        m = box('#destinations'),
        row = selected.getBoundingClientRect()
      // A narrow clip can leave both centres clickable. Probe the
      // whole diameter of a thumb target on each axis.
      const hit = (s) => {
        const el = document.querySelector(s),
          b = box(s)
        const x = b.left + b.width / 2,
          y = b.top + b.height / 2
        return (
          b.top >= sky.top &&
          b.bottom <= sky.bottom + 1 &&
          b.left >= 0 &&
          b.right <= innerWidth &&
          [
            [0, 0],
            [18, 0],
            [-18, 0],
            [0, 18],
            [0, -18],
          ].every(([dx, dy]) => el.contains(document.elementFromPoint(x + dx, y + dy)))
        )
      }
      if (!hit('.wheelConfirm') || !hit('.wheelCancel')) return false
      const cancel = document.querySelector('.wheelCancel')
      const clip = cancel.style.clipPath
      try {
        cancel.style.clipPath = 'inset(calc(50% - 10px) 0)'
        if (hit('.wheelCancel')) return false
      } finally {
        cancel.style.clipPath = clip
      }
      return (
        menu.getAttribute('role') === 'listbox' &&
        document.activeElement === menu &&
        selected === menu.querySelector('[aria-current=true]') &&
        selected.getAttribute('role') === 'option' &&
        selected.id &&
        menu.getAttribute('aria-activedescendant') === selected.id &&
        Math.abs(row.top + row.height / 2 - m.top - m.height / 2) < 2 &&
        m.top >= box('.findHead').bottom - 1 &&
        m.bottom <= sky.bottom + 1 &&
        m.right <= sky.right + 1 &&
        m.left > sky.left + sky.width * 0.25 &&
        stops.length &&
        stops.every((s, i) => +s.dataset.stop === stops.length - i - 1)
      )
    }),
  )
}

export async function frontierPage(newPage) {
  const page = await newPage({ reducedMotion: 'reduce' })
  // Scroll timelines advance on browser refreshes, outside the script clock.
  await page.context().addInitScript('window.repaint=requestAnimationFrame.bind(window)')
  await page.context().addInitScript(JOURNEY)
  await page.clock.install()
  page.setDefaultTimeout(5500)
  return page
}

export async function legendGroups(page) {
  const groups = floors.map((floor) => levelKinds[floor].map(kindLabel))
  assert(groups.every((group) => group.length))
  const key = page.locator('.moduleLegend')
  ordered(
    await key.locator('h4 + ul').evaluateAll((uls) => uls.map((ul) => [...ul.children].map((li) => li.textContent))),
    groups,
  )
  ordered(await key.locator('section:last-child ul:not(.discovery) li').allTextContents(), statuses)
  assert((await key.locator('.discovery li').innerText()).trim())
  ordered(await page.locator('[data-filter="status"] option:not([value=""])').allTextContents(), statuses)
  return [floors, statuses]
}

export async function checkLevelTitle(section) {
  // A station used to float near the top of the screen independently
  // of its label. Keep them together and clear of the highest cab.
  const gaps = await section.evaluate((section) => {
    const box = (s) => section.querySelector('.landing header ' + s).getBoundingClientRect()
    const hull = box('.levelStation'),
      title = box('h2'),
      description = box('p')
    const cab = document.querySelector('.cab').getBoundingClientRect()
    return [
      (title.top + title.bottom - hull.top - hull.bottom) / 2,
      title.left - hull.right,
      description.left - title.left,
      description.top - title.bottom,
      cab.top - hull.bottom,
    ]
  })
  const [offset, gutter, indent, spacing, clearance] = gaps
  assert(
    Math.abs(offset) < 2 &&
      6 <= gutter &&
      gutter <= 26 &&
      Math.abs(indent) < 2 &&
      0 <= spacing &&
      spacing <= 10 &&
      clearance >= 4,
    gaps,
  )
}

export async function leaveGantry(page) {
  // Start alone brings the whole assembly to the left with Carriers
  // readable. No extra gesture should be needed to expose the selector.
  const panel = page.locator('.stations')
  assert(await page.locator('.position').isVisible())
  assert(
    (await page.locator('#currentStop').textContent()) ===
      (await page.locator('.findingStream header h2').first().innerText()),
  )
  const docked = (p) => {
    const point = (s, y) => new DOMPoint(0, y).matrixTransform(p.querySelector(s).getScreenCTM())
    const a = point('.gantry', -30),
      b = point('.coupling', 35),
      sky = p.getBoundingClientRect()
    const cab = p.querySelector('.cab').getBoundingClientRect()
    const landing = p.parentElement.querySelector('.landing')
    return (
      Math.hypot(a.x - b.x, a.y - b.y) < 1 &&
      Math.abs(a.x - sky.x - p.querySelector('.vehicle').offsetWidth / 2) < 1 &&
      p.querySelector('.gantry').getBoundingClientRect().bottom <=
        document.querySelector('.stops').getBoundingClientRect().top &&
      +getComputedStyle(landing.querySelector('.arrival')).opacity === 1 &&
      cab.right <= landing.getBoundingClientRect().left &&
      new DOMMatrixReadOnly(getComputedStyle(p.querySelector('.launchScene')).transform).a > 1 &&
      getComputedStyle(p.querySelector('.cab')).transform === 'none' &&
      !getComputedStyle(p.querySelector('.cab')).getPropertyValue('--zoom') &&
      p.closest('#frontier') === document.activeElement
    )
  }
  assert(await panel.evaluate(docked))
  await page.evaluate(() => journeyProbe().leaveGantry())
  assert(await panel.evaluate(docked))
}

export async function checkFilterColour(page, active) {
  assert(
    await page.locator('.findFilter svg').evaluate((icon, active) => {
      const probe = document.createElement('span')
      probe.style.color = 'var(--accent)'
      icon.parentNode.append(probe)
      const accent = getComputedStyle(probe).color
      probe.remove()
      return (getComputedStyle(icon).color === accent) === active
    }, active),
    ['Status accent', active],
  )
}
