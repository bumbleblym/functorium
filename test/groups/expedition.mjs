import { publication } from '../public-reference.mjs'
import assert from 'node:assert/strict'
import { inventory, journey } from '../../dist/findings.js'
import { duration, dock } from '../../dist/stations.js'
import { decode } from '../pixels.mjs'
import { wheelClock } from '../journey.mjs'
import { freshDocument, ordered, reject } from '../checks.mjs'
import { checkPress, checkWheelInk } from './wheel.mjs'
import {
  proofSearch,
  checkPicker,
  checkSurface,
  frontierPage,
  checkLevelTitle,
  leaveGantry,
  checkFilterColour,
  legendGroups,
  difference,
} from './frontier.mjs'

function distance(a, b) {
  assert.equal(a.length, b.length)
  return Math.hypot(...a.map((x, i) => x - b[i]))
}

function adjacent(path) {
  return path.slice(1).map((point, i) => [path[i], point])
}

// Compare projected layer motion on the same fixed-clock frames.
function departure(path) {
  const origin = path[0]
  for (const row of path) {
    const camera = row.centre - origin.centre
    const vehicle = row.pan - origin.pan
    assert(Math.abs(vehicle - camera) < 1, 'Separated pan ' + [row.time, vehicle, camera])
  }
  // A continuous glide through the last visible ink is fine, even
  // at maximum speed. A hold, reversal or lurch in any layer isn't.
  for (const [index] of path[0].fades.entries()) {
    const i = path.findIndex((row) => row.fades[index] === 0)
    assert(2 <= i && i < path.length - 2)
    for (const key of ['pan', 'scroll', 'top']) {
      const positions = path.slice(i - 2, i + 3).map((p) => p[key])
      const steps = adjacent(positions).map(([a, b]) => a - b)
      assert(
        Math.min(...steps) > 0 && adjacent(steps).every(([a, b]) => Math.abs(a - b) < 1.5),
        'Interrupted fade ' + [key, path[i].time, steps],
      )
    }
  }
}

function departureControls(faults) {
  const reasons = ['Separated pan', 'Interrupted fade', 'Interrupted fade']
  assert.equal(faults.length, reasons.length)
  for (const [index, path] of faults.entries()) {
    assert.throws(
      () => departure(path),
      (error) => error instanceof assert.AssertionError && error.message.startsWith(reasons[index]),
      'Missed departure fault ' + reasons[index],
    )
  }
}

async function checkBirdMotion(page) {
  // Seek both motions separately. A silhouette that teleports
  // between keyframes still crosses the shaft at the midpoint.
  await page
    .locator('.present .flypast.bird')
    .first()
    .evaluate((bird) => {
      const body = bird.querySelector('svg')
      const moving = (el) => el.getAnimations().find((a) => a instanceof CSSAnimation)
      const sweep = moving(bird),
        bob = moving(body)
      for (const a of [sweep, bob]) {
        a.pause()
        a.effect.updateTiming({ delay: 0 })
        a.currentTime = 0
      }
      const path = (a, axis) =>
        Array.from({ length: 17 }, (_, i) => {
          a.currentTime = (a.effect.getTiming().duration * (i + 1)) / 18
          return body.getBoundingClientRect()[axis]
        })
      const smooth = (points) => {
        const span = Math.max(...points) - Math.min(...points)
        return span > 1 && points.slice(1).every((p, i) => Math.abs(p - points[i]) < span / 4)
      }
      for (const [animation, axis] of [
        [sweep, 'x'],
        [bob, 'y'],
      ]) {
        const points = path(animation, axis)
        if (!smooth(points)) throw Error('Expected a continuous bird path ' + JSON.stringify(points))
        const easing = animation.effect.getTiming().easing
        try {
          animation.effect.updateTiming({ easing: 'steps(2)' })
          if (smooth(path(animation, axis))) throw Error('Missed a jumping bird')
        } finally {
          animation.effect.updateTiming({ easing })
        }
      }
    })
}

function glide(path) {
  // Progress along the measured chord must be continuous, starting
  // and ending more gently than in transit. No specific easing curve.
  const steps = adjacent(path).map(([a, b]) => distance(a, b))
  assert(Math.min(...steps) > 0 && Math.max(steps[0], steps.at(-1)) < Math.min(...steps.slice(2, 4)), steps)
  assert(
    adjacent(path).every(([a, b]) => distance(a, path.at(-1)) > distance(b, path.at(-1))),
    path,
  )
}

