import { initialPoint } from '../../dist/space.js'
import { expressions } from '../../dist/formula.js'
import assert from 'node:assert/strict'
import { loadCube } from '../playwright.mjs'

async function checkTypography(page) {
  const operation = page.locator('#study .signature').first()
  const heading = operation.locator(':scope > details > summary')
  await heading.click()
  const definitions = operation.locator('summary', { hasText: 'Definitions and examples' })
  await definitions.click()
  const code = '#study .signature details[open] details[open] pre'
  await page.locator(code).first().scrollIntoViewIfNeeded()
  const selectors = [
    '#vertices .chosen',
    '#gizmo button span:last-child',
    '.tensors button[aria-pressed=true]>span',
    '#structureName',
    '#meaning',
    code,
    '#equation',
    '#formulaArrow',
  ]
  if (page.context().browser().browserType().name() === 'chromium') {
    const session = await page.context().newCDPSession(page)
    await session.send('DOM.enable')
    await session.send('CSS.enable')
    const root = (await session.send('DOM.getDocument')).root.nodeId
    for (const selector of selectors) {
      const node = await session.send('DOM.querySelector', { nodeId: root, selector })
      const fonts = (await session.send('CSS.getPlatformFontsForNode', node)).fonts
      console.log(
        selector,
        fonts.map((f) => [f.postScriptName, f.glyphCount]),
      )
      assert(fonts.length, JSON.stringify(selector))
    }
    await session.detach()
  }
  const result = await page.evaluate(
    ({ selectors, expressions }) => {
      const $ = (s) => document.querySelector(s),
        box = (e) => e.getBoundingClientRect()
      for (const [i, s] of selectors.entries()) {
        const style = getComputedStyle($(s))
        if ([1, 2, 4].includes(i)) {
          if (!style.fontFamily.startsWith('system-ui')) return [s, style.fontFamily]
        } else if (!style.fontFamily.includes('ui-monospace') || style.fontVariantLigatures !== 'none')
          return [s, style.fontFamily, style.fontVariantLigatures]
      }
      const metrics = new Map(
        [...document.querySelectorAll('.nameMetrics span,.compassMetrics span')].map((e) => [
          e.textContent,
          box(e),
        ]),
      )
      for (const b of document.querySelectorAll(
        '#vertices button:not([hidden]), #gizmo button span:last-child',
      )) {
        const a = metrics.get(b.textContent),
          r = box(b)
        if (Math.abs(a.width - r.width) > 0.2 || Math.abs(a.height - r.height) > 0.2)
          return [b.textContent, a, r]
      }
      const arrow = box($('#formulaArrow')),
        eq = box($('#equation'))
      const [left, right] = expressions.map((text) => text.length)
      const cell = eq.width / (left + 3 + right)
      if (Math.abs(arrow.width - cell) > 0.2 || Math.abs(arrow.left - eq.left - (left + 1) * cell) > 0.5)
        return ['arrow', arrow, eq]
      for (const s of ['.outer', '.inner']) {
        const r = box($('#formulaMotion ' + s))
        if (
          Math.abs(r.width - (s === '.outer' ? left : right) * cell) > 0.5 ||
          Math.abs(r.left - eq.left - (s === '.outer' ? 0 : (left + 3) * cell)) > 0.5
        )
          return [s, eq, r]
      }
    },
    { selectors, expressions: expressions(initialPoint) },
  )
  assert(!result, JSON.stringify(result))
  await definitions.click()
  await heading.click()
  console.log('Rendered labels, type families and formula cells passed')
}

export default async function (context) {
  const { newPage, url, run } = context
  let page
  try {
    await run('typography', async () => {
      page = await newPage({
        baseURL: url,
        viewport: { width: 1440, height: 960 },
        hasTouch: true,
        reducedMotion: 'reduce',
      })
      await loadCube(page, url)
      await checkTypography(page)
    })
  } finally {
    await page?.close()
  }
}
