"""Loopback performance contract on the built site. Run outside the worker pool."""
from math import ceil, isfinite


def enforce(label, samples, limit, fraction=.90):
    assert samples and all(isfinite(t) and t > 0 for t in samples), (label, samples)
    value = sorted(samples)[ceil(fraction * len(samples))-1]
    if value > limit:
        raise AssertionError(f"{label} {value:.1f} ms exceeds {limit} ms. Samples {samples}")
    return round(value, 1)


def check_journeys(browser, url):
    # Drive real departures and the longest jump. Record wall intervals
    # through paint scheduling, including the frames where scenery changes.
    for mode in ("mondrian", "bifrost"):
        page = browser.new_page(viewport=dict(width=1280, height=820), reduced_motion="no-preference")
        page.goto(url + '#frontier=' + mode)
        page.locator('.begin').wait_for()
        traces = page.evaluate("""async()=>{
          const find=s=>document.querySelector(s)
          const panel=find('.stations'), root=find('#frontier')
          const next=()=>new Promise(done=>requestAnimationFrame(()=>done(performance.now())))
          await next()
          await next()
          // Count only landing reads. A second pass after reflow is fine.
          const stages=[...root.querySelectorAll('[data-stage]')]
          let reads=0
          for(const stage of stages){
            const rect=stage.getBoundingClientRect.bind(stage)
            stage.getBoundingClientRect=()=>{reads++;return rect()}
          }
          async function sample(button){
            const positions=new Set(), times=[]
            const star=find('.present .meteor')
            let then=await next()
            reads=0
            if(button)button.click()
            do {
              const now=await next()
              times.push(now-then)
              then=now
              positions.add(button?root.scrollTop:star.getBoundingClientRect().x)
            } while(button?panel.classList.contains('moving'):times.length<48)
            if(positions.size<32)throw Error('No sustained motion')
            if(reads>stages.length*2)throw Error('Measured landings during travel: '+reads)
            return times
          }
          const launch=await sample(find('.begin'))
          find('.position').click()
          const travel=await sample(find('#destinations [data-stop="'+stages.at(-1).dataset.stage+'"]'))
          if(stages.at(-1).dataset.stage!==find('#destinations [aria-current=true]').dataset.stop)
            throw Error('Did not reach the last stop')
          if(!find('.scenery'))return {launch,travel}
          const layer=find('.present')
          if(!layer.querySelector('.meteor')||getComputedStyle(layer).maskImage!=='none')
            throw Error('Expected shooting stars without a full-screen mask')
          return {launch,travel,scenery:await sample(null)}
        }""")
        assert ("scenery" in traces) == (mode == "mondrian")
        for phase, samples in traces.items():
            print(mode, phase, 'frame p90', enforce(mode+' '+phase, samples, 35), 'ms', flush=True)
        page.close()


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
                               ('Gemini', '#gemini=1', '#gemini .cSection'),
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
      const views=['#toGemini','#toOperations','#toOrion']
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
    check_journeys(browser, url)


if __name__ == '__main__':
    from render import site, sync_playwright
    with site() as origin, sync_playwright() as pw, pw.chromium.launch() as engine:
        check_budget(engine, origin)
