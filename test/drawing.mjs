import assert from 'node:assert/strict'
import { loadCube } from './playwright.mjs'

export async function openOperations(page, key, [width, height] = [1440, 960], reduced = true) {
  // Establish the new layout before loading the first vertex.
  await page.setViewportSize({ width, height })
  await page.emulateMedia({ reducedMotion: reduced ? 'reduce' : 'no-preference' })
  await loadCube(page, '?' + key)
}

export async function setMotion(page, reduced) {
  // WebKit can update a fresh query before the application's live media listener.
  const query = await page.evaluateHandle(() => matchMedia('(prefers-reduced-motion: reduce)'))
  try {
    await page.emulateMedia({ reducedMotion: reduced ? 'reduce' : 'no-preference' })
    await page.waitForFunction(([q, value]) => q.matches === value, [query, reduced])
  } finally {
    await query.dispose()
  }
}

export async function sampleMotion(page, probe) {
  await page.clock.pauseAt(new Date(await page.evaluate(() => Date.now() + 2000)))
  try {
    await page.evaluate(`(() => {
      window.motionDone = false
      window.motionProbe = (${probe})().finally(() => { window.motionDone = true })
    })()`)
    for (let i = 0; i < 64; i++) {
      await page.clock.runFor(256)
      if (await page.evaluate(() => window.motionDone)) return await page.evaluate(() => window.motionProbe)
    }
    assert.fail('Motion probe exceeded 16 seconds')
  } finally {
    await page.clock.resume()
  }
}
