"""Run with CHROMIUM=/path/to/chromium python -B test/pacing.py after building."""
from render import os, site, sync_playwright


def sample(page, session, action):
    def metrics():
        return {v["name"]: v["value"] for v in session.send("Performance.getMetrics")["metrics"]}

    before = metrics()
    intervals = page.evaluate("""action => new Promise(resolve => {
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
    })""", action)
    after = metrics()
    intervals.sort()
    n = len(intervals)
    print(f"{n:3} frames, median {intervals[n//2]:4.1f} ms, p95 {intervals[int(n*.95)]:5.1f} ms,"
          f" >25ms {sum(x>25 for x in intervals):2},"
          f" layouts {after['LayoutCount']-before['LayoutCount']:3.0f},"
          f" style {after['RecalcStyleCount']-before['RecalcStyleCount']:3.0f},"
          f" script {(after['ScriptDuration']-before['ScriptDuration'])*1000/n:4.1f} ms/frame", flush=True)


with site() as url, sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=os.getenv("CHROMIUM"), args=["--no-sandbox"])
    for rate, width, height in [(1, 1366, 850), (4, 390, 844)]:
        page = browser.new_page(viewport=dict(width=width, height=height), is_mobile=rate>1,
                                has_touch=rate>1, reduced_motion="no-preference")
        session = page.context.new_cdp_session(page)
        session.send("Performance.enable")
        session.send("Emulation.setCPUThrottlingRate", {"rate": rate})
        for mode, action in [('cube', 0), ('cube', 3), ('nested', 3), ('nested', 'orbit')]:
            page.goto(url)
            page.locator(f'[data-projection={mode}]').click()
            page.locator('#drawing:not(.moving)').wait_for()
            page.wait_for_timeout(300)
            print(f"{rate}x {mode} {action}", end=" ")
            sample(page, session, action)
        page.close()
    browser.close()
