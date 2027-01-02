import assert from 'node:assert/strict'
import walk from '../count-pages.mjs'
import { freshDocument } from '../checks.mjs'
import { loadCube } from '../playwright.mjs'

async function checkCounts(page) {
  const report = await page.evaluate(walk)
  assert(
    ['issued', 'quotes', 'articles', 'comparisons'].every((k) => report[k]) && !report.errors.length,
    JSON.stringify(report),
  )
  for (const article of ['licences.html', 'polaris.html']) {
    await freshDocument(page, new URL(article, page.url()).href)
    await page.waitForFunction(() => !!window.countAudit)
    const errors = await page.evaluate(() => {
      countAudit.flush()
      return [...countAudit.errors.values()]
    })
    assert(!errors.length, JSON.stringify([article, errors]))
  }
  console.log('Verified', report.issued, 'count calls in the browser')
}

export default async function (context) {
  const { newPage, url, run } = context
  let page
  try {
    await run('counts', async () => {
      page = await newPage({
        baseURL: url,
        viewport: { width: 1440, height: 960 },
        hasTouch: true,
        reducedMotion: 'reduce',
      })
      await loadCube(page, url)
      await checkCounts(page)
    })
  } finally {
    await page?.close()
  }
}
