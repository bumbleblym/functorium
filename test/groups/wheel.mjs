import assert from 'node:assert/strict'
import { decode } from '../pixels.mjs'

// The level and milestone selectors acknowledge a press before opening.
export async function checkPress(page) {
  const picker = page.locator('.position')
  const root = page.locator('#frontier')
  const before = await root.evaluate((e) => e.scrollTop)
  // Exercise touch capture, including a drag that leaves and returns to
  // the button. Some platforms still deliver a click on release.
  assert(
    await picker.evaluate((button) => {
      const box = button.getBoundingClientRect()
      const x = box.left + box.width / 2,
        y = box.top + box.height / 2
      const send = (type, dx = 0) =>
        button.dispatchEvent(
          new PointerEvent(type, {
            bubbles: true,
            cancelable: true,
            pointerId: 23,
            pointerType: 'touch',
            isPrimary: true,
            clientX: x + dx,
            clientY: y,
          }),
        )
      const tint = () => +getComputedStyle(button, '::after').opacity
      for (const event of ['pointermove', 'pointercancel', 'lostpointercapture']) {
        if (tint() || !send('pointerdown') || tint() !== 1) return false
        if (!send(event, box.width) || tint()) return false
        send('pointerup')
        button.dispatchEvent(new MouseEvent('click', { bubbles: true, detail: 1 }))
        if (button.getAttribute('aria-expanded') !== 'false') return false
      }
      return true
    }),
    'Cancelled touch opened the picker or left feedback behind',
  )
  // Compare the real button with the pointer hovering in both images.
  await picker.hover()
  const idle = await picker.screenshot()
  await page.mouse.down()
  try {
    assert.equal(await picker.getAttribute('aria-expanded'), 'false')
    assert(!idle.equals(await picker.screenshot()), 'No feedback while holding the picker')
  } finally {
    await page.mouse.up()
  }
  await page.waitForFunction(() => document.querySelector('.stopWheel') && !document.querySelector('.stations.moving'))
  await page.keyboard.press('Escape')
  await page.locator('.stopWheel').waitFor({ state: 'detached' })
  assert(await picker.evaluate((b) => b === document.activeElement && !b.classList.contains('pressed')))
  assert.equal(await root.evaluate((e) => e.scrollTop), before)
}

export async function checkWheelInk(page) {
  const [x, y, row, top, bottom, shaft] = await page.evaluate(() => {
    const q = (s) => document.querySelector(s)
    const sky = q('.wheelSky').getBoundingClientRect()
    const hull = q('.wheelVessel').getScreenCTM()
    const row = q('#destinations [aria-selected=true]').getBoundingClientRect()
    return [hull.e, hull.f, row.left, sky.top, sky.bottom, !!q('.mondrian')]
  })
  // Exercise both palettes at each size without disturbing the saved
  // preference or activating controls outside the wheel.
  const toggle = () => page.evaluate(() => document.documentElement.classList.toggle('light'))
  const capture = async () => painted(decode(await page.screenshot({ scale: 'css' })), x, y, row, top, bottom, shaft)
  await capture()
  // Hide real artwork and repeat exactly the same screenshot check.
  for (const [selector, reason] of [
    ['.wheelGlow', 'wheel glow'],
    ['.wheelRails', 'wheel shaft'],
  ]) {
    if (!shaft && selector === '.wheelRails') continue
    const fault = await page.addStyleTag({ content: selector + ' {display:none!important}' })
    try {
      await assert.rejects(
        capture,
        (error) => error instanceof assert.AssertionError && error.message.startsWith(reason),
        'Accepted missing ' + reason,
      )
    } finally {
      await fault.evaluate((e) => e.remove())
    }
  }
  await toggle()
  try {
    await capture()
  } finally {
    await toggle()
  }
}

function median(values) {
  return values.sort((a, b) => a - b)[Math.floor(values.length / 2)]
}

function painted(image, x, y, row, top, bottom, shaft) {
  // Read the violet excess on both sides, clear of the needle.
  // Median strips ignore individual stars. A solid disc gives a flat
  // profile or a single step instead of fading towards the row.
  function violet(at) {
    const column = Math.round(x + at * (at < 0 ? x : row - x))
    const tones = []
    for (let i = column - 1; i <= column + 1; i++) {
      for (let j = Math.round(y) + 6; j < Math.round(y) + 15; j++) {
        const [, green, blue] = image.getpixel([i, j])
        tones.push(blue - green)
      }
    }
    return median(tones)
  }
  for (const side of [-1, 1]) {
    const [near, mid, far] = [0.55, 0.75, 0.98].map((at) => violet(side * at))
    assert(near > mid && mid > far && near - far >= 4, 'wheel glow ' + [near, mid, far])
    assert(near >= 16, 'weak wheel glow ' + [near, mid, far])
  }
  assert(violet(-0.98) >= 4 && violet(0.98) <= 3, 'glow lost at edge or leaking onto row')
  // Follow the outer fade by pixel. A stack of translucent discs can
  // have enough ink but leave steps across the dark sky.
  const strip = []
  for (let i = Math.round(0.55 * x); i < Math.round(x) - 1; i++) strip.push(violet(-i / x))
  assert(strip.length > 1 && strip.slice(1).every((v, i) => Math.abs(v - strip[i]) <= 3), 'glow band ' + strip)
  if (!shaft) return
  // Measure each rail against its immediate surroundings.
  function contrast(at) {
    const level = Math.round(top + at * (bottom - top))
    const lines = []
    for (let j = level - 3; j <= level + 3; j++) {
      const ink = []
      for (let i = Math.round(x) - 7; i <= Math.round(x) + 7; i++) ink.push(image.getpixel([i, j])[1])
      lines.push(Math.max(...ink) - Math.min(...ink))
    }
    return median(lines)
  }
  for (const levels of [
    [0.02, 0.13, 0.25],
    [0.98, 0.83, 0.68],
  ]) {
    const [edge, middle, inner] = levels.map(contrast)
    assert(
      edge < middle && middle < inner && inner >= 30 && edge < inner * 0.3,
      'wheel shaft ' + [levels, edge, middle, inner],
    )
  }
}