async function checkStopWheel(page) {
  // The first destination comes out of the selector. It is the actual
  // button in the scrollable wheel, not a copy over a moving page.
  const root = page.locator('#frontier')
  const menu = page.locator('#destinations')
  const picker = page.locator('.position')
  async function settled(index) {
    assert(
      await page.evaluate((i) => {
        const q = (s) => document.querySelector(s)
        return (
          !q('.stopWheel,.stations.moving') &&
          +q('#destinations [aria-current=true]').dataset.stop === i &&
          Math.abs(
            q('[data-stage="' + i + '"]').getBoundingClientRect().bottom -
              q('.stations').getBoundingClientRect().bottom,
          ) < 2
        )
      }, index),
      index,
    )
  }

  function pose(wheel = false) {
    return page.evaluate((wheel) => {
      const hull = document.querySelector(wheel ? '.wheelCraft' : '.cab,.ship')
      const m = hull.getScreenCTM()
      return [m.e, m.f, Math.hypot(m.a, m.b)]
    }, wheel)
  }

  function centre(item) {
    return item.evaluate((e) => {
      const b = e.getBoundingClientRect()
      return [b.x + b.width / 2, b.y + b.height / 2]
    })
  }

  function anchor(item) {
    // A folded row takes its leading edge, centre line and height
    // from Layers. Centring the full label over it clips the text.
    return item.evaluate((e) => {
      const b = e.getBoundingClientRect()
      return [b.left, b.y + b.height / 2, b.height]
    })
  }

  async function preview(index) {
    await page.waitForFunction((i) => {
      const row = document.querySelector('#destinations [aria-selected=true]')
      const mid = (e) => {
        const b = e.getBoundingClientRect()
        return b.y + b.height / 2
      }
      return row?.dataset.stop === String(i) && Math.abs(mid(row) - mid(document.querySelector('.wheelNeedle'))) < 2
    }, index)
  }

  const current = menu.locator('[aria-current=true]')
  const sibling = menu.locator('[data-stop="1"]')
  await page.clock.pauseAt(await page.evaluate(() => Date.now() + 2000))
  const step = await wheelClock(page)
  try {
    // A cold WebKit paint can arrive several refreshes late. Simulate
    // that gap independently of runner speed. The label and craft
    // must still start together at their original screen positions.
    let start = await pose()
    let button = await anchor(picker)
    await picker.evaluate((e) => e.click())
    await step(0)
    assert((await current.getAttribute('aria-selected')) === 'true')
    assert(await page.locator('.wheelCraft .nozzles').evaluate((jets) => +getComputedStyle(jets).fillOpacity === 0))
    assert(distance(start, await pose(true)) < 2 && distance(button, await anchor(current)) < 4)
    function wheelDuration() {
      return page.locator('.wheelCraft').evaluate(
        (e) =>
          e
            .getAnimations()
            .find((a) => a.effect.getKeyframes().some((k) => k.transform))
            .effect.getTiming().duration,
      )
    }

    let span = await wheelDuration()
    const lag = Math.round(span * 0.3)
    await step(lag)
    const delayed = await pose(true)
    assert(distance(start, delayed) > 5 && distance(button, await anchor(current)) > 5)
    assert(
      await menu.evaluate((m) => {
        const sky = document.querySelector('.wheelSky')
        const rail = sky.querySelector('.wheelRails')
        const stars = sky.querySelector('svg')
        const source = document.querySelector('.starlight svg').children
        const points = [...stars.children]
        const bounds = sky.getBoundingClientRect()
        return (
          bounds.left <= 1 &&
          bounds.right >= innerWidth - 1 &&
          points.length > 0 &&
          points.length === source.length &&
          points.every((point, i) => {
            const paint = (e) => +getComputedStyle(e).opacity * getComputedStyle(e).fillOpacity
            return paint(point) > 0 && paint(point) < paint(source[i])
          }) &&
          !!rail === !!document.querySelector('.mondrian') &&
          !document.querySelector('.findingStream').inert &&
          m.closest('[role=dialog]:not([aria-modal=true],[aria-hidden])')?.getAttribute('aria-label')
        )
      }),
    )
    await step(Math.round(span / 2) - lag)
    // A delayed first refresh must use the elapsed time. Compare it
    // below with the same instant in an uninterrupted opening.
    assert(distance(start, await pose(true)) > distance(start, delayed))
    // An early plateau at full opacity delays the underlying paint
    // until the middle of the return, even with smooth hull motion.
    assert(
      await page.locator('.wheelGlow').evaluate((glow) => {
        const sky = document.querySelector('.wheelSky')
        function ink(el) {
          let a = 1
          for (; el; el = el.parentElement) {
            const s = getComputedStyle(el)
            if (s.visibility === 'hidden' || s.display === 'none') return 0
            a *= +s.opacity
          }
          return a
        }
        const fade = ink(sky)
        const together = () => Math.abs(ink(glow) - fade) < 0.05
        if (fade <= 0 || fade >= 1 || !together()) return false
        // An extra fade dims the halo even when the sky is correct.
        const opacity = glow.style.opacity
        try {
          glow.style.setProperty('opacity', '.5', 'important')
          return !together()
        } finally {
          glow.style.opacity = opacity
        }
      }),
      'The halo and sky must fade together through half zoom',
    )
    const midway = await pose(true)
    await page.keyboard.press('Escape')
    await step(0)
    assert(distance(midway, await pose(true)) < 2, 'Cancelling mid-zoom jumped to the end')
    await step(Math.round(span) + 100)
    await settled(0)
    assert(await menu.isHidden())
    assert((await page.locator('.wheelFrame').getAttribute('aria-hidden')) === 'true')
    assert(
      await page
        .locator('.wheelFrame')
        .evaluate(
          (wheel) =>
            +getComputedStyle(wheel).opacity === 0 &&
            getComputedStyle(wheel).pointerEvents === 'none' &&
            [...wheel.querySelectorAll('button')].every((b) => getComputedStyle(b).visibility === 'hidden'),
        ),
    )
    for (const [origin, index] of [
      [0, 4],
      [4, 0],
    ]) {
      start = await pose()
      button = await anchor(picker)
      const before = await root.evaluate((e) => e.scrollTop)
      await picker.evaluate((e) => e.click())
      await step(0)
      assert((await page.locator('.stations.moving').count()) === 1)
      assert(distance(start, await pose(true)) < 2)
      assert(distance(button, await anchor(current)) < 4)
      assert(distance(await centre(current), await centre(sibling)) < 4)
      // Check actual projected positions at equal time intervals.
      // Repeating a pose and catching up later must fail even if
      // both endpoints and every callback time are correct.
      const [trajectory, disturbed] = [[start], [start]]
      await step(16)
      assert(distance(start, await pose(true)) > 0.05)
      let last = 16
      const samples = new Set([1, 2, 3, 4, 5].map((i) => Math.round((i * span) / 6)))
      for (const t of [...new Set([...samples, lag])].sort((a, b) => a - b)) {
        await step(t - last)
        last = t
        let point = await pose(true)
        if (t === lag && origin === 0) {
          assert(distance(delayed, point) < 2, [delayed, point])
        }
        if (samples.has(t)) {
          trajectory.push(point)
          if (trajectory.length === 3) {
            // Displace the projected craft at one frame of the actual zoom.
            point = await page.evaluate(() => {
              const el = document.querySelector('.wheelCraft')
              return journeyProbe().change(el, 'translate', '120vw 0', () => {
                const m = el.getScreenCTM()
                return [m.e, m.f, Math.hypot(m.a, m.b)]
              })
            })
          }
          disturbed.push(point)
        }
      }
      await step(Math.round(span) - last + 100)
      const opened = await pose(true)
      trajectory.push(opened)
      glide(trajectory)
      disturbed.push(opened)
      await reject(glide, disturbed)
      assert(opened[2] > start[2] * 1.25)
      assert(await page.locator('.wheelCraft').isVisible())
      assert(distance(button, await anchor(current)) > 50)
      assert(Math.abs((await centre(current))[1] - (await centre(sibling))[1]) > 40)
      await checkPicker(page)
      if (origin === 0) {
        await checkWheelInk(page)
      }
      // Read status from the itinerary, independently of distance
      // opacity and the previewed stop's highlight.
      if (origin === 0 && (await page.locator('.bifrost').count())) {
        assert(
          await menu.evaluate((menu, milestones) => {
            const swatch = document.createElement('span')
            menu.append(swatch)
            const colour = (token) => {
              swatch.style.color = 'var(--' + token + ')'
              return getComputedStyle(swatch).color
            }
            const full = colour('text'),
              muted = colour('muted'),
              selected = colour('accent')
            swatch.remove()
            return (
              full !== muted &&
              new Set(milestones.map((m) => !!m.revision)).size === 2 &&
              milestones.every(({ date, revision }, i) => {
                const reached = !!revision
                const row = menu.querySelector('[data-stop="' + i + '"]')
                const star = row.querySelector('svg[role=img]'),
                  time = row.querySelector('time')
                const text = getComputedStyle(row.querySelector('strong')).color
                return (
                  star?.clientWidth >= 14 &&
                  star.getAttribute('aria-label') === (reached ? 'Reached' : 'Ahead') &&
                  (getComputedStyle(star.querySelector('path')).fill !== 'none') === reached &&
                  text === (!reached ? muted : i ? full : selected) &&
                  (!date ||
                    (parseFloat(getComputedStyle(time).fontSize) >= 14 && getComputedStyle(time).color === text))
                )
              })
            )
          }, journey.milestones),
        )
      }
      const target = menu.locator(`[data-stop="${index}"]`)
      await target.evaluate((e) => {
        // A handler can start late in its frame. Put the wall clock
        // ahead of the frame clock, beyond the entire test step.
        const now = performance.now
        performance.now = () => now.call(performance) + 1000
        try {
          e.click()
        } finally {
          performance.now = now
        }
      })
      assert((await target.getAttribute('aria-selected')) === 'true')
      await step(400)
      assert((await current.getAttribute('data-stop')) === String(origin))
      assert((await root.evaluate((e) => e.scrollTop)) === before)
      await page.locator('.wheelConfirm').evaluate((e) => e.click())
      span = await wheelDuration()
      const [early, middle, late] = [Math.round(span / 5), Math.round((span * 5) / 8), Math.round(span) - 8]
      await step(early)
      assert(
        (await current.getAttribute('data-stop')) === String(index) &&
          (await root.evaluate((e) => e.scrollTop)) !== before,
      )
      assert(
        await page
          .locator('.wheelCraft .thrusters')
          .evaluate(
            (jets) =>
              journeyProbe().alpha(jets) > 0 &&
              +getComputedStyle(jets).fillOpacity > 0.9 &&
              jets.getBoundingClientRect().height > 5,
          ),
        'No burn on return',
      )
      await step(middle - early)
      assert(
        await page
          .locator('.wheelActions')
          .evaluate((e) => 0 < +getComputedStyle(e).opacity && +getComputedStyle(e).opacity < 0.5),
        'Actions left the fade mid-return',
      )
      await step(late - middle)
      assert(
        await page
          .locator('.wheelCraft .thrusters')
          .evaluate((jets) => journeyProbe().alpha(jets) * getComputedStyle(jets).fillOpacity === 0),
        'Exhaust still visible at docking',
      )
      const end = await pose(true)
      const label = await anchor(target)
      await step(100)
      await settled(index)
      assert(distance(end, await pose()) < 2)
      assert(distance(label, await anchor(picker)) < 4)
    }
  } finally {
    await step(null)
    await page.clock.resume()
  }
  // Native scrolling alone selects a different option in each direction.
  // Keep the page still until confirmation and recover the same scroll
  // offset on either form of cancellation.
  const before = await root.evaluate((e) => e.scrollTop)
  await picker.click()
  await checkPicker(page)
  // Keep the reading unavailable without invalidating its whole subtree.
  // Try to leave by keyboard, direct focus and a background activation.
  await page.keyboard.press('Shift+Tab')
  assert(await page.evaluate(() => !!document.activeElement.closest('.top,.findHead')), 'Wheel trapped backward Tab')
  await menu.focus()
  for (const [key, target] of [
    ['Tab', '.wheelCancel'],
    ['Shift+Tab', '#destinations'],
    ['Tab', '.wheelCancel'],
    ['Tab', '.wheelConfirm'],
    ['Tab', '.top .brand'],
  ]) {
    await page.keyboard.press(key)
    assert(await page.locator(target).evaluate((e) => document.activeElement === e), [key, target])
  }
  await menu.focus()
  assert(
    await menu.evaluate((m) => {
      const link = document.querySelector('.findingStream a[href]')
      if (!link) return false
      let reached = false
      const record = (e) => {
        reached = true
        e.preventDefault()
      }
      link.addEventListener('click', record)
      link.focus({ preventScroll: true })
      link.click()
      link.removeEventListener('click', record)
      return (
        !reached &&
        link.closest('[aria-hidden=true]') &&
        document.activeElement === m &&
        getComputedStyle(document.querySelector('#frontier')).overflowY === 'hidden'
      )
    }),
    'Wheel leaked focus or activation to the reading',
  )
  assert((await root.evaluate((e) => e.scrollTop)) === before)
  // Scrolling the stars must leave the light on the vehicle.
  const glow = page.locator('.wheelGlow')
  const light = await glow.boundingBox()
  assert(light)
  assert(
    await glow.evaluate((el) => {
      const sky = el.parentElement.getBoundingClientRect()
      const hub = document.querySelector('.wheelNeedle').getBoundingClientRect()
      const box = el.getBoundingClientRect()
      return (
        Math.abs(box.top + box.height / 2 - hub.top - hub.height / 2) < 1 &&
        box.height > document.querySelector('#destinations [aria-selected=true]').getBoundingClientRect().height &&
        box.top >= sky.top - 1 &&
        box.bottom <= sky.bottom + 1
      )
    }),
    'Halo must stay centred on the needle',
  )
  for (const index of [2, 1]) {
    await menu.evaluate((list, i) => {
      const row = list.querySelector('[data-stop="' + i + '"]')
      list.scrollTop += row.offsetTop - list.querySelector('[aria-selected=true]').offsetTop
    }, index)
    await preview(index)
    const box = await glow.boundingBox()
    assert(box && Object.keys(box).every((k) => Math.abs(box[k] - light[k]) < 1), 'Halo drifted with stars')
    assert((await root.evaluate((e) => e.scrollTop)) === before && (await current.getAttribute('data-stop')) === '0')
  }
  await page.locator('.wheelCancel').click()
  await page.waitForFunction(() => !document.querySelector('.stopWheel'))
  assert(
    (await picker.evaluate((e) => document.activeElement === e)) &&
      (await root.evaluate((e) => e.scrollTop)) === before,
  )
  await settled(0)
  assert(
    await page
      .locator('.findingStream a[href]')
      .first()
      .evaluate((a) => {
        a.focus({ preventScroll: true })
        return document.activeElement === a && !a.closest('[aria-hidden=true]')
      }),
    'Background focus stayed blocked after dismissal',
  )
  await page.emulateMedia({ reducedMotion: 'reduce' })
  try {
    await picker.click()
    await checkPicker(page)
    await page.keyboard.press('ArrowUp')
    await preview(1)
    await page.keyboard.press('Escape')
    assert((await root.evaluate((e) => e.scrollTop)) === before)
    await settled(0)
    for (const [index, key] of [
      [1, 'ArrowUp'],
      [0, 'ArrowDown'],
    ]) {
      await picker.click()
      await page.keyboard.press(key)
      await preview(index)
      await page.keyboard.press('Enter')
      await settled(index)
    }
  } finally {
    await page.emulateMedia({ reducedMotion: 'no-preference' })
  }
}

