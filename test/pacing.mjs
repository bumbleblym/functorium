// Optional, live CPU-throttled projection and rotation sample.
import { launch, withSite } from './driver.mjs'

async function sample(page, session, action) {
  async function metrics() {
    return Object.fromEntries((await session.send('Performance.getMetrics')).metrics.map(v => [v.name,v.value]))
  }
  const before = await metrics()
  const intervals = await page.evaluate(action => new Promise(resolve => {
      const drawing = document.querySelector('#drawing')
      const times = []
      let n = 0, last
      function tick(t) {
        if (last) times.push(t - last)
        last = t
        if (action === 'orbit' && n < 48)
          drawing.dispatchEvent(new KeyboardEvent('keydown', {key:'ArrowRight'}))
        else if (!n)
          document.querySelector('#selectors [data-axis="' + action + '"][aria-pressed=false]').click()
        else if (!drawing.classList.contains('moving')) return resolve(times)
        if (++n > 300) throw Error('motion did not settle')
        requestAnimationFrame(tick)
      }
      requestAnimationFrame(tick)
    }), action)
  const after = await metrics()
  const diff = key => after[key]-before[key]
  intervals.sort((a,b) => a-b)
  const n = intervals.length
  console.log({action, frames:n, median:intervals[Math.floor(n/2)], p95:intervals[Math.floor(n*.95)],
    over25ms:intervals.filter(x => x>25).length, layouts:diff('LayoutCount'), style:diff('RecalcStyleCount'),
    scriptMsPerFrame:diff('ScriptDuration')*1000/n})
}

await withSite(async url => {
  const browser = await launch('chromium')
  try {
    for (const [rate,width,height] of [[1,1366,850],[4,390,844]]) {
      const page = await browser.newPage({ viewport:{width,height}, isMobile:rate>1, hasTouch:rate>1,
        reducedMotion:'no-preference' })
      const session = await page.context().newCDPSession(page)
      await session.send('Performance.enable')
      await session.send('Emulation.setCPUThrottlingRate', {rate})
      for (const [mode,action] of [['cube',0],['cube',3],['nested',3],['nested','orbit']]) {
        await page.goto(url)
        await page.locator('[data-projection='+mode+']').click()
        await page.locator('#drawing:not(.moving)').waitFor()
        await page.waitForTimeout(300)
        console.log(rate+'x',mode)
        await sample(page,session,action)
      }
      await page.close()
    }
  } finally {
    await browser.close()
  }
})
