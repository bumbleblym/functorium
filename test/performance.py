"""Loopback performance contract on the built site. Run outside the worker pool."""
from math import ceil, isfinite


def enforce(label, samples, limit, fraction=.90):
    assert samples and all(isfinite(t) and t > 0 for t in samples), (label, samples)
    value = sorted(samples)[ceil(fraction * len(samples))-1]
    if value > limit:
        raise AssertionError(f"{label} {value:.1f} ms exceeds {limit} ms. Samples {samples}")
    return round(value, 1)


def check_budget(browser, url):
    # A single scheduling hitch must not hide a sustained regression.
    for samples, limit in [([1501], 1500), ([16]*8+[36]*2, 35), ([60]*10, 50)]:
        try:
            enforce('negative control', samples, limit)
        except AssertionError:
            continue
        raise AssertionError("Accepted an over-budget trace")

    errors = []
    for name, path, ready in [('Atlas', '#atlas', '#vertices .chosen'),
                               ('Compare', '#compare=1', '#compare .cSection'),
                               ('Orion', '#orion=functor', '#nodes .node')]:
        page = browser.new_page(viewport=dict(width=1280, height=800))
        page.on('pageerror', lambda e: errors.append(str(e)))
        page.add_init_script("""window.painted=new Promise(done=>addEventListener('load',()=>
          requestAnimationFrame(()=>requestAnimationFrame(()=>done(performance.now())))))""")
        page.goto(url + path)
        load = page.evaluate('window.painted')
        assert page.locator(ready).first.is_visible(), name
        print(name, 'navigation through paint', enforce(name, [load], 1500), 'ms', flush=True)
        if name != 'Orion':
            page.close()

    page.click('#layerPicker [data-layer=proposed]')
    page.click('#in')
    page.evaluate("window.kept = document.querySelector('#details h1')")
    page.mouse.move(350, 375)
    page.mouse.down()
    # Keep input and clocks in the page. Wall intervals between rAF callbacks
    # include the browser's style, layout and paint scheduling after each event.
    frames = """async pan=>{
      const frame=()=>new Promise(r=>requestAnimationFrame(()=>r(performance.now())))
      const canvas=document.querySelector('#canvas'), plane=document.querySelector('#plane')
      const positions=new Set(), times=[], work=[], viewNames=new Set()
      const views=['#toCompare','#toOperations','#toOrion']
      let start=await frame()
      for(let i=0;i<48;i++){
        if(pan){
          canvas.dispatchEvent(new PointerEvent('pointermove',{pointerId:1,buttons:1,
            clientX:350+Math.sin(i/8)*100,clientY:375+Math.sin(i/5)*100}))
          positions.add(plane.style.transform)
        } else {
          const view=document.querySelector(views[i%views.length])
          view.click()
          if(view.getAttribute('aria-current')!=='true')throw Error('Inactive view '+view.id)
          viewNames.add(view.id)
        }
        work.push(performance.now()-start)
        const end=await frame()
        times.push(end-start)
        start=end
      }
      if(pan ? positions.size<40 : viewNames.size!==3) throw Error('No camera or view changes')
      return [times,work]
    }"""
    for label, pan, limit in [('pan', True, 35), ('switch', False, 50)]:
        times, work = page.evaluate(frames, pan)
        if pan:
            page.mouse.up()
        print(label, 'frame p90', enforce(label, times, limit), 'ms, handler p90',
              round(sorted(work)[43], 1), 'ms', flush=True)
    assert page.evaluate("window.kept === document.querySelector('#details h1')"), "Unchanged inspector was rebuilt"
    assert not errors, errors
    page.close()


if __name__ == '__main__':
    from render import site, sync_playwright
    with site() as origin, sync_playwright() as pw, pw.chromium.launch() as engine:
        check_budget(engine, origin)