async function checkLaunchMotion(page) {
  // Sample every 8 ms, keeping every 16 ms pose and its midpoint.
  // The faster lift-off bends the planet path within one 60 Hz frame.
  // The axis-aligned height catches a sudden reversal of the ship's bank
  // even when the underlying SVG scale is perfectly differentiable.
  let path
  await page.clock.pauseAt(await page.evaluate(() => Date.now() + 1000))
  try {
    const [samples, faults] = await page.evaluate(async () => {
      const monitor = journeyProbe()
      monitor.controls()
      const frames = [monitor.pose()]
      const camera = document.querySelector('.planetCamera')
      const map = document.querySelector('.starMap')
      const title = document.querySelector('.launchTitle')
      const root = document.querySelector('#frontier'),
        base = root.scrollTop
      const panel = document.querySelector('.stations')
      const landing = document.querySelector('.findingStream .landing')
      const craft = document.querySelector('.ship,.cab')
      const vehicle = document.querySelector('.vehicle')
      const controls = [title, document.querySelector('.begin')]
      const path = []
      controls[1].click()
      const effects = document.getAnimations().filter((a) => a.id === 'departure')
      const duration = effects[0]?.effect.getTiming().duration
      const dock = document.querySelector('.findDock')
      for (const a of effects) a.pause()
      const trail = map?.querySelector('.trail')
      const clip = map?.querySelector('#travelled rect')
      const planets = map?.querySelector('.waypoints'),
        levels = new Set()
      function sample(time) {
        for (const a of effects) a.currentTime = time
        frames.push(monitor.pose())
        if (root.scrollTop !== base) throw Error('Native scroll competed with the camera')
        const far = +getComputedStyle(panel.querySelector('.starlight svg:last-child')).opacity
        const heading = +getComputedStyle(title).opacity
        if (
          (time === 0 && far <= 0) ||
          (heading === 0 && far > 0) ||
          (heading > 0.2 && heading < 0.8 && !(far > 0 && far < heading))
        )
          throw Error('Stars cover the reading column or lost the title fade')
        const ink = +getComputedStyle(dock.querySelector('.findSearch')).opacity
        const backing = +getComputedStyle(dock.querySelector('.stops'), '::before').opacity
        if (ink !== backing || (time === 0 && ink !== 0) || (time === duration && ink !== 1))
          throw Error('Corner reveals diverged from the camera')
        const m = craft.getScreenCTM()
        const box = craft.getBoundingClientRect()
        const lens = camera.getBoundingClientRect()
        if (trail) {
          levels.add(monitor.alpha(planets) * +getComputedStyle(planets).fillOpacity)
          const edge = new DOMMatrixReadOnly(getComputedStyle(clip).transform).f
          const road = trail.getScreenCTM()
          if (Math.abs(road.f + edge * road.d - m.f) > 1) throw Error('Detached road at ' + time + 'ms')
        }
        path.push({
          time,
          scale: Math.hypot(m.a, m.b),
          ...projection(),
          reading: +getComputedStyle(landing.querySelector('.arrival')).opacity,
          height: box.height,
          width: box.width,
          x: m.e,
          zoom: lens.width,
          hidden: getComputedStyle(title).visibility === 'hidden',
        })
      }
      function projection() {
        const lens = camera.getBoundingClientRect()
        return {
          fades: controls.map((e) => monitor.alpha(e)),
          pan: parseFloat(getComputedStyle(vehicle).translate),
          top: lens.top,
          centre: lens.left + lens.width / 2,
          scroll: panel.getBoundingClientRect().bottom - landing.getBoundingClientRect().bottom,
        }
      }
      for (let t = 0; t < duration; t += 8) sample(t)
      sample(duration)
      if (map && levels.size < 3) throw Error('Missing gradual planet reveal')
      const reveal = path.find((row) => row.reading > 0)
      if (!reveal) throw Error('Missing reading during departure')
      for (const a of effects) a.currentTime = reveal.time
      monitor.firstInk()
      // Move each actual layer for one frame as the title vanishes.
      const cut = path.findIndex((p) => !p.fades[0])
      const faults = [
        [vehicle, '0px'],
        [landing, '0 12px'],
        [camera, '0 12px'],
      ].map(([el, shift]) =>
        path.slice(cut - 2, cut + 3).map(({ time }) => {
          for (const a of effects) a.currentTime = time
          const pose = time === path[cut].time ? monitor.change(el, 'translate', shift, projection) : projection()
          return { time, ...pose }
        }),
      )
      for (const a of effects) a.currentTime = duration
      for (const a of effects) a.finish()
      // Sample the first native scroll frame and its successor. The
      // scroll timeline must never flash the old pose at the handoff.
      for (let i = 0; i < 2; i++) {
        await new Promise(repaint)
        frames.push(monitor.pose())
      }
      monitor.check('departure and handoff', frames)
      monitor.trip()
      return [path, faults]
    })
    path = samples
    assert(Math.abs(path.at(-1).scroll) < 1 && path.at(-1).reading === 1)
    // Rounding the camera with scrollTop used to leave the last
    // refreshes stationary even with perfectly punctual callbacks.
    const tail = path.slice(-4).map((r) => r.pan)
    assert(tail[0] > tail[1] && tail[1] > tail[2] && tail[2] >= tail[3] && tail[3] === 0, ['Premature landing', tail])
    assert(Math.max(...path.map((row) => row.zoom)) > path[0].zoom)
    const peak = Math.max(...path.map((row) => row.scale))
    const early = path.filter((row) => row.time <= 100).map((row) => row.scale)
    assert(Math.max(...early) > 1.005 * path[0].scale, 'Delayed zoom')
    const hold = path.filter((row) => row.scale >= 0.9999 * peak)
    assert(hold.at(-1).time - hold[0].time >= 0.075 * path.at(-1).time && hold[0].x - hold.at(-1).x > 10, hold)
    // During the zoom the top of the camera can surge while scrollTop
    // remains smooth. Compare actual CSS pixels on the same frames.
    const frames = adjacent(path)
    const scroll = Math.max(...frames.map(([a, b]) => a.scroll - b.scroll))
    const pan = frames.filter(([, b]) => b.time <= hold[0].time).map(([a, b]) => [b.time, a.top - b.top])
    const speed = Math.max(...pan.map(([_, step]) => step))
    assert(speed <= 1.33 * scroll, ['Camera surge', speed, scroll])
    const hidden = path.find((row) => row.hidden).time
    const fades = []
    for (const channel of path[0].fades.map((_, i) => path.map((row) => row.fades[i]))) {
      assert(channel[0] === 1 && channel.at(-1) === 0)
      assert(
        adjacent(channel).every(([a, b]) => 0 <= a - b && a - b < 0.05),
        'Fade jumped or reversed',
      )
      fades.push(path[channel.indexOf(0)].time)
    }
    assert(Math.max(...fades) === hidden, 'Title visibility and fade disagree')
    departure(path)
    departureControls(faults)
    // Until the lens begins braking, equal pan distances must buy
    // equal magnification. Inspect the two independent projections.
    const start = path[0]
    const span = hold[0].zoom - start.zoom
    const cruise = path.filter((r) => r.zoom - start.zoom <= 0.8 * span)
    const end = cruise.at(-1)
    assert(cruise.length > 20 && span > 0)
    for (const r of cruise) {
      const panFraction = (r.centre - start.centre) / (end.centre - start.centre)
      const zoomFraction = (r.zoom - start.zoom) / (end.zoom - start.zoom)
      assert(Math.abs(panFraction - zoomFraction) < 0.01, ['Lens outran pan', r])
    }
    // A diminishing scale can hide a broadside rebound. Neither
    // projected dimension may grow again, even over several frames.
    for (const axis of ['height', 'width']) {
      let smallest = Infinity
      for (const row of path) {
        if (row.time >= hold.at(-1).time) {
          smallest = Math.min(smallest, row[axis])
          assert(row[axis] <= smallest + 0.2, ['Hull rebound', axis, smallest, row])
        }
      }
    }
    const size = path.map((row) => row.height)
    const steps = adjacent(size).map(([a, b]) => b - a)
    const jerk = Math.max(...adjacent(steps).map(([a, b]) => Math.abs(a - b)))
    assert(jerk < 0.011 * Math.max(...size), [jerk, size])
  } finally {
    await page.clock.resume()
  }
  await page.waitForFunction(() => !document.querySelector('.stations.moving'))
  const root = page.locator('#frontier')
  async function reset() {
    await root.evaluate((e) => (e.scrollTop = e.scrollHeight))
    await page.waitForFunction(() => +getComputedStyle(document.querySelector('.launchTitle')).opacity === 1)
  }

  await reset()
  // Interrupt during the reveal. Derive the scroll to restore from the
  // reading's actual travel, independently of either camera timeline.
  const moment = path.reduce((best, row) => (Math.abs(row.reading - 0.5) < Math.abs(best.reading - 0.5) ? row : best))
  for (const inputType of ['wheel', 'touchstart']) {
    const [before, after] = await root.evaluate(
      async (root, [time, input]) => {
        const q = (s) => document.querySelector(s)
        const panel = q('.stations'),
          landing = q('.findingStream .landing'),
          craft = q('.ship,.cab')
        const monitor = journeyProbe()
        const base = root.scrollTop,
          origin = landing.getBoundingClientRect().bottom
        const pose = () => {
          const m = craft.getScreenCTM(),
            card = landing.getBoundingClientRect()
          return {
            x: m.e,
            y: m.f,
            width: craft.getBoundingClientRect().width,
            scroll: root.scrollTop,
            reading: +getComputedStyle(landing.querySelector('.arrival')).opacity,
            top: card.top,
            altitude: card.bottom - origin,
          }
        }
        // Step the passive details at the same times as the native camera.
        const pending = [],
          request = window.requestAnimationFrame
        const step = (f) => {
          window.requestAnimationFrame = (cb) => {
            const id = request.call(window, cb)
            pending.push(() => {
              cancelAnimationFrame(id)
              cb(performance.now())
            })
            return id
          }
          try {
            f()
          } finally {
            window.requestAnimationFrame = request
          }
        }
        step(() => q('.begin').click())
        const effects = document.getAnimations().filter((a) => a.id === 'departure')
        const advance = (t) => {
          for (const a of effects) {
            a.pause()
            a.currentTime = t
          }
          step(() => pending.splice(0).forEach((run) => run()))
        }
        advance(time)
        const before = pose(),
          start = monitor.pose()
        document.body.dispatchEvent(new WheelEvent('wheel', { bubbles: true, deltaY: 1 }))
        if (!panel.classList.contains('moving')) throw Error('Wheel outside the reader interrupted launch')
        root.dispatchEvent(
          input === 'wheel'
            ? new WheelEvent('wheel', { bubbles: true, deltaY: 1 })
            : new Event('touchstart', { bubbles: true }),
        )
        await new Promise(repaint)
        const first = monitor.pose(),
          after = pose()
        if (panel.classList.contains('moving') || document.getAnimations().some((a) => a.id === 'departure'))
          throw Error('Interrupted departure still active')
        if (before.scroll !== base) throw Error('Scroll moved before handoff')
        await new Promise(repaint)
        monitor.check('interruption', [start, first, monitor.pose()])
        return [before, after]
      },
      [moment.time, inputType],
    )
    assert(0.25 < before.reading && before.reading < 0.75 && Math.abs(before.reading - after.reading) < 0.015, [
      before,
      after,
    ])
    assert(Math.abs(before.scroll - before.altitude - after.scroll) <= 1, [before, after])
    assert(
      ['x', 'y', 'width', 'top'].every((k) => Math.abs(before[k] - after[k]) < 2),
      [before, after],
    )
    await reset()
  }
}

async function directLink(button, follow) {
  // Watch the whole trip. A wheel that opens and closes between sampled
  // frames would escape a check of the destination or midpoint alone.
  const arrived = await button.evaluateHandle((link) => {
    const panel = document.querySelector('.stations')
    const { anchor, stop } = link.dataset
    const target = anchor
      ? document.querySelector('[data-finding="' + CSS.escape(anchor) + '"]')
      : document.querySelector('[data-stage="' + stop + '"]')
    const changes = []
    const opened = (records) =>
      records.some((r) =>
        [...r.addedNodes].some((node) => node.matches?.('.stopWheel') || node.querySelector?.('.stopWheel')),
      )
    const observer = new MutationObserver((records) => changes.push(...records))
    observer.observe(document.body, { childList: true, subtree: true })
    const probe = document.createElement('div')
    probe.className = 'stopWheel'
    panel.append(probe)
    probe.remove()
    if (!opened(observer.takeRecords())) throw Error('Missed a transient wheel')
    const edge = anchor ? 'top' : 'bottom'
    const aligned = () => Math.abs(target.getBoundingClientRect()[edge] - panel.getBoundingClientRect()[edge]) < 2
    if (aligned()) throw Error('Expected a different destination')
    return () => {
      changes.push(...observer.takeRecords())
      observer.disconnect()
      return !opened(changes) && target.isConnected && aligned()
    }
  })
  try {
    await follow()
    assert(await arrived.evaluate((check) => check()), 'Reading link failed to reach its target directly')
  } finally {
    await arrived.dispose()
  }
}

async function checkPlanetAxes(page) {
  // Check every body, excluding the paths for the rings and moons.
  assert(
    await page.locator('.starMap').evaluate((svg) => {
      const bodies = [...svg.querySelectorAll('[data-star]')].map((star) => star.querySelector('.world .crust'))
      const proportional = (body) => {
        if (!body || body.childElementCount !== 1) return false
        const { width, height } = body.getBoundingClientRect()
        if (width <= 0 || Math.min(width, height) < 0.8 * Math.max(width, height)) return false
        // A rotated ellipse can have a square screen box. Measure the
        // projected principal axes, including transforms on the shape.
        const shape = body.firstElementChild
        const { width: w, height: h } = shape.getBBox(),
          { a, b, c, d } = shape.getScreenCTM()
        const p = Math.hypot(w * a + h * d, w * b - h * c),
          q = Math.hypot(w * a - h * d, w * b + h * c)
        // The two singular values are |p-q|/2 and (p+q)/2.
        return p + q > 0 && Math.abs(p - q) >= 0.8 * (p + q)
      }
      if (!bodies.length || !bodies.every(proportional)) return false
      const distort = (transform) =>
        journeyProbe().change(bodies[0], 'transform', transform, () => bodies.every(proportional))
      return !distort('scale(1,.5)') && !distort('rotate(45deg) scale(1,.5)')
    }),
    'Planet body outside the four-fifths bound',
  )
}

