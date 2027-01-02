import assert from 'node:assert/strict'
import { decode } from './pixels.mjs'

// Pillow's RGB to L conversion from the existing screenshot checks. The
// order matters. Wires count changed pixels, halos compare luminance.
const luminance = (r, g, b) => (19595 * r + 38470 * g + 7471 * b + 32768) >> 16

function sameSize(a, b) {
  assert.equal(a.width, b.width)
  assert.equal(a.height, b.height)
}
export function pixelDelta(a, b) {
  sameSize(a, b)
  return {
    getpixel([x, y]) {
      const [r, g, b0] = a.getpixel([x, y])
      const [R, G, B] = b.getpixel([x, y])
      return luminance(Math.abs(r - R), Math.abs(g - G), Math.abs(b0 - B))
    },
    get visible() {
      let count = 0
      for (let i = 0; i < a.data.length; i += 4) {
        if (
          luminance(
            Math.abs(a.data[i] - b.data[i]),
            Math.abs(a.data[i + 1] - b.data[i + 1]),
            Math.abs(a.data[i + 2] - b.data[i + 2]),
          ) >= 2
        )
          count++
      }
      return count
    },
  }
}

export function luminanceDifference(a, b) {
  sameSize(a, b)
  let sum = 0
  for (let i = 0; i < a.data.length; i += 4) {
    const gray = ({ data }) => luminance(data[i], data[i + 1], data[i + 2])
    sum += Math.abs(gray(a) - gray(b))
  }
  return sum
}

export async function checkWires(page, projection, expected) {
  await page.locator(`[data-projection="${projection}"]`).click()
  await page.mouse.move(1, 1)
  await page.locator('#drawing:not(.moving)').waitFor()
  const lines = await page
    .locator('#skeleton .cubeEdge')
    .evaluateAll((ls) => [...new Set(ls.filter((l) => +l.style.opacity > 0).map((l) => l.dataset.wire))])
  assert.equal(lines.length, expected, JSON.stringify([projection, lines]))
  // Measure the contribution of each complete edge to the composited
  // picture. Firefox can report correct source styles but paint no pixels.
  const clip = await page.locator('#drawing').boundingBox()
  const capture = async () => decode(await page.screenshot({ clip }))
  const reference = await capture()
  const missing = []
  for (const line of lines) {
    const hide = await page.addStyleTag({ content: `#skeleton [data-wire="${line}"] { display:none }` })
    const delta = pixelDelta(reference, await capture())
    await hide.evaluate((s) => s.remove())
    if (delta.visible < 4) missing.push(line)
  }
  assert.deepEqual(missing, [], projection + ' edges without a visible stroke')
  console.log(projection, expected, 'edges painted')
}