export async function findingsJourney({ newPage, url }, w, h) {
  const page = await frontierPage(newPage)
  const root = page.locator('#frontier')
  async function layout() {
    assert(await root.evaluate((e) => e.scrollWidth <= e.clientWidth + 1), [w, page.url(), 'overflow'])
  }

  function horizon() {
    return root.evaluate((e) => e.getBoundingClientRect().bottom)
  }

  async function atBase() {
    assert(await root.evaluate((e) => e.scrollTop > 0 && Math.abs(e.scrollHeight - e.clientHeight - e.scrollTop) < 2))
    assert((await page.locator('.vehicle[aria-hidden=true]').count()) === 1)
    assert((await page.locator('.position').getAttribute('aria-expanded')) === 'false')
    assert((await page.locator('.position').isHidden()) && (await page.locator('#destinations').isHidden()))
    assert(
      (await page.locator('.findSearch').isHidden()) &&
        !(await page.locator('.openKey:visible,.findFilter:visible').count()),
    )
    // Hidden controls must stay out of keyboard focus.
    assert(
      await page.locator('.findDock').evaluate((dock) =>
        [...dock.querySelectorAll('input,button,select')].every((el) => {
          el.focus({ preventScroll: true })
          return el !== document.activeElement
        }),
      ),
    )
    await layout()
  }

  function launchGeometry(craft) {
    // In a single camera move every distance from the horizon and
    // every dimension is multiplied by the very same scale.
    return page.evaluate((craft) => {
      const box = (s) => document.querySelector(s).getBoundingClientRect()
      const ground = box('.planet')
      const parts = craft === '.ship' ? [craft, '.pad'] : [craft, '.cable']
      const geometry = parts.flatMap((s) => {
        const b = box(s)
        return [b.x + b.width / 2 - ground.x - ground.width / 2, b.y - ground.y, b.width, b.height]
      })
      return [ground.width, ground.height, ...geometry]
    }, craft)
  }

  async function checkLaunch(craft) {
    await checkSurface(page, w, h)
    // Sample the actual visible layers through departure. A smooth
    // scrollTop can still hide a one-frame cut to the first reading.
    await root.evaluate(async (root) => {
      const find = (s) => document.querySelector(s)
      const monitor = journeyProbe(),
        { alpha } = monitor
      const landing = find('.landing'),
        dock = find('.findDock')
      const panel = find('.stations'),
        map = find('.mapFrame')
      const h = panel.offsetHeight,
        base = root.scrollHeight - root.clientHeight
      const frames = []
      for (let i = 0; i <= 20; i++) {
        root.scrollTop = base - (i * h) / 20
        await new Promise(repaint)
        if (landing.getBoundingClientRect().top > panel.getBoundingClientRect().top + 2)
          throw Error('Reading above the first landing entered the launch')
        const frame = monitor.scene(),
          visible = frame.ink
        if (dock.inert) {
          const targets = [...dock.querySelectorAll('.findSearch,.position,.openKey,.findFilter')]
          const backing = getComputedStyle(dock.querySelector('.stops'), '::before')
          if (targets.some((el) => alpha(el) > 0) || +backing.opacity > 0)
            throw Error('Inert controls visible during launch')
          if (targets.some((el) => getComputedStyle(el).visibility !== 'hidden') || backing.visibility !== 'hidden')
            throw Error('Hidden controls staged during launch')
        }
        if (!visible && getComputedStyle(landing).pointerEvents !== 'none')
          throw Error('Invisible landing intercepts clicks')
        // The planet can rise as the camera pans. Its backing store
        // must still cover the bottom at the highest visible pose.
        const planet = find('.planet')
        if (alpha(planet) > 0) {
          const bounds = planet.getBoundingClientRect()
          if (bounds.bottom < innerHeight) throw Error('Cropped planet exposed the bottom of the sky')
          if (map && (bounds.left > 0 || bounds.right < innerWidth))
            throw Error('Cropped planet exposed a side of the sky')
        }
        frames.push(frame)
      }
      await monitor.sequence(frames)
      root.scrollTop = base
      await new Promise(repaint)
    })
    // A smooth scroll is insufficient. Sample the rendered centre in
    // both directions, checking the handoff and the coupling itself.
    const path = await root.evaluate(async (root, craft) => {
      const h = root.querySelector('.stations').offsetHeight,
        base = root.scrollHeight - root.clientHeight
      const point = (s, y) => new DOMPoint(0, y).matrixTransform(document.querySelector(s).getScreenCTM())
      const monitor = journeyProbe(),
        frames = [],
        path = []
      // Retain the paired five-percent samples. On the way back also
      // follow every refresh of a two-second, one-screen scroll.
      for (let i = -20; i <= 120; i++) {
        root.scrollTop = base - (i < 0 ? 1 + i / 20 : 1 - i / 120) * h
        await new Promise(repaint)
        if (i >= 0) frames.push(monitor.pose())
        const { x, y } = point(craft, 0)
        if (craft === '.cab') {
          const c = point('.coupling', 35),
            g = point('.gantry', -30)
          if (Math.hypot(c.x - g.x, c.y - g.y) > 1) throw Error('Cab left the gantry during the pan')
          const foot = point('.gantry', 0),
            horizon = point('.planet', 0)
          if (Math.hypot(foot.x - horizon.x, foot.y - horizon.y) > 1) throw Error('Floating gantry')
        }
        if (i <= 0 || i % 6 === 0) path.push([x, y])
      }
      monitor.check('return', frames)
      return path
    }, craft)
    for (const [a, b] of path.map((p, i) => [p, path.at(-1 - i)])) {
      assert(distance(a, b) < 1, [craft, a, b])
    }
    // No initial dip, pause, direction change or surge as the lens
    // reaches full zoom. Compare five-percent steps to the trip.
    const steps = adjacent(path)
      .slice(0, 20)
      .map(([a, b]) => distance(a, b))
    const span = distance(path[0], path[20])
    assert(Math.max(...steps) < 0.115 * span + 1 && Math.min(...steps.slice(8, 12)) > 0.055 * span - 1, [craft, path])
    assert(
      adjacent(path)
        .slice(0, 20)
        .every(([a, b]) => b[1] <= a[1] + 1),
      [craft, path],
    )
    const before = await launchGeometry(craft)
    await root.evaluate((e) => (e.scrollTop -= document.querySelector('.stations').offsetHeight * 0.25))
    await page.waitForFunction(() => getComputedStyle(document.querySelector('.launchTitle')).opacity < 0.6)
    const after = await launchGeometry(craft)
    const ratio = after[0] / before[0]
    assert(ratio > 1.1 && (await page.locator('.planet').evaluate((el) => +getComputedStyle(el).opacity > 0)))
    assert(
      before.every((x, i) => Math.abs(after[i] - ratio * x) < 1.1),
      [craft, before, after],
    )
    // At maximum zoom both visible hulls must still be on their docks.
    await root.evaluate(
      (e) => (e.scrollTop = e.scrollHeight - e.clientHeight - document.querySelector('.stations').offsetHeight / 2),
    )
    await page.waitForFunction(() => +getComputedStyle(document.querySelector('.launchTitle')).opacity === 0)
    const full = await launchGeometry(craft)
    assert(full[0] > after[0] && before.every((x, i) => Math.abs(full[i] - (x * full[0]) / before[0]) < 1.1))
    const size = await page.evaluate((craft) => {
      function edge(selector, bottom = false) {
        const e = document.querySelector(selector),
          b = e.getBBox()
        return new DOMPoint(0, b.y + (bottom ? b.height : 0)).matrixTransform(e.getScreenCTM()).y
      }
      const cab = craft === '.cab'
      const dock = cab ? '.gantry' : '.pad'
      if (
        Math.abs(edge(dock) - edge(cab ? '.coupling' : '.fins', true)) > 1 ||
        +getComputedStyle(document.querySelector('.planet')).opacity < 0.99
      )
        throw Error('Vehicle left its dock before full zoom')
      return cab ? edge('.cabin', true) - edge('.cabin') : edge('.fins', true) - edge('.ship')
    }, craft)
    await root.evaluate((e) => (e.scrollTop = e.scrollHeight))
    await page.waitForFunction(() => +getComputedStyle(document.querySelector('.launchTitle')).opacity === 1)
    return size
  }

  async function travel(control) {
    let start
    const launch = await control.evaluate((e) => e.matches('.begin'))
    if (launch) {
      await checkLaunchMotion(page)
      start = (await page.locator('.planetCamera').boundingBox()).width
    }
    const before = await root.evaluate((e) => e.scrollTop)
    const index = await control.getAttribute('data-stop')
    const height = (await page.locator('.stations').boundingBox()).height
    if (index) {
      const target = await page.locator(`[data-stage="${index}"]`).boundingBox()
      const distance = target.y + target.height - (await horizon())
      if (Math.abs(distance) > 6 * height) {
        // Align the deadline to a refresh. Observe every frame
        // and keep the independent progress and midpoint checks.
        await page.clock.pauseAt(await page.evaluate(() => Date.now() + 2000))
        try {
          // Use the clock length only to schedule observations.
          // Movement is checked against the destination geometry.
          const span = Math.ceil(duration(distance, height))
          await page.clock.runFor(await page.evaluate((ms) => (16 - ((performance.now() + ms) % 16)) % 16, span))
          await control.click()
          const trace = await page.evaluateHandle((ms) => journeyProbe().trace(ms), span)
          let previous = 0
          for (let step = 1; step < 11; step++) {
            await page.clock.runFor(Math.floor((step * span) / 10) - Math.floor(((step - 1) * span) / 10))
            const progress = ((await root.evaluate((e) => e.scrollTop)) - before) / distance
            assert(previous < progress && progress <= previous + 0.14, [step, previous, progress])
            if (step === 5) {
              assert(Math.abs(progress - 0.5) < 0.01)
              assert((await page.locator('.stations.moving').count()) === 1)
              if (await control.evaluate((e) => e.matches('.nextStop'))) {
                assert(!(await page.locator('.stopWheel').count()))
              }
            }
            previous = progress
          }
          await trace.evaluate((check) => check())
          await trace.dispose()
          assert(Math.abs(previous - 1) < 0.01)
          assert(!(await page.locator('.stations.moving').count()))
        } finally {
          await page.clock.resume()
        }
        return
      }
    }
    await control.click()
    if (launch) {
      await page.waitForFunction(
        (width) =>
          document.querySelector('.stations.moving') &&
          document.querySelector('.planetCamera').getBoundingClientRect().width > width + 2,
        start,
      )
    } else {
      await page.waitForFunction((y) => {
        const el = document.querySelector('#frontier')
        return document.querySelector('.stations.moving') && Math.abs(el.scrollTop - y) > 2
      }, before)
    }
    if (await control.evaluate((e) => e.matches('.begin,.nextStop'))) {
      assert(!(await page.locator('.stopWheel').count()))
    }
    // Exercise real departure frames and the cruise. Advance the browser
    // clock across long runs instead of sleeping through dozens of screens.
    if (Math.trunc((await control.getAttribute('data-stop')) || 0) > 0) {
      const y = await root.evaluate((e) => e.scrollTop)
      await page.clock.fastForward(800)
      await page.waitForFunction((y) => document.querySelector('#frontier').scrollTop !== y, y)
      assert(Math.abs((await root.evaluate((e) => e.scrollTop)) - before) > Math.abs(y - before))
      await page.clock.fastForward(2250)
      assert(!(await page.locator('.stations.moving').count()))
    }
    // Native launch also runs passive callbacks between painted poses.
    // Sample the actual cascade while the live gesture settles.
    await page.waitForFunction(() => {
      journeyProbe().requireStream()
      return !document.querySelector('.stations.moving')
    })
  }

  let lift, sky
  async function center() {
    const box = await page.locator('.vehicle').boundingBox()
    return box.x + box.width / 2
  }

  async function choose(dest) {
    await lift.click()
    await checkPicker(page)
    const before = await root.evaluate((e) => e.scrollTop)
    await dest.click()
    assert((await dest.getAttribute('aria-selected')) === 'true')
    assert((await root.evaluate((e) => e.scrollTop)) === before)
    await page.locator('.wheelConfirm').click()
    await page.waitForFunction(() => !document.querySelector('.stopWheel,.stations.moving'))
  }

  async function jump(index) {
    await choose(page.locator(`#destinations [data-stop="${index}"]`))
    await page.waitForFunction(
      (i) => document.querySelector('#destinations [aria-current=true]').dataset.stop === i,
      String(index),
    )
    assert((await lift.getAttribute('aria-expanded')) === 'false')
    const bounds = await page.locator(`[data-stage="${index}"]`).boundingBox()
    assert(Math.abs(bounds.y + bounds.height - (await horizon())) < 3, [index, bounds])
    await layout()
  }

  async function toStars() {
    const end = page.locator('#destinations button[data-end]:first-child')
    await choose(end)
    await page.waitForFunction(
      () => document.querySelector('#frontier').scrollTop === 0 && !document.querySelector('.moving'),
    )
    assert((await end.getAttribute('aria-current')) === 'true')
    assert(!(await page.locator('#destinations [data-stop][aria-current=true]').count()))
    const ending = await end.evaluate((e) =>
      [...e.childNodes]
        .filter((n) => n.nodeType === 3)
        .map((n) => n.data)
        .join('')
        .trim(),
    )
    assert(ending && (await page.locator('#currentStop').textContent()) === ending)
    if (await page.locator('.bifrost').count()) {
      assert(Math.abs((await center()) - w / 2) < 2)
    } else {
      assert(Math.abs((await center()) - sky.x - (await page.locator('.vehicle').boundingBox()).width / 2) < 2)
    }
    await layout()
  }

  async function painted(layer) {
    // Put a figure in the viewport, clear of the cab. A running
    // animation can report plausible positions under a hidden parent.
    await page.emulateMedia({ reducedMotion: 'no-preference' })
    await page.waitForFunction(() => {
      const pair = [...document.querySelectorAll('.scenery.present .skyPlane')]
      return (
        pair.length === 2 &&
        pair.every(
          (plane) =>
            +getComputedStyle(plane).opacity > 0.99 &&
            getComputedStyle(plane.querySelector('.flypast')).visibility === 'visible' &&
            +getComputedStyle(plane.querySelector('.flypast')).opacity > 0.99 &&
            +getComputedStyle(plane.querySelector('.flypast svg')).opacity > 0.99,
        )
      )
    })
    if ((await layer.getAttribute('data-sky')) === '0') {
      await checkBirdMotion(page)
    }
    // Sample the real paint stack at a crossing. Removing the front
    // plane's elevation must put both flights behind the shaft.
    const figures = layer.locator('.skyBand:first-child .flypast')
    assert(
      await figures.evaluateAll((figures) => {
        const cable = document.querySelector('.cable')
        for (const el of [cable, ...figures]) el.style.pointerEvents = 'auto'
        const c = cable.getBoundingClientRect()
        const ahead = (el) => {
          const a = el.getAnimations().find((a) => a instanceof CSSAnimation)
          a.pause()
          a.effect.updateTiming({ delay: 0 })
          a.currentTime = a.effect.getTiming().duration * 0.5
          const r = el.getBoundingClientRect()
          const stack = document.elementsFromPoint(c.left + c.width / 2, r.top + r.height / 2)
          if (!stack.includes(el) || !stack.includes(cable))
            throw Error(
              'Missed the shaft: ' + el.className + ' ' + JSON.stringify([c, r, stack.map((x) => x.className)]),
            )
          return stack.indexOf(el) < stack.indexOf(cable)
        }
        const [far, near] = figures,
          front = near.closest('.skyPlane')
        const depth = !ahead(far) && ahead(near)
        front.style.zIndex = 'auto'
        const flat = !ahead(near)
        front.style.removeProperty('z-index')
        for (const el of [cable, ...figures]) el.style.removeProperty('pointer-events')
        return depth && flat
      }),
    )
    const drift = []
    for (const figure of await figures.all()) drift.push(await flight(figure, layer))
    await page.emulateMedia({ reducedMotion: 'reduce' })
    return drift
  }

  async function flight(figure, layer) {
    assert(
      await figure.evaluate((el) => {
        for (const a of el.getAnimations({ subtree: true })) {
          a.pause()
          a.effect.updateTiming({ delay: 0 })
          a.currentTime = a.effect.getTiming().duration * 0.28
        }
        const visible = (e) => {
          let alpha = 1
          for (let n = e; n; n = n.parentElement) {
            const s = getComputedStyle(n)
            if (s.visibility !== 'visible' || s.display === 'none') return false
            alpha *= Number(s.opacity)
          }
          return alpha >= 0.35
        }
        const figures = [...el.parentElement.querySelectorAll('use')]
        if (figures.length !== 1 || !figures.every(visible)) return false
        const parent = el.closest('.skyPlane')
        parent.style.transition = 'none'
        parent.style.opacity = '0'
        const hidden = !figures.some(visible)
        parent.style.removeProperty('opacity')
        const restored = figures.every(visible)
        parent.style.removeProperty('transition')
        return hidden && restored
      }),
    )
    // Verify actual pixels too, so clipping or a blank symbol fails.
    const box = await figure.boundingBox()
    assert(box.x > 0 && box.y > 0 && box.x + box.width <= w && box.y + box.height <= h)
    async function crop() {
      return decode(await page.screenshot({ clip: box }))
    }

    const shown = await crop()
    await figure.evaluate((e) => (e.style.visibility = 'hidden'))
    const delta = difference(shown, await crop())
    assert(delta.filter((v) => v >= 9).length > 8, [w, await layer.getAttribute('data-sky')])
    await figure.evaluate((e) => e.style.removeProperty('visibility'))
    // Freeze the flight, then move only the camera. Every figure must
    // descend past the cab, more slowly than a module, and retrace.
    const drift = await figure.evaluate(async (e) => {
      const root = document.querySelector('#frontier'),
        layer = e.closest('.skyPlane')
      const top = root.scrollTop,
        height = layer.clientHeight
      const move = async (distance) => {
        await new Promise((resolve) => {
          root.addEventListener('scroll', resolve, { once: true })
          root.scrollTop = top - distance * height
        })
        return e.getBoundingClientRect()
      }
      const before = e.getBoundingClientRect()
      const after = await move(0.25),
        travel = top - root.scrollTop
      if (!e.closest('.present') || Math.abs(after.x - before.x) > 1) throw Error('Flight changed under pause')
      if (layer.closest('.scenery').dataset.sky === '0') {
        // On a long level one stretch must clear the rail and
        // another enter it. Neither is pinned to the viewport.
        const other = layer.lastElementChild
        const visible = (band) => {
          const box = band.getBoundingClientRect(),
            frame = layer.getBoundingClientRect()
          return box.bottom > frame.top && box.top < frame.bottom
        }
        if (visible(other)) throw Error('Second band already visible')
        await move(2)
        if (!e.closest('.present') || visible(e.parentElement) || !visible(other))
          throw Error('No passage into fresh scenery')
        await move(0.25)
        if (Math.abs(e.getBoundingClientRect().y - after.y) > 1) throw Error('Drift on return')
      }
      const back = await move(0)
      if (Math.hypot(back.x - before.x, back.y - before.y) > 1) throw Error('Unexpected motion on return')
      return (after.y - before.y) / travel
    })
    return drift
  }

  async function scenery() {
    // Inspect the live, independent layers, including motion on a real frame.
    assert(
      await page.locator('.stations').evaluate((p) => {
        const figures = [...p.querySelectorAll('.present .flypast')]
        return (
          figures.length > 0 &&
          figures.every((el) => {
            const rect = el.getBoundingClientRect(),
              style = getComputedStyle(el)
            const ink = getComputedStyle(el.querySelector('use'))
            const alpha = style.opacity * ink.opacity * ink.strokeOpacity
            return rect.width < innerWidth * 0.1 && alpha > 0 && alpha <= 0.4
          })
        )
      }),
    )
    const figure = page.locator('.present .flypast').first()
    const before = (await figure.boundingBox()).x
    await page.waitForFunction(
      (x) => document.querySelector('.present .flypast').getBoundingClientRect().x !== x,
      before,
    )
    // Every path must cross the shaft, even while the cab rests.
    // Clip flights at the rail and wrap only beyond its edges.
    assert(
      await page.locator('.stations').evaluate((p) => {
        const rail = p.querySelector('.vehicle').getBoundingClientRect()
        const { width } = rail
        const track = (e) => {
          const a = e.getAnimations().find((a) => a instanceof CSSAnimation),
            { duration } = a.effect.getTiming()
          a.effect.updateTiming({ delay: 0 })
          a.pause()
          const at = (t) => {
            a.currentTime = duration * t
            const r = e.getBoundingClientRect()
            return { x: r.x + r.width / 2, y: r.y + r.height / 2 }
          }
          if (e.matches('.meteor')) {
            // Project the actual first stroke of the icon. Its forward
            // direction must agree with motion on both sides of the bend.
            const glyph = document.querySelector('#sky-meteor path')
            const facing = (t) => {
              const before = at(t - 0.02),
                after = at(t + 0.02)
              at(t)
              const matrix = e.querySelector('svg').getScreenCTM()
              const tail = glyph.getPointAtLength(0).matrixTransform(matrix)
              const tip = glyph.getPointAtLength(18).matrixTransform(matrix)
              const dx = after.x - before.x,
                dy = after.y - before.y
              const x = tip.x - tail.x,
                y = tip.y - tail.y
              return (x * dx + y * dy) / (Math.hypot(x, y) * Math.hypot(dx, dy))
            }
            if (![0.15, 0.5, 0.85].every((t) => facing(t) > 0.998)) throw Error('Meteor streak leaves its path')
          }
          const path = [0.05, 0.5, 0.95].map(at)
          const clip = e.closest('.skyPlane'),
            layer = clip.getBoundingClientRect()
          if (
            Math.abs(layer.left - rail.left) > 1 ||
            Math.abs(layer.right - rail.right) > 1 ||
            getComputedStyle(clip).overflowX !== 'hidden'
          )
            throw Error('Scenery escaped the rail')
          const span = Math.abs(path[2].x - path[0].x) / width
          if (span < 0.85 || Math.abs(path[1].x - (rail.left + width / 2)) > width * 0.25)
            throw Error('Expected a full crossing: ' + e.className)
          for (const t of [0.001, 0.999]) {
            at(t)
            const box = e.getBoundingClientRect()
            if (box.left < rail.right && box.right > rail.left) throw Error('Visible wrap: ' + e.className)
          }
          return path.map((point) => point.y)
        }
        const [birds, clouds, planes, orbit, meteors] = [...p.querySelectorAll('.scenery')].map((layer) =>
          [0, 1].flatMap((i) => [...layer.children].map((plane) => track(plane.children[i].firstElementChild))),
        )
        const dy = ([y, , z]) => z - y
        const arc = ([y, m, z]) => m - (y + z) / 2
        return [0, 2].every(
          (i) =>
            [birds, planes].every((pair) => dy(pair[i]) * dy(pair[i + 1]) < 0) &&
            clouds.every((path) => Math.abs(dy(path)) < Math.abs(dy(planes[i]))) &&
            arc(orbit[i]) * arc(orbit[i + 1]) < 0 &&
            meteors.every((path) => dy(path) > 0 && arc(path) < 0) &&
            Math.abs(dy(meteors[i]) - dy(meteors[i + 1])) > 1,
        )
      }),
    )
    await page.emulateMedia({ reducedMotion: 'reduce' })
    await page.waitForFunction(() =>
      [...document.querySelectorAll('.flypast,.flypast svg')].every(
        (e) => getComputedStyle(e).animationName === 'none' && getComputedStyle(e).visibility === 'hidden',
      ),
    )
  }

  try {
    await page.setViewportSize({ width: w, height: h })
    await page.emulateMedia({ colorScheme: w === 320 ? 'light' : 'dark' })
    await freshDocument(page, url + `?readings=${w}#atlas`)
    await page.locator('#toFrontier').click()
    await page.locator('.stations').waitFor()
    assert(page.url().endsWith('#frontier=mondrian'))
    await atBase()
    assert(await page.locator('[data-novel=false] .prior').count())
    assert(await page.locator('[data-novel=true]').count())
    assert((await page.locator('.skyNode').count()) === (await page.locator('[data-finding]').count()))
    // The keyboard shortcut can start the ascent. The legend then
    // fits or scrolls, independent of the visible stop and filters.
    await page.keyboard.press('/')
    assert(await page.getByLabel('Search findings').evaluate((el) => document.activeElement === el))
    assert(await page.locator('.position').isVisible())
    await page.keyboard.press('Escape')
    const guide = page.getByRole('button', { name: 'Module key', exact: true })
    const key = page.locator('.moduleKey')
    await guide.click()
    assert(
      (await key.isVisible()) &&
        (await key.evaluate((e) => {
          const r = e.getBoundingClientRect()
          return (
            r.top >= 0 &&
            r.bottom <= innerHeight &&
            e.scrollWidth <= e.clientWidth + 1 &&
            (e.scrollHeight <= e.clientHeight || getComputedStyle(e).overflowY === 'auto')
          )
        })),
    )
    const legend = await key.locator('li').allTextContents()
    // A station marks a level. Its module hulls follow in families,
    // including the corrections visible only on the Errata page.
    assert(
      await key.locator('.moduleLegend h4').evaluateAll((headings) => {
        const stops = [...document.querySelectorAll('.landing header')]
        return (
          headings.length === stops.length &&
          headings.every(
            (h, i) =>
              h.textContent.trim() === stops[i].querySelector('h2').textContent &&
              h.querySelector('svg').innerHTML === stops[i].querySelector('.levelStation').innerHTML,
          )
        )
      }),
    )
    const [floors, statuses] = await legendGroups(page)
    await key.getByRole('button', { name: 'Close module key' }).click()
    assert(await key.isHidden())
    await root.evaluate((e) => (e.scrollTop = e.scrollHeight))
    await page.locator('.begin').waitFor()
    await atBase()
    // Render each actual module at its displayed size, including its
    // transforms, strokes and theme. Compare ink rather than path names.
    assert(
      await page.evaluate((statuses) => {
        const modules = [...document.querySelectorAll('.skyNode')]
        const canvas = document.createElement('canvas'),
          ctx = canvas.getContext('2d', { willReadFrequently: true })
        const width = (canvas.width = Math.round(modules[0].getBoundingClientRect().width))
        const height = (canvas.height = Math.round(modules[0].getBoundingClientRect().height))
        const bg = getComputedStyle(document.body).backgroundColor
        const grey = (c) => c === 'none' || c === bg || new Set(c.match(/[0-9]+/g)).size === 1
        const raster = (svg, attachment) => {
          ctx.fillStyle = bg
          ctx.fillRect(0, 0, width, height)
          const paper = ctx.getImageData(0, 0, 1, 1).data[0]
          for (const path of attachment ? [svg.querySelectorAll('.fitting')[1]] : svg.querySelectorAll('path')) {
            const s = getComputedStyle(path)
            if (!grey(s.stroke) || !grey(s.fill)) throw Error('Coloured module')
            const d = new Path2D(path.getAttribute('d'))
            ctx.save()
            ctx.translate(width / 2, height / 2)
            ctx.scale(width / svg.viewBox.baseVal.width, height / svg.viewBox.baseVal.height)
            if (attachment) ctx.translate(-29, 0)
            else for (const { matrix: m } of path.transform.baseVal) ctx.transform(m.a, m.b, m.c, m.d, m.e, m.f)
            if (s.fill !== 'none') {
              ctx.fillStyle = s.fill
              ctx.fill(d)
            }
            if (s.stroke !== 'none') {
              ctx.lineWidth = parseFloat(s.strokeWidth)
              ctx.lineCap = s.strokeLinecap
              ctx.lineJoin = s.strokeLinejoin
              ctx.strokeStyle = s.stroke
              ctx.stroke(d)
            }
            ctx.restore()
          }
          const pixels = ctx.getImageData(0, 0, width, height).data
          const mask = new Set()
          for (let i = 0; i < pixels.length; i += 4) if (Math.abs(pixels[i] - paper) > 90) mask.add(i)
          return mask
        }
        const distinguish = (masks, ratio) => {
          for (const [i, a] of masks.entries())
            for (const b of masks.slice(0, i)) {
              let difference = 0
              for (const pixel of a) if (!b.has(pixel)) difference++
              const union = difference + b.size
              const changed = 2 * union - a.size - b.size
              if (changed < 20 || changed < ratio * union) return false
            }
          return true
        }
        const fittings = new Map(modules.map((svg) => [svg.dataset.status, svg]))
        if (fittings.size !== statuses.length || !statuses.every((s) => fittings.has(s))) return false
        const signs = [...fittings.values()].map((svg) => raster(svg, true))
        return (
          distinguish(signs, 0.4) &&
          !distinguish([...signs, signs[0]], 0.4) &&
          distinguish(
            modules.map((svg) => raster(svg, false)),
            0.04,
          )
        )
      }, statuses),
    )
    // Rasterise the hulls alone. A different starting corner, direction
    // or string spelling of the very same contour cannot distinguish it.
    const kinds = new Set(inventory().map((row) => row.kind))
    const hulls = Array.from(kinds, (kind) => dock({ kind, status: statuses[0], novel: true }))
    assert(hulls.length)
    assert(
      await page.evaluate((hulls) => {
        const canvas = document.createElement('canvas')
        canvas.width = canvas.height = 72
        const ctx = canvas.getContext('2d'),
          root = document.createElement('div')
        ctx.scale(2, 2)
        ctx.translate(18, 18)
        const silhouettes = new Set()
        for (const svg of hulls) {
          root.innerHTML = svg
          ctx.clearRect(-18, -18, 36, 36)
          ctx.fill(new Path2D(root.querySelector('.hull').getAttribute('d')))
          const mask = ctx
            .getImageData(0, 0, 72, 72)
            .data.filter((_, i) => i % 4 === 3)
            .map((a) => a > 127)
            .join('')
          if (silhouettes.has(mask) || !mask.includes('1')) return false
          silhouettes.add(mask)
        }
        return true
      }, hulls),
    )
    assert(
      (await page.locator('.launchTitle h1').innerText()) ===
        (await page.locator('.findTabs [aria-current=page]').innerText()),
    )
    assert((await page.locator('.begin').innerText()).trim() && (await page.locator('.begin').isEnabled()))
    ordered(await page.locator('.findingStream header h2').allTextContents(), floors)
    lift = page.getByLabel('Jump to level')
    assert(Math.abs((await center()) - w / 2) < 2)
    const cabHeight = await checkLaunch('.cab')
    await page
      .locator('#frontier')
      .evaluate((e) => (e.scrollTop -= document.querySelector('.stations').offsetHeight * 0.19))
    await page.waitForFunction(
      () =>
        getComputedStyle(document.querySelector('.launchTitle')).visibility !== 'hidden' &&
        getComputedStyle(document.querySelector('.launchTitle')).opacity < 1,
    )
    assert(await page.locator('.launchTitle').evaluate((e) => +getComputedStyle(e).opacity > 0))
    const pill = page.locator('.begin')
    await pill.hover()
    assert(
      await pill.evaluate((e) => {
        const style = getComputedStyle(e)
        return e.matches(':hover') && +style.opacity > 0 && style.color !== style.backgroundColor
      }),
    )
    assert(await page.locator('.findingStream .arrival').evaluate((e) => +getComputedStyle(e).opacity === 0))
    await page.locator('#frontier').evaluate((e) => (e.scrollTop = e.scrollHeight))
    await page.waitForFunction(() => +getComputedStyle(document.querySelector('.launchTitle')).opacity === 1)
    const start = await page.locator('.cab').boundingBox()
    sky = await page.locator('.stations').boundingBox()
    assert(start.y + start.height / 2 > sky.y + sky.height * 0.62)
    await page.emulateMedia({ reducedMotion: 'no-preference' })
    await travel(page.locator('.begin'))
    await page.clock.fastForward(3000)
    await leaveGantry(page)
    assert(await page.locator('.position').isVisible())
    assert(
      (await page.locator('#currentStop').textContent()) ===
        (await page.locator('.findingStream header h2').first().innerText()),
    )
    await page.locator('.position').click()
    await checkPicker(page)
    await page.keyboard.press('Escape')
    await page.waitForFunction(() => !document.querySelector('.stopWheel'))
    assert(await page.locator('#destinations').isHidden())
    assert((await page.locator('.cab').boundingBox()).width > start.width)
    assert((await center()) - sky.x < sky.width * 0.18)
    await checkPress(page)
    await checkStopWheel(page)
    await jump(floors.length - 1)
    const high = (await page.locator('.cab').boundingBox()).y
    // Jumping over a level no longer creates its animations. Visit
    // every sky before seeking all the paths in the same document.
    await page.emulateMedia({ reducedMotion: 'reduce' })
    for (let level = 0; level < floors.length; level++) {
      await jump(level)
      assert((await page.locator(`.scenery.present[data-sky="${level}"]:not([hidden])`).count()) === 1)
    }
    await page.emulateMedia({ reducedMotion: 'no-preference' })
    await scenery()
    await jump(0)
    const low = (await page.locator('.cab').boundingBox()).y
    assert(high + sky.height * 0.26 < low)
    let depth = 1
    const scenes = new Set()
    for (let i = 0; i < floors.length; i++) {
      await jump(i)
      const layer = page.locator('.scenery.present')
      assert((await layer.getAttribute('data-sky')) === String(i))
      const [far, near] = await painted(layer)
      assert(0 < far && far < near && near < depth, [w, i, far, near, depth])
      depth = far
      const scene = await layer.locator('use').first().getAttribute('href')
      assert(scene && !scenes.has(scene), [i, scene])
      scenes.add(scene)
      if (i === floors.length - 1) {
        assert(
          await page
            .locator('.starlight svg')
            .last()
            .evaluate((e) => +getComputedStyle(e).opacity === 0),
        )
        assert(
          await page
            .locator('.starlight svg')
            .first()
            .evaluate((e) => +getComputedStyle(e).opacity > 0.4),
        )
      }
      assert(await page.locator(`[data-stage="${i}"] header h2`).isVisible())
      const section = page.locator(`[data-stage="${i}"]`)
      await checkLevelTitle(section)
      const station = await section.locator('.landing header .levelStation').boundingBox()
      const symbol = await section.locator('article .skyNode').first().boundingBox()
      assert(station.width > 1.25 * symbol.width && station.height > symbol.height)
      assert(Math.abs(station.x + station.width / 2 - (await center())) < 2)
      assert(symbol.y < station.y && station.y >= sky.y - 1, [i, station, sky])
    }
    // The camera stays put as the last module meets the cabin.
    await jump(floors.length - 1)
    function docked() {
      return page.evaluate(() => {
        const cab = document.querySelector('.cab').getBoundingClientRect()
        const node = [...document.querySelectorAll('.skyNode')].at(-1).getBoundingClientRect()
        const cable = document.querySelector('.cable')
        const scene = document.querySelector('.launchScene')
        if (getComputedStyle(scene).opacity !== '1' || getComputedStyle(cable, '::after').opacity !== '1')
          throw Error('Cabin or lower shaft faded out')
        return [
          cab.width,
          cab.x,
          node.x + node.width / 2 - cab.x - cab.width / 2,
          node.top - cab.bottom,
          node.bottom - document.querySelector('.stations').getBoundingClientRect().bottom,
          +getComputedStyle(cable, '::before').opacity,
        ]
      })
    }

    await root.evaluate((e) => (e.scrollTop = document.querySelector('.stations').offsetHeight))
    const close = await docked()
    assert(close.at(-1) > 0.99)
    await root.evaluate((e) => (e.scrollTop /= 2))
    await page.waitForFunction(() => +getComputedStyle(document.querySelector('.cable'), '::before').opacity < 1)
    const mid = await docked()
    assert(0 < mid.at(-1) && mid.at(-1) < 1 && Math.abs(mid[0] - close[0]) < 1 && Math.abs(mid[1] - close[1]) < 1, mid)
    await toStars()
    const [width, x, dx, dy, overflow, upper] = await docked()
    assert(upper === 0 && Math.abs(width - close[0]) < 1 && Math.abs(x - close[1]) < 1)
    assert(Math.abs(dx) < 2 && Math.abs(dy) < 2 && overflow <= 0, [dx, dy, overflow])
    // On tap the actual stars disperse before the title resolves.
    const question = page.locator('.starQuestion')
    const { findings } = publication()
    const notes = findings.notes
    const names = notes.filter((note) => note.basis === 'Question').map((note) => note.headline)
    function bright() {
      return question.locator('canvas').evaluate((c) => {
        const a = c.getContext('2d').getImageData(0, 0, c.width, c.height).data
        let n = 0
        for (let i = 3; i < a.length; i += 4) if (a[i] > 150) n++
        return n
      })
    }

    const title = question.locator('.questionTitle')
    const path = question.locator('.questionPath')
    async function progress(i, moving = false) {
      // The single bright marker rests on the current point. When the
      // words have dispersed, it must be between the two inscriptions.
      assert(
        await path.evaluate(
          (path, [index, count, moving]) => {
            const points = path.querySelectorAll('circle')
            const stars = path.querySelectorAll('.questionStar')
            if (points.length !== count || stars.length !== 1) return false
            const star = stars[0].getBoundingClientRect()
            if (!star.width || !star.height || +getComputedStyle(stars[0]).opacity === 0) return false
            const centre = (e) => {
              const r = e.getBoundingClientRect()
              return [r.x + r.width / 2, r.y + r.height / 2]
            }
            const [x, y] = centre(stars[0]),
              [a, b] = centre(points[index])
            if (!moving) return Math.hypot(x - a, y - b) < 1
            const [c, d] = centre(points[index + 1]),
              t = (x - a) / (c - a)
            return t > 0 && t < 1 && Math.abs(y - (b + t * (d - b))) < 1
          },
          [i, names.length, moving],
        ),
        [w, i, moving, 'question marker off its path'],
      )
    }

    async function inscription(i) {
      assert((await bright()) > 100)
      await progress(i)
      const text = await title.textContent()
      async function announced() {
        const label = await question.getAttribute('aria-label')
        assert(text && label && label.startsWith(text))
        const progress = label.slice(text.length)
        assert.deepEqual((progress.match(/\d+/g) ?? []).map(Number), [i + 1, names.length])
        assert(/\bnext\b/i.test(progress), progress)
      }

      await announced()
      if (!i) {
        const previous = await question.getAttribute('aria-label')
        try {
          await question.evaluate((q, title) => q.setAttribute('aria-label', title), text)
          await reject(announced)
        } finally {
          await question.evaluate((q, label) => q.setAttribute('aria-label', label), previous)
        }
      }
      return text
    }

    await page.emulateMedia({ reducedMotion: 'no-preference' })
    assert(await path.evaluate((p) => !p.getAnimations({ subtree: true }).length), 'constellation animating while idle')
    const seen = [await inscription(0)]
    await page.clock.pauseAt(await page.evaluate(() => Date.now() + 2000))
    try {
      await question.click()
      await page.clock.fastForward(525)
      assert((await bright()) < 100)
      await progress(0, true)
      await page.clock.fastForward(600)
      seen.push(await inscription(1))
    } finally {
      await page.clock.resume()
      await page.emulateMedia({ reducedMotion: 'reduce' })
    }
    // With reduced motion, keyboard activation switches instantly.
    // Check every remaining inscription and the wrap. An extra title
    // appended by the view cannot hide after the catalogue's last one.
    for (let i = 2; i < names.length; i++) {
      await question.press('Enter')
      seen.push(await inscription(i))
    }
    assert.deepEqual(seen.toSorted(), names.toSorted())
    await question.press('Enter')
    assert((await inscription(0)) === seen[0])
    await jump(0)
    const nearby = page.locator('[data-stage="0"] [data-anchor]').first()
    await directLink(nearby, async () => {
      await nearby.click()
    })
    assert(await page.locator('.stations').evaluate((e) => e.scrollLeft === 0))
    assert(
      Math.abs(
        (await page.locator('.skyNode').first().boundingBox()).x +
          (await page.locator('.skyNode').first().boundingBox()).width / 2 -
          (await center()),
      ) < 2,
    )
    await page.locator('#frontier').evaluate((e) => (e.scrollTop -= e.scrollHeight * 0.04))
    await page.waitForFunction((before) => document.querySelector('.cab').getBoundingClientRect().y < before, low)
    await checkFilterColour(page, false)
    for (const level of statuses) {
      await page.getByLabel('Status', { exact: true }).selectOption({ label: level })
      await checkFilterColour(page, true)
      const labels = await page.locator('.findingMeta span').allTextContents()
      assert.deepEqual(new Set(labels), new Set([level]))
      assert(!(await page.locator(`[data-dock]:not([data-status="${level}"])`).count()))
    }
    await page.getByLabel('Status', { exact: true }).selectOption({ label: 'Proved' })
    await guide.click()
    assert(await key.isVisible())
    assert.deepEqual(await key.locator('li').allTextContents(), legend)
    await page.keyboard.press('Escape')
    assert(await key.isHidden())
    const hit = proofSearch()
    await page.getByLabel('Search findings').fill(hit.term)
    assert((await page.locator('.findTotal').textContent()) === '1 finding')
    const proof = page.locator(`[data-finding="${hit.owner}"]`)
    const child = proof.locator(`[data-child="${hit.child}"]`)
    assert(
      (await child.evaluate((e) => e.open)) && (await child.locator('li').first().textContent()).includes(hit.term),
    )
    await layout()
    await proof.locator('.findingMeta a').click()
    await page.locator('.findHead > a:not(.frontierReading)').waitFor()
    assert(
      page.url().includes('#frontier=mondrian&finding=') && (await page.locator('article[data-finding]').count()) === 1,
    )
    assert((await page.locator('.findHead > a:not(.frontierReading)').getAttribute('href')) === '#frontier=mondrian')
    await page.keyboard.press('/')
    assert(await page.getByLabel('Search findings').evaluate((e) => e === document.activeElement))
    await page.locator('.findTabs [href="#frontier=errata"]').click()
    const example = page
      .locator('#frontier article')
      .filter({ has: page.locator('pre') })
      .first()
    assert(await example.locator('blockquote').textContent())
    const sources = await example.locator('.findingSource').all()
    assert(sources.length)
    for (const source of sources) assert((await source.getAttribute('href')).startsWith('https:'))
    await layout()
    await page.locator('.findTabs [href="#frontier=bifrost"]').click()
    await page.locator('.findTabs [href="#frontier=bifrost"][aria-current]').waitFor()
    await atBase()
    lift = page.getByLabel('Jump to milestone')
    const milestones = journey.milestones.map((m) => m.title)
    assert.match(await page.locator('.launchTitle p').innerText(), /^\d+ milestones, \d+ findings, \d+ novel findings$/)
    assert(Math.abs((await center()) - w / 2) < 2 && (await page.locator('.vehicle').boundingBox()).width >= 90)
    for (const selector of ['.launchTitle', '.begin', '.ship']) {
      const box = await page.locator(selector).boundingBox()
      assert(Math.abs(box.x + box.width / 2 - w / 2) < 2, [selector, box])
    }
    const shipHeight = await checkLaunch('.ship')
    assert(Math.abs(cabHeight - shipHeight) < 2, [cabHeight, shipHeight])
    const launch = await page.locator('.ship').boundingBox()
    assert(launch.y > sky.y + sky.height * 0.5)
    // The ship rests on the first planet's pad across aspect ratios.
    assert(
      await page.locator('.planet').evaluate((planet) => {
        const box = (selector) => document.querySelector(selector).getBoundingClientRect()
        // Match geometry without the stroke. Firefox includes stroke
        // widths in SVG client rectangles.
        const edges = (selector) => {
          const e = document.querySelector(selector),
            b = e.getBBox(),
            m = e.getScreenCTM()
          const a = new DOMPoint(b.x, b.y).matrixTransform(m)
          const z = new DOMPoint(b.x + b.width, b.y + b.height).matrixTransform(m)
          return { left: a.x, top: a.y, right: z.x, bottom: z.y }
        }
        const pad = edges('.pad'),
          fins = edges('.ship .fins')
        return (
          planet.dataset.planet === document.querySelector('[data-star="0"]').dataset.planet &&
          +getComputedStyle(planet).opacity === 1 &&
          box('.planet > circle:last-of-type').width > innerWidth &&
          pad.left < fins.left &&
          pad.right > fins.right &&
          Math.abs(pad.top - fins.bottom) < 2 &&
          pad.bottom < box('.begin').top &&
          +getComputedStyle(document.querySelector('.exhaust')).opacity === 0
        )
      }),
    )
    assert((await page.locator('.begin').innerText()).trim() && (await page.locator('.begin').isEnabled()))
    assert((await page.locator('[data-milestone]').count()) > 1)
    assert((await page.locator('[data-star]').count()) === (await page.locator('[data-milestone]').count()))
    assert((await page.locator('[data-milestone="foundry"] .introduced').innerText()).includes('Functor'))
    assert(
      await page.evaluate((milestones) => {
        return milestones.every(({ date }, i) => {
          const header = document.querySelector('[data-stage="' + i + '"] h2 time')
          const buttons = document.querySelectorAll('button[data-stop="' + i + '"]:is(.nextStop,#destinations button)')
          return (
            !!header === !!date &&
            buttons.length === (i ? 2 : 1) &&
            [...buttons].every((b) => {
              const time = b.querySelector('time')
              return date ? time?.dateTime === date && time.textContent === header.textContent : !time
            })
          )
        })
      }, journey.milestones),
    )
    // The flown prefix is the part of the static road behind the
    // horizontal clip at the ship. Find its end on the actual path.
    function flown() {
      return page.locator('.trail').evaluate((trail) => {
        const aperture = trail.parentElement
        if (!getComputedStyle(aperture).clipPath.includes('#travelled')) throw Error('Untravelled road exposed')
        const clip = document.querySelector('#travelled rect')
        const edge = new DOMMatrixReadOnly(getComputedStyle(clip).transform).f
        const world = trail.getScreenCTM()
        const cut = new DOMPoint(0, edge).matrixTransform(aperture.getScreenCTM()).matrixTransform(world.inverse()).y
        let low = 0,
          high = trail.getTotalLength()
        for (let i = 0; i < 28; i++) {
          const mid = (low + high) / 2
          if (trail.getPointAtLength(mid).y > cut) low = mid
          else high = mid
        }
        const tip = trail.getPointAtLength(low).matrixTransform(world)
        const craft = new DOMPoint().matrixTransform(document.querySelector('.wanderer .ship').getScreenCTM())
        if (Math.hypot(tip.x - craft.x, tip.y - craft.y) >= 1) throw Error('Ship left trail')
        return low
      })
    }

    assert((await flown()) < 0.001)
    assert(
      await page.locator('.starMap').evaluate((svg) => {
        return (
          getComputedStyle(svg.querySelector('.beacon text')).display === 'none' &&
          svg.querySelectorAll('.world').length === svg.querySelectorAll('[data-star]').length &&
          svg.querySelector('[data-star="0"][aria-current=step]') !== null
        )
      }),
    )
    await checkPlanetAxes(page)
    async function shipAtTip() {
      await flown()
      assert(
        await page.locator('.mapFrame').evaluate((svg) => {
          const ship = svg.querySelector('.wanderer .ship')
          return (
            ship.querySelector('circle').getBoundingClientRect().width > 1 &&
            ship.querySelector('.exhaust').getBoundingClientRect().height > 2 &&
            ship.getBoundingClientRect().height > 14 &&
            !svg.querySelector('.needle')
          )
        }),
      )
    }

    await shipAtTip()
    await root.evaluate(
      (e) => (e.scrollTop = e.scrollHeight - e.clientHeight - document.querySelector('.stations').offsetHeight / 2),
    )
    await page.waitForFunction(() => +getComputedStyle(document.querySelector('.launchTitle')).opacity === 0)
    // The second half of the camera move used to overlap lift-off.
    // Compare the actual SVG contacts at full magnification.
    assert(
      await page.evaluate(() => {
        const pad = document.querySelector('.pad'),
          fins = document.querySelector('.fins')
        const edge = (el, y) => new DOMPoint(0, y).matrixTransform(el.getScreenCTM())
        const a = edge(pad, pad.getBBox().y),
          b = edge(fins, fins.getBBox().y + fins.getBBox().height)
        return (
          Math.hypot(a.x - b.x, a.y - b.y) < 2 &&
          +getComputedStyle(pad.closest('.planet')).opacity > 0.99 &&
          +getComputedStyle(document.querySelector('.exhaust')).opacity < 0.01
        )
      }),
    )
    await shipAtTip()
    assert(sky.width * 0.18 < (await center()) - sky.x && (await center()) - sky.x < sky.width * 0.45)
    async function waypointOpacity(expected) {
      // Starlight replaces the planets only during pullback. Follow
      // the actual worlds, including opacity inherited from the map.
      assert(
        await page.locator('.waypoints').evaluate((group, expected) => {
          const marks = [...group.querySelectorAll('.world :is(circle,ellipse,path,polygon)')]
          const { alpha, change } = journeyProbe()
          const shown = () =>
            marks.length > 0 &&
            marks.every((el) => {
              const s = getComputedStyle(el)
              return alpha(el) * s.fillOpacity === expected && alpha(el) * s.strokeOpacity === expected
            })
          return shown() && !change(marks[0], 'fill-opacity', 1 - expected, shown)
        }, expected),
      )
    }

    await waypointOpacity(0)
    // Manual departure unlocks the same picker. Scrolling back to the
    // pad must dismiss its menu and take the picker out of tab order.
    await root.evaluate((e) => (e.scrollTop -= document.querySelector('.stations').offsetHeight * 0.4))
    await page.locator('.position').click()
    await checkPicker(page)
    await root.evaluate((e) => (e.scrollTop = e.scrollHeight))
    await page.waitForFunction(() => +getComputedStyle(document.querySelector('.launchTitle')).opacity === 1)
    await atBase()
    await page.emulateMedia({ reducedMotion: 'no-preference' })
    await travel(page.locator('.begin'))
    assert(await page.locator('.position').isVisible())
    assert((await page.locator('#currentStop').textContent()) === milestones[0])
    await checkPress(page)
    await checkStopWheel(page)
    await shipAtTip()
    await waypointOpacity(1)
    assert(await page.locator('.planet').isHidden())
    assert(await page.locator('.exhaust').evaluate((e) => +getComputedStyle(e).opacity === 1))
    const flying = await page.locator('.ship').boundingBox()
    // Reveal the opacity profile of the actual rail map on a solid
    // field, independent of which planets happen to cross its edges.
    const probe = await page.addStyleTag({
      content: `
          .starMap {background:red}
          .starMap .voyage,.pilot,.stops {visibility:hidden}
        `,
    })
    try {
      const rect = await page.locator('.starMap').boundingBox()
      const image = decode(await page.screenshot({ clip: rect }))
      function ink(row) {
        const [r, g] = image.getpixel([Math.floor(image.width / 2), Math.trunc(image.height * row)])
        return r - g
      }

      for (const rows of [
        [0.01, 0.04, 0.15],
        [0.99, 0.96, 0.85],
      ]) {
        const [edge, mid, inside] = rows.map(ink)
        assert(edge + 40 < mid && mid < inside - 40 && inside > 245, [w, rows, edge, mid, inside])
      }
    } finally {
      await probe.evaluate((style) => style.remove())
    }
    assert((await center()) - sky.x < sky.width * 0.18)
    assert(flying.y < launch.y && flying.width < launch.width)
    const before = await page.locator('.wanderer').evaluate((e) => e.style.transform)
    // Scroll within a stage, away from both boundaries. Retrace the same
    // curve on the way back. Moving only at the next header would stall.
    const y = await root.evaluate((e) => e.scrollTop)
    const extent = (await page.locator('[data-stage="0"]').boundingBox()).height
    let previous = before
    const arcs = []
    for (const fraction of [0.3, 0.5, 0.7, 0.5, 0.3, 0]) {
      await root.evaluate((e, y) => (e.scrollTop = y), y - extent * fraction)
      await page.waitForFunction((x) => document.querySelector('.wanderer').style.transform !== x, previous)
      previous = await page.locator('.wanderer').evaluate((e) => e.style.transform)
      arcs.push(await flown())
      await shipAtTip()
    }
    assert(
      arcs[0] < arcs[1] && arcs[1] < arcs[2] && arcs[3] === arcs[1] && arcs[4] === arcs[0] && arcs.at(-1) < arcs[0],
    )
    assert(previous === before)
    // A disclosure can change a stage's height without a scroll event.
    // The map must advance and return at the same viewport offset.
    await root.evaluate((e) => {
      const stage = e.querySelector('[data-stage="0"]')
      const d = document.createElement('details')
      d.id = 'test-disclosure'
      d.innerHTML = '<summary>Details</summary><div style="height:100vh"></div>'
      d.open = true
      stage.append(d)
    })
    await page.waitForFunction((x) => document.querySelector('.wanderer').style.transform !== x, before)
    assert((await root.evaluate((e) => e.scrollTop)) === y)
    await page.locator('#test-disclosure').evaluate((el) => el.remove())
    await page.waitForFunction((x) => document.querySelector('.wanderer').style.transform === x, before)
    const onward = page.locator('[data-stage="0"] .nextStop')
    await directLink(onward, async () => {
      await travel(onward)
    })
    assert((await page.locator('.wanderer').evaluate((e) => e.style.transform)) !== before)
    assert((await page.locator('#currentStop').textContent()) === milestones[1])
    await jump(2)
    await shipAtTip()
    assert((await page.locator('#currentStop').textContent()) === milestones[2])
    assert(await page.locator('[data-star="2"][aria-current=step]').count())
    assert(
      await page
        .locator('.starlight svg')
        .last()
        .evaluate((e) => +getComputedStyle(e).opacity === 0),
    )
    assert(
      await page.locator('.starMap .trail').evaluate((p) => {
        const points = p
          .getAttribute('d')
          .split(' C')
          .map((c) => c.split(' ').at(-1).replace(/^[ML]/, '').split(',').map(Number))
        const edge = p.parentElement.getScreenCTM().f
        const m = p.getScreenCTM()
        const visible = points.filter(([x, y]) => new DOMPoint(x, y).matrixTransform(m).y >= edge - 0.01)
        return (
          visible.length === 4 &&
          points.length === document.querySelectorAll('[data-star]').length + 1 &&
          points.every(([x, y], i) => !i || (y < points[i - 1][1] && x !== points[i - 1][0]))
        )
      }),
    )
    await jump((await page.locator('[data-stage]').count()) - 1)
    // Two controlled draws keep the fresh-sky check deterministic.
    await page.evaluate(() => {
      window.originalRandom = Math.random
      Math.random = () => 0.25
    })
    // Keep references to the actual trail and planets across the pullback.
    const voyage = await page.locator('.starMap').evaluateHandle((svg) => {
      const trail = svg.querySelector('.trail')
      return {
        trail,
        path: trail.getAttribute('d'),
        scale: Math.hypot(trail.getScreenCTM().a, trail.getScreenCTM().b),
        planets: [...svg.querySelectorAll('[data-star]')],
      }
    })
    await toStars()
    assert(
      await page.locator('.starMap').evaluate((svg, { trail, path, scale, planets }) => {
        const box = svg.closest('.stations').getBoundingClientRect()
        const { top } = document.querySelector('.position').getBoundingClientRect()
        function visible(el) {
          let b = el.getBoundingClientRect()
          if (el === trail) {
            // A rotated bounding rectangle includes empty corners far
            // outside the actual stroke. Bound every cubic by all four
            // of its control points in screen space instead.
            const m = el.getScreenCTM()
            const points = el
              .getAttribute('d')
              .slice(1)
              .replaceAll('C', '')
              .split(' ')
              .map((p) => {
                const [x, y] = p.split(',').map(Number)
                return new DOMPoint(x, y).matrixTransform(m)
              })
            const xs = points.map((p) => p.x),
              ys = points.map((p) => p.y)
            const left = Math.min(...xs),
              right = Math.max(...xs),
              bottom = Math.max(...ys),
              top = Math.min(...ys)
            b = { left, right, top, bottom, width: right - left, height: bottom - top }
          }
          if (
            b.width < 1 ||
            b.height < 1 ||
            b.left < box.left ||
            b.right > box.right ||
            b.bottom > top ||
            b.top < box.top
          )
            return false
          for (; el; el = el.parentElement) {
            const s = getComputedStyle(el)
            if (!+s.opacity || s.visibility !== 'visible' || s.display === 'none') return false
          }
          return true
        }
        const bridge = svg.querySelector('.bridge'),
          glint = svg.querySelector('.sparkle')
        const caption = svg.querySelector('.beacon text')
        const tip = bridge.getPointAtLength(bridge.getTotalLength()).matrixTransform(bridge.getScreenCTM())
        const light = new DOMPoint().matrixTransform(glint.getScreenCTM())
        const stroke = getComputedStyle(bridge)
        // Each waypoint of the actual flown path must land on the
        // corresponding star when the course opens into the sky.
        const legs = trail.getAttribute('d').split(' C').slice(1)
        const linked = planets.every((planet, i) => {
          const [x, y] = legs[i].split(' ').at(-1).split(',').map(Number)
          const end = new DOMPoint(x, y).matrixTransform(trail.getScreenCTM())
          const star = new DOMPoint().matrixTransform(planet.getScreenCTM())
          return Math.hypot(star.x - end.x, star.y - end.y) < 1
        })
        return (
          linked &&
          getComputedStyle(trail.parentElement).clipPath === 'none' &&
          svg.querySelector('.trail') === trail &&
          legs.length === planets.length &&
          path.split(' C').length === planets.length + 1 &&
          visible(trail) &&
          Math.hypot(trail.getScreenCTM().a, trail.getScreenCTM().b) < scale &&
          planets.every((el) => svg.contains(el) && visible(el.querySelector('.starlit'))) &&
          visible(bridge) &&
          +stroke.opacity < 1 &&
          stroke.strokeDasharray !== 'none' &&
          visible(glint) &&
          Math.hypot(light.x - tip.x, light.y - tip.y) < 2 &&
          (matchMedia('(prefers-reduced-motion:reduce)').matches || glint.getAnimations().length > 0) &&
          visible(caption) &&
          caption.textContent.trim() &&
          caption.getBoundingClientRect().right < light.x
        )
      }, voyage),
    )
    function places() {
      return page.locator('.starMap [data-star]').evaluateAll((stars) => stars.map((e) => e.getAttribute('transform')))
    }

    const firstSky = await places()
    await page.evaluate(() => {
      Math.random = () => 0.75
    })
    await root.evaluate((e) => (e.scrollTop = document.querySelector('.stations').offsetHeight / 4))
    await page.waitForFunction(() => +getComputedStyle(document.querySelector('.beyond')).opacity < 0.9)
    await root.evaluate((e) => (e.scrollTop = 0))
    await page.waitForFunction(() => +getComputedStyle(document.querySelector('.beyond')).opacity === 1)
    assert.deepEqual(await places(), firstSky)
    // Rolling the same chart back restores the flight curve exactly.
    await page.emulateMedia({ reducedMotion: 'reduce' })
    await jump((await page.locator('[data-stage]').count()) - 1)
    assert(
      await page
        .locator('.starMap')
        .evaluate(
          (svg, { trail, path, planets }) =>
            svg.querySelector('.trail') === trail &&
            trail.getAttribute('d') === path &&
            planets.every((el) => svg.contains(el)),
          voyage,
        ),
    )
    await voyage.dispose()
    await toStars()
    await page.evaluate(() => {
      Math.random = window.originalRandom
    })
    const secondSky = await places()
    assert.equal(firstSky.length, secondSky.length)
    assert(firstSky.every((a, i) => a !== secondSky[i]))
    // Open from the control, then check every displayed summary and
    // revision against its own gain, including subsequent disclosures.
    const later = page.locator('.laterWork').first()
    await jump(Math.trunc(await later.evaluate((d) => d.closest('[data-stage]').dataset.stage)))
    await later.locator('summary').click()
    assert(
      await later.evaluate((first, milestones) => {
        if (!first.open) return false
        const panels = [...document.querySelectorAll('.laterWork')]
        for (const panel of panels) panel.open = true
        try {
          const check = () =>
            milestones.every(({ id, revision, extensions = [] }, i) => {
              const header = document.querySelector('[data-stage="' + i + '"] [data-milestone]')
              const link = (r) => 'https://github.com/bumbleblym/functorium/commit/' + r
              const original = header.querySelector(':scope > .findingSource')
              if (header.dataset.milestone !== id || original?.href !== (revision && link(revision))) return false
              const items = header.querySelectorAll('.laterWork > div')
              return (
                items.length === extensions.length &&
                extensions.every(({ revision, summary }, j) => {
                  const row = items[j],
                    a = row.querySelector('a')
                  return (
                    row.querySelector('p')?.textContent === summary &&
                    a?.href === link(revision) &&
                    a.getBoundingClientRect().width > 0 &&
                    row.scrollWidth <= row.clientWidth + 1
                  )
                })
              )
            })
          if (!check()) return false
          const links = panels.flatMap((p) => [...p.querySelectorAll('a')])
          const last = links.at(-1),
            original = last.href
          try {
            last.href = '#missing'
            return !check()
          } finally {
            last.href = original
          }
        } finally {
          for (const panel of panels) panel.open = panel === first
        }
      }, findings.journey.milestones),
      'Missing, clipped or misdirected Bifrost revision',
    )
    await later.locator('summary').click()
    await page.emulateMedia({ reducedMotion: 'no-preference' })
    await jump(0)
    await page.emulateMedia({ reducedMotion: 'reduce' })
    await page.locator('.findingPlace').first().click()
    await page.locator('#explore').waitFor()
    assert(page.url().includes('#orion=') && page.url().includes('selected='))
  } finally {
    await page.close()
  }
}
