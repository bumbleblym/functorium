"""Playwright regression checks against dist/. See TESTING.md."""
from argparse import ArgumentParser, SUPPRESS
from contextlib import contextmanager
from functools import cache, partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from inspect import signature
from io import BytesIO
from threading import Thread
from time import monotonic
from urllib.parse import unquote, urljoin
import json
import math
from pathlib import Path
import os
import re
import sys

from browser import performance, worker_barrier, run_all, run_batches, timed, viewport, worker_option
from browsers import BUDGETS, PLAYWRIGHT
from journey import JOURNEY, departure, departure_controls
from performance import one_screen, scheduled_launch

from PIL import Image, ImageChops
from press import check_press
from playwright.sync_api import sync_playwright


class Quiet(SimpleHTTPRequestHandler):
    # Reuse loopback connections across the module graph in this archive.
    protocol_version = "HTTP/1.1"
    disable_nagle_algorithm = True

    def log_message(self, *args):
        pass


class AuditedSite(Quiet):
    # Parser-inserted modules execute in document order. An init script
    # awaiting import() could finish after app.js had issued its first counts.
    audit = b'<script type="module">' + Path('test/counts.mjs').read_bytes() + b'</script>'

    def do_GET(self):
        path = Path(self.translate_path(self.path))
        if path.is_dir():
            path = path / "index.html"
        if path.suffix != ".html" or not path.is_file():
            return super().do_GET()
        html = path.read_bytes().replace(b"<head>", b"<head>" + self.audit, 1)
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(html)))
        self.end_headers()
        self.wfile.write(html)


@contextmanager
def site(handler=Quiet):
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(handler, directory="dist")) as server:
        Thread(target=server.serve_forever, args=(0.05,), daemon=True).start()
        try:
            yield f"http://127.0.0.1:{server.server_port}/"
        finally:
            server.shutdown()


def fresh_document(page, url):
    response = page.goto(url)
    assert response is not None and response.ok, url  # Reject fragment-only navigation.


def load_cube(page, url):
    fresh_document(page, url)
    page.locator("#vertices .chosen").wait_for()
    page.evaluate("document.fonts.ready")


def open_operations(page, case, size=(1440, 960), *, reduced=True):
    # A visible vertex can still have the previous layout's radius if a
    # resize is pending. Establish the baseline before the first paint.
    width, height = size
    page.set_viewport_size(dict(width=width, height=height))
    page.emulate_media(reduced_motion="reduce" if reduced else "no-preference")
    load_cube(page, urljoin(page.url, "?" + case))


def set_motion(page, *, reduced):
    # WebKit can return the new value for a fresh query before it updates
    # the live MediaQueryList used by the application. Observe an existing
    # query through the change before sending the next gesture.
    query = page.evaluate_handle("matchMedia('(prefers-reduced-motion: reduce)')")
    try:
        page.emulate_media(reduced_motion="reduce" if reduced else "no-preference")
        page.wait_for_function("([q, value]) => q.matches === value", arg=[query, reduced])
    finally:
        query.dispose()


def check_appearance(browser, url):
    page = browser.new_page(color_scheme="light", reduced_motion="reduce")
    page.add_init_script("""{
      const observer = new MutationObserver(() => {
        if (!document.querySelector('link[rel=stylesheet]')) return
        window.initialLight = document.documentElement.classList.contains('light')
        observer.disconnect()
      })
      observer.observe(document, {childList:true,subtree:true})
    }""")

    def check(light, override=None, initial=False):
        page.locator("#vertices .chosen").wait_for()
        page.wait_for_function("""light => document.documentElement.classList.contains('light') === light
          && document.querySelector('#space').classList.contains('bright') === light""", arg=light)
        if initial:
            assert page.evaluate("initialLight") == light
        assert page.evaluate("localStorage.getItem('functorium.theme')") == override

    def faces(percent):
        assert page.locator('#view-faceOpacity').input_value() == str(percent)
        result = page.locator('#skeleton polygon').evaluate_all("""els=>{
          const visible=els.map(e=>getComputedStyle(e)).filter(s=>s.display!=='none')
          return [visible.map(s=>+s.fillOpacity),new Set(visible.map(s=>s.fill)).size]
        }""")
        if percent:
            assert result == [[percent/100]*3,1],result
        else:
            assert all(value==0 for value in result[0]),result

    # Discover the large JSON module with the document. A generic fetch
    # preload can start a second transfer when the module graph reaches it.
    requests = []
    page.on("request", lambda request: requests.append(request.url))
    page.goto(url)
    check(True, initial=True)
    # Only the moving thumb casts a shadow. The generic pressed style
    # adds a second, stationary blur even on the initial projection.
    assert page.locator('#projectionPicker [aria-pressed=true]').evaluate("""button=>{
      const thumb=getComputedStyle(button.parentElement,'::before')
      const depth=getComputedStyle(button.parentElement,'::after')
      return getComputedStyle(button).boxShadow==='none' &&
        [thumb,depth].every(layer=>layer.content!=='none' && layer.backgroundColor!=='rgba(0, 0, 0, 0)')
    }"""), 'Expected one moving highlight and shadow on the projection picker'
    catalogue = urljoin(url, "views.json")
    assert page.locator('head link[rel=modulepreload][as=json][href="views.json"][fetchpriority=high]').count() == 1
    # Engines without JSON modulepreload must be able to discover the
    # data directly from the document, before parsing data.js.
    assert page.locator('head script[type=module]:not([src])').evaluate_all(
        """scripts=>scripts.some(s=>s.textContent.includes("'./views.json'"))"""
    ), 'Shared data only reachable through an external script'
    assert requests.count(catalogue) == 1, requests
    for path in ('catalogue.json','elevator.js','frontier.json'):
        assert urljoin(url,path) not in requests, ('eager data on Atlas',path)
    # Return to the atlas in the same turn as the first Frontier request.
    # Even a cached import resolves later and must respect the new route.
    assert page.evaluate("""async()=>{
      const {navigate}=await import('./app.js')
      const reading=document.querySelector('#frontier')
      const loading=navigate('#frontier=mondrian')
      if(!reading.matches('[aria-busy=true]'))throw Error('No cold Frontier request')
      navigate('#atlas')
      await loading
      return reading.hidden && !reading.matches('[aria-busy]') &&
        !reading.querySelector('.stations') && !document.querySelector('#operations').hidden
    }"""), 'A late Frontier response replaced the current route'
    opacity=page.locator('#view-faceOpacity')
    light=int(opacity.input_value())
    faces(light)
    page.emulate_media(color_scheme="dark")
    check(False)
    dark=int(opacity.input_value())
    faces(dark)
    assert 0<light<dark<100, (light,dark)
    reject(faces,light)
    page.locator("#theme").click()
    check(True, "light")
    page.reload()
    check(True, "light", True)
    page.emulate_media(color_scheme="light")
    page.emulate_media(color_scheme="dark")
    check(True, "light")
    page.locator("#theme").click()
    check(False)
    page.emulate_media(color_scheme="light")
    check(True)
    page.locator("#theme").click()
    page.reload()
    check(False, "dark", True)
    page.locator("#theme").click()
    check(True)
    # An unrelated value at this unscoped key must survive a reload.
    page.evaluate("localStorage.setItem('light','other')")
    page.reload()
    page.locator('#vertices .chosen').wait_for()
    assert page.evaluate("localStorage.getItem('light')") == 'other'
    page.evaluate("localStorage.setItem('light','false')")
    page.reload()
    check(True, initial=True)
    page.emulate_media(color_scheme="dark")
    check(False)
    assert page.evaluate("localStorage.getItem('light')") == 'false'
    page.evaluate("localStorage.setItem('light','true')")
    page.reload()
    check(False, initial=True)
    assert page.evaluate("localStorage.getItem('light')") == 'true'
    page.locator("#theme").click()
    check(True, "light")
    faces(light)
    page.locator('[data-axis="3"][data-value=Sum]').click()
    # The Sum tint must leave the active theme and adaptive fill intact.
    page.wait_for_selector("#space.bright")
    faces(light)
    page.locator("#theme").click()
    page.wait_for_selector("#space:not(.bright)")
    faces(dark)
    # Changing another setting must not pin the theme-dependent default.
    page.reload()
    page.locator("#vertices .chosen").wait_for()
    page.locator("#theme").click()
    faces(light)
    for percent in [0,1,50,99,100,dark]:
        page.locator('#view-faceOpacity').evaluate("""(e,v)=>{
          e.value=v; e.dispatchEvent(new Event('input',{bubbles:true}))
        }""",percent)
        faces(percent)
    page.reload()
    page.locator("#vertices .chosen").wait_for()
    faces(dark)
    page.locator("#viewRestore").evaluate("b=>b.click()")
    faces(light)
    page.locator("#theme").click()
    faces(dark)
    page.add_init_script("""Object.defineProperty(window,'localStorage',{
      get(){throw new DOMException('Blocked','SecurityError')}
    })""")
    page.reload()
    page.locator("#vertices .chosen").wait_for()
    assert not page.evaluate("initialLight")
    page.locator("#theme").click()
    page.wait_for_selector("html.light #space.bright")
    page.close()
    print("System appearance, overrides, migration, tint and blocked storage passed")


def check_typography(page):
    operation = page.locator("#study .signature").first
    heading = operation.locator(":scope > details > summary")
    heading.click()
    definitions = operation.locator("summary", has_text="Definitions and examples")
    definitions.click()
    code = "#study .signature details[open] details[open] pre"
    page.locator(code).first.scroll_into_view_if_needed()
    selectors = ["#vertices .chosen", "#gizmo button span:last-child",
                 ".tensors button[aria-pressed=true]>span", "#structureName",
                 "#meaning", code, "#equation", "#formulaArrow"]
    if page.context.browser.browser_type.name == "chromium":
        session = page.context.new_cdp_session(page)
        session.send("DOM.enable")
        session.send("CSS.enable")
        root = session.send("DOM.getDocument")["root"]["nodeId"]
        for selector in selectors:
            node = session.send("DOM.querySelector", {"nodeId": root, "selector": selector})
            fonts = session.send("CSS.getPlatformFontsForNode", node)["fonts"]
            print(selector, [(f["postScriptName"], f["glyphCount"]) for f in fonts])
            assert fonts, selector
        session.detach()
    result = page.evaluate("""selectors => {
      const $=s=>document.querySelector(s), box=e=>e.getBoundingClientRect()
      for (const [i,s] of selectors.entries()) {
        const style=getComputedStyle($(s))
        if ([1,2,4].includes(i)) {
          if (!style.fontFamily.startsWith('system-ui')) return [s,style.fontFamily]
        } else if (!style.fontFamily.includes('ui-monospace') || style.fontVariantLigatures!=='none')
          return [s,style.fontFamily,style.fontVariantLigatures]
      }
      const metrics = new Map([...document.querySelectorAll('.nameMetrics span,.compassMetrics span')]
          .map(e=>[e.textContent,box(e)]))
      for (const b of document.querySelectorAll('#vertices button:not([hidden]), #gizmo button span:last-child')) {
        const a=metrics.get(b.textContent), r=box(b)
        if (Math.abs(a.width-r.width)>.2 || Math.abs(a.height-r.height)>.2)
          return [b.textContent,a,r]
      }
      const arrow=box($('#formulaArrow')), eq=box($('#equation'))
      const cell=eq.width/21
      if (Math.abs(arrow.width-cell)>.2 || Math.abs(arrow.left-eq.left-10*cell)>.5)
        return ['arrow',arrow,eq]
      for(const s of ['.outer','.inner']){
        const r=box($('#formulaMotion '+s))
        if(Math.abs(r.width-9*cell)>.5 ||
           Math.abs(r.left-eq.left-(s==='.outer'?0:12*cell))>.5) return [s,eq,r]
      }
    }""", selectors)
    assert not result, result
    definitions.click()
    heading.click()
    print("Rendered labels, type families and formula cells passed")


def check_halos(browser, url):
    # Remove wires and glyph fill. The halo alone should reproduce the
    # translucent surface underneath it, even for the active inner cube.
    page = browser.new_page(viewport=dict(width=402,height=681), reduced_motion='reduce')
    page.goto(url)
    page.locator('#vertices .chosen').wait_for()
    page.add_style_tag(content="""
      #skeleton :is(.cubeEdge,circle) {visibility:hidden}
      #vertices button {color:transparent!important}
    """)
    for theme in ('light','dark'):
        page.emulate_media(color_scheme=theme)
        page.wait_for_function("light=>document.documentElement.classList.contains('light')===light",
                               arg=theme=='light')
        for projection,tensor,op in [('cube','Product','Alt'),('nested','Sum','SumAlt')]:
            page.locator(f'[data-projection={projection}]').click()
            page.locator(f'[data-axis="3"][data-value={tensor}]').click()
            page.mouse.move(1,1)
            label=page.get_by_text(op,exact=True).and_(page.locator('#vertices button'))
            clip=label.bounding_box()
            def image():
                return Image.open(BytesIO(page.screenshot(clip=clip))).convert('L')
            reference=image()
            hide=page.add_style_tag(content='.halo{visibility:hidden}')
            surface=image()
            hide.evaluate("s=>s.remove()")
            flat=page.add_style_tag(content='.halo:not(:first-of-type){visibility:hidden}')
            canvas=image()
            flat.evaluate("s=>s.remove()")
            diff=lambda im: sum(ImageChops.difference(surface,im).tobytes())
            assert diff(reference)<diff(canvas)*.35,(theme,op,diff(reference),diff(canvas))
    page.close()
    print('Surface-matched glyph strokes passed in both themes and projections')


def check_wires(page, projection, expected):
    page.locator(f'[data-projection="{projection}"]').click()
    page.mouse.move(1, 1)
    page.locator("#drawing:not(.moving)").wait_for()
    lines = page.locator("#skeleton .cubeEdge").evaluate_all(
        "ls => [...new Set(ls.filter(l => +l.style.opacity > 0).map(l => l.dataset.wire))]"
    )
    assert len(lines) == expected, (projection, lines)

    # Measure the contribution of each complete edge to the composited
    # picture. Firefox can report correct source styles but paint no pixels.
    clip = page.locator("#drawing").bounding_box()

    def capture():
        return Image.open(BytesIO(page.screenshot(clip=clip))).convert("RGB")

    reference = capture()
    missing = []
    for line in lines:
        hide = page.add_style_tag(content=f'#skeleton [data-wire="{line}"] {{ display:none }}')
        delta = ImageChops.difference(reference, capture()).convert("L")
        hide.evaluate("s => s.remove()")
        if sum(delta.histogram()[2:]) < 4:
            missing.append(line)
    assert not missing, (projection, "no visible stroke", missing)
    print(projection, expected, "edges painted")


def check_clearance(page):
    # Use actual SVG endpoints and path lengths, including strokes that
    # span more than one marker plane. Hit paths stay corner to corner.
    result=page.evaluate("""()=>{
      const $=s=>document.querySelector(s), all=s=>[...document.querySelectorAll(s)]
      const set=(id,value)=>{
        const input=$('#view-'+id)
        input.value=value
        input.dispatchEvent(new Event('input',{bubbles:true}))
      }
      const hits=all('#geometry .hit')
      for (const projection of ['cube','nested']) {
        $('[data-projection='+projection+']').click()
        for (const diameter of [2,6,16]) {
          set('radius',diameter)
          for (const axis of [3,2,0,1]) {
            $('#selectors [data-axis="'+axis+'"][aria-pressed=false]').click()
            const dot=$('circle.selected'), id=dot.dataset.point, radius=+dot.getAttribute('r')
            const gap=radius+1.75
            let count=0
            for (const [i,hit] of hits.entries()) {
              if (hit.tabIndex!==0) continue
              const full=hit.getTotalLength()
              const incident=hit.dataset.edge.split('~').includes(id)
              const parts=all('.cubeEdge[data-wire="'+i+'"]')
              const ink=parts.reduce((sum,p)=>sum+p.getTotalLength(),0)
              const expected=incident ? Math.max(0,full-gap) : full
              if (Math.abs(ink-expected)>.002) return [id,hit.dataset.edge,ink,expected]
              if (!incident) continue
              count++
              const dist=p=>Math.hypot(p.x-dot.cx.baseVal.value,p.y-dot.cy.baseVal.value)
              if(Math.min(dist(hit.getPointAtLength(0)),dist(hit.getPointAtLength(full)))>.002)
                return 'shortened hit path'
              for(const path of parts) {
                const length=path.getTotalLength()
                if (!length) continue
                const at=path.getPointAtLength(0), origin=hit.getPointAtLength(0)
                if (Math.min(dist(at),dist(path.getPointAtLength(length)))<gap-.002)
                  return 'wrong end trimmed'
                if(getComputedStyle(path).strokeDasharray!=='none' &&
                  Math.abs(parseFloat(path.style.strokeDashoffset)+Math.hypot(at.x-origin.x,at.y-origin.y))>.002)
                  return 'shifted dash phase'
              }
            }
            if(count!==(projection==='nested'?4:3)) return [projection,count]
          }
        }
      }
      $('#viewRestore').click()
      $('[data-projection=cube]').click()
    }""")
    assert result is None,result
    print("Selected vertex clearance, dashed intervals and full hit paths passed")


def check_compass(page):
    """Sweep both charts through signed axis stops and complete turns."""
    for w,h,size in [(1440,900,60), (1440,900,135), (1920,1200,100), (402,874,100), (402,874,135), (874,402,100),
                     (402,681,60), (402,681,100), (402,681,135), (320,568,100), (375,667,100),
                     (568,320,135), (568,320,60), (756,352,100), (844,390,100), (1440,1032,100),
                     (1920,1477,135),(2560,1440,100),(2560,720,60),(900,900,100),(1024,1024,135)]:
        page.set_viewport_size(dict(width=w,height=h))
        page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
        page.wait_for_function("([w,h]) => innerWidth===w && innerHeight===h",arg=[w,h])
        result = page.evaluate(r"""size => {
          const $ = s => document.querySelector(s)
          const g = $('#gizmo'), stage = $('#space'), drawing = $('#drawing')
          const box = e => e.getBoundingClientRect()
          const set = $('#view-compassSize')
          const rect = JSON.stringify(box(drawing))
          set.value = size
          set.dispatchEvent(new Event('input',{bubbles:true}))
          const fixed = JSON.stringify(box(g))
          const tips = [...g.querySelectorAll('button')]
          const key = key => g.dispatchEvent(new KeyboardEvent('keydown',{key,cancelable:true}))
          const bounds = box(stage), canvas = box(drawing)
          if (Math.abs(canvas.left+canvas.right-bounds.left-bounds.right) > .1 ||
              Math.abs(canvas.top+canvas.bottom-bounds.top-bounds.bottom) > .1)
            return 'off-centre drawing'
          const widgets = [...document.querySelectorAll('.slicePicker,#projectionPicker,.cameraTools')].map(box)
          const near = (a,b) => Math.abs(a-b) < .08
          const x = box(g).left + box(g).width/2, y = box(g).top + box(g).height/2
          const {width,height} = bounds
          const left=x-bounds.left, bottom=bounds.bottom-y
          const reference = width===402 && innerHeight===681
          const radius = drawing.dataset.radius
          if (size===100) {
            for (const b of drawing.querySelectorAll('#vertices button:not([hidden])')) {
              const r = box(b)
              for (const tip of tips) {
                const t = box(tip.lastElementChild)
                if (r.left<t.right && r.right>t.left && r.top<t.bottom && r.bottom>t.top)
                  return ['compass at home',b.textContent,tip.title]
              }
            }
          }
          // A preview must leave room for the labels, and the
          // unzoomed diagram should still occupy a useful part of it.
          if (size===100) {
            const xs = [...drawing.querySelectorAll('circle[data-point]')]
              .filter(dot=>+dot.style.opacity>0).map(dot=>+dot.getAttribute('cx'))
            const usable = points => Math.max(...points)-Math.min(...points) >= Math.min(width,height)*.25
            if (!usable(xs) || usable(xs.map(()=>xs[0]))) return ['collapsed diagram',width,height,xs]
          }
          const arm = (b) => {
            const r = box(b.firstElementChild)
            return Math.hypot(r.left+r.width/2-x, r.top+r.height/2-y)
          }
          const spelling = () => tips.map(b=>b.lastElementChild.textContent)
          let previous
          for (let pass=0;pass<2;pass++) {
            const names=spelling(), actual=names.join()
            const distinct=items=>items.length===tips.length && items.every(s=>s.trim()) &&
              new Set(items).size===items.length
            if (!distinct(names) || distinct(names.map(()=>names[0])) ||
                !distinct(tips.map(b=>b.title))) return ['ambiguous compass',actual]
            for (const [i,b] of tips.entries()) {
              const label=b.lastElementChild, style=getComputedStyle(label)
              const lines=names[i].split('\n').length
              if (style.textAlign!=='center' || !near(box(label).height,lines*parseFloat(style.lineHeight)))
                return ['line layout',actual,box(label),style.lineHeight]
              if (b.getAttribute('aria-label')!=='Align with '+b.title ||
                  !names[i].split('\n').every(word=>b.title.includes(word.replace(/\.$/,''))) ||
                  /\b(Dom|Cod|Co|Contra)\b/.test(b.title)) return 'short accessible name'
            }
            const inspect = () => {
              if (JSON.stringify(box(g))!==fixed || JSON.stringify(box(drawing))!==rect)
                throw Error('view moved')
              if (spelling().join()!==actual) throw Error('legend changed during rotation')
              if (drawing.dataset.radius!==radius && $('[data-projection=cube]').ariaPressed==='true')
                throw Error('scale changed')
              for (const d of drawing.querySelectorAll('circle[data-point]')) {
                if (+d.style.opacity===0) continue
                const x=d.cx.baseVal.value, y=d.cy.baseVal.value
                if (Math.min(x,y,canvas.width-x,canvas.height-y)<d.r.baseVal.value)
                  throw Error('clipped dot '+d.dataset.point)
              }
              const readable = []
              for (const b of drawing.querySelectorAll('#vertices button:not([hidden])')) {
                const r = box(b)
                if (+getComputedStyle(b).opacity >= .4) readable.push(r)
                if (Math.min(r.left-canvas.left,canvas.right-r.right,r.top-canvas.top,canvas.bottom-r.bottom)<1)
                  throw Error('clipped operation '+b.textContent)
                if (widgets.some(t => t.bottom>r.top && t.left<r.right && t.right>r.left))
                  throw Error('toolbar overlap '+b.textContent)
              }
              for (const b of tips) {
                const r = box(b.lastElementChild)
                if (+getComputedStyle(b.lastElementChild).opacity>.01 && readable.some(t =>
                    r.left<t.right && r.right>t.left && r.top<t.bottom && r.bottom>t.top))
                  throw Error('compass touches operation '+b.title)
                const tip=box(b.firstElementChild), tx=tip.left+tip.width/2, ty=tip.top+tip.height/2
                if (tx<x-8 && Math.abs(ty-y)<.1 && r.right>tx-1.8)
                  throw Error('arm overlaps '+b.title)
                if (Math.min(r.left-bounds.left,bounds.right-r.right,r.top-bounds.top,
                    bounds.bottom-r.bottom) < (Math.min(width,height)>=680?15.5:5.95)) throw Error('clipped '+b.title+' '+JSON.stringify([bounds,size,r]))
              }
            }
            const lengths = [0,0,0]
            for (const tip of tips) {
              tip.click()
              inspect()
              for (const b of tips) {
                const i = +b.dataset.dim
                if (i===+tip.dataset.dim) {
                  if (!near(arm(b),0)) return 'misaligned axis'
                } else {
                  if (lengths[i] && !near(lengths[i],arm(b))) return 'arm resized'
                  lengths[i]=arm(b)
                }
              }
            }
            if (!lengths.every(v=>v>0) || !near(lengths[1],lengths[2]) || lengths[0]<lengths[1])
              return ['arm proportions',lengths]
            if (previous && previous.some((n,i)=>!near(lengths[i],n))) return 'chart resized arms'
            previous=lengths
            for (const [direction,steps] of [['ArrowRight',36],['ArrowUp',21],['ArrowDown',21],[']',36]]) {
              for (let i=0;i<steps;i++) { key(direction); inspect() }
            }
            key('Home')
            // Exercise both projections and tensors at the reference size.
            // Repeating them at every size exhausts WebKit's history quota.
            if (reference && size===100) {
              for (const selector of ['[data-projection=nested]','[data-axis="3"][data-value=Sum]',
                                      '[data-projection=cube]','[data-axis="3"][data-value=Product]']) {
                $(selector).click()
                inspect()
              }
            }
            $('.current .dial').click()
          }
          if (left>=width/2 || bottom>=height/2)
            return ['insets',left,bottom]
          return null
        }""",size)
        assert result is None, (w,h,size,result)
    page.set_viewport_size(dict(width=1440,height=960))
    page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
    print("Proportional compass, multiline names, fixed centre and rotation bounds passed")


def check_tip_targets(page):
    page.set_viewport_size(dict(width=402,height=681))
    drawing = page.locator("#drawing")
    pose = lambda: drawing.get_attribute("data-pose")
    tips = page.locator("#gizmo button")
    def centre(el):
        r = el.bounding_box()
        return r["x"]+r["width"]/2, r["y"]+r["height"]/2
    for i in range(6):
        button = tips.nth(i)
        button.press("Enter")
        expected = pose()
        drawing.press("Home")
        # Let the new home hit regions reach the compositor before touch
        # input. A synthesized click may arrive after touchscreen.tap returns.
        page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
        label = button.locator("span:last-child")
        assert label.evaluate("""el=>{
          const r=el.getBoundingClientRect()
          return document.elementFromPoint(r.left+r.width/2,r.top+r.height/2)===el
        }"""), i
        page.touchscreen.tap(*centre(label))
        page.wait_for_function("pose=>document.querySelector('#drawing').dataset.pose===pose",
                               arg=expected,timeout=2500)
        drawing.press("Home")
        page.mouse.click(*centre(button.locator("span:first-child")))
        assert pose() == expected, ("tip",i,pose(),expected)
    for w,h in [(402,681),(402,874),(756,352),(320,568)]:
        page.set_viewport_size(dict(width=w,height=h))
        drawing.press("Home")
        for _ in range(6):
            page.keyboard.press("ArrowRight")
        label = tips.nth(3).locator("span:last-child")
        assert label.text_content() == "Contra"
        assert label.evaluate("""e=>{
          const r=e.getBoundingClientRect()
          return document.elementFromPoint(r.x+r.width/2,r.y+r.height/2)===e
        }""")
        page.touchscreen.tap(*centre(label))
        assert pose() == "0.70711,0.00000,-0.70711,0.00000", (w,h,pose())
    drawing.press("Home")
    page.set_viewport_size(dict(width=1440,height=960))
    page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
    print("Mouse, keyboard, touch and Contra over the Sum hit target passed")


def check_poles(page):
    """Measure the actual foreground and rear squares before and after eversion."""
    drawing = page.locator('#drawing')
    radius = drawing.get_attribute('data-radius')
    for sign, layer in [(1,'Sum'), (-1,'Product')]:
        page.locator(f'#gizmo button[data-dim="0"][data-sign="{sign}"]').evaluate('b => b.click()')
        pose = drawing.get_attribute('data-pose')
        set_motion(page, reduced=False)
        page.locator(f'[data-axis="3"][data-value="{layer}"]').click()
        page.locator('#drawing:not(.moving)').wait_for()
        assert drawing.get_attribute('data-pose') == pose and drawing.get_attribute('data-radius') == radius
        widths = page.locator(f'#skeleton circle[data-layer="{layer}"]').evaluate_all("""
          dots => [1,-1].map(side => {
            const xs = dots.filter(d => side * Number(d.style.getPropertyValue('--depth')) > 0)
                           .map(d => d.cx.baseVal.value)
            return xs.length === 4 ? Math.max(...xs) - Math.min(...xs) : 0
          })
        """)
        assert widths[0] > widths[1] > 0, (sign,layer,widths)
        set_motion(page, reduced=True)
        page.locator('.current .dial').click()
    page.locator('#cameraReset').click()
    print("Polar perspective and eversion in both coordinate systems passed")


def check_inspection(browser, url):
    """Camera movement changes projected paths but never the inspected pair."""
    page = browser.new_page(viewport=dict(width=1440, height=960), has_touch=True,
                            reduced_motion="reduce")
    page.goto(url)
    first = 'id-product.id-product~id-sum.id-product'
    second = 'dual-product.id-product~id-product.id-product'
    hit = lambda pair: page.locator(f'.hit[data-edge="{pair}"]')
    hit(first).wait_for(state='attached')
    def midpoint(pair):
        return hit(pair).evaluate("""e=>{
            const p=e.getPointAtLength(e.getTotalLength()/2).matrixTransform(e.getScreenCTM())
            return [p.x,p.y]
        }""")
    def check(pair, dimension, inspected=True):
        result = page.evaluate("""([pair,dim,inspected])=>{
          const all=s=>[...document.querySelectorAll(s)]
          const ids=(s,k)=>all(s).map(e=>e.dataset[k]).sort().join('~')
          const wires=all('#geometry .hit'), i=wires.findIndex(e=>e.dataset.edge===pair)
          const accent=getComputedStyle(document.querySelector('circle.paired')).fill
          const parts=all('.cubeEdge.inspected')
          const pressed=inspected ? pair : ''
          if(!parts.length || parts.some(p=>+p.dataset.wire!==i || getComputedStyle(p).stroke!==accent ||
              +getComputedStyle(p).opacity===0)) return 'wire '+parts.map(p=>wires[p.dataset.wire].dataset.edge)
          if(ids('circle.paired','point')!==pair || ids('#vertices .paired','point')!==pair ||
             all('#vertices .paired').some(e=>getComputedStyle(e).color!==accent)) return 'endpoints'
          if(ids('#selectors .choice.inspected','dim')!==String(dim)) return 'selector'
          if(ids('.hit[aria-pressed=true]','edge')!==pressed ||
             ids('#comparison [data-endpoint]','endpoint')!==pressed ||
             (new URLSearchParams(location.hash.slice(1)).get('edge')||'')!==pressed) return 'selection'
        }""", [pair,dimension,inspected])
        assert result is None, result

    page.mouse.move(*midpoint(first))
    check(first,0,False)
    page.mouse.click(*midpoint(first))
    check(first,0)
    route = page.url
    drawing = page.locator('#drawing')
    pose = drawing.get_attribute('data-pose')
    x,y = midpoint(second)
    page.mouse.move(x,y)
    page.mouse.down()
    for dx,dy in [(35,10),(130,-55),(-45,60)]:
        page.mouse.move(x+dx,y+dy,steps=4)
        check(first,0)
    page.mouse.up()
    page.wait_for_function("p=>document.querySelector('#drawing').dataset.pose!==p",arg=pose)
    page.mouse.wheel(0,-80)
    page.wait_for_function("+document.querySelector('#drawing').dataset.zoom>1")
    check(first,0)
    assert page.url == route
    page.locator('#cameraReset').click()
    page.mouse.move(*midpoint(second))
    check(first,0)
    page.mouse.click(*midpoint(second))
    check(second,1)
    hit(first).press('Enter')
    check(first,0)
    page.touchscreen.tap(*midpoint(second))
    check(second,1)
    page.locator('#comparison [data-exit]').click()
    page.mouse.move(*midpoint(first))
    check(first,0,False)
    page.mouse.wheel(0,-10)
    page.wait_for_function("+document.querySelector('#drawing').dataset.zoom>1")
    assert not page.locator('.cubeEdge.inspected,.choice.inspected,.paired').count()

    # Drive the camera with the browser clock paused between frames. A
    # pointer on the moving wire cannot start or leave behind a preview.
    set_motion(page, reduced=False)
    page.clock.install(time=1000000000)
    page.clock.pause_at(1000000001)
    x,y = midpoint(first)
    page.mouse.move(x,y)
    page.mouse.down()
    page.mouse.move(x+35,y-15)
    page.mouse.up()
    page.clock.run_for(32)
    released = drawing.get_attribute('data-pose')
    page.clock.run_for(64)
    assert drawing.get_attribute('data-pose') == released
    page.locator('#cameraReset').evaluate('b=>b.click()')
    page.clock.run_for(32)
    start = drawing.get_attribute('data-pose')
    page.mouse.move(*midpoint(second))
    assert not page.locator('.cubeEdge.inspected').count()
    page.clock.run_for(64)
    assert drawing.get_attribute('data-pose') != start
    # Hover again late in the 240 ms reset, while the wire still moves.
    page.clock.run_for(96)
    approaching = drawing.get_attribute('data-pose')
    page.mouse.move(*midpoint(first))
    assert not page.locator('.cubeEdge.inspected').count()
    page.clock.run_for(104)
    settled = drawing.get_attribute('data-pose')
    assert settled != approaching
    page.clock.run_for(160)
    assert drawing.get_attribute('data-pose') == settled
    assert not page.locator('.cubeEdge.inspected,.choice.inspected,.paired').count()
    page.mouse.move(*midpoint(second))
    check(second,1,False)
    page.close()
    print("Inspected wire, endpoints, coordinate and route survive camera movement")


def check_orbit_feedback(browser, url):
    page=browser.new_page(viewport=dict(width=402,height=681),reduced_motion='no-preference')
    page.clock.install(time=1000000000)
    page.clock.pause_at(1000000001)
    page.goto(url)
    page.clock.run_for(160)
    def ink():
        return page.evaluate("""()=>{
          const css=s=>getComputedStyle(document.querySelector(s))
          return [+css('.chartPill').opacity,+css('.cameraTools').opacity,
                  css('#gizmo button').color,css('circle.selected').fill]
        }""")
    resting=ink()
    page.mouse.move(30,190)
    page.mouse.down()
    page.mouse.move(55,210)
    page.clock.run_for(64)
    mid=ink()
    page.clock.run_for(96)
    active=ink()
    assert .8<active[0]==active[1]<mid[0]<resting[0]==1,(resting,mid,active)
    assert active[2]!=resting[2] and active[3]==resting[3]
    page.mouse.move(70,225)
    page.clock.run_for(256)
    assert ink()==active
    page.mouse.up()
    page.clock.run_for(80)
    assert active[0]<ink()[0]<1
    page.clock.run_for(128)
    assert ink()==resting
    # A drag through nested names must not leave native selection ink.
    for selector in ('#cameraReset','.current .dial','[data-axis="3"][data-value=Sum]',
                     '[data-projection=nested]'):
        page.evaluate('s=>document.querySelector(s).click()',selector)
        page.clock.run_for(512)
    page.mouse.move(23,170)
    page.mouse.down()
    page.mouse.move(80,200)
    page.clock.run_for(68)
    page.mouse.move(120,242)
    page.clock.run_for(150)
    page.mouse.up()
    assert page.evaluate("getSelection().toString()")==''
    page.close()
    print('Sustained camera gesture and reversible toolbar and compass contrast passed')


def check_axis_feedback(browser, url):
    page = browser.new_page(viewport=dict(width=1280,height=820), has_touch=True, reduced_motion='reduce')
    page.goto(url)
    page.locator('#vertices .chosen').wait_for()
    def colours(selector):
        return page.locator(selector).evaluate_all("""els=>els.map(e=>{
          const s=getComputedStyle(e)
          return e.tagName==='I' ? s.backgroundColor : s.color
        })""")
    compass = '#gizmo button,#gizmo i'
    controls = '#selectors .binary :is(.ic,button>span)'
    for system in ('operational','categorical'):
        if system=='categorical':
            page.locator('#theme').click()
            page.locator('.current .dial').click()
        page.mouse.move(2,2)
        tips, fields = colours(compass), colours(controls)
        for i in range(3):
            for j,sign in enumerate((-1,1)):
                field = page.locator(f'[data-axis="{i}"]').nth(j)
                field.hover()
                assert colours(compass)==tips, (system,i,sign)
                tip = page.locator(f'#gizmo [data-dim="{i}"][data-sign="{sign}"]')
                tip.locator('span:first-child').hover(force=True)
                assert colours(controls)==fields, (system,i,sign)
        page.locator('[data-axis="1"]').first.press('Tab')
        assert colours(compass)==tips
    # Sample both the immediate and decaying portions of a selection pulse.
    page.mouse.move(2,2)
    set_motion(page, reduced=False)
    page.clock.install(time=1000000000)
    page.clock.pause_at(1000000001)
    page.evaluate("""()=>document.querySelector('[data-axis="1"][aria-pressed=false]').click()""")
    for duration in (32,160,256):
        page.clock.run_for(duration)
        assert colours(compass)==tips
    page.close()
    print('Independent compass and selector feedback passed')


def check_feedback(browser, url):
    page = browser.new_page(viewport=dict(width=1440, height=960), has_touch=True,
                            reduced_motion="reduce", color_scheme="light")
    page.goto(url)
    page.locator("#vertices .chosen").wait_for()
    alt, rear = "id-sum.id-product", "id-product.dual-product"
    def read(point):
        return page.evaluate("""id=>{
          const dot=document.querySelector('circle[data-point="'+id+'"]')
          const name=document.querySelector('#vertices [data-point="'+id+'"]')
          const d=getComputedStyle(dot), b=getComputedStyle(name)
          return {r:dot.r.baseVal.value, hit:dot.r.baseVal.value+parseFloat(d.strokeWidth)/2,
            fill:d.fill, color:b.color,
            ink:+b.opacity, opacity:+d.opacity, position:name.style.transform,
            selected:document.querySelector('circle.selected').r.baseVal.value,
            accent:getComputedStyle(document.querySelector('#vertices .chosen')).color}
        }""", point)
    def move(selector):
        b = page.locator(selector).bounding_box()
        page.mouse.move(b["x"] + b["width"]/2, b["y"] + b["height"]/2)
    def field(key, value):
        page.locator("#view-"+key).evaluate("""(e,x)=>{
          e.value=x; e.dispatchEvent(new Event("input",{bubbles:true}))
        }""", value)
    for projection in ["cube", "nested"]:
        page.locator("[data-projection="+projection+"]").click()
        for chart in ["operational", "categorical"]:
            if page.locator("#chartPicker").get_attribute("data-system") != chart:
                page.locator(".current .dial").click()
            for _ in range(2):
                page.locator("#theme").click()
                rest = read(alt)
                assert 0 < rest["r"] < rest["selected"]
                assert rest["hit"] >= 12-.001
                move('circle[data-point="'+alt+'"]')
                over = read(alt)
                def emphasis(r):
                    assert rest["r"] < r["r"] < r["selected"] == rest["selected"], r
                emphasis(over)
                reject(emphasis, rest)
                assert over["fill"] != rest["fill"] and over["color"] not in (rest["color"],rest["accent"])
                assert over["position"] == rest["position"] and abs(over["hit"] - rest["hit"]) < .001
                page.mouse.move(1, 1)
                move('#vertices [data-point="'+alt+'"]')
                assert read(alt) == over, ("label", projection, chart)
                move('[data-axis="0"][data-value=Sum]')
                assert read(alt) == over, ("selector", projection, chart)
                page.mouse.move(1, 1)
                assert read(alt) == rest
                original = read(rear)
                move('circle[data-point="'+rear+'"]')
                assert read(rear)["ink"] == 1 and original["ink"] < 1, (chart, original, read(rear))
                page.mouse.move(1, 1)
    field("radius", 12)
    page.keyboard.press("Tab")
    label = page.locator('#vertices [data-point="'+alt+'"]')
    label.focus()
    enlarged=read(alt)
    assert over["r"] < enlarged["r"] < enlarged["selected"] and enlarged["selected"]>over["selected"]
    label.press("ArrowLeft")
    assert rest["r"] < read(alt)["r"] < enlarged["r"]
    page.locator("#cameraReset").click()
    page.locator('[data-axis="0"][data-value=Product]').press("Tab")
    assert page.evaluate("document.activeElement.dataset.value") == "Sum"
    assert read(alt)["r"] == enlarged["r"]
    page.dispatch_event("#drawing", "pointercancel")
    assert rest["r"] < read(alt)["r"] < enlarged["r"]
    page.locator('[data-axis="0"][data-value=Sum]').tap()
    assert page.locator('#vertices .active').count() == 0 and read(alt)["r"] == enlarged["selected"]
    # Looking down from Sum, the Product selector previews Apply behind
    # Alt. Even full feedback must respect the end-on occlusion.
    page.locator('[data-projection=cube]').click()
    page.locator('#gizmo button[data-dim="0"][data-sign="1"]').press("Enter")
    move('[data-axis="0"][data-value=Product]')
    hidden = read("id-product.id-product")
    assert hidden["r"] == enlarged["r"] and hidden["ink"] == 0 and read(alt)["ink"] == 1, hidden
    page.close()

    # Sample the shared frame clock at normal and half speed. The native
    # pointer event is the same for the nested inactive layer and rear dots.
    page = browser.new_page(viewport=dict(width=1440,height=960), reduced_motion="no-preference")
    page.clock.install(time=1000000000)
    page.clock.pause_at(1000000001)
    page.goto(url)
    page.clock.run_for(64)
    for speed in (1, .5):
        field("speed", speed)
        rest = read(rear)
        move('circle[data-point="'+rear+'"]')
        page.clock.run_for(int(64 / speed))
        mid = read(rear)
        page.clock.run_for(int(80 / speed))
        end = read(rear)
        assert rest["r"] < mid["r"] < end["r"] < end["selected"], (rest,mid,end)
        assert rest["ink"] < mid["ink"] < end["ink"] == 1
        assert all(mid[key] not in (rest[key],end[key]) for key in ("color","fill"))
        assert abs(rest["hit"]-mid["hit"]) < .001 and abs(rest["hit"]-end["hit"]) < .001
        assert rest["position"] == mid["position"] == end["position"]
        page.mouse.move(2, 2)
        page.clock.run_for(int(64 / speed))
        assert rest["r"] < read(rear)["r"] < end["r"]
        page.clock.run_for(int(80 / speed))
        assert read(rear) == rest
    page.close()
    print("Linked dot, label and selector feedback, keyboard, touch and animation passed")


def check_nested_legibility(browser, url):
    page = browser.new_page(viewport=dict(width=402,height=681), reduced_motion='reduce')
    page.goto(url+'#operations=id-sum.dual-sum&projection=nested')
    selected = page.locator('#vertices .chosen')
    selected.wait_for()
    assert selected.text_content() == 'SumUndecide'
    inner = page.locator('#view-inner')
    def resize(w,h):
        page.set_viewport_size(dict(width=w,height=h))
        page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
    def set_field(name,value):
        page.locator('#view-'+name).evaluate("""(el,v)=>{
          el.value=v
          el.dispatchEvent(new Event('input',{bubbles:true}))
        }""",value)
    def saved():
        return page.evaluate("JSON.parse(localStorage.getItem('functorium.view.v1'))?.settings ?? {}")
    scale = int(inner.input_value())
    for theme in ('light','dark'):
        page.emulate_media(color_scheme=theme)
        for w,h in [(402,681),(402,874),(320,568),(568,320),(756,352),(844,390),(874,402),(768,1024),(1440,960)]:
            resize(w,h)
            for chart in ('operational','categorical'):
                if page.locator('#chartPicker').get_attribute('data-system') != chart:
                    page.locator('.current .dial').click()
                page.mouse.move(1,1)
                result = page.evaluate("""()=>{
                  const labels=[...document.querySelectorAll('#vertices button')]
                  const ink=b=>+getComputedStyle(b).opacity
                  const active=labels.filter(b=>b.dataset.layer==='Sum')
                  const dots=[...document.querySelectorAll('circle[data-point]')].filter(d=>ink(d)>.6)
                  const gap=b=>{
                    const r=b.getBoundingClientRect()
                    return Math.min(...dots.filter(d=>+d.parentNode.style.zIndex>+b.style.zIndex).map(d=>{
                      const t=d.getBoundingClientRect(), x=t.left+t.width/2, y=t.top+t.height/2
                      return Math.hypot(Math.max(0,r.left-x,x-r.right),Math.max(0,r.top-y,y-r.bottom))-d.r.baseVal.value
                    }),100)
                  }
                  return [active.map(b=>[ink(b),gap(b)]), labels.filter(b=>b.dataset.layer==='Product').map(ink),
                          ink(document.querySelector('#vertices .chosen'))]
                }""")
                active,inactive,chosen = result
                clear = [a for a,gap in active if gap>=3]
                assert len(active)==8 and len(clear)>=7 and inactive==[0]*8, (theme,w,h,chart,result)
                assert min(clear)>(.48 if w>h and h<500 else .5), (theme,w,h,chart,result)
                assert all(a<.01 for a,gap in active if gap<0), (theme,w,h,chart,result)
                assert chosen==1, (theme,w,h,chart,result)
                if w>h and h<500 and chart=='operational':
                    # At home the rear name should clear the two foreground
                    # uprights and their sloping bottom edge, even unselected.
                    bounds = page.evaluate("""()=>{
                      const dots = layer => [...document.querySelectorAll('#vertices [data-layer='+layer+']')]
                        .map(b => document.querySelector('circle[data-point="'+b.dataset.point+'"]'))
                      const span = layer => {
                        const xs=dots(layer).map(d=>d.cx.baseVal.value)
                        return Math.max(...xs)-Math.min(...xs)
                      }
                      const [left,right] = ['SumApply','SumDivise'].map(name=>
                        dots('Sum').find(d=>document.querySelector('#vertices [data-point="'+d.dataset.point+'"]').textContent===name))
                      const r=[...document.querySelectorAll('#vertices button')].find(b=>b.textContent==='SumUndivise').getBoundingClientRect()
                      const origin=document.querySelector('#drawing').getBoundingClientRect()
                      return [span('Product'),span('Sum'),r.left-origin.x-left.cx.baseVal.value,
                              right.cx.baseVal.value+origin.x-r.right,right.cy.baseVal.value+origin.y-r.bottom]
                    }""")
                    assert min(bounds[2:])>=-1.5,(w,h,bounds)
                    if w==844:
                        assert bounds[0]>175 and bounds[1]>120, bounds
    wide = int(inner.input_value())
    assert wide < scale, (wide,scale)
    set_field('radius',8)
    assert 'inner' not in saved()
    resize(402,681)
    assert int(inner.input_value()) == scale
    for key in ('ArrowRight','+','Home'):
        page.locator('#drawing').press(key)
        assert int(inner.input_value()) == scale
    # A real nearer point can still hide the selected name end-on.
    page.locator('#gizmo [data-dim="2"][data-sign="-1"]').press('Enter')
    assert selected.evaluate('e=>+getComputedStyle(e).opacity') == 0
    page.locator('#drawing').press('Home')
    set_field('inner',wide)
    set_field('labelSize','Large')
    assert saved()['inner']==wide
    page.reload()
    selected.wait_for()
    resize(320,568)
    assert int(inner.input_value())==wide
    page.locator('#viewRestore').evaluate('b=>b.click()')
    assert 'inner' not in saved() and int(inner.input_value())>wide
    page.close()
    print('Nested label contrast, selected occlusion and responsive scale persistence passed')


def check_nested(page):
    tensor = lambda name: page.locator(f'#selectors [data-axis="3"][data-value="{name}"]')
    active = page.locator("#vertices .chosen")
    for chart in ["operational", "categorical"]:
        if page.locator('#chartPicker').get_attribute('data-system') != chart:
            page.locator('.current .dial').click()
        positions = None
        for layer, expected in [("Sum", "SumApply"), ("Product", "Apply")]:
            tensor(layer).click()
            assert active.count() == 1 and active.text_content() == expected
            assert page.locator("#skeleton circle.selected").count() == 1
            page.mouse.move(2, 2)
            geometry = page.evaluate("""layer=>{
              const dots = [...document.querySelectorAll('#skeleton circle[data-layer]')]
              const labels = [...document.querySelectorAll('#vertices button')]
              const inactive = el=>el.dataset.layer!==layer
              return {
                xy: dots.map(d=>[d.cx.baseVal.value,d.cy.baseVal.value]),
                muted: dots.filter(inactive).map(d=>+getComputedStyle(d).opacity),
                names: labels.filter(inactive).map(b=>+getComputedStyle(b).opacity),
                faces: [...document.querySelectorAll('#skeleton polygon')]
                  .filter(p=>p.style.display!=='none').map(p=>+p.style.fillOpacity)
              }
            }""",layer)
            assert len(geometry['muted'])==8 and all(0<x<1 for x in geometry['muted']) and geometry['names']==[0]*8,geometry
            assert len([a for a in geometry['faces'] if 0<a<max(geometry['muted'])])>=3,geometry
            if positions is not None:
                assert geometry['xy']==positions
            positions = geometry['xy']
            before = page.url
            for value in ["Product", "Sum"]:
                tensor(value).hover()
                page.mouse.down()
                page.locator("#vertices .counterpart").wait_for()
                assert page.url == before and active.text_content() == expected
                assert page.locator("#vertices button:not(.unnamed)").count() == 16
                page.mouse.up()
                assert page.locator(".counterpart").count() == 0 and page.url == before
            opposite = tensor("Product" if layer == "Sum" else "Sum")
            page.mouse.move(2, 2)
            opposite.hover()
            preview = page.locator("#vertices .active")
            assert preview.evaluate("el=>getComputedStyle(el).color") != active.evaluate(
                "el=>getComputedStyle(el).color"
            )
            page.mouse.down()
            rect = opposite.bounding_box()
            page.mouse.move(rect["x"] + 5, rect["y"] + 8)
            page.mouse.up()
            assert page.url == before
    print("Nested layer taps, previews, holds and drag cancellation passed")


def check_transparent_layers(page):
    """Hit-test both hidden layers, then inspect their operations with the keyboard."""
    page.mouse.move(2, 2)
    page.evaluate("""() => {
      for (const [key, value] of [['inactive', 100], ['bridges', 'Hidden']]) {
        const field = document.querySelector('#view-' + key)
        field.value = value
        field.dispatchEvent(new Event('input', { bubbles: true }))
      }
    }""")
    for active, inactive in [('Sum', 'Product'), ('Product', 'Sum')]:
        page.locator(f'#selectors [data-axis="3"][data-value="{active}"]').click()
        page.mouse.move(2, 2)
        dots = page.locator(f'#skeleton circle[data-layer="{inactive}"]')
        assert dots.count() == 8 and dots.evaluate_all("""dots => dots.every(dot => {
          const r = dot.getBoundingClientRect()
          const stack = document.elementsFromPoint(r.left + r.width/2, r.top + r.height/2)
          const label = document.querySelector('#vertices [data-point="' + dot.dataset.point + '"]')
          return getComputedStyle(dot).opacity === '0' && !stack.includes(dot) &&
            getComputedStyle(dot).pointerEvents === 'none' &&
            getComputedStyle(label).pointerEvents === 'none' && label.tabIndex === 0
        })""")
        # The 12 inactive wires and 8 bridges still support keyboard comparisons.
        assert page.locator('#geometry .hit[tabindex="0"]').evaluate_all(
            "hits => hits.filter(h => getComputedStyle(h).pointerEvents === 'none').length"
        ) == 20
        label = page.locator(f'#vertices [data-layer="{inactive}"]').first
        label.focus()
        assert label.evaluate("el => document.activeElement === el && +getComputedStyle(el).opacity > 0")
        label.blur()
    page.locator("#viewRestore").evaluate("button => button.click()")
    print("Transparent layers exclude pointer hits and retain keyboard inspection")


def check_sheet(page):
    def state():
        return page.locator("#operations").get_attribute("data-sheet")

    def geometry():
        return page.locator("#drawing").evaluate("""el => [
          el.getBoundingClientRect().toJSON(), el.dataset.radius, el.dataset.pose, el.dataset.zoom
        ]""")

    def dismiss():
        page.keyboard.press("Escape")
        assert state() == "collapsed"

    def elevation():
        return page.locator('#sheet').evaluate("""el=>{
          const css=getComputedStyle(el)
          return [parseFloat(css.borderTopLeftRadius),css.boxShadow,css.borderTopColor]
        }""")

    def sweep(x, y, top):
        gap = top - page.locator('#selectors').evaluate('el=>el.getBoundingClientRect().bottom')
        operation = page.locator('#sheet.operation').count()
        samples, arrows = [], []
        for travel in (0, gap+12, gap+28, gap+60, gap+12, 0):
            page.mouse.move(x,y-travel)
            samples.append(elevation())
            if operation:
                arrows.append(page.locator('#formulaArrow').evaluate("""el=>
                  el.getBoundingClientRect().top - el.closest('#sheet').getBoundingClientRect().top"""))
        assert 0==samples[0][0]<samples[1][0]<samples[2][0]<samples[3][0], samples
        assert len({s[1] for s in samples})==4 and samples[:2]==samples[5:3:-1], samples
        assert all(abs(a-arrows[0])<.1 for a in arrows)
        return samples

    for width, height in [(320, 568), (568, 320), (844, 390), (390, 752)]:
        page.set_viewport_size({"width": width, "height": height})
        page.locator("#operations.compact").wait_for()
        page.locator("#sheetHandle").wait_for()
        page.evaluate("new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))")
        before = geometry()
        assert page.evaluate("""() => document.documentElement.scrollHeight <= innerHeight &&
          ['.spaceToolbar','#square','#chartPicker','#sheetHandle'].every(s => {
            const b = document.querySelector(s).getBoundingClientRect()
            return b.top >= 0 && b.bottom <= innerHeight+1 && b.right <= innerWidth+1
          })""")
        resting = "preview" if width==844 else "collapsed"
        assert state()==resting
        before_name = page.locator("#structureName").text_content()
        row = page.locator("#chartPicker").bounding_box()
        system = lambda: page.locator("#chartPicker").get_attribute("data-system")
        for direction in [1, -1]:
            original = system()
            x, y = row["x"] + row["width"]/2, row["y"]+row["height"]/2
            page.mouse.move(x,y)
            page.mouse.down()
            page.mouse.move(x+2,y+direction*56,steps=5)
            page.mouse.up()
            assert system() != original and geometry() == before and state() == resting
            assert page.locator("#structureName").text_content() == before_name
        if resting == "collapsed":
            page.locator("#sheetHandle").tap()
        assert state() == "preview" and geometry() == before
        preview = elevation()
        page.locator("#sheetHandle").press("ArrowUp")
        assert state() == "expanded" and geometry() == before
        full = elevation()
        if width==568:
            assert 0 < preview[0] < full[0]
        page.locator("#sheetHandle").press("ArrowDown")
        assert state() == "preview"
        handle = page.locator("#sheetHandle").bounding_box()
        x, y = handle["x"]+60, handle["y"]+15
        page.mouse.move(x,y)
        page.mouse.down()
        surface = page.locator("#sheet").bounding_box()
        if resting == "preview":
            inspector = sweep(x,y,surface['y'])
            assert geometry()==before
        page.mouse.move(x, y+56,steps=6)
        moved = page.locator("#sheet").bounding_box()
        assert moved["height"] == surface["height"] and abs(moved["y"] - surface["y"] - 56)<2
        page.mouse.up()
        assert state() == "collapsed" and geometry() == before
        flat = elevation()
        page.locator("#viewToggle").tap()
        assert state() == "half" and geometry() == before
        assert page.locator("#sheet #viewPanel").is_visible()
        if width>height:
            assert flat[0]==0 and elevation()==flat
            page.locator('#viewGroups summary').first.tap()
            assert elevation()==preview
            page.locator('#sheetHandle').press('ArrowUp')
            assert elevation()==full and geometry()==before, (width,state(),elevation(),full)
            if resting=="preview":
                page.locator('#sheetHandle').press('ArrowDown')
                page.mouse.move(x,y)
                page.mouse.down()
                assert sweep(x,y,surface['y'])==inspector
                page.mouse.up()
        dismiss()
        assert page.evaluate("document.activeElement.id") == "viewToggle"
        target = page.locator('#selectors [data-axis="3"][aria-pressed=false]')
        target.press("Enter")
        assert state() == "collapsed" and geometry() == before
        assert page.locator("#sheetHandle").text_content() == page.locator("#structureName").text_content()
        page.locator("#vertices .chosen").press("Enter")
        assert state() == "preview" and geometry() == before
        dismiss()
        assert page.evaluate('document.activeElement.matches("#vertices .chosen")')
        edge = page.locator('#geometry .hit[tabindex="0"]').first
        edge.press("Enter")
        assert state() == "half" and page.locator("#comparison").is_visible()
        if width>height:
            assert elevation()==flat
        dismiss()
        assert page.evaluate('document.activeElement.matches(".hit")')
        page.locator("#sheetHandle").tap()
        page.locator("#sheetHandle").press("ArrowUp")
        page.locator("#comparison [data-exit]").click()
        assert state() == "collapsed"
    print("Fixed geometry, swipe, keyboard and shared sheet passed")

    # Exercise interruptions using the actual animation clock.
    set_motion(page, reduced=False)
    page.evaluate("""() => {
      const change = i => document.querySelector('#selectors [data-axis="'+i+'"][aria-pressed=false]').click()
      change(0); change(1); change(2)
    }""")
    assert state() == "collapsed"
    page.locator('#drawing:not(.moving)').wait_for()
    assert state() == "collapsed"
    page.evaluate("""() => {
      for(let i=0;i<3;i++)document.querySelector('#vertices button:not([hidden]):not(.chosen)').click()
    }""")
    assert state() == "collapsed"
    page.locator('#drawing:not(.moving)').wait_for()
    assert state() == "preview"
    assert page.locator('#sheetHandle').text_content() == page.locator('#structureName').text_content()
    dismiss()
    page.evaluate("""() => {
      document.querySelector('#vertices button:not([hidden]):not(.chosen)').click()
      document.querySelector('#drawing').dispatchEvent(new WheelEvent('wheel',{deltaY:10}))
    }""")
    page.locator('#drawing:not(.moving)').wait_for()
    assert state() == "collapsed"
    print("Latest selection and camera cancellation passed")


def check_sheet_clearance(browser, url):
    page = browser.new_page(viewport=dict(width=402, height=874), reduced_motion='reduce')
    page.goto(url)
    page.locator('#vertices .chosen').wait_for()
    page.evaluate('document.fonts.ready')
    # Read actual text and surface bounds independently of the projected boxes.
    def sample():
        return page.evaluate("""()=>{
          const $=s=>document.querySelector(s), box=e=>e.getBoundingClientRect()
          const sheet=box($('#sheet')), stage=box($('#space')), drawing=$('#drawing')
          const overlap=sheet.left<stage.right-.1 && sheet.top<stage.bottom-.1
          const labels=[...document.querySelectorAll('#vertices button:not([hidden]),#gizmo button span:last-child')]
          const ink={}
          for (const el of labels) {
            const b=box(el), gap=sheet.top-b.bottom, css=getComputedStyle(el)
            const alpha=+css.opacity, base=+css.getPropertyValue('--visibility')
            ink[el.textContent]=alpha
            if (overlap && gap<=0) {
              if (alpha!==0) throw Error('Cut label '+el.textContent+' '+gap)
              if (document.elementsFromPoint(b.x+b.width/2,b.top+1).includes(el))
                throw Error('Invisible hit '+el.textContent)
            } else if ((!overlap || gap>=7) && Math.abs(alpha-base)>.001)
              throw Error('Unobstructed label '+el.textContent+' '+gap)
          }
          return {ink,top:sheet.top,frame:[drawing.dataset.pose,drawing.dataset.zoom,drawing.dataset.radius,
                  ...labels.map(el=>[box(el).x,box(el).y])]}
        }""")
    handle = page.locator('#sheetHandle')
    for projection, theme in [('cube','light'), ('nested','dark')]:
        page.emulate_media(color_scheme=theme)
        page.locator(f'[data-projection={projection}]').click()
        page.locator('#viewToggle').click()
        for w,h in [(402,874),(402,681),(568,320),(1440,900),(402,681)]:
            page.set_viewport_size(dict(width=w,height=h))
            page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
            sample()
        page.locator('#viewClose').click()
        # Drag the operation inspector from its flush preview across both kinds
        # of label and back. The projected positions must not follow the sheet.
        handle.click()
        start = sample()
        b = handle.bounding_box()
        x,y = b['x']+70,b['y']+18
        page.mouse.move(x,y)
        page.mouse.down()
        for target in ['#gizmo [data-dim="0"][data-sign="1"] span:last-child','#vertices .chosen']:
            name,bottom = page.locator(target).evaluate('e=>[e.textContent,e.getBoundingClientRect().bottom]')
            amounts = []
            for gap in (10,5,3,0,3,5,10):
                page.mouse.move(x,y+bottom-start['top']+gap)
                s = sample()
                assert s['frame']==start['frame']
                amounts.append(s['ink'][name])
            assert amounts==amounts[::-1] and amounts[0]>amounts[1]>amounts[2]>amounts[3]==0, (name,amounts)
        page.mouse.up()
        page.keyboard.press('Escape')
    # Freeze a real snap, interrupt it with the close action and check that
    # both frames use their current edge, even though the destination changed.
    set_motion(page,reduced=False)
    # A live MediaQueryList can change before its listener updates the sheet.
    # Establish the painted starting style before triggering either snap.
    page.wait_for_function("""() => {
        const sheet=document.querySelector('#sheet'), css=getComputedStyle(sheet)
        return document.querySelector('#operations').dataset.sheet==='collapsed' &&
          css.transitionProperty==='--opening' && parseFloat(css.transitionDuration)>0 &&
          +css.getPropertyValue('--opening')===0
    }""", timeout=5000)
    def midway(button, fraction):
        page.evaluate("""([button,fraction])=>{
          document.getElementById(button).click()
          const sheet=document.querySelector('#sheet')
          const a=sheet.getAnimations().find(t=>t.transitionProperty==='--opening')
          if(!a) throw Error('Missing --opening transition after '+button+
            ', duration '+getComputedStyle(sheet).transitionDuration)
          a.pause()
          a.currentTime=a.effect.getTiming().duration*fraction
        }""", [button,fraction])
        page.evaluate('new Promise(r=>requestAnimationFrame(r))')
        return sample()
    rest=sample()
    opening=midway('viewToggle',.8)
    closing=midway('viewClose',.2)
    assert opening['top']<closing['top']<rest['top'] and opening['frame']==closing['frame']==rest['frame']
    page.close()
    print('Live sheet clearance, label hits, resizing and interrupted motion passed')


def check_adjustments(browser, url):
    page = browser.new_page(has_touch=True, reduced_motion="reduce")
    page.goto(url)
    page.locator('#vertices .chosen').wait_for()
    def snapshot():
        return page.evaluate("""() => {
          const $=s=>document.querySelector(s), rect=s=>$(s).getBoundingClientRect()
          const drawing=$('#drawing')
          return [rect('#space'),rect('#gizmo'),drawing.dataset.pose,drawing.dataset.zoom,
                  $('#vertices .chosen').dataset.point,location.hash]
        }""")
    def group(text):
        return page.locator('#viewGroups summary').and_(page.get_by_text(text,exact=True))
    panel=page.locator('#viewPanel')
    for i,(w,h) in enumerate([(320,568),(402,681),(568,320),(756,352),(402,874)]):
        page.set_viewport_size(dict(width=w,height=h))
        page.emulate_media(color_scheme='dark' if i%2 else 'light')
        page.locator('#operations.compact').wait_for()
        page.locator('[data-projection=nested]' if i%2 else '[data-projection=cube]').tap()
        page.locator('#drawing').press('ArrowRight')
        page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
        before=snapshot()
        page.locator('#viewToggle').tap()
        if w in (320,402):
            assert panel.evaluate("""el=>{
              const boxes=[...el.querySelectorAll('details:not([hidden]) summary')].map(e=>e.getBoundingClientRect())
              const bottom=el.querySelector('footer').getBoundingClientRect().bottom
              return boxes.length>=7 && Math.abs(innerHeight-bottom-parseFloat(getComputedStyle(el).paddingBottom))<1 &&
                !el.closest('#sheet').matches('.moreAbove,.moreBelow') && boxes[0].top===boxes[1].top && boxes[1].left>=boxes[0].right &&
                boxes.every(b=>b.height>=42 && b.bottom<=innerHeight) &&
                el.scrollHeight<=el.clientHeight+1 && el.scrollWidth<=el.clientWidth
            }""")
        group('Faces').tap()
        assert page.locator('#operations').get_attribute('data-sheet')=='preview'
        stage=before[0]
        sheet=page.locator('#sheet').bounding_box()
        assert (abs(sheet['y']-stage['bottom'])<.5 if w<h else sheet['x']>=stage['right']-.5)
        assert page.locator('#viewGroups details:visible').count()==1
        slider=page.locator('#view-faceOpacity')
        b=slider.bounding_box()
        assert b['height']>=40 and b['y']+b['height']<=h
        old=slider.input_value()
        page.touchscreen.tap(b['x']+b['width']*(.32 if int(old)>50 else .72),b['y']+7)
        assert slider.input_value()!=old and snapshot()==before
        assert page.locator('#sheet').bounding_box()==sheet
        assert page.evaluate("""()=> {
          const value=+document.querySelector('#view-faceOpacity').value
          return JSON.parse(localStorage['functorium.view.v1']).settings.faceOpacity===value &&
            [...document.querySelectorAll('#skeleton polygon')].some(p=>
              p.style.display!=='none' && Math.abs(+p.style.fillOpacity-value/100)<.001)
        }""")
        page.locator('#viewBack').tap()
        assert group('Faces').evaluate('el=>document.activeElement===el')
        group('Motion').press('Enter')
        animations = page.locator('#view-transitions')
        animations.select_option('On')
        assert page.locator('#view-speed').is_visible()
        animations.select_option('System')
        page.locator('#viewBack').tap()
        group('Vertices & edges').press('Enter')
        overflowing = panel.evaluate('el=>el.scrollHeight>el.clientHeight+1')
        if overflowing:
            page.locator('#sheet.moreBelow:not(.moreAbove)').wait_for()
            panel.evaluate('el=>el.scrollTop=el.scrollHeight')
            page.locator('#sheet.moreAbove:not(.moreBelow)').wait_for()
        preview_scroll = panel.evaluate('el=>el.scrollTop')
        assert (preview_scroll>0)==overflowing and snapshot()==before
        page.locator('#sheetHandle').press('ArrowUp')
        assert page.locator('#operations').get_attribute('data-sheet')=='expanded'
        assert page.locator('#viewRestore').is_visible()
        page.locator('#sheetHandle').press('ArrowDown')
        assert page.locator('#viewBack').is_visible() and snapshot()==before
        assert abs(panel.evaluate('el=>el.scrollTop')-preview_scroll)<1
        if w==402:
            for x,y in [(844,390),(402,681)]:
                page.set_viewport_size(dict(width=x,height=y))
                page.wait_for_function("stack=>document.querySelector('#square').inert===stack",arg=x<y)
                assert page.locator('#viewBack').is_visible()
                assert page.locator('#sheetHandle').text_content()=='Vertices & edges'
        page.keyboard.press('Escape')
        assert page.evaluate("document.activeElement.id")== 'viewToggle'
    page.close()
    print("Single-group preview, live sliders, scrolling, expansion and return passed")


def check_view_dependencies(browser,url):
    page = browser.new_page(viewport=dict(width=402,height=681), reduced_motion='reduce',has_touch=True)
    page.goto(url)
    page.locator('#vertices .chosen').wait_for()
    page.locator('#viewToggle').tap()
    page.locator('#sheetHandle').press('ArrowUp')
    panel=page.locator('#viewPanel')
    panel.evaluate("p=>p.querySelectorAll('details').forEach(d=>d.open=true)")
    field=lambda key: page.locator('#view-'+key)
    def hidden(*keys):
        for key in keys:
            assert field(key).is_hidden() and field(key).is_disabled(),key
    def motion(on):
        page.wait_for_function("on=>document.querySelector('#view-speed').disabled!==on",arg=on)
        for name in ['speed','propagation']:
            assert field(name).is_enabled()==on and field(name).is_visible()==on,name
    motion(False)
    assert field('transitions').locator(':checked').text_content()=='System · Off'
    field('transitions').select_option('On')
    motion(True)
    field('speed').press('ArrowLeft')
    assert field('speed').get_attribute('aria-valuetext')=='0.75×'
    field('propagation').uncheck()
    field('transitions').select_option('System')
    motion(False)
    set_motion(page,reduced=False)
    motion(True)
    assert not field('propagation').is_checked() and field('speed').input_value()=='0.75'
    field('transitions').select_option('Off')
    set_motion(page,reduced=True)
    set_motion(page,reduced=False)
    motion(False)
    field('transitions').select_option('System')
    motion(True)
    field('speed').focus()
    set_motion(page,reduced=True)
    motion(False)
    assert field('transitions').evaluate("el=>document.activeElement===el")
    set_motion(page,reduced=False)
    motion(True)
    field('propagation').focus()
    set_motion(page,reduced=True)
    motion(False)
    assert field('accent').evaluate("el=>document.activeElement===el")
    set_motion(page,reduced=False)
    motion(True)
    hidden('light')
    field('shading').press('ArrowRight')
    field('light').select_option('Below')
    field('faceOpacity').press('Home')
    hidden('shading','light')
    page.locator('[data-reset=faceOpacity]').tap()
    assert field('shading').input_value()=='1' and field('light').input_value()=='Below'
    page.locator('[data-reset=shading]').tap()
    hidden('light')
    field('shading').press('ArrowRight')
    assert field('light').is_visible() and field('light').input_value()=='Below'
    field('labels').select_option('None')
    hidden('labelSize','rearOpacity')
    field('labels').select_option('Selected')
    hidden('rearOpacity')
    assert field('labelSize').is_visible()
    field('hiddenOpacity').press('ArrowRight')
    field('hiddenEdges').select_option('Hidden')
    hidden('hiddenOpacity')
    field('hiddenEdges').select_option('Dashed')
    assert field('hiddenOpacity').get_attribute('aria-valuetext')=='66%'
    assert field('compass').locator(':checked').text_content()=='Auto · Short'
    field('compass').select_option('Full')
    assert 'Contravariant' in page.locator('#gizmo').text_content()
    field('compass').select_option('Hidden')
    hidden('compassSize')
    page.locator('[data-reset=compass]').tap()
    assert field('compassSize').is_visible()
    page.locator('#viewRestore').click()
    assert panel.locator('.modified').count()==0
    page.locator('#viewClose').click()
    # Interrupt a real turn by switching the system to reduced motion.
    assert page.evaluate("""()=>{
      document.querySelector('[data-axis="3"][data-value=Sum]').click()
      return document.querySelector('#drawing').classList.contains('moving')
    }""")
    set_motion(page,reduced=True)
    page.locator('#drawing:not(.moving)').wait_for()
    assert page.locator('#vertices .chosen').text_content()=='SumApply'
    assert page.locator('#equation').text_content()=='F a + F b → F (a × b)'
    page.close()
    print('Effective motion, interruption, lighting, labels, compass and inactive overrides passed')


def check_setting_samples(browser, url):
    page = browser.new_page(has_touch=True, reduced_motion='reduce', color_scheme='dark')
    for w,h,projection in [(402,874,'cube'),(568,320,'nested'),(1440,900,'cube')]:
        page.set_viewport_size(dict(width=w,height=h))
        page.emulate_media(reduced_motion='reduce')
        fresh_document(page, url+f'?sample={w}#operations=dual-sum.id-product&system=categorical&projection='+projection)
        page.locator('#vertices .chosen').wait_for()
        page.locator('#drawing').press('ArrowLeft')
        page.locator('#drawing').press('+')
        page.locator('#viewToggle').tap()
        def group(name):
            page.locator('#viewGroups summary').and_(page.get_by_text(name,exact=True)).tap()
        def state():
            return page.evaluate("""()=>{
              const $=s=>document.querySelector(s), d=$('#drawing')
              return [location.href,history.length,d.dataset.pose,d.dataset.zoom,d.dataset.radius,
                      $('#structureName').textContent,$('#equation').textContent,
                      [...document.querySelectorAll('[data-axis][aria-pressed=true]')].map(b=>b.dataset.value),
                      $('#vertices [aria-pressed=true]').dataset.point]
            }""")
        def active():
            return page.evaluate("""()=>[...document.querySelectorAll('#vertices button')]
              .filter(e=>!e.hidden && +getComputedStyle(e).opacity>.2).map(e=>e.dataset.layer)""")
        group('Faces')
        before = state()
        preview=page.locator('#previewSum')
        preview.tap()
        assert preview.get_attribute('aria-pressed')=='true' and set(active())=={'Sum'}
        assert state()==before and page.evaluate("localStorage.getItem('functorium.view.v1')") is None
        assert page.locator('#space.bright').count()==0 and state()==before
        original=page.locator('#view-shading').input_value()
        page.locator('#view-shading').press('ArrowRight')
        assert page.locator('#view-light').is_visible() and set(active())=={'Sum'}
        page.locator('[data-reset=shading]').tap()
        assert page.locator('#view-shading').input_value()==original and state()==before
        preview.press('Enter')
        assert set(active())=={'Product'} and state()==before
        preview.tap()
        if w<1000:
            page.locator('#viewBack').tap()
        else:
            group('Faces')
            # Desktop disclosures close before the queued toggle ends the preview.
            page.locator('#previewSum[aria-pressed=false]').wait_for(state='attached')
        assert set(active())=={'Product'} and state()==before
        if w<1000:
            page.locator('#sheetHandle').press('ArrowUp')
        group('Selection')
        assert state()==before
        if page.locator('#operations.stacked').count():
            assert not active()
        trace=page.locator('#replayTrace')
        turn=page.locator('#replayEversion')
        assert trace.is_hidden() and turn.evaluate('b=>b.hidden')
        set_motion(page,reduced=False)
        trace.wait_for()
        trace.tap()
        page.locator('.lights g').first.wait_for(state='attached')
        assert state()==before
        if w<1000:
            assert page.locator('#viewBack').is_visible()
            page.wait_for_function("""()=>document.querySelector('#sheet').getBoundingClientRect().top >=
              document.querySelector('#space').getBoundingClientRect().bottom-1 ||
              !document.querySelector('#operations.stacked')""")
        page.locator('#drawing:not(.moving)').wait_for()
        assert page.locator('.lights g').count()==0 and state()==before
        if projection=='cube':
            if w<1000:
                page.locator('#viewBack').tap()
            group('Motion')
            turn.press('Enter')
            page.locator('#drawing.everting').wait_for()
            page.wait_for_function("document.querySelector('#vertices .chosen').dataset.layer==='Sum'")
            assert state()==before
            page.locator('#drawing:not(.moving)').wait_for()
            assert set(active())=={'Product'} and state()==before
            turn.tap()
            page.locator('#drawing.everting').wait_for()
            set_motion(page,reduced=True)
            turn.wait_for(state='hidden')
        else:
            assert turn.evaluate('b=>b.hidden')
            trace.tap()
            page.locator('#viewClose').tap()
        assert set(active())=={'Product'} and state()==before and page.locator('.lights g').count()==0
        assert page.evaluate("localStorage.getItem('functorium.view.v1')") is None
        assert page.evaluate("!localStorage.length && !sessionStorage.length")
    page.close()
    print('Sum preview, trace and eversion preserve route, history, selection and camera')


def check_overrides(browser, url):
    page=browser.new_page(viewport=dict(width=1024,height=768),has_touch=True,
                          reduced_motion='reduce',color_scheme='light')
    page.goto(url+'#operations=id-sum.dual-sum&projection=nested')
    page.locator('#vertices .chosen').wait_for()
    desktop=int(page.locator('#view-inner').input_value())
    light=page.locator('output[for=view-faceOpacity]').text_content()
    page.locator('#theme').click()
    dark=page.locator('output[for=view-faceOpacity]').text_content()
    assert light!=dark
    page.locator('#theme').click()
    # Use an actual v1 record independent of today's defaults and serializer.
    # Explicit adaptive values remain fixed even at their old defaults.
    page.evaluate("""() => localStorage.setItem('functorium.view.v1', JSON.stringify({
      version: 1, settings: {faceOpacity: 18, inner: 46, thickness: 2.5,
                             shading: 0}
    }))""")
    page.reload()
    page.locator('#viewToggle').tap()
    page.evaluate("""()=>Object.defineProperty(navigator,'clipboard',{value:{writeText:t=>window.copied=t}})""")
    def reset(key):
        return page.locator('[data-reset="'+key+'"]')
    def output(key):
        return page.locator('output[for=view-'+key+']').text_content()
    def saved():
        return page.evaluate("JSON.parse(localStorage.getItem('functorium.view.v1'))?.settings ?? {}")
    assert output('faceOpacity')=='18%' and output('inner')=='46%'
    assert output('shading')=='0%'
    assert page.locator('#viewGroups .modified').count()==3
    page.locator('#viewGroups summary').and_(page.get_by_text('Faces',exact=True)).tap()
    reset('faceOpacity').press('Enter')
    assert output('faceOpacity')==light and saved()==dict(thickness=2.5,inner=46)
    assert page.evaluate("document.activeElement.id")=='view-faceOpacity'
    page.locator('#theme').tap()
    assert output('faceOpacity')==dark and reset('faceOpacity').is_hidden()
    page.get_by_text('Nested cubes',exact=True).and_(page.locator('#viewGroups summary')).tap()
    reset('inner').tap()
    assert saved()==dict(thickness=2.5)
    page.set_viewport_size(dict(width=402,height=681))
    page.locator('#operations.compact').wait_for()
    if not page.locator('#view-inner').is_visible():
        page.locator('#viewGroups summary').and_(page.get_by_text('Nested cubes',exact=True)).tap()
    page.wait_for_function("desktop=>Number(document.querySelector('#view-inner').value)>desktop",arg=desktop)
    val=int(page.locator('#view-inner').input_value())
    assert output('inner')==f'Auto · {val}%'
    page.locator('#view-inner').press('ArrowRight')
    page.locator('#view-inner').press('ArrowLeft')
    assert saved()==dict(thickness=2.5,inner=val) and output('inner')==f'{val}%'
    page.set_viewport_size(dict(width=1440,height=960))
    page.locator('#operations:not(.compact)').wait_for()
    page.locator('#viewCopy').click()
    exported=page.evaluate('JSON.parse(window.copied)')
    assert exported['version']==1 and exported['settings']['inner']==val
    assert 'faceOpacity' not in exported['settings'] and 'pose' not in exported['settings']
    assert not {'inertia','eversion','background','vertexStyle','offset'} & exported['settings'].keys()
    page.locator('#viewRestore').click()
    assert saved()=={} and output('inner')==f'Auto · {desktop}%'
    page.locator('#viewPaste').click()
    page.locator('#viewJSON').fill(page.evaluate('window.copied'))
    page.locator('#viewApply').click()
    assert saved()==dict(thickness=2.5,inner=val)
    page.reload()
    page.locator('#vertices .chosen').wait_for()
    assert output('inner')==f'{val}%' and output('faceOpacity')==dark
    page.close()
    print('Current preferences, per-field restore, adaptive values and portable exports passed')


def check_desktop_editor(browser, url):
    page=browser.new_page(viewport=dict(width=1024,height=768),has_touch=True,reduced_motion='reduce')
    page.goto(url)
    page.locator('#vertices .chosen').wait_for()
    panel=page.locator('#viewPanel')
    inspector=page.locator('#inspector')
    drawing=page.locator('#drawing')
    trigger=page.locator('#viewToggle')
    def framing():
        return drawing.evaluate('d=>[d.getBoundingClientRect(),d.dataset.pose,d.dataset.zoom,d.dataset.radius]')
    def scroll(el):
        return el.evaluate('e=>e.scrollTop')
    def groups():
        return panel.locator('details').evaluate_all('els=>els.map(e=>e.open)')
    def captions():
        return panel.locator('details:not([hidden])').evaluate_all('''groups=>groups.map(g=>[
          g.querySelector('summary').textContent,
          ...[...g.querySelectorAll('div:not([hidden]) label')].map(l=>l.textContent)
        ])''')
    page.locator('#study summary').first.press('Enter')
    inspector.evaluate('e=>e.scrollTop=64')
    initial=scroll(inspector)
    assert initial>0
    before=framing()
    trigger.tap()
    assert inspector.is_hidden() and panel.is_visible() and framing()==before
    assert panel.bounding_box()['y']>=page.locator('#selectors').evaluate('e=>e.getBoundingClientRect().bottom')
    panel.evaluate("p=>p.querySelectorAll('details').forEach(d=>d.open=true)")
    panel.evaluate('e=>e.scrollTop=95')
    offset=scroll(panel)
    assert offset>0
    opened=groups()
    desktop=captions()
    page.locator('#viewClose').tap()
    assert scroll(inspector)==initial and page.locator('#study details').first.evaluate('d=>d.open')
    trigger.press('Enter')
    assert scroll(panel)==offset and groups()==opened,(scroll(panel),offset,groups(),opened)
    for control in ['[data-axis="0"][data-value="Sum"]','.current .dial','[data-projection=nested]',
                    '#theme','[data-projection=cube]']:
        page.locator(control).tap()
        assert panel.is_visible() and scroll(panel)==offset and groups()==opened, control
        assert not page.locator('#square').evaluate('e=>e.inert')
    assert framing()==before
    drawing.press('ArrowLeft')
    drawing.press('+')
    changed=framing()
    assert changed[1:3]!=before[1:3] and scroll(panel)==offset
    page.locator('#view-faceOpacity').press('ArrowRight')
    val=page.locator('#view-faceOpacity').input_value()
    for width,height in [(402,681),(844,390),(1024,768)]:
        page.set_viewport_size(dict(width=width,height=height))
        page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
        assert panel.is_visible() and page.locator('#view-faceOpacity').is_visible()
        assert captions()==desktop, (width,height,captions())
        assert page.locator('#view-faceOpacity').input_value()==val
    assert groups()==opened and framing()==changed
    page.keyboard.press('Escape')
    assert panel.is_hidden() and inspector.is_visible() and scroll(inspector)==0
    assert page.locator('#structureName').text_content()==page.locator('#vertices .chosen').text_content()=='Alt'
    assert page.locator('#study details').first.evaluate('d=>d.open')
    assert trigger.evaluate('b=>b===document.activeElement')
    page.close()
    print('Desktop editor, selector changes, independent scroll, focus and responsive handoff passed')


def check_settings_camera(browser,url):
    page = browser.new_page(has_touch=True, reduced_motion='reduce')
    drawing, panel = page.locator('#drawing'), page.locator('#viewPanel')
    def state():
        return panel.evaluate("""panel=>{
          const $=s=>document.querySelector(s)
          let opacity=1
          for(let e=panel;e;e=e.parentElement) opacity*=+getComputedStyle(e).opacity
          return {hidden:panel.hidden,scroll:panel.scrollTop,opacity,sheet:$('#operations').dataset.sheet,
                  groups:[...panel.querySelectorAll('details')].map(d=>[d.open,d.className]),
                  sensitivity:$('#view-sensitivity').value,expanded:$('#viewToggle').ariaExpanded,hash:location.hash}
        }""")
    def camera():
        return drawing.evaluate("async d=>{await new Promise(requestAnimationFrame);return [d.dataset.pose,d.dataset.zoom]}")
    def centre(selector):
        return page.locator(selector).first.evaluate("""el=>{
          const r=el.getBoundingClientRect()
          return [r.left+r.width/2,r.top+r.height/2]
        }""")
    for w,h in [(402,681),(874,402),(1440,900)]:
        page.set_viewport_size(dict(width=w,height=h))
        page.goto(url+f'?settings={w}'+('#operations=id-sum.dual-sum&projection=nested&system=categorical'
                                      if w==402 else ''))
        page.locator('#vertices .chosen').wait_for()
        compact = page.locator('#operations.compact').count()
        page.locator('#viewToggle').tap()
        if not compact:
            panel.evaluate("p=>p.querySelectorAll('details').forEach(d=>d.open=true)")
        else:
            page.locator('#viewGroups summary').and_(page.get_by_text('Camera', exact=True)).tap()
        slider = page.locator('#view-sensitivity')
        slider.press('ArrowRight')
        panel.evaluate('p=>p.scrollTop=p.scrollHeight')
        before = state()
        assert not before['hidden'] and before['opacity']==1 and before['expanded']=='true', before
        assert abs(before['scroll']-panel.evaluate('p=>p.scrollHeight-p.clientHeight'))<=1
        r = drawing.bounding_box()
        empty = (r['x']+16,r['y']+64)
        for target in [None,'.spaceToolbar','#vertices .chosen','#skeleton circle.selected','#geometry .hit[tabindex="0"]',
                       '#gizmo button span:first-child']:
            drawing.press('Home')
            pose = camera()[0]
            if target == '.spaceToolbar':
                left = page.locator('.chartDock').bounding_box()
                right = page.locator('.cameraTools').bounding_box()
                x = (left['x'] + left['width'] + right['x']) / 2
                y = centre(target)[1]
                assert left['x'] + left['width'] < x < right['x']
            else:
                x,y = centre(target) if target else empty
            page.mouse.move(x,y)
            page.mouse.down()
            assert state()==before, (w,target,'press')
            page.mouse.move(x+34,y-20,steps=3)
            assert camera()[0]!=pose and state()==before, (w,target,'drag')
            page.mouse.up()
            assert state()==before, (w,target,'release',state())
        page.mouse.move(*empty)
        for held in (False,True):
            zoom = camera()[1]
            if held:
                page.mouse.down()
            page.mouse.wheel(0,-120)
            page.wait_for_function("z=>document.querySelector('#drawing').dataset.zoom!==z",arg=zoom)
            if held:
                page.mouse.up()
            assert state()==before
        # A pinch can start on different surfaces. A compatibility click
        # after the last release must not dismiss settings or activate a dot.
        zoom = camera()[1]
        drawing.evaluate("""d=>{
          const vertex=d.querySelector('circle.selected')
          const send=(el,type,id,x)=>el.dispatchEvent(new PointerEvent(type,{
            pointerId:id,pointerType:'touch',bubbles:true,clientX:x,clientY:200}))
          send(d,'pointerdown',1,40)
          send(vertex,'pointerdown',2,140)
          send(vertex,'pointermove',2,190)
          send(d,'pointerup',1,40)
          send(vertex,'pointerup',2,190)
          vertex.dispatchEvent(new MouseEvent('click',{bubbles:true,detail:1}))
          send(d,'pointerdown',3,80)
          send(d,'pointercancel',3,80)
        }""")
        assert float(camera()[1])>float(zoom) and state()==before
        page.touchscreen.tap(*empty)
        panel.wait_for(state='hidden')
        page.locator('#viewToggle').tap()
        page.locator('#viewClose').tap()
        assert panel.is_hidden()
    page.close()
    print('Camera gestures, settings continuity and outside taps passed')


def reject(check, *args):
    try:
        check(*args)
    except AssertionError:
        return
    raise AssertionError(f"{check.__name__} missed an injected regression")


def check_title(browser,url):
    page=browser.new_page(viewport=dict(width=402,height=681),reduced_motion='no-preference',color_scheme='dark')
    page.goto(url)
    page.locator('#vertices .chosen').wait_for()
    handle=page.locator('#sheetHandle')
    page.evaluate("document.fonts.ready")
    page.evaluate("Promise.all(document.getAnimations().map(a=>a.finished))")
    def sample():
        return page.evaluate("""()=>{
          const $=s=>document.querySelector(s), box=s=>$(s).getBoundingClientRect()
          const name=box('#structureName'),sheet=box('#sheet'),css=getComputedStyle($('#structureName'))
          return [parseFloat(css.fontSize),name.left,name.top-sheet.top,innerHeight-sheet.top,
                  box('#meaning').top-sheet.top,+getComputedStyle($('#sheetHandle span')).opacity,
                  box('#drawing').toJSON(),box('#formulaArrow').x,
                  box('#formulaArrow').y-sheet.y,parseFloat(getComputedStyle($('#formula')).fontSize)]
        }""")
    first=sample()
    travel=page.evaluate("innerHeight-document.querySelector('#space').getBoundingClientRect().bottom")-first[3]
    assert first[0]>0 and first[5]==0 and handle.text_content()=='Apply',first
    def expanding(samples):
        # One heading follows the sheet on the way up and back down.
        assert all(a[0]<b[0] and a[2]<b[2] for a,b in zip(samples,samples[1:])), samples
    drag=[first]
    if browser.browser_type.name=='chromium':
        session=page.context.new_cdp_session(page)
        obj=session.send('Runtime.evaluate',{'expression':"document.getElementById('sheetHandle')"})['result']
        node=session.send('Accessibility.getPartialAXTree',{'objectId':obj['objectId']})['nodes'][0]
        assert node['name']['value']=='Apply' and node['description']['value']=='F a × F b → F (a × b)'
        session.detach()
    b=handle.bounding_box()
    x,y=b['x']+80,b['y']+18
    page.mouse.move(x,y)
    page.mouse.down()
    for dy in (24,65,113,65,24):
        page.mouse.move(x,y-dy)
        s=sample()
        drag.append(s)
        assert abs(s[1]-first[1])<.2 and first[2]<s[2]<s[4],s
        assert abs(s[4]-first[4])<.2 and s[5:7]==first[5:7],s
        assert s[7]<=first[7]+.2 and s[8]>first[8] and first[9]<=s[9],s
    expanding(drag[:4])
    expanding(drag[:2:-1])
    reject(expanding, [first,drag[1],drag[1]])
    page.mouse.move(x,y)
    page.mouse.up()
    page.keyboard.press('Escape')
    page.evaluate("Promise.all(document.getAnimations().map(a=>a.finished))")
    # Sample the native sheet transition without relying on wall-clock sleeps.
    def midway(button):
        page.evaluate("""button=>{
          document.getElementById(button).click()
          for (const a of document.querySelector('#sheet').getAnimations()) {
            a.pause()
            a.currentTime=a.effect.getTiming().duration*.4
          }
        }""",button)
        s=sample()
        t=(s[3]-first[3])/travel
        assert 0<t<1 and abs(s[4]-first[4])<.2 and s[5:7]==first[5:7],s
        return s
    opened=midway('sheetHandle')
    closed=midway('sheetClose')
    expanding([first,closed,opened])
    assert first[8]<closed[8]<opened[8] and first[7]>=closed[7]>opened[7],(closed,opened)
    page.evaluate("document.getAnimations().forEach(a=>a.finish())")
    assert abs(sample()[0]-first[0])<.01
    handle.press('Enter')
    page.evaluate("Promise.all(document.getAnimations().map(a=>a.finished))")
    assert sample()[0]>opened[0] and page.get_by_role('heading',name='Apply',exact=True).count()==1
    assert handle.get_attribute('aria-description') is None
    assert page.locator('#formula').aria_snapshot().count('F a × F b → F (a × b)')==1
    assert page.locator('#structureName').evaluate("""el=>{
      const selection=getSelection()
      selection.selectAllChildren(el)
      return selection.toString()
    }""")=='Apply'
    page.close()
    print('One native heading follows sheet travel, reversals and interrupted snaps')


def sample_motion(page, probe):
    """Measure every 16 ms frame of the real DOM exchange, even on a busy host."""
    page.clock.pause_at(page.evaluate("Date.now()/1000 + 2"))
    try:
        page.evaluate("""() => {
          window.motionDone = false
          window.motionProbe = (""" + probe + """)().finally(() => { window.motionDone = true })
        }""")
        for _ in range(64):
            page.clock.run_for(256)
            if page.evaluate("window.motionDone"):
                return page.evaluate("window.motionProbe")
        raise AssertionError("Motion probe exceeded 16 seconds")
    finally:
        page.clock.resume()


def check_preview(page):
    page.clock.install()
    sizes = [(320,568),(375,667),(402,681),(402,699),(402,700),(402,874),
             (568,320),(756,352),(874,402),(768,1024)]
    for i,(w,h) in enumerate(sizes):
        # Each visit writes 16 shared URLs. Stay under WebKit's history limit.
        if i%4==0:
            open_operations(page, f"preview={i}", (w,h))
            page.locator('[data-projection=nested]').click()
        else:
            page.set_viewport_size(dict(width=w,height=h))
        page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
        # Playwright's animation clock can advance two synthetic frames
        # before WebKit delivers the native ResizeObserver callback. Check
        # the measured stop, independent of the sheet state under test.
        page.wait_for_function("""([width,height]) => {
          const el=id=>document.getElementById(id)
          const stop=Number(el('sheet').style.getPropertyValue('--full-stop'))
          const expected=el('operations').getBoundingClientRect().height-el('sheetBar').offsetHeight-1
          return innerWidth===width && innerHeight===height && Math.abs(stop-expected)<.1
        }""", arg=[w,h],timeout=5000)
        if (w,h) in [(756,352),(874,402)]:
            assert page.locator('#operations').get_attribute('data-sheet')=='preview',(w,h)
            assert page.locator('#sheet').bounding_box()['y'] >= page.locator('#selectors').evaluate('e=>e.getBoundingClientRect().bottom')
        else:
            page.locator('#sheetHandle').tap()
        # Changing a node from the open summary must not collapse the surface.
        result = page.evaluate("""() => {
          const $ = s=>document.querySelector(s), rect=s=>$(s).getBoundingClientRect()
          const stage=rect('#space'), sheet=rect('#sheet')
          const pose=()=>JSON.stringify([rect('#drawing'),rect('#gizmo'),$('#drawing').dataset.pose])
          const fixed=pose()
          if (innerHeight>innerWidth ? Math.abs(sheet.top-stage.bottom)>.2 : sheet.left<stage.right-.2)
            return ['stage',stage,sheet]
          if (getComputedStyle($('#sheetHandle span')).opacity!='0' || rect('#study').height)
            return 'extra content'
          const seen=new Set()
          const arrow=rect('#formulaArrow')
          for (const b of document.querySelectorAll('#vertices button:not([hidden])')) {
            b.click()
            if ($('#operations').dataset.sheet!=='preview' || sheet.top!==rect('#sheet').top ||
                fixed!==pose()) return 'reopened'
            const name=$('#structureName').textContent
            seen.add(name)
            const pos=rect('#formulaArrow')
            if(Math.abs(arrow.left-pos.left)>.2 || Math.abs(arrow.top-pos.top)>.2)
              return [name,'arrow moved',arrow,pos]
            if ($('#copyFormula').dataset.copy!==$('#equation').textContent) return 'copy'
            const gap=rect('#copyFormula svg').left-rect('#equation').right
            if(gap<8 || Math.abs(rect('#copyFormula').right-rect('#derived').right)>.2 ||
               Math.abs(rect('#meaning').left-rect('#equation').left)>.2)
              return [name,'formula alignment',gap]
            if (rect('#equation').bottom+26.5>innerHeight) return [name,'orbit clearance']
            for (const s of ['#structureName','#classLink','#meaning','#equation']) {
              const r=rect(s)
              if (r.top<sheet.top || r.bottom>innerHeight || r.left<sheet.left ||
                  r.right>sheet.right || $(s).scrollWidth>$(s).clientWidth+1)
                return [name,s,r]
            }
          }
          return seen.size
        }""")
        assert result==16,(w,h,result)
        if (w,h) in [(320,568),(568,320),(402,681)]:
            # Follow a full exchange inside the clip of the open summary.
            page.locator('#vertices [data-point="id-product.id-product"]').evaluate("b=>b.click()")
            result=sample_motion(page, """async()=>{
              const $=s=>document.querySelector(s)
              const bounds=s=>$(s).getBoundingClientRect()
              const deadline = performance.now() + 10000
              const frame = () => {
                if (performance.now() > deadline) throw Error('Summary motion did not settle')
                return new Promise(requestAnimationFrame)
              }
              const set=(key,value)=>{
                const input=$('#view-'+key)
                input.value=value
                input.dispatchEvent(new Event('input',{bubbles:true}))
              }
              // Exercise real motion without racing a change of media query.
              // Leave enough samples near the peak even on loaded runners.
              set('transitions','On')
              set('speed',.5)
              await frame()
              await frame()
              const start=bounds('#formulaArrow')
              $('#vertices [data-point="dual-sum.dual-product"]').click()
              let peak=0, frames=0, clearance=Infinity
              do {
                await frame()
                frames++
                const b=bounds('.expression.outer'), arrow=bounds('#formulaArrow')
                const floor=Math.min(innerHeight,bounds('#inspector').bottom)
                if(Math.abs(arrow.x-start.x)>.2 || Math.abs(arrow.y-start.y)>.2)
                  return ['arrow moved',start,arrow]
                clearance=Math.min(clearance,floor-b.bottom)
                peak=Math.max(peak,b.bottom-bounds('#equation').bottom)
              } while($('#drawing').classList.contains('moving'))
              set('speed',1)
              set('transitions','System')
              if(clearance<2) return ['orbit clearance',clearance]
              if(peak<=18) return ['missed crossing',peak,frames]
              if($('#operations').dataset.sheet!=='preview') return 'closed preview'
            }""")
            assert result is None,(w,h,result)
        if w==402 and h==681:
            page.locator('#vertices [data-point="id-product.id-product"]').evaluate("b=>b.click()")
            page.evaluate("""() => {
              window.stops=[]
              new MutationObserver(records=>stops.push(...records.map(r=>r.oldValue)))
                .observe(document.querySelector('#operations'),{
                  attributeFilter:['data-sheet'],attributeOldValue:true
                })
            }""")
            for name in ['Alt','Apply']:
                page.get_by_text(name,exact=True).and_(page.locator('#vertices button')).tap()
                assert page.locator('#structureName').text_content()==name
                assert page.locator('#operations').get_attribute('data-sheet')=='preview'
            assert page.evaluate('stops.every(s=>s==="preview")')
        page.locator('#sheetClose').tap()
        page.locator('[data-axis="3"][aria-pressed=false]').tap()
        assert page.locator('#operations').get_attribute('data-sheet')=='collapsed'
    print('Stable operation previews and unclipped summaries across phone and tablet sizes passed')


def check_disclosures(browser,url):
    page = browser.new_page(viewport=dict(width=402,height=681), reduced_motion='reduce')
    page.goto(url)
    page.locator('#vertices .chosen').wait_for()
    for w,h in [(402,681),(568,320),(320,568),(768,1024),(1440,960)]:
        page.set_viewport_size(dict(width=w,height=h))
        page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
        if page.locator('#operations.compact').count():
            page.locator('#sheetHandle').press('ArrowUp')
            page.locator('#sheetHandle').press('ArrowUp')
        buttons = page.locator('#inspector .copy:visible')
        positions = buttons.evaluate_all("""els=>els.map(e=>{
          const r=e.getBoundingClientRect(),icon=e.querySelector('svg').getBoundingClientRect()
          return [r.right,icon.left+icon.width/2]
        })""")
        assert len(positions)==3 and all(max(xs)-min(xs)<.2 for xs in zip(*positions)), (w,h,positions)
        references = page.locator('#study summary',has_text='References')
        references.press('Enter')
        # Apply cites its laws and pairing. Provider links stay with the definitions.
        links = references.locator('..').get_by_role('link')
        assert links.count()==3 and not links.filter(has_text='Haddock').count(), (w,h)
        assert references.evaluate("""s=>{
          const style=getComputedStyle(s)
          const focus=s.getBoundingClientRect().bottom+parseFloat(style.outlineWidth)+parseFloat(style.outlineOffset)
          return focus <= s.parentElement.querySelector('a').getBoundingClientRect().top
        }"""), (w,h)
        work = 'Applicative programming with effects'
        credit = 'Conor McBride & Ross Paterson (2008) · Section 7'
        href = 'https://doi.org/10.1017/S0956796807006326'
        paper = page.get_by_role('link',name=work)
        assert paper.get_attribute('href')==href and credit in paper.text_content(), work
        # A long source title can wrap. Keep its link marker with the last word.
        assert paper.evaluate("""a=>{
          const title=document.createRange()
          title.selectNodeContents(a.firstChild)
          const last=Array.from(title.getClientRects()).at(-1)
          const marker=a.lastElementChild.getBoundingClientRect()
          return marker.top<last.bottom && last.top<marker.bottom && a.scrollWidth<=a.clientWidth+1
        }"""), (work,w,h)
        references.press('Space')
    def marker(summary):
        return summary.evaluate("""s=>{
          const icon=getComputedStyle(s,'::before')
          return [s.parentElement.open, getComputedStyle(s).listStyleType,
                  Math.sign(new DOMMatrix(icon.transform).b), parseFloat(icon.transitionDuration)]
        }""")
    def exercise(detail):
        summary = detail.locator(':scope > summary')
        label = summary.text_content()
        assert marker(summary)==[False,'none',-1,0], label
        summary.press('Enter')
        assert marker(summary)==[True,'none',1,0], label
        # A nested summary accepts keyboard input only while its parent is open.
        for child in detail.locator(':scope > div > details').all():
            exercise(child)
        summary.press('Space')
        assert marker(summary)==[False,'none',-1,0], label
    for detail in page.locator('#study > details, #study > .signature > details').all():
        exercise(detail)
    for code in page.locator('#study summary code').all():
        assert code.evaluate("e=>getComputedStyle(e).userSelect || getComputedStyle(e).webkitUserSelect")=='text'
    set_motion(page,reduced=False)
    summary = page.locator('#study summary').first
    # The application updates the sheet duration in its own media change listener.
    page.wait_for_function("""() => parseFloat(getComputedStyle(
      document.querySelector('#study summary'), '::before').transitionDuration) > 0""")
    summary.click()
    summary.press('Enter')
    page.evaluate("Promise.allSettled(document.getAnimations().map(a=>a.finished))")
    assert marker(summary)[:3]==[False,'none',-1]
    page.close()
    print('Aligned copies and reversible native keyboard disclosures passed')


def check_providers(browser,url):
    cases = [
        (320,568,'id-product.id-product','Apply','Key.Zip'),
        (402,874,'id-sum.id-product','Alt','Alternative'),
        (402,874,'dual-sum.id-product','Decide','Decidable'),
        (402,874,'dual-sum.dual-product','Filterable','Filterable'),
        (402,681,'id-sum.id-sum','Functor','MonadZip'),
        (320,568,'dual-product.id-sum','Contravariant','Contravariant'),
        (844,390,'dual-product.dual-product','Functor','Functor'),
        (1440,960,'dual-product.dual-product','Functor','Unzip'),
    ]
    # Each URL loads a fresh document at its requested size. Reuse the
    # process and immutable module cache within this read-only matrix.
    page = browser.new_page(reduced_motion='reduce')
    for i,(w,h,point,primary,destination) in enumerate(cases):
        page.set_viewport_size(dict(width=w,height=h))
        load_cube(page, url+f'?provider={i}#operations='+point)
        assert page.locator('#vertices .chosen').get_attribute('data-point') == point
        if page.locator('#operations.compact').count():
            page.locator('#sheetHandle').press('ArrowUp')
            page.locator('#sheetHandle').press('ArrowUp')
        link=page.locator('#classLink button')
        assert link.get_attribute('data-go')==primary and primary in link.get_attribute('aria-label')
        title=page.locator('#structureName').text_content()
        assert link.text_content()==('Haskell class' if primary==title else primary)
        operation=page.locator('#study .signature').first
        operation.locator('summary').first.press('Enter')
        links=operation.locator('.providers button')
        ids=links.evaluate_all('els=>els.map(e=>e.dataset.go)')
        assert ids[0]==primary and destination in ids and len(set(ids))==len(ids)
        canonical = primary in ('Functor','Contravariant')
        assert operation.locator('.providers.canonical button').count()==int(canonical)
        if point in ('id-sum.id-sum','dual-product.dual-product'):
            assert ids==['Functor','MonadZip','Unzip'],ids
            assert operation.get_by_role('heading',name='Coinciding by law').is_visible()
            assert operation.locator('dt button').evaluate_all('els=>els.map(e=>e.dataset.go)')==ids[1:]
            assert operation.locator('dd code').all_text_contents()==['munzip','unzip, unzipWith']
        else:
            assert not operation.locator('dl.providers').count()
        assert links.evaluate_all("""els=>els.every(e=>{
          const p=e.parentElement.getBoundingClientRect(),r=e.getBoundingClientRect()
          return r.left>=p.left-1 && r.right<=p.right+1 && r.height>=24 &&
            e.getAttribute('aria-label').includes(e.dataset.go)
        })"""), (w,ids)
        definitions=operation.locator('summary',has_text='Definitions and examples')
        definitions.press('Enter')
        assert operation.locator('details details h4').all_text_contents()==ids
        sources = operation.locator('details details .studyRefs a').all_text_contents()
        assert [label.split(' · ')[0] for label in sources]==ids
        definitions.press('Space')
        if primary!=destination:
            link=operation.locator(f'button[data-go="{destination}"]')
        link.press('Enter')
        assert page.locator('#details h1').text_content()==destination
        assert not page.locator('#details').get_by_text('Compatibility', exact=True).count()
        assert page.locator('.node[aria-pressed=true]').get_attribute('data-node')==destination
        assert page.evaluate("!localStorage.length && !sessionStorage.length")
    page.close()
    # A new set of providers must not shift the open unit to a different section.
    page=browser.new_page(viewport=dict(width=1440,height=960), reduced_motion='reduce')
    page.goto(url+'#operations=id-product.id-product')
    unit=page.locator('#study .signature').last
    unit.locator('summary').first.press('Enter')
    assert unit.locator('[data-go="Repeat"]').is_visible()
    page.locator('#selectors [data-axis="0"][data-value="Sum"]').click()
    page.locator('#selectors [data-axis="2"][data-value="Oplax"]').click()
    page.locator('#selectors [data-axis="3"][data-value="Sum"]').click()
    assert page.locator('#structureName').text_content()=='SumUnalt'
    assert page.locator('#classLink').text_content()=='open question'
    counit=unit.locator('[data-go="Comonad"]')
    assert counit.is_visible()
    counit.press('Enter')
    assert page.locator('#details h1').text_content()=='Comonad'
    page.close()
    print('Operation and unit providers open the corresponding class in Orion')


def check_formula(page):
    page.clock.install()
    open_operations(page, "formula")
    page.locator('[data-projection=nested]').click()
    page.locator('[data-axis="0"][data-value="Sum"]').click()
    formula = 'F a × F b → F (a + b)'
    assert page.locator('#formula').aria_snapshot().count(formula)==1
    box = page.locator('#equation').bounding_box()
    x,y = box['x'],box['y']+box['height']/2
    page.mouse.move(x+.3,y)
    page.mouse.down()
    page.mouse.move(x+box['width']-.5,y,steps=8)
    page.mouse.up()
    assert page.evaluate('getSelection().toString()')==formula
    if page.context.browser.browser_type.name=='chromium':
        page.bring_to_front()
        page.context.grant_permissions(['clipboard-read','clipboard-write'])
        page.keyboard.press('Control+c')
        page.wait_for_function('async text=>await navigator.clipboard.readText()===text',arg=formula)
        page.evaluate("navigator.clipboard.writeText('')")
        page.get_by_role('button',name='Copy formula').click()
        assert page.evaluate('navigator.clipboard.readText()')==formula
        page.context.clear_permissions()
    page.evaluate('getSelection().removeAllRanges()')
    set_motion(page,reduced=False)
    result = sample_motion(page, """async()=>{
      const $=s=>document.querySelector(s)
      const choose=name=>[...document.querySelectorAll('#vertices button')].find(b=>b.textContent===name).click()
      const deadline = performance.now() + 15000
      const tick = () => {
        if (performance.now() > deadline) throw Error('Formula motion did not settle')
        return new Promise(requestAnimationFrame)
      }
      const pos=()=>JSON.stringify($('#formulaArrow').getBoundingClientRect())
      const arrow=pos()
      const [a,b]=document.querySelectorAll('#formulaMotion .expression')
      const turn=e=>parseFloat(e.querySelector('svg').style.transform.slice(7))
      const matrix=e=>new DOMMatrix(getComputedStyle(e).transform)
      const initial=[turn(a),turn(b)]
      const bounds=e=>e.getBoundingClientRect()
      const gap=bounds($('#copyFormula svg')).left-bounds($('#equation')).right
      if(gap<8 || Math.abs(bounds($('#copyFormula')).right-bounds($('#derived')).right)>.2 ||
         Math.abs(bounds($('#meaning')).left-bounds($('#equation')).left)>.2)
        return 'formula alignment'
      for(const name of ['Decide','Alt']){
        choose(name)
        await tick()
        if(turn(a)!==initial[0]||turn(b)!==initial[1]||matrix(a).m42) return 'variance'
      }
      for(const [name,front,back,index] of [['SumUnapply',a,b,1],['Alt',b,a,2]]) {
        const target=name==='Alt'?'F a × F b → F (a + b)':'F (a × b) → F a + F b'
        choose(name)
        let crossing=false
        do {
          await tick()
          if($('#copyFormula').dataset.copy!==target || $('#equation').textContent!==target ||
             pos()!==arrow || $('#formulaArrow').textContent!=='→') return 'destination or layout'
          const frontMatrix=matrix(front)
          if(frontMatrix.m11>1 && matrix(back).m11<1 && back.style.opacity==='0') crossing=true
          if(Math.abs(frontMatrix.m41)<18 && frontMatrix.m42<21) return 'arrow clearance'
          if(bounds(front).bottom>bounds($('#study')).top+.5) return 'operation clearance'
        } while($('#drawing').classList.contains('moving'))
        if(!crossing || matrix(front).m41<=0 || matrix(back).m41>=0 ||
           turn(a)!==initial[0]+45*index || turn(b)!==initial[1]+45*index) return 'orbit '+name
      }
      choose('SumUnapply')
      while(matrix(a).m11===1 && $('#drawing').classList.contains('moving')) await tick()
      const before=a.style.transform
      choose('Alt')
      if(before!==a.style.transform) return 'interruption'
      while($('#drawing').classList.contains('moving')) await tick()
      if(pos()!==arrow || matrix(a).m11!==1 || matrix(a).m41>=0 || turn(b)!==initial[1]+180)
        return 'settled'
    }""")
    assert not result,result
    # Also let an uninterrupted exchange settle on the running clock.
    page.get_by_text('SumUnapply',exact=True).and_(page.locator('#vertices button')).evaluate("e=>e.click()")
    page.locator('#drawing:not(.moving)').wait_for(timeout=4500)
    assert page.locator('#equation').text_content() == 'F (a × b) → F a + F b'
    set_motion(page,reduced=True)
    for w,h in [(900,900),(1024,1023),(1024,1024),(1440,900),(1440,1032),
                (1920,1080),(1920,1477),(2560,1440)]:
        page.set_viewport_size(dict(width=w,height=h))
        page.locator('#theme').click()
        result=page.evaluate("""()=>{
          const $=s=>document.querySelector(s)
          const box=s=>$(s).getBoundingClientRect()
          const layout=()=>JSON.stringify(['#formula','#formulaArrow','#copyFormula','#study'].map(s=>[box(s).x,box(s).y]))
          const start=layout()
          for(const name of ['Apply','Alt','SumUndecide','SumUnapply']){
            const b=[...document.querySelectorAll('#vertices button')].find(b=>b.textContent===name)
            b.click()
            const gap=box('#copyFormula svg').left-box('#equation').right
            if(gap<8 || layout()!==start || box('#meaning').left!==box('#formula').left ||
               ['#copyType','#copyUnit'].some(s=>Math.abs(box(s).right-box('#copyFormula').right)>.2))
              return [name,gap,box('#formula')]
          }
        }""")
        assert not result,(w,h,result)
    print('Native equation, rotating tensors, interrupted orbit and fixed arrow passed')


def check_breakpoints(page):
    open_operations(page, "resize")
    page.locator('[data-axis="0"][data-value=Sum]').click()
    drawing = page.locator('#drawing')
    drawing.press("ArrowRight")
    drawing.press("+")
    def state():
        return page.evaluate("""()=>['pose','zoom'].map(k=>document.querySelector('#drawing').dataset[k])
          .concat(document.querySelector('#vertices .chosen').textContent,location.hash)""")
    fixed = state()
    assert fixed[2]=='Alt' and float(fixed[1])>1
    cases = [(1024,1023,'side'),(1024,1024,'side'),(1024,1025,'side'),(900,900,'side'),
             (820,900,'side'),(819,900,'stack'),(768,1024,'stack'),(820,900,'side'),
             (900,548,'side'),(900,547,'compact'),(874,402,'compact'),(756,352,'compact'),
             (559,340,'compact'),(512,402,'compact'),(511,402,'stack'),(402,874,'stack'),(1440,900,'side')]
    for w,h,expected in cases:
        page.set_viewport_size(dict(width=w,height=h))
        page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
        mode = page.evaluate("""()=>{
          const box=s=>document.querySelector(s).getBoundingClientRect()
          const stage=box('#space'), selectors=box('#square')
          if(document.documentElement.scrollHeight>innerHeight+1 ||
             stage.right>innerWidth+.1 || stage.bottom>innerHeight+.1) return 'overflow'
          if(!box('#sheetHandle').height) return stage.width>=480 && selectors.width>=340?'side':'cramped'
          return selectors.top>=stage.bottom-.1?'stack':'compact'
        }""")
        assert mode==expected and state()==fixed,(w,h,mode,state())
    print('Sidebar, stacked controls and short-window sheet keep the same selection, orbit and zoom')


def check_partial_overlap(page):
    open_operations(page, "compass-fade")
    page.locator('.current .dial').click()
    page.locator('[data-axis="3"][data-value=Sum]').click()
    # Isolate this pair. At narrow widths a second name can enter the
    # clearance zone just as SumApply fades, keeping the compass dim.
    labels = page.locator('#view-labels')
    labels.select_option('Selected', force=True)
    for w,h in [(402,681),(375,667),(320,568)]:
        page.set_viewport_size(dict(width=w,height=h))
        page.locator('#drawing').press('Home')
        page.mouse.move(w//2,165)
        page.mouse.down()
        samples=[]
        for dy in (108,112,116,120,112):
            page.mouse.move(w//2,165+dy)
            samples.append(page.evaluate(r"""async()=>{
              await new Promise(requestAnimationFrame)
              const name=document.querySelector('#vertices .chosen')
              const tip=document.querySelector('#gizmo [data-dim="1"][data-sign="1"] span:last-child')
              if(name.textContent!=='SumApply' || tip.textContent!=='Dom.\nDual') throw Error('wrong labels')
              const a=name.getBoundingClientRect(), b=tip.getBoundingClientRect()
              return [+getComputedStyle(name).opacity, +getComputedStyle(tip).opacity,
                      Math.min(a.right,b.right)-Math.max(a.left,b.left),
                      Math.min(a.bottom,b.bottom)-Math.max(a.top,b.top)]
            }"""))
        page.mouse.up()
        # Font metrics affect coverage. At 112px the tip should still
        # yield as much as at 108px, despite the cube name fading.
        ink,low,dx,dy=samples[1]
        assert dx>6 and dy>6 and .4<ink<.65 and samples[0][0]>.7,(w,h,samples)
        assert abs(low-samples[0][1])<.03 and low<.3,(w,h,samples)
        # Recover gradually, then retrace the fade on reversal.
        assert low<samples[2][1]<samples[3][1] and samples[3][1]>.65,(w,h,samples)
        assert abs(samples[4][1]-low)<.01,(w,h,samples)
    labels.select_option('All', force=True)


def check_overlaps(page):
    open_operations(page, "overlap")
    page.mouse.move(1,1)
    for w,h in [(402,681),(756,352)]:
        page.set_viewport_size(dict(width=w,height=h))
        page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
        result=page.evaluate(r"""()=>{
          const $=s=>document.querySelector(s), all=s=>[...document.querySelectorAll(s)]
          const key=k=>$('#drawing').dispatchEvent(new KeyboardEvent('keydown',{key:k,cancelable:true}))
          const turn=(i,j)=>{
            key('Home')
            for(let n=0;n<j;n++)key('ArrowUp')
            for(let n=0;n<i;n++)key('ArrowRight')
          }
          const opacity=el=>+getComputedStyle(el).opacity
          const chart=c=>{ if($('#chartPicker').dataset.system!==c) $('.current .dial').click() }
          const select=(pr,tensor,c)=>{
            $('[data-projection='+pr+']').click()
            $('[data-axis="3"][data-value='+tensor+']').click()
            chart(c)
          }
          // Deliberately overlap the actual boxes. A pass must come from
          // contrast, never from moving a name out of the test region.
          const check=(i,j,name,other)=>{
            turn(i,j)
            const find=text=>all('#vertices button,#gizmo button span:last-child').find(el=>el.textContent===text)
            const a=find(name), b=find(other)
            const first=a.getBoundingClientRect(), second=b.getBoundingClientRect()
            const dx=Math.min(first.right,second.right)-Math.max(first.left,second.left)
            const dy=Math.min(first.bottom,second.bottom)-Math.max(first.top,second.top)
            const near=b.closest('#gizmo') || +a.style.zIndex>+b.style.zIndex ? a : b
            const far=near===a ? b : a
            // A centre-plane name now has about 82% contrast, while
            // the compass must still yield to its full measured box.
            const minimum = far.closest('#gizmo') ? .82 : .95
            if(dx<12 || dy<7 || opacity(near)<minimum || opacity(far)>.08)
              return [name,other,dx,dy,opacity(near),opacity(far)]
          }
          let error
          if(innerWidth===402){
            select('nested','Sum','operational')
            error=check(32,6,'SumUndecide','SumDivise')
          }else{
            select('cube','Sum','operational')
            error=check(20,1,'SumUndecide','SumAlt')
            select('cube','Sum','categorical')
            error ||= check(0,5,'SumUndivise','Cod.\nId')
          }
          if(error)return error
          for(const pr of ['nested','cube'])for(const tensor of ['Product','Sum'])
            for(const c of ['operational','categorical']){
              select(pr,tensor,c)
              key('Home')
              const state=()=>all('#vertices button:not([hidden]),#gizmo button span:last-child')
                .map(el=>[el.style.transform,opacity(el)])
              const initial=JSON.stringify(state())
              for(let n=0;n<35;n++) {
                key('ArrowRight')
                if(!state().every(([,a])=>a>=0 && a<=1))return 'invalid alpha'
              }
              key('Home')
              if(initial!==JSON.stringify(state()))return 'history-dependent name'
            }
        }""")
        assert result is None,(w,h,result)
    print('Nonadjacent names, compass priority and repeatable full turns passed')


def check_stage(page):
    open_operations(page, "stage")
    header = None
    for w,h in [(320,568),(568,320),(402,681),(402,699),(402,700),(402,874),
                (756,352),(874,402),(768,1024),(900,900),(1024,768),(1024,1023),
                (1024,1024),(1440,900),(1440,1032),(1920,1080),(1920,1477),(2560,1440)]:
        page.set_viewport_size(dict(width=w,height=h))
        page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
        info = page.evaluate("""() => {
          const box = e=>e.getBoundingClientRect()
          const nav = [...document.querySelectorAll('.top nav button')]
          const top = box(document.querySelector('.top'))
          const header = ['.brand','nav','.actions'].map(s=>box(document.querySelector(s)))
          const stage = box(document.querySelector('#space'))
          const canvas = box(document.querySelector('#drawing'))
          const error = message => ({error:message})
          if (document.querySelector('#operations.stacked')) {
            const toolbar=box(document.querySelector('.spaceToolbar'))
            const controls=box(document.querySelector('#selectors'))
            if (Math.abs(toolbar.left-controls.left)>.2 || Math.abs(toolbar.right-controls.right)>.2)
              return error('toolbar gutters')
          }
          if (header.some((r,i)=>r.left<(i?header[i-1].right:0) || r.right>innerWidth+.1 ||
              Math.abs(r.top+r.bottom-top.top-top.bottom)>1.1)) return error('header overlap')
          if (nav.map(b=>b.id).join()!=='toOperations,toOrion,toGemini,toFrontier' ||
              nav.map(b=>b.textContent.trim()).join()!=="Atlas,Orion,Gemini,Frontier" || nav.some(b=>!b.textContent.trim() ||
              b.scrollWidth>b.clientWidth+1 || (innerWidth<=780 &&
              (parseFloat(getComputedStyle(b).fontSize)<11 || box(b.querySelector('svg')).width<18))))
            return error('navigation')
          const frontier=nav.at(-1).querySelector('svg')
          const [horizon,star]=[...frontier.querySelectorAll('path')].map(p=>p.getBBox())
          if(!star || horizon.width<18 || star.height<10 || star.y+star.height>horizon.y ||
             Math.abs(star.x+star.width/2-12)>.1)return error('Frontier rising star')
          if (Math.abs(canvas.left+canvas.right-stage.left-stage.right)>.1 ||
              Math.abs(canvas.top+canvas.bottom-stage.top-stage.bottom)>.1 ||
              document.documentElement.scrollHeight>innerHeight+1) return error('stage')
          const tools = [...document.querySelectorAll('.spaceToolbar > *')].map(box)
          if (tools.some((b,i)=>b.left < (i ? tools[i-1].right : stage.left) || b.right>stage.right))
            return error('toolbar overlap')
          return {header:header.concat(nav.map(box)).map(r=>[r.x,r.y,r.width,r.height]),
              x:Math.round((tools[0].right + tools[1].left)/2),top:stage.top+3,bottom:stage.bottom-5}
        }""")
        assert 'error' not in info,(w,h,info)
        if w==402:
            if header:
                assert header==info['header'],(h,header,info)
            header=info['header']
        if w not in [320,402,756,1920] or h in [699,700]:
            continue
        drawing=page.locator('#drawing')
        reset=page.locator('#cameraReset')
        assert reset.locator('svg').count()==1 and reset.text_content()=='Reset'
        page.mouse.move(0,0)
        assert reset.evaluate("b=>b.classList.contains('home') && +getComputedStyle(b).opacity<1")
        drawing.press('+')
        assert reset.evaluate("b=>!b.classList.contains('home') && +getComputedStyle(b).opacity===1")
        drawing.press('0')
        before=drawing.get_attribute('data-pose')
        radius=drawing.get_attribute('data-radius')
        for y in [info['top'],info['top']+18,info['bottom']]:
            x=info['x']
            page.mouse.move(x,y)
            page.mouse.down()
            page.mouse.move(x+25,y,steps=3)
            page.mouse.up()
            page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
            assert drawing.get_attribute('data-pose')!=before,(w,h,x,y)
            assert drawing.get_attribute('data-radius')==radius
            assert reset.evaluate("b=>!b.classList.contains('home')")
            reset.click()
            assert reset.evaluate("b=>b.classList.contains('home')")
            assert drawing.get_attribute('data-pose')==before
        assert page.locator('#operations').get_attribute('data-sheet')==('preview' if w==756 else 'collapsed')
    print('Compact navigation, stable browser-chrome resizing and full-stage orbit passed')


def check_small_controls(page):
    open_operations(page, "small", (568,320))
    page.locator('[data-projection=nested]').tap()
    for chart in ['operational','categorical']:
        if page.locator('#chartPicker').get_attribute('data-system') != chart:
            page.locator('.current .dial').tap()
        for axis in range(4):
            for side in [1,0]:
                inactive = page.locator(f'[data-axis="{axis}"][aria-pressed=false]')
                label = inactive.get_attribute('aria-label')
                rect = inactive.bounding_box()
                assert rect['width'] >= 24 and rect['height'] >= 38, rect
                x = rect['x'] + (rect['width'] - 2 if side else 2)
                page.touchscreen.tap(x, rect['y'] + rect['height']/2)
                selected = page.locator(f'[data-axis="{axis}"][aria-pressed=true]')
                assert selected.get_attribute('aria-label') == label
                assert page.locator('#operations').get_attribute('data-sheet') == 'collapsed'
    page.locator('.current .dial').tap()
    page.set_viewport_size(dict(width=390,height=844))
    page.locator('[data-axis="3"][data-value=Sum]').tap()
    page.mouse.move(1,1)
    page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
    def name(s):
        return page.get_by_text(s,exact=True).and_(page.locator('#vertices button'))
    def alpha(el):
        return el.evaluate("el=>+getComputedStyle(el).opacity")
    near, rear = name('SumAlt'), name('SumUnalt')
    assert .6 < alpha(rear) < alpha(near) and alpha(near) > .9, (alpha(near),alpha(rear))
    position = rear.bounding_box()
    rear.focus()
    assert rear.bounding_box() == position
    assert page.locator('#operations').get_attribute('data-sheet') == 'collapsed'
    rear.blur()
    for width,height in [(320,568),(402,681),(756,352)]:
        page.set_viewport_size(dict(width=width,height=height))
        for chart in ['operational','categorical']:
            if page.locator('#chartPicker').get_attribute('data-system') != chart:
                page.locator('.current .dial').tap()
            page.mouse.move(1,1)
            page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
            # At home the four near names occupy separate boxes in either chart.
            assert page.evaluate("""()=>{
              const dots=[...document.querySelectorAll('#skeleton circle[data-layer=Sum]')]
              const near=dots.filter(dot=>+dot.style.getPropertyValue('--depth')>0)
              const names=near.map(dot=>document.querySelector('#vertices [data-point="'+dot.dataset.point+'"]'))
              if(names.length!==4 || names.some(el=>+getComputedStyle(el).opacity<.82)) return false
              const boxes=names.map(el=>el.getBoundingClientRect())
              return boxes.every(a=>boxes.every(b=>a===b ||
                a.bottom<=b.top || b.bottom<=a.top || a.right<=b.left || b.right<=a.left))
            }"""),(width,height,chart)
    print("Landscape touch edges and inner label depth contrast passed")


def check_switches(page):
    open_operations(page, "switches", (320,568), reduced=False)
    # Probe the actual clip paths at the join. At every sample each point
    # belongs to exactly one caption, even with two unequal word lengths.
    assert page.evaluate("""() => {
      return [...document.querySelectorAll('#selectors .current .binary,#selectors .tensors .binary')].every(g=>{
        const labels = [...g.querySelectorAll('button > span')]
        const box = g.getBoundingClientRect(), x = box.x + box.width/2, y = box.y + box.height/2
        const old = g.style.getPropertyValue('--position')
        const edge = Math.min(...labels.map(l=>l.getBoundingClientRect().width/2))-1
        for (const l of labels) l.style.pointerEvents='auto'
        try {
          for (const p of [.4,.5,.6]) {
            g.style.setProperty('--position',p)
            for (const d of [-edge,-2,2,edge]) {
              const hit = document.elementsFromPoint(x+d,y).filter(el=>labels.includes(el))
              if (hit.length!==1 || (p===.5 && hit[0]!==labels[Number(d<0)])) return false
            }
          }
          return true
        } finally {
          g.style.setProperty('--position',old)
          for (const l of labels) l.style.removeProperty('pointer-events')
        }
      })
    }""")
    for selector in ["#projectionPicker", ".tensors [data-dim='0']", ".current [data-dim='1']"]:
        group = page.locator(selector)
        button = group.locator("button[aria-pressed=false]")
        name = button.get_attribute("aria-label")
        box = button.bounding_box()
        x, y = box["x"] + box["width"]/2, box["y"] + box["height"]/2
        page.mouse.move(x, y)
        page.mouse.down()
        page.wait_for_function("""s => {
          const p = +document.querySelector(s).style.getPropertyValue('--position')
          return p > 0 && p < 1
        }""", arg=selector, timeout=2000)
        assert button.get_attribute("aria-label") == name
        page.mouse.move(x + box["width"], y)
        page.mouse.move(x, y)
        page.mouse.up()
        assert button.get_attribute("aria-label") == name
    # Let the real pointer cancellation finish before changing media.
    page.wait_for_function("""() => document.querySelector('#projectionPicker')
        .style.getPropertyValue('--position') === '0'""", timeout=2000)
    assert page.locator('#operations').get_attribute('data-sheet') == 'collapsed'
    set_motion(page, reduced=True)
    for width, height, short in [(320,568,True),(402,681,True),(402,874,True),(568,320,True),
                                 (1024,768,True),(1366,900,False),(1440,960,False),(1800,900,False)]:
        page.set_viewport_size(dict(width=width,height=height))
        page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
        def tracks():
            return page.locator('#selectors .current .choice,#selectors .tensors .choice').evaluate_all(
                "els=>els.map(e=>{const r=e.getBoundingClientRect();return [r.x,r.width]})")
        layout = tracks()
        assert layout[:2]==layout[2:], (width,layout)
        for word in ('Covariant','Contravariant'):
            variance = page.locator(f'.current [data-value={word}]')
            variance.click()
            suffix = variance.locator('.suffix')
            assert suffix.is_visible() != short, (width,word)
            assert suffix.evaluate("s=>getComputedStyle(s).backgroundColor === 'rgba(0, 0, 0, 0)'")
            assert tracks()==layout
            assert variance.evaluate("""b=>{
              const r=b.getBoundingClientRect(), text=b.querySelector('span').getBoundingClientRect()
              return Math.min(text.left-r.left,r.right-text.right)>=3
            }"""), (width,word)
        for _ in range(2):
            page.locator('.current .dial').click()
            assert tracks()==layout
        for selector in ["#projectionPicker", ".current .choice", ".tensors [data-dim='3']"]:
            group = page.locator(selector).first
            selected = group.locator("button[aria-pressed=true]")
            name = selected.get_attribute('aria-label')
            label = selected.locator('svg' if selector=='#projectionPicker' else ':scope > span').bounding_box()
            # The selected label can stay selected even when an overlay eats
            # the click. Listen on the actual button, after capture handlers.
            probe = selected.evaluate_handle("""button => {
                let hits = 0
                const record = event => { if (event.isTrusted) hits++ }
                button.addEventListener('click', record)
                return {
                    read() { const n = hits; hits = 0; return n },
                    stop() { button.removeEventListener('click', record) }
                }
            }""")

            def click_label(fraction):
                page.mouse.click(label["x"]+label["width"]*fraction,label["y"]+label["height"]/2)
                assert selected.get_attribute('aria-label') == name, (width,name,fraction)
                return probe.evaluate("p => p.read()")

            if width == 320 and selector == "#projectionPicker":
                blocker = page.evaluate_handle("""() => {
                    const cover = document.body.appendChild(document.createElement('div'))
                    cover.style.cssText = 'position:fixed;inset:0;z-index:2147483647;pointer-events:auto'
                    return cover
                }""")
                try:
                    assert click_label(.5) == 0, "control failed to block the selected button"
                finally:
                    blocker.evaluate("cover => cover.remove()")
                    blocker.dispose()
            for fraction in [.03, .5, .97]:
                assert click_label(fraction) == 1, ("missed selected button",width,name,fraction)
            probe.evaluate("p => p.stop()")
            probe.dispose()
        assert page.locator('#operations').get_attribute('data-sheet')=='collapsed' or width>1000
    print("Switch hit areas, responsive captions, cancellation and complementary wipes passed")


def check_switch_spring(browser, url):
    # A delayed first frame can cover the entire spring. Use an isolated
    # page so the native pointer and slide checks keep the browser clock.
    page = browser.new_page(viewport=dict(width=320, height=568), has_touch=True,
                            reduced_motion="no-preference")
    page.clock.install(time=1000000000)
    page.clock.pause_at(1000000001)
    try:
        fresh_document(page, url + "?spring")
        page.evaluate("document.fonts.ready")
        page.clock.run_for(64)
        group = page.locator("#projectionPicker")

        def toggle():
            group.evaluate("g => g.querySelector('[aria-pressed=false]').click()")

        def sample():
            return group.evaluate("""g => ({
              position: Number.parseFloat(g.style.getPropertyValue('--position')),
              geometry: [g,...g.querySelectorAll('svg,span')].map(n=>n.getBoundingClientRect().toJSON()),
              opacity: [...g.querySelectorAll('svg')].map(s=>+getComputedStyle(s).opacity),
              sheet: document.querySelector('#operations').dataset.sheet
            })""")

        initial = sample()
        assert initial['position'] == 0 and len(initial['opacity']) == 2, initial

        def position():
            state = sample()
            assert state['geometry'] == initial['geometry'], state
            assert len(state['opacity']) == 2 and min(state['opacity']) > 0, state
            return state['position']

        toggle()
        page.clock.run_for(16)
        first = position()
        page.clock.run_for(16)
        mid = position()
        assert 0 < first < mid < 1, (first, mid)
        toggle()
        assert position() == mid
        for _ in range(90):
            page.clock.run_for(16)
            if position() == 0:
                break
        assert position() == 0 and sample()['sheet'] == 'collapsed'

        # Also exercise the original slow-frame case in both directions.
        for endpoint in (1, 0):
            toggle()
            page.clock.fast_forward(240)
            assert position() == endpoint and sample()['sheet'] == 'collapsed'
    finally:
        page.close()


def check_slide(page):
    open_operations(page, "slide", (390,844), reduced=False)
    def settle():
        page.locator("#drawing:not(.moving)").wait_for(timeout=4500)
    def offset():
        return page.locator('.current').evaluate("e=>+e.style.getPropertyValue('--offset')")
    def tap_tip(kind):
        box = page.locator('.dial.peek' if kind=='peek' else '.current .dial').bounding_box()
        page.touchscreen.tap(box["x"]+box["width"]/2, box["y"]+box["height"]/2)
    def chart():
        return page.locator("#chartPicker").get_attribute("data-system")
    def pose():
        return page.locator("#drawing").evaluate("e=>[e.dataset.pose,e.dataset.zoom,e.dataset.radius]")
    before = pose()
    assert page.locator("#chartPicker .chart").count() == 2
    # A real tap should change only that bit, never the angle or sheet.
    for expected in ["Divise", "Apply"]:
        page.locator('.current [data-axis="1"][aria-pressed=false]').tap()
        settle()
        assert page.locator("#structureName").text_content() == expected
        actual = (offset(), chart(), pose())
        assert actual == (0, "operational", before), (expected, before, actual)
        assert page.locator("#operations").get_attribute("data-sheet") == "collapsed"
    tap_tip('peek')
    settle()
    assert offset() == 0 and chart() == "categorical"
    tap_tip('dial')
    settle()
    assert offset() == 0 and chart() == "operational"
    # On an Oplax point the first field selects opposite ends in the
    # two charts. Check the highlight alongside the values in flight.
    set_motion(page, reduced=True)
    page.locator('.current [data-value=Oplax]').click()
    set_motion(page, reduced=False)
    tensor = page.locator('.tensors').bounding_box()
    track = page.locator('.current .choice').first.bounding_box()
    x, y = round(track['x']+track['width']/2), round(track['y']+track['height']/2)
    page.mouse.move(x,y)
    page.mouse.down()
    # Calibrate the drag against a small measured movement, then
    # exercise both sides of the midpoint, including repeated turns.
    page.mouse.move(x,y-10)
    page.wait_for_function("()=>+document.querySelector('.current').style.getPropertyValue('--offset')!==0")
    pitch=round(10/abs(offset()))
    assert 20<pitch<track['width']*2, (pitch,track)
    half=round(pitch/2)
    drags=[6,round(.4*pitch),half-1,half,half+1,round(.75*pitch),pitch]
    for dy in [-d for d in drags+[round(1.25*pitch),2*pitch,3*pitch,4*pitch,pitch,6]]+[0]+drags+[2*pitch,pitch,half,0]:
        page.mouse.move(x,y+dy,steps=2)
        page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
        result = page.locator('#chartPicker').evaluate("""(el,[dy,pitch]) => {
          const spacing=parseFloat(getComputedStyle(el).getPropertyValue('--step'))
          const all = s => [...el.querySelectorAll(s)]
          const box = e => e.getBoundingClientRect()
          const centre = e => box(e).top + box(e).height/2
          const active = el.querySelector('.current')
          const field = active.querySelector('.choice')
          const step = -Math.sign(dy)*Math.round(Math.abs(dy)/pitch)
          const distance = Math.abs(-dy/pitch-step)
          if ((el.dataset.system === 'categorical') !== !!(step%2)) return 'chart'
          if (getComputedStyle(el).perspective!=='none') return 'perspective'
          const text = [field.querySelector('svg'),field.querySelector('[aria-pressed=true] > span')]
          const neutral = getComputedStyle(document.querySelector('.tensors .rowLabel')).color
          const dials = all('.dial')
          for (const dial of dials) {
            const offset = +dial.closest('.chart').style.getPropertyValue('--offset')
            const style = getComputedStyle(dial)
            const y=centre(dial)
            const top=centre(field)-spacing
            const icon = box(dial.querySelector('svg')), word = box(dial.querySelector('span'))
            if (Math.abs((icon.left+word.right)/2 - box(el).left - box(dial.parentNode).width/2)>1)
              return 'chart centre'
            if (y<top-.15 || y>centre(field)+.15 || !box(dial).height ||
                style.color!==neutral || getComputedStyle(dial.querySelector('svg')).color!==neutral)
              return ['chart name',offset,box(dial).height,y,centre(field),style.color,neutral]
            if (!distance && !(offset ? +style.opacity>0 && +style.opacity<1 : +style.opacity===1)) return 'rest opacity'
          }
          if (distance===.5 && dials.filter(d=>+getComputedStyle(d).opacity>0).length!==1)
            return 'rear ink at crossing'
          // At the crossing only the label following the drag is in front.
          if (Math.abs(dy)===pitch/2) {
            const front = dials.find(d=>+getComputedStyle(d).opacity>0)
            const name = dy>0 ? 'Categorical' : 'Operational'
            if (front.ariaLabel!==name || front.closest('.chart').style.zIndex!=='1')
              return ['backwards wheel',dy,front.ariaLabel]
          }
          if (text.some(e=>Math.abs(centre(e)-centre(field)-spacing*(dy/pitch+step))>.6)) return 'tracking'
          const heads = all('.headings').filter(h=>box(h).height && +getComputedStyle(h).opacity>0)
          const strength=+getComputedStyle(el.querySelector('.domains')).opacity
          if (all('.domains').length!==1 || heads.length !== (strength===0?0:step%2?1:2))
            return 'duplicated headings'
          if ((!distance && strength!==1) || (distance===.5 && strength!==0) ||
              (distance>0 && distance<.25 && !(strength>0 && strength<1))) return 'heading fade'
          for (const h of heads) {
            if (Math.abs(+getComputedStyle(h).opacity-strength) > .01 ||
                getComputedStyle(h).transform!=='none') return 'heading fade'
            for (const [i,span] of [...h.children].entries()) {
              const r = box(active.querySelectorAll('.choice')[i])
              if (Math.abs(box(span).left+box(span).right-r.left-r.right)>.1 ||
                  Math.abs(centre(span)-centre(h))>box(h).height/2)
                return 'heading position'
            }
            if (h.classList.contains('mapping') || step%2) {
              if (box(h).bottom>box(field).top+.5) return 'top heading'
            } else if (box(h).top<box(field).bottom-.5) return 'bottom heading'
          }
          const ctx = document.createElement('canvas').getContext('2d',{willReadFrequently:true})
          const rgb = color => {
            ctx.fillStyle=color
            ctx.fillRect(0,0,1,1)
            return ctx.getImageData(0,0,1,1).data
          }
          const palette = getComputedStyle(el)
          const mid = rgb(palette.getPropertyValue('--mid'))
          const accent = rgb(palette.getPropertyValue('--accent'))
          for (const row of all('.chart')) {
            const away = +row.style.getPropertyValue('--away')
            for (const b of row.querySelectorAll('button[data-index]')) {
              if (Math.abs(+getComputedStyle(b).opacity-(1-away))>.01) return 'value fade'
              for (const part of [b.querySelector('svg'),b.querySelector('span')]) {
                const caption = part.matches('span')
                const target = caption ? rgb(palette.getPropertyValue('--text')) : accent
                const weight = row===active && (caption || b.ariaPressed==='true') ? strength : 0
                const color = rgb(getComputedStyle(part).color)
                if (color.some((c,i)=>Math.abs(c-mid[i]-(target[i]-mid[i])*weight)>2))
                  return ['accent',b.title,weight,Array.from(color),Array.from(mid),Array.from(accent)]
              }
            }
          }
          const ink = getComputedStyle(field,'::before')
          const shift = Math.abs(dy) % (2*pitch)
          const t = Math.min(shift,2*pitch-shift)/pitch
          // The initial press spring may still be relaxing while dragging.
          const [op,cat] = all('[data-dim="1"]').map(g=>+g.style.getPropertyValue('--position'))
          const progress = (1-t)*op+t*cat
          if (Math.abs(progress-t)>.071) return 'unexpected press excursion'
          const probe = document.createElement('div')
          probe.style.cssText='position:absolute;width:calc(100px * '+ink.getPropertyValue('--thumb')+')'
          document.body.append(probe)
          const fraction = box(probe).width/100
          probe.remove()
          if (!ink.clipPath.startsWith('inset') || Math.abs(fraction-progress)>.01)
            return ['highlight',ink.clipPath,progress,fraction]
          return null
        }""",[dy,pitch])
        assert result is None, (dy, result)
        assert page.locator('.current .choice').first.bounding_box() == track
        assert page.locator('.tensors').bounding_box() == tensor
    page.mouse.up()
    settle()
    assert page.locator("#structureName").text_content() == "Unapply" and pose() == before
    assert page.locator("#operations").get_attribute("data-sheet") == "collapsed"
    # Speed affects the tangent, never the side of the midpoint we settle on.
    for pause in [0,110]:
        for dy in [sign*d for d in [6,half-1,half,half+1,2*pitch] for sign in [-1,1]]:
            previous = chart()
            page.mouse.move(x,y)
            page.mouse.down()
            page.mouse.move(x,y+dy)
            if pause:
                page.wait_for_timeout(pause)
            page.mouse.up()
            settle()
            assert offset()==0 and (chart()!=previous)==(pitch/2 <= abs(dy) < 1.5*pitch), (dy,pause,chart())
    picker = page.locator('#chartPicker')
    for cause in ['pointercancel','lostpointercapture']:
        picker.evaluate("""el => el.addEventListener('pointerdown',
            e=>el.captured=e.pointerId,{once:true})""")
        page.mouse.move(x,y)
        page.mouse.down()
        page.mouse.move(x,y-half-6,steps=3)
        picker.evaluate("""(el,type) => {
            const pointerId=el.captured
            if (type==='pointercancel') el.dispatchEvent(new PointerEvent(type,{pointerId}))
            else el.releasePointerCapture(pointerId)
        }""",cause)
        page.mouse.move(x,y-1)
        page.mouse.up()
        settle()
        assert offset()==0 and chart()==('categorical' if cause=='pointercancel' else 'operational')
        assert not picker.evaluate("el=>el.classList.contains('dragging')")
    page.locator(".current .dial").press("ArrowDown")
    page.wait_for_function("document.querySelector('#drawing').classList.contains('moving')")
    page.keyboard.press("ArrowUp")
    settle()
    assert offset() == 0 and chart() == "operational"
    page.mouse.move(x,y)
    page.mouse.wheel(0, 100)
    page.wait_for_function("document.querySelector('.current').dataset.chart === 'categorical'")
    settle()
    assert offset() == 0 and chart() == "categorical"
    set_motion(page, reduced=True)
    def scroll(deltas):
        page.locator("#chartPicker").evaluate("""(el, values) => {
          // A burst is one input stream. Construct all its events before
          // dispatch so a busy frame cannot insert a gesture-ending pause.
          const stream=values.map(deltaY=>new WheelEvent('wheel',{deltaY,cancelable:true,bubbles:true}))
          for (const event of stream) el.dispatchEvent(event)
        }""", deltas)
    # One large trackpad flick, followed immediately by a fresh impulse
    # and a deliberate reversal. Each contributes exactly one step.
    scroll([-6, -38, -136, -118, -98, -70, -42, -18, -4, -1])
    assert offset() == 0 and chart() == "operational"
    scroll([-12, -91, -65, -22, -5])
    assert offset() == 0 and chart() == "categorical"
    scroll([3, 24, 109, 91, 62, 30, 3])
    final = (offset(), chart(), pose())
    assert final == (0, "operational", before), (final, before)
    for key in ["ArrowDown","ArrowUp"]:
        for i in range(6):
            page.locator(".current .dial").press(key)
            assert chart() == ("operational" if i%2 else "categorical")
            assert pose() == before
    assert page.locator("#operations").get_attribute("data-sheet") == "collapsed"
    print("Flat slide, stationary tracks, heading fades, wheel and repeated gestures passed")


# Include both sides of the desktop variance column threshold.
VIEWPORTS = [(320, 568), (568, 320), (402, 681), (390, 760), (844, 390),
             (1361, 900), (1362, 900), (1440, 900)]


def check_coordinates(page, url, width, height):
    """Visit all 16 states in both coordinate systems, projections and themes."""
    page.set_viewport_size(dict(width=width, height=height))
    for projection in ["cube", "nested"]:
        # A distinct document for each projection keeps the exhaustive
        # matrix below WebKit's history limit. Share only the browser cache.
        load_cube(page, url + f"?coordinates={projection}-{width}x{height}")
        assert page.locator('[data-projection=cube]').get_attribute("aria-pressed") == "true"
        page.locator(f'[data-projection={projection}]').click()
        for chart in ["operational","categorical"]:
            if page.locator("#chartPicker").get_attribute("data-system") != chart:
                page.locator(".current .dial").click()
            for theme in range(2):
                page.locator("#theme").click()
                result = page.evaluate("""() => {
                  const $ = s => document.querySelector(s)
                  const all = s => [...document.querySelectorAll(s)]
                  const box = el => el.getBoundingClientRect()
                  const value = n => $('#selectors [data-axis="'+n+'"][aria-pressed=true]').dataset.value
                  const layout = () => JSON.stringify(all('#projectionPicker,.current .choice,.tensors .choice,#drawing,.binary svg').map(el=> {
                    const b=box(el)
                    return [b.x,b.y,b.width,b.height].map(x=>Math.round(x*100))
                  }))
                  const before = layout()
                  const [dial,peek,tensor] = ['.current .dial','.dial.peek','.tensors .rowLabel'].map($)
                  const center = el => box(el).top + box(el).height/2
                  const level = (a,b) => Math.abs(center(a)-center(b)) <= 1
                  const slide = $('#chartPicker')
                  if (!level(dial,$('.current .choice')) || !level(tensor,$('.tensors .choice')) ||
                      Math.abs(center(dial)-center(peek)-parseFloat(getComputedStyle(slide).getPropertyValue('--step')))>1 || $('.readout') ||
                      !(box(peek).height>0 && box(peek).height<box(dial).height)) return 'row alignment'
                  const anchor = box(tensor).left + box(tensor).width/2
                  for (const el of [dial,peek,tensor]) {
                    const icon = box(el.querySelector('svg')), word = box(el.querySelector('span'))
                    if (Math.abs((icon.left+word.right)/2-anchor)>1 ||
                        icon.left<box(el).left-1 || word.right>box(el).right+1)
                      return 'row centre or clipping '+el.innerText
                  }
                  if (peek.parentElement === dial.parentElement || all('#chartPicker .dial').length !== 2 ||
                      [dial,peek].some(el => (getComputedStyle(el.querySelector('.chartSuffix')).display !== 'none')
                        !== (box(slide).width >= 330))) return 'responsive chart names'
                  const preview = all('.peek').filter(el=> {
                    const b=box(el)
                    return b.width>0 && document.elementFromPoint(b.x+b.width/2,center(el))?.closest('.peek')===el
                  })
                  if (preview.length!==1 || preview[0]!==peek) return 'alternate preview'
                  const seen = new Set()
                  for (let i=0; i<16; ++i) {
                    if (i) {
                      const axis = Math.log2(i & -i)
                      $('#selectors [data-axis="'+axis+'"][aria-pressed=false]').click()
                    }
                    const name = $('#vertices .chosen')
                    seen.add(name.dataset.point)
                    const [domain,codomain] = name.dataset.point.split('.').map(s=>s.split('-'))
                    const category = $('.current').dataset.chart === 'categorical'
                    const orientations = [domain[0],codomain[0]]
                    const mapping = [domain[0]===codomain[0]?'covariant':'contravariant', codomain[0]==='id'?'lax':'oplax']
                    const expected = [domain[1], ...(category ? orientations : mapping),codomain[1]]
                    if ([0,1,2,3].some(n => value(n).toLowerCase()!==expected[n])) return 'selectors '+name.dataset.point
                    const summary = innerWidth===844
                    if (layout()!==before || $('#operations').dataset.sheet!==(summary?'preview':'collapsed')) return 'shift or sheet '+name.dataset.point
                    if ($('#structureName').textContent!==name.textContent) return 'identity'
                    if (summary) {
                      if ($('#inspector').inert || $('#square').inert || box($('#meaning')).height===0 ||
                          box($('#sheet')).top<box($('#selectors')).bottom ||
                          $('#sheetHandle').hasAttribute('aria-description')) return 'landscape summary'
                    } else if ($('#operations').classList.contains('compact')) {
                      const [a,b]=all('.tensors .choice').map(box), arrow=box($('#formulaArrow'))
                      const title=box($('#structureName')), eq=box($('#equation'))
                      if (Math.abs(arrow.left+arrow.width/2-(a.right+b.left)/2)>1 ||
                          Math.abs(title.left-box(tensor).left)>1 || title.right+3>eq.left ||
                          eq.bottom>innerHeight || eq.right>innerWidth || eq.top<box($('#sheet')).top)
                        return ['handle placement',name.textContent,title,eq,a,b,arrow]
                      const sign=t=>t==='sum'?'+':'×'
                      const terms=['F a '+sign(codomain[1])+' F b','F (a '+sign(domain[1])+' b)']
                      if (mapping[1]==='oplax') terms.reverse()
                      if ($('#equation').textContent!==terms.join(' → ') ||
                          $('#sheetHandle').getAttribute('aria-description')!==terms.join(' → ') ||
                          !$('#inspector').inert) return 'collapsed expression'
                    }
                    for (const b of all('#projectionPicker button,[data-axis]')) {
                      const caption = b.querySelector('span')
                      const active = b.getAttribute('aria-pressed')==='true'
                      if (!b.title || b.title !== b.getAttribute('aria-label') || !b.querySelector('svg')) return 'icon '+b.outerHTML
                      if (b.hasAttribute('data-projection')) {
                        const target = box(b), icon = box(b.querySelector('svg'))
                        if (caption || b.textContent.trim() || target.width<34 || target.height<36 ||
                            Math.abs(icon.x+icon.width/2-target.x-target.width/2)>1 ||
                            [target.left+1,target.right-1,icon.x+icon.width/2].some(
                              x=>document.elementFromPoint(x,target.y+target.height/2)?.closest('button')!==b))
                          return 'projection hit '+b.title
                        continue
                      }
                      if (+getComputedStyle(caption).opacity !== Number(active)) return 'caption '+b.title
                      const hit = (x,y) => document.elementFromPoint(x,y)?.closest('button')
                      const label = box(caption), target = box(b), cy = target.y+target.height/2
                      const icon = box(b.querySelector('svg'))
                      if (hit(icon.x+icon.width/2,cy)!==b) return 'icon hit '+b.title
                      if (!active && (target.width < 24 || target.height < 34 ||
                          [target.left+1,target.right-1].some(x=>hit(x,cy)!==b)))
                        return 'inactive hit '+b.title+' '+target.width
                      if (active && (label.left < target.left+3 || label.right>target.right-3 ||
                          [label.left+1,label.right-1,target.left+3,target.right-3].some(x=>hit(x,cy)!==b)))
                        return 'caption hit or padding '+b.title+' '+[label.left-target.left,target.right-label.right]
                      if (active && b.title==='Product' && target.right-label.right <
                          Math.min(7, (box(b.parentNode).width-6-label.width)/2-24)-.5)
                        return 'Product clearance '+(target.right-label.right)
                      const group = b.parentNode, r = box(group)
                      const [left,right] = [...group.querySelectorAll('svg')].map(box)
                      if (Math.abs(box(caption).x+box(caption).width/2-r.x-r.width/2)>1 ||
                          box(caption).x < left.right+1 || box(caption).right > right.x-1) return 'alignment '+b.title+' '+r.width
                    }
                  }
                  if (document.documentElement.scrollHeight > innerHeight+1 || box($('#selectors')).bottom>innerHeight+1) return 'overflow'
                  return seen.size
                }""")
                assert result == 16, (width, height, projection, chart, theme, result)
        assert page.evaluate("!localStorage.length && !sessionStorage.length")


def ordered(actual, expected):
    """All options in source order, including groups whose labels can change."""
    def match(items):
        assert items == expected, (items, expected)

    assert expected and all(expected), expected
    match(actual)
    reject(match, actual[1:])
    reject(match, actual+[actual[-1]])
    if len(actual)>1 and actual[0]!=actual[1]:
        reject(match, [actual[1],actual[0],*actual[2:]])


def inspector_book(page, published, owners):
    # Keep the observations and claims from this live document. Transfer
    # plain JSON once instead of serialising every object and property
    # through the driver, including unused trials of unrelated classes.
    book = json.loads(page.evaluate("""async owners=>{
      const {claims,observations,statements,contexts,articles,modules,works,
             quotations,trials,shapeTrials}=(await import('./data.js')).catalogue.lawBook
      const selected=law=>owners.includes(law.lawOwner.class)
      return JSON.stringify({claims,observations,statements,contexts,articles,modules,works,
        quotations,trials:trials.filter(([law])=>selected(law)),
        shapeTrials:shapeTrials.filter(t=>selected(t.law))})
    }""", owners))
    # A missing trial must not disappear from both the expected and the
    # displayed list. Compare the complete selection to the download.
    ordered(book['trials'], [row for row in published['trials']
                             if row[0]['lawOwner'].get('class') in owners])
    ordered(book['shapeTrials'], [row for row in published['shapeTrials']
                                  if row['law']['lawOwner'].get('class') in owners])
    return book


def check_atlas(browser, root):
    traversals = [('Traversable1','ApplyTransformation',2),
                  ('Traversable','ApplicativeTransformation',3)]
    data = browser.publication()
    assert any(r["document"]["documentId"] == "comonad-45"
               for r in data["lawBook"]["facts"]["readings"] if "document" in r)
    page = browser.new_page(reduced_motion="reduce")
    for width, height in [(320, 568), (1280, 860)]:
        # Share only the static assets. Start both sizes in fresh documents
        # and exercise both real reloads and the subsequent hash navigation.
        url = root + f"?atlas={width}"
        page.set_viewport_size(dict(width=width, height=height))
        fresh_document(page, url)
        page.locator("#vertices .chosen").wait_for()
        page.locator("#toOrion").click()
        assert page.url.endswith("#orion=functor"), page.url
        assert not page.locator("#explore.drawer,.node[aria-pressed=true],.node.provider").count()
        assert page.locator("#details h1").text_content() == "Class hierarchy"
        page.locator("#resumeOperation").click()
        assert "op=" in page.url and "selected=" not in page.url
        assert page.locator("#details h1").text_content() == "zip"
        assert not page.locator("#details .provisions,#nodes [aria-pressed=true]").count()
        assert "type isomorphism" in page.locator("#details .shapeNote").text_content()
        assert page.locator("#details .methodList").evaluate("""list => {
          const names = [...list.querySelectorAll(':scope > li > code')].map(el => el.firstChild.textContent.split('.')[0])
          return names.length > 1 && names.length === new Set(names).size && !list.querySelector('details[open]')
        }""")
        slots = page.locator('#details [data-bag]').first
        slots.locator('summary').first.click()
        slots.locator('[data-parallel=First]').select_option('MonadZip.mzip')
        slots.locator('[data-parallel=Second]').select_option('Apply.liftF2')
        assert 'Agreement with Apply pairing' in slots.inner_text()
        assert 'min on []' in slots.inner_text() and '× on []' in slots.inner_text()
        for family, inside, outside in [('logical', 'Zip.zip', 'Apply.liftF2'),
                                         ('arithmetic', 'Apply.liftF2', 'Zip.zip')]:
            slots.locator('[data-parallel=family]').select_option(family)
            choices = slots.locator('[data-parallel=First] option').all_text_contents()
            assert any(inside in v for v in choices) and not any(outside in v for v in choices)
        slots.locator('summary').first.click()
        more = page.locator("#details .moreMethods").first
        assert not more.locator("code").first.is_visible()
        more.locator("summary").click()
        assert more.locator("code").first.is_visible()
        more.locator("summary").click()
        assert not more.locator("code").first.is_visible()
        if width <= 780:
            page.keyboard.press("Escape")
        page.locator("#clear").click()
        assert "op=" not in page.url and not page.locator(".node.provider").count()
        page.locator("#resumeOperation").click()
        assert page.locator("#details h1").text_content() == "zip"
        page.locator('#details .providerLinks [data-go="Apply"]').click()
        assert "selected=Apply" in page.url and "op=" not in page.url
        page.reload()
        page.locator("#details .provision.lit").first.wait_for()
        assert not page.locator("#slice").is_visible()
        assert page.locator('.wire.dep[data-a="Functor"][data-b="Apply"]').count() == 1
        page.locator("#toOperations").click()
        pairing = "id-product.id-product"
        choice = "id-sum.id-product"

        charts = page.evaluate("""async()=>{
          const {slices,operationsOf}=await import('./data.js')
          const active=operationsOf('Apply')
          return [...slices.values()].map(({id,name,rows})=>
            ({id,name,rows:rows?.map(r=>[r.operation,active.has(r.operation)])}))
        }""")
        ordered(page.locator('#slice option').evaluate_all("els=>els.map(o=>[o.value,o.textContent])"),
                [[c['id'],c['name']] for c in charts])
        names={c['id']:c['name'] for c in charts}

        def check_picker(chart):
            cube = chart == "cube"
            name = names[chart]
            host = ".spaceToolbar" if cube else ".chartHeading"
            assert page.locator(host + " .chartPill #slice").is_visible()
            assert page.locator("#sliceName").is_visible() != cube
            assert page.get_by_role('combobox',name='Atlas chart').count() == 1
            assert page.get_by_role('group',name='Projection',exact=True).count() == int(cube)
            assert page.evaluate("""name => {
              if (document.querySelectorAll('#slice').length !== 1 || document.querySelectorAll('#sliceName').length !== 1)
                return false
              const select = document.querySelector('#slice')
              if (document.querySelector('.top #slice') || document.querySelector('#sliceName').textContent !== name)
                return false
              const label = select.parentNode, pill = label.parentNode
              const rect = el => el.getBoundingClientRect()
              const box = rect(select), [icon,caret] = [...label.querySelectorAll('svg')].map(rect)
              const group = document.querySelector('#projectionPicker')
              const frame = rect(pill), tools = rect(pill.closest('.spaceToolbar,.chartHeading'))
              return label.title === 'Atlas chart · '+select.selectedOptions[0].textContent &&
                pill.getAnimations().length===0 && pill.textContent.trim()===select.textContent.trim() &&
                box.width >= 44 && box.height >= 36 && box.left <= icon.left &&
                box.top <= icon.top && icon.bottom <= box.bottom && icon.width>0 &&
                icon.right <= caret.left && caret.width > 0 && caret.right <= box.right &&
                Math.abs(frame.left-tools.left)<1 && Math.abs(frame.left-box.left)<=1 &&
                (group.hidden ? !rect(group).width && frame.right-box.right<=1 :
                  rect(group).left===box.right && rect(group).right<=frame.right &&
                  group.querySelectorAll('button[aria-pressed=true]').length===1) &&
                [box.left+3,box.right-3].every(x=>document.elementFromPoint(x,box.top+18)===select) &&
                frame.right <= innerWidth
            }""", name), (name, width)

        def check_apply(point):
            check_picker("cube")
            assert page.evaluate("""([point, pairing, choice]) => {
              const provided = value => document.querySelectorAll(`#vertices .provided[data-point="${value}"]`).length
              const chosen = document.querySelectorAll('#vertices .chosen')
              return chosen.length === 1 && chosen[0].dataset.point === point &&
                provided(pairing) === 1 && provided(choice) === 0
            }""", [point, pairing, choice])
            assert "selected=Apply" in page.url

        check_apply(pairing)
        signature_text = page.locator('#study .signature').first.text_content()
        for text in ("Zip.zip", "MonadZip.mzip", "disagree on lists"):
            assert text in signature_text, text
        page.locator('#selectors [data-axis="0"][data-value="Sum"]').click()
        check_apply(choice)
        page.reload()
        page.locator('#vertices .chosen').wait_for()
        check_apply(choice)
        page.locator('#selectors [data-axis="0"][data-value="Product"]').click()
        check_apply(pairing)
        # The same native picker must work both ways without losing class focus.
        page.get_by_role("button", name="Nested cubes", exact=True).click()
        page.locator('#slice').focus()
        page.locator('#slice').select_option('composition')
        check_picker("composition")
        assert page.locator('#slice').evaluate('el=>el===document.activeElement')
        page.locator('#slice').select_option('cube')
        check_apply(pairing)
        assert page.locator('#slice').evaluate('el=>el===document.activeElement')
        assert page.locator('[data-projection=nested]').get_attribute('aria-pressed') == 'true'
        page.get_by_role("button", name="Single cube", exact=True).click()
        page.locator('#slice').focus()
        set_motion(page, reduced=False)
        # Scrub the real animations, independent of frame rate on a busy runner.
        assert page.evaluate("""async () => {
          const select=document.querySelector('#slice'), pill=select.closest('.chartPill')
          for (const value of ['composition','cube']) {
            const before=pill.getBoundingClientRect()
            select.value=value
            select.dispatchEvent(new Event('change'))
            const [animation]=pill.getAnimations()
            if (!animation) return false
            animation.pause()
            animation.currentTime=animation.effect.getTiming().duration/2
            const mid=pill.getBoundingClientRect()
            animation.finish()
            const end=pill.getBoundingClientRect()
            if (!(Math.min(before.width,end.width)<mid.width && mid.width<Math.max(before.width,end.width)) ||
                (end.width>before.width)!==(value==='cube') || document.activeElement!==select) return false
            await new Promise(resolve=>requestAnimationFrame(resolve))
          }
          return true
        }""")
        set_motion(page, reduced=True)
        check_apply(pairing)
        # Leave the pairing table open for the interaction below.
        tables=[c for c in charts if c.get('rows') is not None]
        for chart in sorted(tables, key=lambda c:c['id']=='closed'):
            name=chart['id']
            page.locator("#slice").select_option(name)
            check_picker(name)
            assert "selected=Apply" in page.url and f"slice={name}" in page.url, page.url
            rows, fits, headings = page.locator("#tableView").evaluate("""el => [
              [...el.querySelectorAll('tbody tr')].map(tr=>[tr.dataset.row,tr.getAttribute('aria-selected')==='true']),
              el.scrollWidth <= el.clientWidth+1,
              [...el.querySelectorAll('thead th')].map(th => th.textContent)
            ]""")
            ordered(rows, chart['rows'])
            assert fits and len(set(headings))==len(headings)==4 and all(headings), (name, headings)
        page.locator("tbody [data-operation]").first.click()
        assert "disagree on lists" in page.locator("#tableView .operationFocus").text_content()
        page.locator("#tableView [data-inspect]").click()
        assert "disagree on lists" in page.locator("#details .operationFocus").text_content()
        for cls in ("Apply", "Zip", "Applicative"):
            assert page.locator(f'#nodes .provider[data-slot="{cls}"]').count() == 1
        assert not page.locator('#nodes .provider[data-slot="Alt"]').count()
        assert page.locator('#details .providerLinks [data-go="MonadZip"]').is_visible()
        page.locator("#searchBtn").click()
        page.locator("#q").fill("mfix")
        page.locator("#matches .result").filter(has_text="Operation · Orion").first.click()
        assert page.locator("#details h1").text_content() == "mfix"
        assert page.locator('#details .providerLinks [data-go="MonadFix"]').is_visible()
        assert not page.locator("#details .places [data-slice]").count()
        page.reload()
        page.locator("#details .operationFocus").wait_for()
        assert page.locator('#nodes .provider[data-slot="MonadFix"]').count() == 1
        page.locator('#details .providerLinks [data-go="MonadFix"]').click()
        assert page.locator("#details h1").text_content() == "MonadFix"
        assert page.locator("#details .provision.lit [data-operation]").text_content() == "mfix"
        book = inspector_book(page, data["lawBook"], [cls for cls, _, _ in traversals])
        claims = book["claims"]
        equality = " ≡ "
        obligations = [d["contents"][0] for d in claims
                       if d["kind"] == "written" and d["contents"][1]["kind"] == "required"]
        observations = [dict(t,law=t.get("subject", t.get("law"))) for t in book["observations"]]
        violations = [t for t in observations if t["left"] != t["right"] and t["law"] in obligations]
        denials = [d["contents"][1]["contents"][0] for d in claims
                   if d["kind"] == "written" and d["contents"][1]["kind"] == "denial"]
        backing = {d["contents"][0]: s["rationale"] for s in book.get("statements", [])
                   for d in s["conclusions"] if d["kind"] == "supports"}
        quotes = [t for t in observations if t["support"] in denials]
        assert all(any(r == t["law"] and t["instance"] in broken
                       for r, _, broken, *_ in data["lawAssessment"]) for t in violations)
        assert violations and quotes
        def owner_of(ref):
            key, = ref["lawOwner"].values()
            return key

        def owner_page(key, family="functor"):
            slot = key in data["atlas"]["parallel"]["slots"]
            page.goto(url + '#orion=' + family + '&selected=' + key + ('&layer=proposed' if slot else ''))
            # Same-document goto can resolve while the previous owner's
            # blockquote is still attached. Wait for the inspector identity
            # independently of the passage the assertion is about to read.
            label = ("Proposal for " if slot else "Details for ") + key
            page.get_by_role("region", name=label, exact=True).wait_for(state="attached")
            return slot

        equations = {'Foldable': ('Right fold via list', 'List.foldr f z . toList'),
                     'Divisible': ('Right identity on the diagonal', 'divide delta m conquer'+equality+'m')}
        visits = [owner_of(t["law"]) for t in quotes + violations] + list(equations)
        for cls in dict.fromkeys(visits):
            slot = owner_page(cls)
            body = page.locator('#details [data-section=laws]')
            if not body.evaluate("el=>el.open"):
                body.locator(':scope > summary').click()
            assert body.evaluate('el=>el.scrollWidth<=el.clientWidth+1')
            if cls in equations:
                law, needle = equations[cls]
                block = body.locator('.law').filter(has=page.locator(f'.verdict[data-assessment="{law}"]'))
                assert needle in block.inner_text(), (cls, law)
            for t in quotes + violations:
                if owner_of(t["law"]) != cls:
                    continue
                law = t["law"]["lawName"]
                verdict = body.locator(f'.verdict[data-assessment="{law}"]')
                # Several examples can have the same law AND instance.
                # Read the one backed by this statement, without borrowing text from another row.
                row = verdict.locator(f'li[data-support={json.dumps(t["support"])}]')
                assert row.count() == 1 and row.is_visible(), (cls, law, t["support"])
                observed = row.inner_text()
                assert t["left"] in observed and t["right"] in observed, (t["support"], observed)
                if t in quotes:
                    continue
                context = dict(book["contexts"])[cls] if slot else cls
                name, = [i["type"] for i in data["concepts"][context]["instances"] if i["key"] == t["instance"]]
                if cls in ("ComonadApply","Key.Zip"):
                    label = "Reported and reproduced" if cls == "ComonadApply" else "Found but unreported"
                    assert label in verdict.locator('.reports li').filter(has_text=name).inner_text()
                if slot:
                    assert not page.locator('#details .instance').count()
                    failed = verdict.locator('[data-finding="Falsified"]').filter(has_text=name)
                    assert failed.count() == 1 and 'Fails' in failed.inner_text()
                else:
                    failed = page.locator('#details .instance').filter(has_text=name)
                    assert "Law violation · " + law in failed.text_content()
                assert "Law violation" in observed and backing[t["support"]] in observed, (t["support"], observed)
                if t["scope"]["kind"] == "genericProbe":
                    assert "Generic · Refuted instance" in observed
                assert "Bounded search" in verdict.locator('.tested').inner_text()
        # Exercise a refuted conjecture with an independent finite success.
        mixed = next((r, heads) for r, rule, _, _, heads in data["lawAssessment"]
                     if rule == "Conjecture" and {"Passed","Falsified"} <= {h[2] for h in heads})
        ref, heads = mixed
        owner = owner_of(ref)
        context = dict(book["contexts"])[owner] if owner_page(owner) else owner
        body = page.locator('#details [data-section=laws]')
        if not body.evaluate("el=>el.open"):
            body.locator(':scope > summary').click()
        verdict = body.locator('.verdict[data-assessment="' + ref["lawName"] + '"]')
        assert verdict.get_attribute("data-verdict") == "Conjecture"
        assert "Checked" not in verdict.evaluate("el=>el.firstChild.textContent")
        for head, level, finding in heads:
            label, = [i["type"] for i in data["concepts"][context]["instances"] if i["key"] == head]
            row = verdict.locator('.carrierResults [data-finding="' + finding + '"]').filter(has_text=label)
            assert row.count() == 1 and (level if finding=="Passed" else "Fails") in row.inner_text()
        for t in observations:
            if t["law"] == ref and "evaluatedInputs" in t["scope"]:
                ending = "comparison agrees" if int(t["right"]) == 1 else "comparisons agree"
                assert f'{t["left"]} of {t["right"]} {ending}' in verdict.text_content()
        assert body.evaluate('el=>el.scrollWidth<=el.clientWidth+1')
        for cls,key,count in traversals:
            owner_page(cls)
            laws = page.locator('#details [data-section=laws]')
            if not laws.evaluate("el=>el.open"):
                laws.locator(':scope > summary').click()
            assert laws.locator('aside.lawSource > blockquote').is_visible()
            assert ('No explicit laws' if cls == 'Traversable1' else 'Explicit laws') in laws.locator('.lawSource b').inner_text()
            assert laws.locator('.lawSource cite').inner_text().startswith('Haddock · ')
            if cls == "Traversable":
                assert laws.locator('.lawSource cite a').is_visible()
                if data.get("lawBook"):
                    anchors = [anchor for _,mod in book["modules"] for anchor,ps in mod["sections"]
                               for _,ids,*_ in ps for i in ids
                               for d in [claims[i]] if d["kind"] == "written"
                               and d["contents"][0]["lawOwner"].get("class") == cls
                               and d["contents"][0]["lawName"] == book["articles"][cls][1]["contents"]]
                    assert anchors and laws.locator('.lawSource cite a').get_attribute("href").endswith("#"+anchors[0])
            badges = laws.locator('.law h4 small').all_text_contents()
            assert sum(label.endswith(' · Coherence') for label in badges) >= 2
            # Transformation definitions belong to the term. The verdict
            # also has disclosures for per-instance trials and examples.
            definitions = laws.locator('.law > details')
            trials = {r['lawName']:heads for r,heads in book['trials'] if r['lawOwner'].get('class')==cls}
            for law_name, heads in trials.items():
                domains = [t for t in book['shapeTrials'] if t['law']['lawOwner'].get('class')==cls
                           and t['law']['lawName']==law_name]
                section = laws.locator('.verdict[data-assessment="' + law_name + '"]')
                assert not section.get_by_text('No difference found in samples', exact=False).count()
                lines = section.locator('details').filter(has_text='Counts, shapes and position maps').locator('li')
                assert lines.count() == len(domains)
                rendered = lines.all_text_contents()
                def count_label(n, noun):
                    return f"{n} {noun}" + ("" if n == 1 else "s")
                for t, line in zip(domains, rendered):
                    region = t['domain']
                    extent = region['bound']
                    if isinstance(extent, int):
                        extent = "all " + count_label(extent, "shape")
                    expected = [region['carrier'], extent, "≤" + count_label(region['positionLimit'], "input position"),
                                count_label(t['cases'], "case")]
                    assert line.split(" · ")[:4] == expected, line
                for head, n, _ in heads:
                    assert any(t['head'] == head and count_label(n, "sampled input") in line.split(" · ")
                               for t, line in zip(domains, rendered))
            assert definitions.count() == (2 if cls == 'Traversable' else 1)
            for definition in definitions.all():
                assert definition.locator('summary').text_content() == key
                definition.locator('summary').click()
                assert definition.locator('pre:visible').count() == count
                assert definition.locator('pre [data-ref=method]').count() >= count
            audit = laws.locator('.readings')
            audit.locator(':scope > summary').click()
            if cls == 'Traversable':
                assert badges.count('Documented') >= 2
                section = audit.locator('details').filter(has_text='Data.Traversable · '+anchors[0])
                section.locator('summary').click()
                assert 't . sequenceA'+equality+'sequenceA . fmap t' in section.inner_text()
                related = audit.locator('details').filter(has_text='Data.Traversable · See also')
                related.locator('summary').click()
                title = 'An Investigation of the Laws of Traversals'
                link = related.get_by_role('link', name=title)
                pin = next(d["pin"] for d in book["works"] if d["citation"]["title"] == title)
                edition = pin["contents"][0]
                assert link.get_attribute('href') == ('https://arxiv.org/abs/'+edition)
                assert 'Definition 3.3' in link.inner_text()
                assert 'Mauro Jaskelioff & Ondrej Rypacek (2012)' in link.text_content()
                paper = audit.locator('details').filter(has_text='(2012) · Page 45')
                paper.locator('summary').click()
                assert paper.get_by_role("link").get_attribute("href") == "https://arxiv.org/abs/" + edition
                for quote in paper.locator("blockquote").all():
                    assert quote.locator("xpath=preceding-sibling::*[1]/a").get_attribute("href") == "https://arxiv.org/abs/" + edition
                paper_text = paper.inner_text()
                assert paper_text.count('section 2.4') == 3
                for law in ['Naturality', 'Identity', 'Composition']:
                    assert 'Traversable · ' + law in paper_text
            else:
                audit.locator('details').first.locator('summary').click()
                assert 'No law stated here.' in audit.inner_text()
            assert laws.evaluate('el=>el.scrollWidth<=el.clientWidth+1')
        owner_page('Strong', 'profunctor')
        laws.locator('.readings > summary').click()
        instance = laws.locator('.readings details').filter(has_text="· Strong (WrappedArrow p) · Instance")
        instance.locator('summary').click()
        assert 'Hierarchy proposal' in instance.inner_text()
        assert '/docs/src/Data.Profunctor.Strong.html#line-' in instance.locator('a').get_attribute('href')
        owner_page('Witherable')
        audit = laws.locator('.readings')
        audit.locator(':scope > summary').click()
        links = audit.locator('a[href$="/Laws.md"], a[href$="/Properties.md"]')
        links.first.wait_for(state="attached")
        assert links.count() == 2
        assert all(re.search(r'/blob/[0-9a-f]{40}/', a.get_attribute('href')) for a in links.all())
        owner_page('Arrow')
        identity = page.locator('#details .law pre').filter(has_text="arr id"+equality+"id")
        # A same-document goto can finish before hashchange renders
        # the new inspector. all_text_contents snapshots without waiting.
        identity.wait_for(state="attached")
        assert identity.locator('[data-ref=builtin]').all_text_contents() == ['id']
        assert identity.locator('[data-ref=method]').all_text_contents() == ['arr', 'id']
        assert identity.locator('[title="Category.id"]').count() == 1
        assert 'assoc ((a,b),c) = (a,(b,c))' in laws.locator('aside.lawSource blockquote').text_content()
        excerpts = laws.locator('aside.lawSource blockquote a')
        assert excerpts.count() and all('/docs/src/' in a.get_attribute('href') for a in excerpts.all())
        text = identity.locator('..')
        button = text.locator('button.seeQuote')
        # Scrolling can move a term under the pointer before the
        # intended hover. Start outside it and verify a closed popup
        # after the focus or scroll has reached the compositor.
        page.mouse.move(0, 0)
        identity.scroll_into_view_if_needed()
        if width <= 400:
            button.focus()
        page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
        popup = text.locator('.lawQuote')
        assert not popup.count() and button.get_attribute("aria-expanded") == "false"
        if width > 400:
            identity.hover()
        else:
            button.press('Enter')
        popup.wait_for()
        assert button.get_attribute("aria-expanded") == "true", (width, text.inner_html()[:200])
        rect = popup.bounding_box()
        assert 0 <= rect['x'] <= width-rect['width'] and 0 <= rect['y'] <= height-rect['height']
        ref = popup.locator('a').first
        ref.hover()
        assert popup.is_visible()
        assert re.search(r'/package/[^/]+/docs/src/[^/]+[.]html#line-[1-9]', ref.get_attribute('href'))
        quote = popup.locator('blockquote').first.text_content()
        assert quote in book['quotations']
        assert unquote(ref.get_attribute('href').split(':~:text=')[1]) == quote
        page.keyboard.press('Escape')
        assert not popup.count()
        assert 'selected=Arrow' in page.url
        owner_page('Traversable')
        multiple = laws.locator('.lawText[data-law="Naturality"]')
        # As for the first popover, let keyboard focus scroll the new
        # anchor into view before opening a panel that dismisses on scroll.
        multiple.locator('.seeQuote').focus()
        page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
        multiple.locator('.seeQuote').press('Enter')
        sources = multiple.locator('.lawQuote')
        sources.wait_for()
        assert sources.locator('blockquote').count() >= 2
        assert sources.locator('a[href^="https://arxiv.org/abs/"]').count() == 1
        page.keyboard.press('Escape')
        owner_page('Monad')
        assert ("'pure' and ('<*>') satisfy") in laws.locator('aside.lawSource blockquote').text_content()
        audit = laws.locator('.readings')
        assert not audit.locator('blockquote').count()
        audit.locator(':scope > summary').press('Enter')
        reference = audit.locator('details').filter(has_text='See Applicative.')
        reference.locator('summary').click()
        assert 'satisfy the applicative functor laws' in reference.inner_text()
        assert laws.evaluate('el=>el.scrollWidth<=el.clientWidth+1')
        assert page.evaluate("!localStorage.length && !sessionStorage.length")
    page.close()


def check_catalogue(browser, url):
    """Keep the shell and navigation stable across subjects, including long names."""
    page = browser.new_page(reduced_motion="reduce")
    for w, h, theme in [(320, 568, "dark"), (844, 390, "light"), (1362, 900, "light")]:
        page.set_viewport_size(dict(width=w, height=h))
        page.emulate_media(color_scheme=theme)
        # A recent index can revalidate as HTTP 304 in WebKit. Keep the
        # first root navigation and require a fresh 2xx document at every size.
        load_cube(page, url if page.url == "about:blank" else urljoin(url, f"?catalogue={w}x{h}"))
        def chrome():
            return page.evaluate("""() => ['.top','.brand','nav','#searchBtn'].map(s => {
              const e=document.querySelector(s), r=e.getBoundingClientRect(), c=getComputedStyle(e)
              return [r.left,r.top,r.width,r.height,c.fontSize,c.backgroundColor]
            })""")
        shell = chrome()
        for target in ("Orion", "Gemini", "Operations"):
            page.locator("#to" + target).click()
            assert shell == chrome(), (w, h, target)
            assert page.locator("main:not([hidden])").evaluate("el => el.scrollWidth <= el.clientWidth+1"), (w, target)
        page.locator("#searchBtn").click()
        field = page.locator("#q")
        field.fill("Traversable")
        field.press("ArrowDown")
        active = page.locator('#matches [aria-selected="true"]')
        assert field.get_attribute("aria-activedescendant") == active.get_attribute("id")
        field.fill("Traversable1")
        field.press("Enter")
        assert page.locator("#details h1").text_content() == "Traversable1"
        assert page.locator(".wire.dep").count() == 5
        page.locator("#pairNow").click()
        assert page.locator("#gemini").evaluate("e=>e.scrollWidth<=e.clientWidth+1"), (w, "gemini")
        page.goto(url+"licences.html")
        assert page.locator("pre").count() == 2
        assert page.evaluate("document.documentElement.classList.contains('light')") == (theme == "light")
        assert page.evaluate("!localStorage.length && !sessionStorage.length")
    page.close()


def check_inspector_actions(browser, url):
    """Use the same controls on a construction, its Orion entry and a comparison."""
    page = browser.new_page(viewport=dict(width=402,height=874), reduced_motion='reduce')
    page.add_init_script("""Object.defineProperty(navigator, 'clipboard', {
      value: {writeText(text) { window.copied = text }}
    })""")
    page.goto(url+'#operations=dual-product.dual-product')
    page.locator('#vertices .chosen').wait_for()
    for _ in range(2):
        page.locator('#sheetHandle').press('ArrowUp')
    def copy(block, imports=''):
        text = block.locator('pre').text_content()
        button = block.get_by_role('button',name='Copy')
        page.evaluate("window.copied = null")
        button.press('Enter')
        assert page.evaluate("window.copied") == imports + text
        assert button.evaluate("b=>document.activeElement===b")
        return text
    operation = page.locator('#study .signature').first
    operation.locator('summary').first.press('Enter')
    source = copy(operation.locator('.snippet:visible').first)
    assert source.startswith('unapply ::') and '<$>' in source
    operation.locator('button[data-go=Functor]').press('Enter')
    definition = copy(page.locator('#sec-def .snippet'))
    assert 'class Functor' in definition
    instances = page.locator('#sec-instances')
    page.locator('[data-section=instances] > summary').press('Enter')
    expected = browser.publication()["concepts"]["Functor"]["instances"]
    assert instances.locator('.instance').count() == sum(bool(i['description']) for i in expected)
    instances.locator('.otherInstances summary').press('Enter')
    rest = instances.locator('.otherInstances code')
    assert rest.first.is_visible()
    assert rest.all_text_contents() == [i['type'] for i in expected if not i['description']]
    assert instances.evaluate("e => e.scrollWidth <= e.clientWidth + 1")
    page.locator('[data-section=instances] > summary').press('Enter')
    laws = page.locator('[data-section=laws]')
    laws.locator(':scope > summary').press('Space')
    assert page.locator('#sec-laws').is_visible()
    page.locator('#sec-rel [data-go=Apply]').first.press('Enter')
    assert page.locator('#details h1').text_content() == 'Apply'
    assert page.locator('#sec-laws').is_visible()
    imports = page.locator('#sec-example .imports').text_content()
    copy(page.locator('#sec-example .snippet'), imports+'\n')
    laws.locator(':scope > summary').press('Enter')
    assert page.locator('#sec-laws').is_hidden()
    page.locator('#pairNow').press('Enter')
    assert page.locator('#gemini h1').inner_text() == 'Gemini'
    assert '#gemini=1&' in page.url
    assert 'Apply' in copy(page.locator('#gemini .snippet').first)
    page.goto(url + '#gemini=1&a=MonadZip&b=Monad')
    report = page.locator('#gemini .parallelReport')
    report.locator('summary').first.click()
    report.locator('[data-parallel=First]').select_option('MonadZip.mzip')
    report.locator('[data-parallel=Second]').select_option('Monad.>>=')
    assert 'No law ties these methods' in report.inner_text()
    page.goto(url + '#gemini=1&a=Apply&b=Applicative')
    contexts = page.locator('#gemini .contextGaps')
    confirmed = contexts.locator('.contextGap').filter(has_text='Confirmed separator')
    confirmed.wait_for()
    assert 'First Bool' in confirmed.inner_text() and 'Monoid a' in confirmed.inner_text()
    assert 'quantified constraints' in contexts.inner_text()
    assert 'Checked' in confirmed.inner_text() and 'model/edge/' in confirmed.inner_text()
    for swapped in [False, True]:
        if swapped:
            page.locator('#swap').click()
        possible = contexts.locator('details').filter(has_text='Apply without Applicative')
        assert not possible.locator('.contextGap').count()
        possible.locator('summary').click()
        possible.locator('.contextGap').first.wait_for()
        assert not possible.locator('strong').count()
        assert page.locator('#gemini').evaluate('e=>e.scrollWidth<=e.clientWidth+1')
    for other, heading in [('Apply', 'Instances and concrete types'), ('Monoidal', 'Concrete types')]:
        page.goto(url + '#gemini=1&a=Semigroupal&b=' + other)
        page.get_by_role('heading', name=heading, exact=True).wait_for()
        assert page.locator('#gemini').evaluate('e=>e.scrollWidth<=e.clientWidth+1')
    page.close()


def check_orion_sheet(browser, url):
    """The class sheet covers Orion without moving it or burying the source."""
    page = browser.new_page(has_touch=True, reduced_motion='reduce')
    data = browser.publication()

    def check_sources(selector, count):
        # Only pinned excerpts may add links to the permanent class sources.
        panel = page.locator(selector)
        assert panel.locator('.crumb a').count() == count
        links = panel.locator('.lawSource blockquote > a.excerpt')
        assert panel.locator('a').count() == count + links.count(), subject
        if subject in data['lawBook']['articles']:
            assert links.count() > 0, subject
        laws = panel.locator('[data-section=laws]')
        collapsed = links.count() and panel.locator('[data-section=laws]:not([open])').count()
        if collapsed:
            laws.locator(':scope > summary').click()
        # Check membership in the current document on both sides of the
        # navigation, without copying all quotations for each panel.
        for link in links.all():
            href = link.get_attribute('href')
            assert '/docs/src/' in href and '#line-' in href
            quote = unquote(href.split(':~:text=')[1])
            assert quote == link.text_content()
            assert page.evaluate("""async q=>
              (await import('./data.js')).catalogue.lawBook.quotations.includes(q)""", quote)
            credit = link.locator('xpath=following-sibling::*[1]')
            assert credit.is_visible() and credit.inner_text() == link.get_attribute('title')
            assert credit.inner_text().split(' · ')[1].replace(' ', '-') in href
        if collapsed:
            laws.locator(':scope > summary').click()

    for w,h,subject in [(320,568,'Contra.Representable'), (402,874,'Apply'), (568,320,'Monoidal')]:
        page.set_viewport_size(dict(width=w,height=h))
        fresh_document(page, url+f'?sheet={w}#orion&selected='+subject)
        page.locator('#details h1').wait_for()
        page.evaluate("document.fonts.ready")
        handle = page.locator('#mobilePeek')
        sheet = page.locator('#classSheet')
        body = page.locator('.detailBody')
        header = page.locator('.classHead')
        camera = page.locator('#plane').evaluate("el=>el.style.transform")
        def check(opened):
            assert handle.get_attribute('aria-expanded') == str(opened).lower()
            assert page.locator('#workspace').evaluate("el=>el.inert") == opened
            assert page.locator('#details').evaluate("el=>el.inert") != opened
            assert page.locator('#plane').evaluate("el=>el.style.transform") == camera
            if opened:
                assert sheet.bounding_box() == page.locator('#workspace').bounding_box(), (w,h)
                assert header.evaluate("el=>el.scrollWidth<=el.clientWidth+1")
            else:
                assert handle.evaluate("el=>el===document.activeElement")
                assert handle.evaluate("""el=>{
                  const name = document.querySelector('#details h1')
                  const r = name.getBoundingClientRect(), bar = el.getBoundingClientRect()
                  return r.top>=bar.top && r.bottom<=bar.bottom+1 &&
                    getComputedStyle(name).fontSize === getComputedStyle(document.querySelector('.crumb')).fontSize &&
                    getComputedStyle(el,'::before').content !== 'none'
                }"""), (w,h)
        check(True)
        assert header.locator('a').is_visible()
        check_sources('#details', 1)
        before = header.bounding_box()
        body.evaluate("el=>el.scrollTop=el.scrollHeight")
        assert body.evaluate("el=>el.scrollTop>0") and header.bounding_box()==before, subject
        page.keyboard.press('Escape')
        check(False)
        handle.press('ArrowUp')
        check(True)
        page.locator('.closePane').click()
        check(False)
        for direction in (-1,1):
            y = handle.bounding_box()['y']+9
            page.mouse.move(w/2,y)
            page.mouse.down()
            page.mouse.move(w/2,y+direction*100,steps=5)
            page.mouse.up()
            check(direction<0)
        handle.click()
        check(True)
        page.locator('#pairNow').click()
        check_sources('#gemini', 2)
        assert page.evaluate("!localStorage.length && !sessionStorage.length")
    page.close()


def check_arrowheads(page):
    """Compare the painted triangle's centre with the last part of the shaft."""
    # Sample both diagonals, the two long bent paths and the vertical join.
    # SVG orient="auto" can be present even when every head points right.
    heads = page.evaluate("""() => {
      const arms = ['Contravariant','Functor']
      return [...arms.map(id=>['Invariant',id]),
        ...['Contravariant','Witherable','AffineShape'].map(id=>[id,'Phantom'])].map(([a,b])=>{
        const wire=document.querySelector(`.wire[data-a="${a}"][data-b="${b}"]`)
        const length=wire.getTotalLength(), matrix=wire.getScreenCTM()
        const at=d=>wire.getPointAtLength(length-d).matrixTransform(matrix)
        const tip=at(0), centre=at(5)
        return [a,b,tip.x,tip.y,centre.x,centre.y,Math.hypot(matrix.a,matrix.b)]
      })
    }""")
    def capture():
        return Image.open(BytesIO(page.screenshot(scale="css"))).convert("RGB")

    arrows = capture()
    hide = page.add_style_tag(content="#wires .wire { marker-end: none !important }")
    delta = ImageChops.difference(arrows, capture()).convert("L")
    hide.evaluate("el=>el.remove()")
    for a, b, x, y, cx, cy, scale in heads:
        # The triangle's centroid lies five graph units behind its endpoint.
        # Stay inside the gap to neighbouring markers.
        radius = round(9 * scale)
        weight = dx = dy = 0
        for i in range(int(x)-radius, int(x)+radius+1):
            for j in range(int(y)-radius, int(y)+radius+1):
                if (i+.5-x)**2 + (j+.5-y)**2 > radius**2:
                    continue
                ink = delta.getpixel((i, j))
                weight += ink
                dx += ink * (i+.5-cx)
                dy += ink * (j+.5-cy)
        assert weight and dx**2+dy**2 < (1.5 * scale * weight)**2, (a, b, x, y, dx, dy, weight)



def check_hierarchy(browser, url):
    """Switch layers without moving, remounting or losing the selected class."""
    page = browser.new_page(reduced_motion="reduce")
    page.set_default_timeout(5000)
    for w, h in [(390, 844), (1440, 900)]:
        page.set_viewport_size(dict(width=w, height=h))
        fresh_document(page, url + f"?layers={w}#orion=functor")
        current = page.locator("#layerPicker [data-layer=current]")
        proposed = page.locator("#layerPicker [data-layer=proposed]")
        current.wait_for()
        page.evaluate("document.fonts.ready")
        assert current.get_attribute("aria-pressed") == "true"
        assert not page.locator(".node[data-slot=Branch]").count()
        page.evaluate("""() => {
          window.path = document.querySelector('.wire[data-a=Functor][data-b=Apply]')
          window.routes = [...document.querySelectorAll('#wires [data-a]')].map(el=>[el,el.getAttribute('d')])
          window.camera = document.querySelector('#plane').style.transform
          window.positions = [...document.querySelectorAll('#nodes [data-slot]')].map(n=>[n,n.style.left,n.style.top])
          window.slot = document.querySelector('[data-slot=Apply]')
        }""")
        proposed.focus()
        page.keyboard.press("Enter")
        assert "layer=proposed" in page.url
        assert page.evaluate("""() =>
          window.path && window.path === document.querySelector('.dormant[data-a=Functor][data-b=Apply]') &&
          document.querySelector('.wire[data-a=Functor][data-b=Product]') &&
          document.querySelector('.wire[data-a=Product][data-b=Apply]') &&
          document.querySelector('.wire[data-a=Invariant][data-b=Functor]') &&
          window.routes.length && window.routes.every(([el,d])=>el.isConnected && d===el.getAttribute('d')) &&
          window.camera === document.querySelector('#plane').style.transform &&
          window.positions.every(([el,x,y]) => el.isConnected && el.style.left===x && el.style.top===y) &&
          window.slot === document.querySelector('.node[data-slot=Apply]')""")
        assert page.evaluate("""() => {
          const x = name => {
            const el = document.querySelector(`.node[data-slot="${name}"]:not(.offstage)`)
            const rect = el.getBoundingClientRect()
            return rect.left + rect.width/2
          }
          const axis = x("Invariant")
          const frame = document.querySelector("#canvas").getBoundingClientRect()
          return Math.abs(axis-frame.left-frame.width/2)<1 &&
            Math.abs(x("Functor")+x("Contravariant")-2*axis)<2 &&
            Math.abs(x("Phantom")-axis)<1 && !document.querySelector('.node[data-slot="EmptyShape"]')
        }"""), (w, "outer diamond")
        check_arrowheads(page)
        assert page.locator(".node[data-slot=TotalLookup]").count() == 1
        assert page.locator(".node[data-slot=Indexable]").count() == 1
        for a,b in [("Semialign","Union"), ("Union","Align")]:
            assert page.locator(f".wire[data-a={a}][data-b={b}]").count() == 1
        assert page.locator(".wire[data-a=Apply][data-b=Applicative]").get_attribute("data-level") == "ByType"
        assert not page.locator(".wire[data-a=Functor][data-b=Applicative]").count()
        # A tensor layer belongs to the cube. A vertex click must not
        # dispatch another navigation or change the hierarchy preference.
        page.locator("#toOperations").click()
        before = page.evaluate("history.length")
        page.locator("#vertices button:not(.chosen)[data-layer]").first.evaluate("el => el.click()")
        assert page.evaluate("history.length") == before + 1
        page.locator("#toOrion").click()
        assert proposed.get_attribute("aria-pressed") == "true"
        page.locator("#branch").click()
        page.locator('#branchMenu [data-branch="Choice"]').click()
        page.locator(".node[data-slot=Branch]:not(.offstage)").click()
        assert "left distribution" in page.locator(".proposalList").text_content()
        if w < 500:
            page.keyboard.press("Escape")
        current.click()
        assert "selected=Branch" in page.url and "layer=" not in page.url
        assert not page.locator(".node[data-slot=Branch]").count()
        page.go_back()
        page.locator(".node[data-slot=Branch][aria-pressed=true]").wait_for()
        assert "layer=proposed" in page.url
        page.keyboard.press("/")
        page.locator("#q").fill("R ∧ A")
        page.keyboard.press("Enter")
        page.locator(".node[data-slot=ZipAssociative][aria-pressed=true]").wait_for()
        assert "R ∧ A" in page.locator(".proposalList").text_content()
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
        fresh_document(page, url + f"?mixed={w}#orion=functor&layer=proposed&selected=ComonadApply")
        proposal = page.locator(".proposal").filter(has_text="Apply → ComonadApply")
        proposal.locator(".modelResult").first.wait_for()
        assert "Checked" not in proposal.locator(":scope > summary").inner_text()
        # A stable model under the same rules is not a change of policy.
        assert "Rule change" not in proposal.locator(":scope > summary").inner_text()
        assert "By laws" in proposal.locator(":scope > summary").inner_text()
        assert page.evaluate("async ()=>(await import('./data.js')).catalogue.hierarchy.projection.ruleChanges") == {}
        assert "Counterexample" not in proposal.locator(":scope > summary").inner_text()
        for name, role in [("Store · Applicative","Contrast"), ("Env","Witness")]:
            model = proposal.locator(".modelResult").filter(has=page.get_by_text(name,exact=True))
            assert model.is_visible() and model.locator("strong").inner_text() == "Checked"
            assert role in model.inner_text() and "supports the proposal" in model.inner_text()
            assert model.locator("small").inner_text().startswith("Domain · ")
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
        slot = page.locator(".slotLaws")
        assert "p <.> q" in slot.inner_text() and "<@>" not in slot.inner_text()
        slot.locator("[data-go=ComonadZip]").click()
        slot.locator("[data-go=ComonadApply]").wait_for()
        assert "zipApply p q" in slot.inner_text()
        assert "NonEmpty" in page.locator(".proposalList").inner_text()
        domain = page.locator(".modelResult .domain").first
        domain.locator("summary").click()
        assert "False" in domain.inner_text() and "True" in domain.inner_text()
        fresh_document(page, url + f"?shape={w}#orion=functor&layer=proposed&selected=SingletonShape")
        pairing = page.locator(".adjunction")
        pairing.wait_for()
        assert "Functor g" in slot.inner_text() and "Applicative" not in slot.inner_text()
        assert "f a ≅ (S, a)" in pairing.inner_text()
        pairing.locator("[data-go=Representable]").click()
        page.locator(".detailBody[aria-label='Details for Representable'] .adjunction").wait_for()
        assert "a → (S → b)" in pairing.inner_text()
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
        fresh_document(page, url + f"?constant={w}#orion=functor&layer=proposed&selected=Phantom")
        details = page.locator(".proposalList")
        details.wait_for()
        assert details.locator(".proposalParents [data-go]").count() == 3
        code = details.locator(".snippet pre").inner_text()
        for signature in ("Getter s a = forall f. (Contravariant f, Functor f)",
                          "Fold s a = forall f. (Contravariant f, Applicative f)"):
            assert signature in " ".join(code.split())
        assert "phantom (k (get s))" in code and "phantom (traverse_ k xs)" in code
        assert code in details.locator("[data-copy]").get_attribute("data-copy")
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
        assert details.get_by_text("Vacuous", exact=True).count() == 2
        assert details.get_by_text("Checked", exact=True).count() >= 1
        details.locator('[data-operation="shape/phantom"]').click()
        page.locator('#tableView .operationFocus').wait_for()
        assert "phantom" in page.locator('#tableView .operationFocus').text_content()
        assert not page.locator('#vertices button, #viewGroups input').count()
        page.locator('#slice').select_option('cube')
        nested = page.locator('#projectionPicker [data-projection=nested]')
        nested.click()
        assert nested.get_attribute('aria-pressed') == 'true'
        fresh_document(page, url + f"?withdraw={w}#orion=functor&layer=proposed&selected=MonadZip")
        page.locator(".node.retiring[data-slot=MonadZip]").wait_for()
        assert "Parallel comprehensions" in page.locator(".proposalList").text_content()
        if w < 500:
            page.keyboard.press("Escape")
        current.click()
        assert page.locator(".node[data-slot=MonadZip][aria-pressed=true]:not(.retiring)").count()
        # A direct Orion visit needs neither the cube geometry nor its editor.
        assert not page.locator('#vertices button, #viewGroups input').count()
        page.locator('#toOperations').click()
        page.locator('#vertices .chosen').wait_for()
        assert page.locator('#viewGroups input').count()
        # A hidden resize must reach the cube before paint. Returning via
        # the tab must not synchronously measure the camera or stage too.
        page.locator('#toGemini').click()
        phone = w > 500
        page.set_viewport_size(dict(width=390, height=844) if phone else dict(width=1440, height=900))
        assert page.evaluate('''async phone=>{
          const frame=()=>new Promise(requestAnimationFrame)
          await frame()
          await frame()
          const root=document.getElementById('operations')
          const targets=['space','drawing'].map(id=>document.getElementById(id))
          let reads=0
          for(const node of targets){
            const rect=node.getBoundingClientRect.bind(node)
            node.getBoundingClientRect=()=>{reads++;return rect()}
          }
          document.getElementById('toOperations').click()
          const synchronous=reads
          await frame()
          await frame()
          return !synchronous && reads>0 && root.classList.contains('compact')===phone &&
            root.querySelector('#vertices .chosen').getBoundingClientRect().width>0
        }''',phone)
    page.close()


def check_orion_frame(browser, url):
    """Expose only the trailing strip of a node on each side. Click that strip."""
    page = browser.new_page(viewport=dict(width=390, height=790), reduced_motion="reduce")
    page.set_default_timeout(5000)
    page.goto(url + "#orion=functor")
    target = page.locator('.node[data-slot="Applicative"]')
    canvas = page.locator("#canvas")
    target.wait_for()
    canvas_box = canvas.bounding_box()
    left, y = canvas_box["x"], canvas_box["y"]
    right = left + canvas_box["width"]
    top, bottom = canvas.evaluate("""e => {
      const r=e.getBoundingClientRect(), inset=s=>parseFloat(e.style.getPropertyValue('--frame-'+s))
      return [r.top+inset('top'), r.bottom-inset('bottom')]
    }""")
    for axis, edge, sign in [('x',left,1),('x',right,-1),('y',top,1),('y',bottom,-1)]:
        fresh_document(page, url + f"?frame={axis}{sign}#orion=functor")
        target.wait_for()
        for strip in [-5, 8]:
            rect = target.locator("span").first.bounding_box()
            size = rect["width" if axis=='x' else "height"]
            delta = edge + sign*(strip-size/2) - (rect[axis]+size/2)
            # Pan with a real pointer, starting well inside the frame.
            x0, y0 = (right+left)/2, (top+bottom)/2
            while abs(delta)>1:
                step = max(-120,min(120,delta))
                page.mouse.move(x0,y0)
                page.mouse.down()
                page.mouse.move(x0+(step if axis=='x' else 0),y0+(step if axis=='y' else 0))
                page.mouse.up()
                delta -= step
            box = target.locator("span").first.bounding_box()
            x, y = box["x"]+box["width"]/2, box["y"]+box["height"]/2
            px, py = (edge+sign*4,y) if axis=='x' else (x,edge+sign*4)
            state = target.evaluate("""(n,[x,y])=>[n.classList.contains('offstage'),
                +getComputedStyle(n).opacity, n.contains(document.elementFromPoint(x,y))]""",[px,py])
            assert state == ([True,0,False] if strip<0 else [False,1,True]), (axis,edge,strip,state,box)
        page.mouse.click(px,py)
        page.wait_for_url(re.compile("selected=Applicative"))
    page.close()


def check_branches(browser, url):
    """Navigate one plane, retaining independent filter, camera and focus state."""
    version = browser.publication()["packages"]["semialign"]
    split_zip = tuple(map(int, version.split(".")[:2])) >= (1, 4)
    page = browser.new_page(reduced_motion="reduce")
    page.set_default_timeout(5000)
    for w, h in [(320, 568), (402, 874), (844, 390), (1440, 900)]:
        page.set_viewport_size(dict(width=w, height=h))
        page.emulate_media(color_scheme="dark" if w in (320, 1440) else "light")
        fresh_document(page, url + f"?branches={w}#orion=functor")
        page.locator("#branch").wait_for()
        page.evaluate("document.fonts.ready")
        nodes = page.locator("#nodes .node")
        assert nodes.count() == sum(n==1 for n in browser.publication()["atlas"]["parallel"]["subjects"].values())
        assert not page.locator(".node[aria-pressed=true]").count()
        assert page.locator('.node[data-slot="Applicative"]:not(.offstage)').count() == 1
        if w == 320:
            assert page.evaluate("""() => {
              const hidden = new Set([...document.querySelectorAll('.node.offstage')].map(n=>n.dataset.slot))
              const crossing = [...document.querySelectorAll('.wire')].filter(p=>hidden.has(p.dataset.a)!==hidden.has(p.dataset.b))
              return crossing.length > 0 && crossing.every(p => +getComputedStyle(p).opacity > 0)
            }""")
        def camera():
            return page.locator("#plane").evaluate("el => el.style.transform")

        def toolbar():
            return page.evaluate("""() => {
              const bounds = [...document.querySelector('.orionBar').children]
                .filter(el => el.getClientRects().length).map(el => el.getBoundingClientRect())
              return bounds.every((r,i) => (!i || r.left >= bounds[i-1].right) &&
                r.right <= document.querySelector('#canvas').getBoundingClientRect().right + 1)
            }""")

        assert toolbar(), (w, "toolbar")
        # Inspect the expanded surface, including the longest page hint.
        for menu in ("page", "branch", "libraries"):
            trigger = page.locator("#" + menu)
            if not trigger.is_visible():
                continue
            trigger.click()
            assert trigger.evaluate("""el => {
              const menu = el.nextElementSibling, r = menu.getBoundingClientRect()
              const area = document.querySelector('#canvas').getBoundingClientRect()
              return r.left >= area.left && r.right <= area.right + 1 &&
                r.bottom <= area.bottom && menu.scrollWidth <= menu.clientWidth + 1
            }"""), (w, menu)
            page.keyboard.press("Escape")
        original = camera()
        page.locator("#libraries").click()
        page.locator('[data-package="semialign"]').uncheck()
        page.keyboard.press("Escape")
        assert toolbar() and original == camera(), (w, "filter")
        assert page.locator('[data-slot="Zip"]').is_disabled()
        assert page.locator('[data-slot="Key.Zip"]').is_enabled()
        page.locator("#branch").click()
        page.locator('[data-branch="Composition"]').click()
        assert page.locator('[data-slot="MonadFix"][data-family=member]').count()==1
        assert page.locator('[data-slot="Alternative"][data-family=prerequisite]').count()==1
        page.locator("#branch").click()
        page.locator('[data-branch="Pairing"]').click()
        assert camera() != original and page.locator("#branchMenu").is_hidden()
        assert page.locator("#branch").evaluate("el => el === document.activeElement")
        assert page.locator("#details h1").text_content() == "Class hierarchy"
        page.locator('[data-slot="Key.Zip"]').click()
        assert page.locator(".node[aria-pressed=true]:not(.offstage)").count() == 1
        link = page.locator("#details .crumb a").get_attribute("href")
        assert "/keys-" in link and link.endswith("Data-Key.html#t:Zip"), link
        if w <= 780:
            page.keyboard.press("Escape")
        page.locator("#fit").click()
        assert page.locator(".node.offstage").count() == 0
        overview = camera()
        page.locator("#searchBtn").click()
        page.locator("#q").fill("RepeatWithIndex")
        page.locator("#q").press("Enter")
        assert page.locator("#details h1").text_content() == "RepeatWithIndex"
        assert page.locator(".wire.dep").count() == (11 if split_zip else 10)
        assert page.locator('[data-slot="Zip"]').is_enabled()
        assert camera() == overview, (w, "search moved Orion")
        if w <= 780:
            page.keyboard.press("Escape")
        page.locator("#percent").click()
        assert camera() != overview
        assert page.locator('[data-slot="RepeatWithIndex"]:not(.offstage)').count() == 1
        assert nodes.evaluate_all("""nodes => nodes.every(el =>
          el.scrollWidth <= el.clientWidth + 1 && el.scrollHeight <= el.clientHeight + 1)"""), w
        assert page.evaluate("!localStorage.length && !sessionStorage.length")
    page.close()


def check_surface(page, w, h):
    # Real ink must reach the viewport edges even outside the scrollport
    # and the reserved dock. A large but clipped SVG would pass a box test.
    def strip():
        return Image.open(BytesIO(page.screenshot(
            clip=dict(x=0,y=h-6,width=w,height=6),scale="css"))).convert("RGB")
    planet=page.locator('.planet')
    assert planet.evaluate("""e=>{
      // Bound the allocated texture independently of the visible globe.
      const h=e.closest('.planetFrame').clientHeight
      const zoom=e.parentElement.getBoundingClientRect().height/h
      const width=e.getBoundingClientRect().width/zoom
      return e.clientHeight<=(h>=460 ? .4 : .6)*h+1 &&
        (innerWidth>420 || width<=innerWidth*1.2)
    }"""), 'Oversized planet texture'
    assert planet.evaluate("""e=>{
      // Project the limb onto the far edge of the screen. There must
      // be a visible arc and room for surface ink beneath it, even
      // when the camera has panned off centre.
      const limb=e.querySelector(':scope > circle:last-of-type')
      function curved(){
        const {a,d,e:x,f:y}=limb.getScreenCTM()
        const r=limb.r.baseVal.value
        const across=Math.max(x,innerWidth-x)/(r*a)
        const drop=r*d*(1-Math.sqrt(1-across*across))
        return drop>=6 && y+drop<=innerHeight-6
      }
      if(!curved())return false
      // Same texture, but stretch the globe until its horizon is flat.
      const view=e.viewBox.baseVal
      const {width,x}=view
      try{
        view.width=width/8
        view.x=x/8
        return !curved()
      }finally{view.width=width;view.x=x}
    }"""), 'Expected a curved horizon above the bottom of the screen'
    shown=strip()
    planet.evaluate("e=>e.style.visibility='hidden'")
    delta=ImageChops.difference(shown,strip()).convert('L')
    planet.evaluate("e=>e.style.removeProperty('visibility')")
    for left in (0,w//2,w-6):
        assert delta.crop((left,0,left+6,6)).getextrema()[0]>3, (w,h,left,'clipped planet')


def check_flight_search(page, url):
    # On a phone opening the keyboard can remove several screens of
    # landing heights, clamping the old scrollTop to the launch pad.
    def keyboard(shown):
        page.set_viewport_size(dict(width=390,height=410 if shown else 720))
        page.evaluate("new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")

    def flying(index):
        assert search.evaluate("e=>document.activeElement===e")
        assert page.locator('.begin').is_hidden()
        assert page.locator('.position').is_visible()
        assert page.locator('#destinations [aria-current=true]').get_attribute('data-stop')==str(index)
        if mode=='bifrost':
            assert page.locator('.planet').is_hidden()
            assert page.locator(f'[data-star="{index}"][aria-current=step]').count()==1

    def landing(index):
        flying(index)
        assert page.locator(f'[data-stage="{index}"]').evaluate("""s=>Math.abs(
            s.getBoundingClientRect().bottom-document.querySelector('.stations').getBoundingClientRect().bottom)<2""")

    for mode in ('bifrost','mondrian'):
        keyboard(False)
        fresh_document(page,url+f"?keyboard={mode}#frontier={mode}")
        page.locator('.begin').click()
        search=page.get_by_label("Search findings")
        search.click()
        keyboard(True)
        landing(0)
        if mode=='bifrost':
            # A rounded scroll position can leave a native scroll
            # animation just inside its range despite the inline pose
            # already having reached the landing. Visit both offsets.
            assert page.evaluate("""async()=>{
              const root=document.querySelector('#frontier')
              const panel=root.querySelector('.stations')
              const base=root.scrollHeight-root.clientHeight-panel.offsetHeight
              const planet=document.querySelector('.planet')
              for(const delta of [1,0]){
                root.scrollTop=base+delta
                await new Promise(done=>repaint(()=>repaint(done)))
                const style=getComputedStyle(planet)
                if(Math.abs(root.scrollTop-base-delta)>.5 ||
                   style.visibility!=='hidden' || +style.opacity!==0)return false
              }
              return true
            }"""), 'A rounded first landing revealed the planet'
            landing(0)
        page.keyboard.press('Escape')
        keyboard(False)
        page.locator('.position').click()
        page.locator('#destinations [data-stop="3"]').click()
        page.locator('.wheelConfirm').click()
        page.keyboard.press('/')
        keyboard(True)
        landing(3)
        search.fill("no-such-finding")
        landing(3)
        clear=page.locator('[data-stage="3"] [data-clear]')
        assert clear.evaluate("""e=>{const b=e.getBoundingClientRect()
          return document.elementFromPoint(b.x+b.width/2,b.y+b.height/2)===e}""")
        clear.click()
        assert search.input_value()==''
        landing(3)
        search.fill("xyxzx")
        hit=page.locator('#frontier article')
        assert hit.count()==1 and hit.get_attribute('data-finding')=='note/position-band'
        assert hit.evaluate("""e=>Math.abs(e.getBoundingClientRect().top-
              document.querySelector('.stations').getBoundingClientRect().top)<2""")
        assert page.locator('.begin').is_hidden()
        search.fill("xyxzx-miss")
        assert not hit.count() and page.locator('.position').is_visible()
        page.keyboard.press('Escape')
        assert search.input_value()==''
        landing(3)
        keyboard(False)
        landing(3)
        page.keyboard.press('Escape')
        assert search.evaluate("e=>document.activeElement!==e")

    # No reading guard may survive a shortcut or a history change.
    picker=page.locator('.position')
    for key,field in [('/',search),('Control+k',page.locator('#q'))]:
        picker.click()
        check_picker(page)
        page.keyboard.press(key)
        assert field.evaluate('e=>document.activeElement===e')
        assert not page.locator('.stopWheel').count()
        page.keyboard.press('Escape')
    picker.click()
    check_picker(page)
    page.evaluate("location.hash='#frontier=bifrost'")
    page.locator('.bifrost .begin').click()
    picker.wait_for()
    assert not page.locator('.stopWheel').count()


def check_wheel_header(page, url):
    page.set_viewport_size(dict(width=390,height=720))
    picker=page.locator('.position')
    menu=page.locator('#destinations')
    def open_wheel():
        picker.click()
        check_picker(page)
    def dismissed():
        assert not page.locator('.stopWheel').count()
        assert page.locator('#frontier').evaluate("e=>e.style.overflowY!=='hidden'")
    def sky():
        return page.locator('.wheelSky').evaluate("s=>getComputedStyle(s).backgroundColor")

    fresh_document(page,url+'?wheel=header#frontier=mondrian')
    for mode in ('mondrian','bifrost'):
        page.locator(f'.{mode} .begin').click()
        open_wheel()
        page.keyboard.press('ArrowUp')
        preview=menu.get_attribute('aria-activedescendant')
        before=sky()
        page.locator('#theme').click()
        assert sky()!=before and page.locator('html.light').count(), (mode,'theme blocked by wheel')
        assert menu.get_attribute('aria-activedescendant')==preview
        page.locator('#theme').press('Enter')
        assert sky()==before and page.locator('.stopWheel').count()
        # WebKit can leave the page itself focused after a header click.
        # Cancel from each focus destination without committing the preview.
        location=picker.text_content()
        for focus in ('#theme','.findTabs [aria-current=page]','body'):
            page.keyboard.press('ArrowUp')
            if focus=='body':
                menu.blur()
            else:
                page.locator(focus).focus()
            assert page.locator(focus).evaluate('e=>document.activeElement===e')
            page.keyboard.press('Escape')
            dismissed()
            assert picker.evaluate('e=>document.activeElement===e') and picker.text_content()==location
            open_wheel()
        page.locator('#theme').focus()
        # Focus in the header must not leave the keyboard shortcut bound
        # to a covered control.
        page.keyboard.press('/')
        assert page.locator('.findSearch input').evaluate('e=>document.activeElement===e')
        dismissed()
        page.keyboard.press('Escape')
        for button,dialog in [('#searchBtn','#q'),('#guide','#modal.info .modalBody')]:
            open_wheel()
            page.locator(button).click()
            page.locator(dialog).wait_for()
            dismissed()
            page.keyboard.press('Escape')
        open_wheel()
        if mode=='mondrian':
            for tab,view in [('#toOperations','#operations'),('#toOrion','#explore'),('#toGemini','#gemini')]:
                page.locator(tab).click()
                page.locator(view).wait_for()
                dismissed()
                # A hidden reader gets a final zero-size resize. Allow
                # delivery before remounting so page errors reach the test.
                page.evaluate('new Promise(resolve=>repaint(()=>repaint(resolve)))')
                page.locator('#toFrontier').click()
                page.locator('.mondrian .begin').click()
                open_wheel()
            page.locator('.findHead select').select_option('Checked')
            dismissed()
            open_wheel()
            page.locator('.findTabs a[href="#frontier=bifrost"]').click()
            page.locator('.bifrost .begin').wait_for()
        else:
            page.locator('#toOrion').click()
            page.locator('#explore').wait_for()
        dismissed()


def check_mobile_globe(page, url):
    # Simulate the safe areas and the hard clip WebKit can impose on
    # fixed descendants of the journey's scrollport on iPhone.
    for w,h,insets in ((390,664,'47px 0 34px'),(844,320,'0 47px 21px')):
        page.set_viewport_size(dict(width=w,height=h))
        fresh_document(page,url+f"?insets={w}#frontier=mondrian")
        page.add_style_tag(content='body{padding:'+insets+'}.stations{clip-path:inset(0)}')
        for mode in ('mondrian','bifrost'):
            if mode=='bifrost':
                page.locator('.findTabs a[href="#frontier=bifrost"]').click()
            page.locator('.'+mode+' .begin').wait_for()
            for fraction in ((0,.25,.5,.75,1) if mode=='mondrian' else (0,.25,.5)):
                page.locator('#frontier').evaluate("""async(root,t)=>{
                  root.scrollTop=root.scrollHeight-root.clientHeight-t*root.querySelector('.stations').offsetHeight
                  await new Promise(repaint)
                }""",fraction)
                if mode=='mondrian':
                    assert page.locator('.scenery:not(.present)').evaluate_all("""layers=>
                      layers.length && layers.every(s=>getComputedStyle(s).display==='none' &&
                        !s.getAnimations({subtree:true}).length)"""), 'Distant flights allocated during launch'
                check_surface(page,w,h)
            if mode=='mondrian':
                # Probe just the lower cable. Its line must end at the surface,
                # even though its layout box extends through the whole rail.
                probe=page.add_style_tag(content='.cable::after{pointer-events:auto}')
                assert page.locator('.cable').evaluate("""cable=>{
                  const {x,y}=new DOMPoint().matrixTransform(document.querySelector('.planet').getScreenCTM())
                  const hit=dy=>document.elementsFromPoint(x,y+dy).includes(cable)
                  return hit(-8) && !hit(8)
                }""")
                probe.evaluate("e=>e.remove()")
            assert page.locator('.planet').evaluate("e=>getComputedStyle(e).pointerEvents==='none'")
        page.locator('#toOperations').click()
        page.locator('.planet').wait_for(state='hidden')


def check_bird_motion(page):
    # Seek both motions separately. A silhouette that teleports
    # between keyframes still crosses the shaft at the midpoint.
    page.locator('.present .flypast.bird').first.evaluate("""bird=>{
      const body=bird.querySelector('svg')
      const sweep=bird.getAnimations().find(a=>a.animationName==='swoop')
      const bob=body.getAnimations().find(a=>a.animationName==='bob')
      for(const a of [sweep,bob]){
        a.pause()
        a.effect.updateTiming({delay:0})
        a.currentTime=0
      }
      const path=(a,axis)=>Array.from({length:17},(_,i)=>{
        a.currentTime=a.effect.getTiming().duration*(i+1)/18
        return body.getBoundingClientRect()[axis]
      })
      const smooth=points=>{
        const span=Math.max(...points)-Math.min(...points)
        return span>1 && points.slice(1).every((p,i)=>Math.abs(p-points[i])<span/4)
      }
      for(const points of [path(sweep,'x'),path(bob,'y')]){
        if(!smooth(points)||smooth(points.map((_,i)=>points[i<8?0:16])))
          throw Error('Expected a continuous bird path '+JSON.stringify(points))
      }
    }""")


def check_parked_wheel(page):
    # Bound the reservation before the tap, independently of which
    # part of the artwork the browser will composite.
    assert page.locator('.wheelFrame').evaluate("""wheel=>{
      const bounded=root=>{
        const reserved=[root,...root.querySelectorAll('*')].filter(
          e=>getComputedStyle(e).willChange!=='auto')
        return reserved.length<=1 && reserved.every(
          e=>e.clientWidth<=innerWidth+1 && e.clientHeight<=innerHeight)
      }
      if(!bounded(wheel))return false
      const extra=document.createElement('div')
      extra.style.cssText='position:absolute;height:200vh;will-change:transform'
      wheel.append(extra)
      try{
        if(bounded(extra))return false
        extra.style.height='40px'
        if(!bounded(extra))return false
        extra.append(extra.cloneNode())
        return !bounded(extra)
      }finally{extra.remove()}
    }"""), 'Hidden wheel reserved more than one viewport-sized surface'


def check_picker(page):
    page.wait_for_function("()=>document.querySelector('.stopWheel') && !document.querySelector('.stations.moving')")
    assert page.locator('.position').get_attribute('aria-expanded')=='true'
    assert page.locator('.position').is_hidden() and page.locator('.findSearch').is_hidden()
    assert page.locator('.openKey:visible').count()==0
    assert page.locator('#destinations').evaluate("""menu=>{
      const box=s=>document.querySelector(s).getBoundingClientRect()
      const stops=[...menu.querySelectorAll('[data-stop]')]
      const selected=menu.querySelector('[aria-selected=true]')
      const sky=box('.stations'),m=box('#destinations'),row=selected.getBoundingClientRect()
      // A narrow clip can leave both centres clickable. Probe the
      // whole diameter of a thumb target on each axis.
      const hit=(s)=>{
        const el=document.querySelector(s),b=box(s)
        const x=b.left+b.width/2,y=b.top+b.height/2
        return b.top>=sky.top && b.bottom<=sky.bottom+1 && b.left>=0 && b.right<=innerWidth &&
          [[0,0],[18,0],[-18,0],[0,18],[0,-18]].every(([dx,dy])=>
            el.contains(document.elementFromPoint(x+dx,y+dy)))
      }
      if(!hit('.wheelConfirm')||!hit('.wheelCancel'))return false
      const cancel=document.querySelector('.wheelCancel')
      const clip=cancel.style.clipPath
      try{
        cancel.style.clipPath='inset(calc(50% - 10px) 0)'
        if(hit('.wheelCancel'))return false
      }finally{cancel.style.clipPath=clip}
      return menu.getAttribute('role')==='listbox' && document.activeElement===menu &&
        selected===menu.querySelector('[aria-current=true]') && selected.getAttribute('role')==='option' &&
        selected.id && menu.getAttribute('aria-activedescendant')===selected.id &&
        Math.abs(row.top+row.height/2-m.top-m.height/2)<2 &&
        m.top>=box('.findHead').bottom-1 && m.bottom<=sky.bottom+1 && m.right<=sky.right+1 &&
        m.left>sky.left+sky.width*.25 &&
        stops.length && stops.every((s,i)=>+s.dataset.stop===stops.length-i-1)
    }""")


def wheel_clock(page):
    """Step native departure and wheel effects alongside Playwright's JavaScript clock.

    The page clock owns rAF but leaves the document timeline running.
    Seek the actual effects at each simulated presentation, including
    the first (possibly delayed) frame of a newly opened wheel.
    """
    advance=page.evaluate_handle("""()=>{
      const monitor=window.journeyProbe?.()
      const proto=Animation.prototype
      const native=Object.getOwnPropertyDescriptor(proto,'startTime')
      // rAF timestamps and the document clock have the same origin.
      // Playwright advances only the former. Expose that clock to the
      // roll and translate starts back into native timeline coordinates.
      const timeline=document.timeline
      const frameTime=performance.now.bind(performance)
      const nativeTime=Object.getOwnPropertyDescriptor(AnimationTimeline.prototype,'currentTime').get
      Object.defineProperty(timeline,'currentTime',{get:frameTime,configurable:true})
      // Preserve the actual start time, including a mid-flight reversal.
      // Driver latency between commands must not advance native time.
      Object.defineProperty(proto,'startTime',{...native,set(start){
        if(this.id==='departure'||this.effect?.target?.closest('.wheelFrame')){
          native.set.call(this,nativeTime.call(timeline)-(frameTime()-start))
          const position=this.currentTime
          this.pause()
          this.currentTime=position
        }else native.set.call(this,start)
      }})
      return elapsed=>{
        if(elapsed===null){
          delete timeline.currentTime
          Object.defineProperty(proto,'startTime',native)
          return
        }
        const wheel=document.querySelector('.wheelFrame')
        const departure=document.getAnimations().filter(a=>a.id==='departure')
        const effects=wheel.getAnimations({subtree:true})
        monitor?.wheel(effects)
        for(const a of [...departure,...effects]){
          const timing=a.effect.getTiming()
          const next=a.currentTime+elapsed
          if(next>=timing.duration)a.finish()
          else a.currentTime=next
        }
      }
    }""")
    def step(elapsed):
        if elapsed is not None:
            page.clock.fast_forward(elapsed)
        advance.evaluate("(advance, ms)=>advance(ms)",elapsed)
    return step


def glide(path):
    # Progress along the measured chord must be continuous, starting
    # and ending more gently than in transit. No specific easing curve.
    steps=[math.dist(a,b) for a,b in zip(path,path[1:])]
    assert min(steps)>0 and max(steps[0],steps[-1])<min(steps[2:4]), steps
    assert all(math.dist(a,path[-1])>math.dist(b,path[-1]) for a,b in zip(path,path[1:])), path


def check_stop_wheel(page):
    # The first destination comes out of the selector. It is the actual
    # button in the scrollable wheel, not a copy over a moving page.
    root=page.locator('#frontier')
    menu=page.locator('#destinations')
    picker=page.locator('.position')
    def settled(index):
        assert page.evaluate("""i=>{
          const q=s=>document.querySelector(s)
          return !q('.stopWheel,.stations.moving') &&
            +q('#destinations [aria-current=true]').dataset.stop===i &&
            Math.abs(q('[data-stage="'+i+'"]').getBoundingClientRect().bottom-
                     q('.stations').getBoundingClientRect().bottom)<2
        }""",index), index

    def pose(wheel=False):
        return page.evaluate("""wheel=>{
          const hull=document.querySelector(wheel?'.wheelCraft':'.cab,.ship')
          const m=hull.getScreenCTM()
          return [m.e,m.f,Math.hypot(m.a,m.b)]
        }""",wheel)

    def centre(item):
        return item.evaluate("""e=>{
          const b=e.getBoundingClientRect()
          return [b.x+b.width/2,b.y+b.height/2]
        }""")

    def preview(index):
        page.wait_for_function("""i=>{
          const row=document.querySelector('#destinations [aria-selected=true]')
          const mid=e=>{const b=e.getBoundingClientRect();return b.y+b.height/2}
          return row?.dataset.stop===String(i) &&
            Math.abs(mid(row)-mid(document.querySelector('.wheelNeedle')))<2
        }""",arg=index)

    current=menu.locator('[aria-current=true]')
    sibling=menu.locator('[data-stop="1"]')
    page.clock.pause_at(page.evaluate("Date.now()/1000 + 2"))
    step=wheel_clock(page)
    try:
        # A cold WebKit paint can arrive several refreshes late. Simulate
        # that gap independently of runner speed. The label and craft
        # must still start together at their original screen positions.
        hull=page.locator('.wheelVessel').evaluate_handle("h=>h.firstElementChild")
        def parked():
            assert menu.evaluate("""m=>{
              const options=[...m.querySelectorAll('button:enabled')]
              const current=options.indexOf(m.querySelector('[aria-current=true]'))
              return current>=0 && Math.abs(current*options[0].offsetHeight-m.scrollTop)<2
            }"""), 'Cold wheel must start on the current enabled row before the tap'
            assert hull.evaluate("""e=>{
              const wheel=document.querySelector('.wheelFrame')
              const view=wheel.querySelector('.wheelVessel').viewBox.baseVal
              return e && view.width<=.65*view.height && wheel.querySelector('.wheelVessel').firstElementChild===e &&
                !wheel.querySelector('.thrusters') && parseFloat(wheel.style.getPropertyValue('--pitch'))>=48
            }""")
        parked()
        track=menu.evaluate_handle("m=>m.parentElement")
        assert track.evaluate("t=>t.classList.contains('wheelTrack')")
        start=pose()
        button=centre(picker)
        assert picker.evaluate("""picker=>{
          const q=s=>document.querySelector(s)
          const menu=q('#destinations'), row=menu.querySelector('[aria-current=true]')
          const layer=getComputedStyle(q('.stations')).zIndex
          if(!row.matches('[aria-selected=true]'))return false
          const writes=new MutationObserver(()=>{})
          writes.observe(menu,{attributes:true,subtree:true,attributeFilter:['aria-selected','style']})
          for(const parked of document.querySelectorAll('.wheelSky,.wheelNeedle,.wheelActions'))
            writes.observe(parked,{attributes:true,attributeFilter:['style']})
          const anchors=[[picker,'getBoundingClientRect'],[q('.stations'),'getBoundingClientRect'],
            [q('.cab,.ship'),'getScreenCTM']]
          let reads=0
          for(const [el,key] of anchors){
            const measure=el[key]
            el[key]=function(){reads++;return measure.call(this)}
          }
          const Native=window.Animation
          window.Animation=new Proxy(Native,{construct(target,args){
            if(args[0]?.target?.closest('.wheelFrame')&&!args[0].target.matches('.wheelVessel,.wheelTrack'))
              throw Error('Allocated a parked animation on tap')
            return Reflect.construct(target,args)
          }})
          const Effect=window.KeyframeEffect
          window.KeyframeEffect=new Proxy(Effect,{construct(target,args){
            if(args[0]?.closest('.wheelFrame')&&!args[0].matches('.wheelVessel,.wheelTrack'))
              throw Error('Parsed a parked row or fade on tap')
            return Reflect.construct(target,args)
          }})
          try{
            picker.click()
            if(getComputedStyle(q('.stations')).zIndex!==layer)
              throw Error('Restacked the journey to open its wheel')
            const animated=(el,prop)=>el.getAnimations().some(a=>
              a.timeline===document.timeline && a.effect.getKeyframes().some(frame=>prop in frame))
            const effects=q('.wheelFrame').getAnimations({subtree:true})
            return !reads && !writes.takeRecords().length && q('.wheelVessel').style.transform &&
              effects.every(a=>a.effect.getKeyframes().length<=5 &&
                a.effect.getKeyframes().every(frame=>!frame.transform ||
                  new DOMMatrixReadOnly(frame.transform).is2D)) &&
              ['.wheelVessel','.wheelTrack','#destinations [data-stop="1"]'].every(
                sel=>animated(q(sel),'transform')) &&
              [q('.wheelSky'),q('.wheelActions'),q('.wheelNeedle'),...row.querySelectorAll('data,small,time')]
                .every(el=>animated(el,'opacity'))
          }finally{
            window.Animation=Native
            window.KeyframeEffect=Effect
            writes.disconnect()
            for(const [el,key] of anchors)delete el[key]
          }
        }"""), 'Opening remeasured or restyled the parked wheel, reset the selection or lost a native animation'
        step(0)
        assert page.locator('.wheelCraft').evaluate("""craft=>{
          const jets=craft.querySelector('.nozzles')
          return getComputedStyle(craft).willChange.includes('transform') &&
            getComputedStyle(jets).willChange==='transform' &&
            +getComputedStyle(jets).fillOpacity===0
        }"""), 'Exhaust must be isolated before the burn'
        assert math.dist(start,pose(True))<2 and math.dist(button,centre(current))<4
        def duration():
            return page.locator('.wheelCraft').evaluate("e=>e.getAnimations().find(a=>a.effect.getKeyframes().some(k=>k.transform)).effect.getTiming().duration")
        span=duration()
        lag=round(span*.3)
        step(lag)
        delayed=pose(True)
        assert math.dist(start,delayed)>5 and math.dist(button,centre(current))>5
        assert menu.evaluate("""(m,track)=>{
          const sky=document.querySelector('.wheelSky')
          const rail=sky.querySelector('.wheelRails')
          const stars=sky.querySelector('svg')
          const source=document.querySelector('.starlight svg').children
          const points=[...stars.children]
          const bounds=sky.getBoundingClientRect()
          return bounds.left<=1 && bounds.right>=innerWidth-1 &&
            m.parentElement===track && getComputedStyle(m).maskImage==='none' &&
            +getComputedStyle(stars).opacity===1 && points.length>0 && points.length===source.length &&
            points.every((point,i)=>{
              const paint=getComputedStyle(point)
              const original=getComputedStyle(source[i])
              if(+original.opacity!==1)return false
              return +paint.opacity===1 && +paint.fillOpacity>0 && +paint.fillOpacity<+original.fillOpacity
            }) &&
            !!rail===!!document.querySelector('.mondrian') &&
            (!rail||(!rail.childElementCount && getComputedStyle(rail).maskImage==='none' &&
              ['::before','::after'].every(end=>getComputedStyle(rail,end).borderImageSource!=='none'))) &&
            !document.querySelector('.findingStream').inert &&
            m.closest('[role=dialog]:not([aria-modal=true],[aria-hidden])')?.getAttribute('aria-label')
        }""",track)
        if page.locator('.mondrian').count():
            assert page.locator('.present .flypast').evaluate_all("""flights=>flights.length>0 &&
              flights.every(f=>getComputedStyle(f).animationPlayState==='paused' &&
                getComputedStyle(f.querySelector('svg')).animationPlayState==='paused' &&
                getComputedStyle(f.closest('.skyPlane')).transitionDuration==='0s' &&
                getComputedStyle(f).transitionDuration==='0s' &&
                getComputedStyle(f.querySelector('svg')).transitionDuration==='0s')""")
        step(round(span/2)-lag)
        # A delayed first refresh must use the elapsed time. Compare it
        # below with the same instant in an uninterrupted opening.
        assert math.dist(start,pose(True))>math.dist(start,delayed)
        assert page.locator('.planetCamera').evaluate("e=>!e.style.opacity")
        # An early plateau at full opacity delays the underlying paint
        # until the middle of the return, even with smooth hull motion.
        assert page.locator('.wheelGlow').evaluate("""glow=>{
          const sky=document.querySelector('.wheelSky')
          function ink(el){
            let a=1
            for(;el;el=el.parentElement){
              const s=getComputedStyle(el)
              if(s.visibility==='hidden'||s.display==='none')return 0
              a*=+s.opacity
            }
            return a
          }
          const fade=ink(sky)
          const together=()=>Math.abs(ink(glow)-fade)<.05
          if(fade<=0 || fade>=1 || !together())return false
          // An extra fade dims the halo even when the sky is correct.
          const opacity=glow.style.opacity
          try{
            glow.style.setProperty('opacity','.5','important')
            return !together()
          }finally{glow.style.opacity=opacity}
        }"""), 'The halo and sky must fade together through half zoom'
        midway=pose(True)
        fold=sibling.evaluate_handle("b=>b.getAnimations().find(a=>a.effect.getKeyframes().some(f=>f.transform)).effect")
        page.keyboard.press("Escape")
        step(0)
        assert math.dist(midway,pose(True))<2, 'Cancelling mid-zoom jumped to the end'
        step(round(span)+100)
        settled(0)
        assert menu.evaluate("(m,track)=>m.parentElement===track",track)
        assert menu.is_hidden()
        assert page.locator('.wheelFrame').get_attribute('aria-hidden')=='true'
        assert page.locator('.wheelFrame').evaluate("""wheel=>
          +getComputedStyle(wheel).opacity===0 && getComputedStyle(wheel).pointerEvents==='none' &&
          !wheel.getAnimations({subtree:true}).length &&
          [wheel,...wheel.querySelectorAll('*')].every(e=>getComputedStyle(e).willChange==='auto') &&
          [...wheel.querySelectorAll('button')].every(b=>getComputedStyle(b).visibility==='hidden')""")
        track.dispose()
        for origin,index in [(0,4),(4,0)]:
            start=pose()
            button=centre(picker)
            before=root.evaluate("e=>e.scrollTop")
            picker.evaluate('e=>e.click()')
            step(0)
            assert page.locator('.stations.moving').count()==1
            assert math.dist(start,pose(True))<2
            if origin==0:
                assert sibling.evaluate(" (b,fold)=>b.getAnimations().some(a=>a.effect===fold)",fold), 'Cancel rebuilt the same row paths'
                fold.dispose()
            assert math.dist(button,centre(current))<4
            assert math.dist(centre(current),centre(sibling))<4
            # Folds must not pull distant milestones into the paint area.
            if page.locator('.bifrost').count():
                assert menu.evaluate("""menu=>{
                  const b=menu.querySelector('[data-end]')
                  const h=menu.getBoundingClientRect()
                  return b.getBoundingClientRect().bottom<h.top &&
                    getComputedStyle(b).transform==='none'
                }""")
            # The native menu keeps all options. Folding a row that
            # ends outside the menu makes it flash in and rasterise
            # part way through the return.
            assert menu.evaluate("""m=>{
              const rows=[...m.querySelectorAll('button:enabled')]
              const selected=m.querySelector('[aria-selected=true]')
              const pitch=selected.offsetHeight
              return rows.every((b,i)=>Math.abs(i-rows.indexOf(selected))*pitch<=m.clientHeight/2+.5 ||
                (!b.getAnimations().length && +getComputedStyle(b).opacity===0))
            }"""), 'Out-of-view row joined the fold'
            # Check actual projected positions at equal time intervals.
            # Repeating a pose and catching up later must fail even if
            # both endpoints and every callback time are correct.
            trajectory=[start]
            step(16)
            assert math.dist(start,pose(True))>.05
            last=16
            samples={round(i*span/6) for i in range(1,6)}
            for t in sorted(samples|{lag}):
                step(t-last)
                last=t
                point=pose(True)
                if t==lag and origin==0:
                    assert math.dist(delayed,point)<2, (delayed,point)
                if t in samples:
                    trajectory.append(point)
            menu.evaluate('''m=>{
              const native=Object.getOwnPropertyDescriptor(Element.prototype,'scrollTop')
              m.redundantWrites=0
              Object.defineProperty(m,'scrollTop',{configurable:true,get:native.get,
                set(x){
                  if(x===native.get.call(this))m.redundantWrites++
                  native.set.call(this,x)
                }})
            }''')
            step(round(span)-last+100)
            assert menu.evaluate('m=>{delete m.scrollTop; return !m.redundantWrites}'), 'Centred list scrolled again on opening'
            opened=pose(True)
            assert menu.evaluate("""m=>{
              const rows=[...m.querySelectorAll('button:enabled')]
              const current=rows.findIndex(b=>b.getAttribute('aria-selected')==='true')
              const reach=Math.ceil(m.clientHeight/(2*rows[current].offsetHeight))
              return getComputedStyle(m.parentElement).willChange==='transform' &&
                getComputedStyle(m.parentElement).contain.split(" ").includes("size") &&
                rows.every((b,i)=>Math.abs(current-i)<=reach ?
                  ['transform','opacity'].every(k=>getComputedStyle(b).willChange.includes(k)) :
                  getComputedStyle(b).willChange==='auto')
            }"""), 'Keep only the folded rows ready between zoom and scroll'
            trajectory.append(opened)
            glide(trajectory)
            for i in range(1,len(trajectory)-1):
                reject(glide, trajectory[:i]+[trajectory[i-1]]+trajectory[i+1:])
            reject(glide, list(reversed(trajectory[:3]))+trajectory[3:])
            assert opened[2]>start[2]*1.25
            assert page.locator('.wheelCraft').is_visible()
            assert math.dist(button,centre(current))>50
            assert abs(centre(current)[1]-centre(sibling)[1])>40
            check_picker(page)
            if origin==0:
                from wheel_ink import check_wheel_ink
                check_wheel_ink(page)
            # Read status from the itinerary, independently of distance
            # opacity and the previewed stop's highlight.
            if origin==0 and page.locator('.bifrost').count():
                assert menu.evaluate("""async menu=>{
                  const {milestones}=(await import('./findings.js')).journey
                  const swatch=document.createElement('span')
                  menu.append(swatch)
                  const colour=token=>{
                    swatch.style.color='var(--'+token+')'
                    return getComputedStyle(swatch).color
                  }
                  const full=colour('text'),muted=colour('muted'),selected=colour('accent')
                  swatch.remove()
                  return full!==muted && new Set(milestones.map(m=>m.reached)).size===2 &&
                    milestones.every(({date,reached},i)=>{
                      const row=menu.querySelector('[data-stop="'+i+'"]')
                      const star=row.querySelector('svg[role=img]'),time=row.querySelector('time')
                      const text=getComputedStyle(row.querySelector('strong')).color
                      return star?.clientWidth>=14 && star.getAttribute('aria-label')===(reached?'Reached':'Ahead') &&
                        (getComputedStyle(star.querySelector('path')).fill!=='none')===reached &&
                        text===(!reached?muted:i?full:selected) &&
                        (!date || (parseFloat(getComputedStyle(time).fontSize)>=14 && getComputedStyle(time).color===text))
                    })
                }""")
            target=menu.locator(f'[data-stop="{index}"]')
            assert target.evaluate("""e=>{
              const m=e.closest('#destinations')
              const native=Object.getOwnPropertyDescriptor(Element.prototype,'scrollTop')
              let before=false
              Object.defineProperty(m,'scrollTop',{configurable:true,get(){
                before=e.getAttribute('aria-selected')==='false'
                return native.get.call(this)
              }})
              // A handler can start late in its frame. Put the wall clock
              // ahead of the frame clock, beyond the entire test step.
              const now=performance.now
              performance.now=()=>now.call(performance)+1000
              try{
                e.click()
                return before
              }finally{performance.now=now;delete m.scrollTop}
            }"""), 'Picking a row forced a scroll read after selection'
            assert target.get_attribute('aria-selected')=='true'
            # Both rims of a short roll need their textures before it
            # starts. Keep the rest of a long list off the compositor.
            assert menu.evaluate("""m=>{
              const rows=[...m.querySelectorAll('button:enabled')]
              const source=rows.findIndex(b=>b.getAttribute('aria-current')==='true')
              const target=rows.findIndex(b=>b.getAttribute('aria-selected')==='true')
              const reach=Math.ceil(m.clientHeight/(2*rows[source].offsetHeight))
              return rows.every((b,i)=>getComputedStyle(b).willChange.includes('transform')===
                (Math.min(Math.abs(i-source),Math.abs(i-target))<=reach))
            }"""), 'The rolling wheel would allocate a rim partway through the gesture'
            step(400)
            assert current.get_attribute('data-stop')==str(origin)
            assert root.evaluate("e=>e.scrollTop")==before
            assert menu.evaluate('''m=>{
              const native=Object.getOwnPropertyDescriptor(Element.prototype,'scrollTop')
              let writes=0
              Object.defineProperty(m,'scrollTop',{configurable:true,get:native.get,
                set(x){writes++;native.set.call(this,x)}})
              try{
                document.querySelector('.wheelConfirm').click()
                return writes===0
              }finally{delete m.scrollTop}
            }'''), 'Centred list scrolled again on confirm'
            span=duration()
            early,middle,late=round(span/5),round(span*5/8),round(span)-8
            step(early)
            assert current.get_attribute('data-stop')==str(index) and root.evaluate('e=>e.scrollTop')!=before
            if origin==0 and page.locator('.mondrian').count():
                assert page.locator('.scenery[data-sky="2"]').evaluate('''s=>
                  s.hidden && !s.getAnimations({subtree:true}).length'''), 'Jump mounted the skipped sky'
            assert page.locator('.wheelCraft .thrusters').evaluate("""jets=>{
              // The flame stays in its existing layer during the
              // return. Only the strength of the burn changes.
              const effects=jets.getAnimations()
              if(!effects.length||effects.some(a=>a.effect.getKeyframes().some(
                  f=>'opacity' in f||'transform' in f)))throw Error('Independent jet raster')
              return +getComputedStyle(jets).opacity===1 &&
                jets.getAttribute('fill-rule')==='evenodd' &&
                [...jets.querySelectorAll('path')].every(p=>+getComputedStyle(p).fillOpacity>.9) &&
                jets.childElementCount===(document.querySelector('.bifrost')?1:2) &&
                [...jets.children].every(g=>g.getBoundingClientRect().height>5)
            }""")
            step(middle-early)
            assert page.locator('.wheelActions').evaluate("e=>0<+getComputedStyle(e).opacity && +getComputedStyle(e).opacity<.5"), 'Actions left the fade mid-return'
            step(late-middle)
            assert page.locator('.wheelCraft .thrusters').evaluate("""e=>{
              const s=getComputedStyle(e)
              return +s.opacity===1 && +s.fillOpacity===0 &&
                [...e.querySelectorAll('path')].every(p=>+getComputedStyle(p).fillOpacity===0) &&
                [...e.children].every(g=>{
                  const style=getComputedStyle(g)
                  const m=new DOMMatrixReadOnly(style.transform)
                  return m.a>0 && m.d===m.a &&
                    m.e===parseFloat(style.getPropertyValue('--outlet')) &&
                    m.f===parseFloat(style.getPropertyValue('--nozzle'))
                })
            }"""), 'Exhaust must go dark without collapsing its layer'
            assert page.locator('.stations.moving').count()==1
            end=pose(True)
            label=centre(target)
            step(100)
            settled(index)
            parked()
            if page.locator('.mondrian').count():
                assert page.locator('.present .flypast').evaluate_all("""flights=>flights.length>0 &&
                  flights.every(f=>getComputedStyle(f).animationPlayState==='running')""")
            assert math.dist(end,pose())<2
            assert math.dist(label,centre(picker))<4
        hull.dispose()
    finally:
        step(None)
        page.clock.resume()

    # Native scrolling alone selects a different option in each direction.
    # Keep the page still until confirmation and recover the same scroll
    # offset on either form of cancellation.
    before=root.evaluate("e=>e.scrollTop")
    picker.click()
    check_picker(page)
    # Keep the reading unavailable without invalidating its whole subtree.
    # Try to leave by keyboard, direct focus and a background activation.
    page.keyboard.press('Shift+Tab')
    assert page.evaluate("!!document.activeElement.closest('.top,.findHead')"), 'Wheel trapped backward Tab'
    menu.focus()
    for key,target in [('Tab','.wheelCancel'),('Shift+Tab','#destinations'),
                       ('Tab','.wheelCancel'),('Tab','.wheelConfirm'),('Tab','.top .brand')]:
        page.keyboard.press(key)
        assert page.locator(target).evaluate("e=>document.activeElement===e"), (key,target)
    menu.focus()
    assert menu.evaluate("""m=>{
      const link=document.querySelector('.findingStream a[href]')
      if(!link)return false
      let reached=false
      const record=e=>{reached=true;e.preventDefault()}
      link.addEventListener('click',record)
      link.focus({preventScroll:true})
      link.click()
      link.removeEventListener('click',record)
      return !reached && link.closest('[aria-hidden=true]') && document.activeElement===m &&
        getComputedStyle(document.querySelector('#frontier')).overflowY==='hidden'
    }"""), 'Wheel leaked focus or activation to the reading'
    assert root.evaluate("e=>e.scrollTop")==before
    # Scrolling the stars must leave the light on the vehicle.
    glow=page.locator('.wheelGlow')
    light=glow.bounding_box()
    assert light
    assert glow.evaluate("""el=>{
      const s=getComputedStyle(el), sky=el.parentElement.getBoundingClientRect()
      const hub=parseFloat(s.getPropertyValue('--hub'))
      const box=el.getBoundingClientRect()
      return el.viewBox.baseVal.width>0 && s.transform==='none' &&
        [s.top,s.left,s.width,s.height].every(x=>Number.isInteger(parseFloat(x))) &&
        Math.abs(box.top-sky.top+box.height/2-hub)<=.5 &&
        box.height>document.querySelector('#destinations [aria-selected=true]').getBoundingClientRect().height &&
        box.top>=sky.top-1 && box.bottom<=sky.bottom+1
    }"""), 'Halo must stay centred with whole-pixel edges'
    for index in [2,1]:
        menu.evaluate("""(list,i)=>{
          const row=list.querySelector('[data-stop="'+i+'"]')
          list.scrollTop+=row.offsetTop-list.querySelector('[aria-selected=true]').offsetTop
        }""",index)
        preview(index)
        box=glow.bounding_box()
        assert box and all(abs(box[k]-light[k])<1 for k in box), 'Halo drifted with stars'
        assert root.evaluate("e=>e.scrollTop")==before and current.get_attribute('data-stop')=='0'
    craft=page.locator('.wheelCraft').element_handle()
    page.locator('.wheelCancel').click()
    page.wait_for_function("()=>!document.querySelector('.stopWheel')")
    assert craft.evaluate("e=>!e.querySelector('.thrusters')")
    assert picker.evaluate("e=>document.activeElement===e") and root.evaluate("e=>e.scrollTop")==before
    settled(0)
    assert page.locator('.findingStream a[href]').first.evaluate("""a=>{
      a.focus({preventScroll:true})
      return document.activeElement===a && !a.closest('[aria-hidden=true]')
    }"""), 'Background focus stayed blocked after dismissal'
    page.emulate_media(reduced_motion="reduce")
    try:
        picker.click()
        check_picker(page)
        page.keyboard.press('ArrowUp')
        preview(1)
        page.keyboard.press('Escape')
        assert root.evaluate("e=>e.scrollTop")==before
        settled(0)
        for index,key in [(1,'ArrowUp'),(0,'ArrowDown')]:
            picker.click()
            page.keyboard.press(key)
            preview(index)
            craft=page.locator('.wheelCraft').element_handle()
            page.keyboard.press('Enter')
            settled(index)
            assert craft.evaluate("e=>!e.querySelector('.thrusters')")
    finally:
        page.emulate_media(reduced_motion="no-preference")


def frontier_page(browser):
    page = browser.new_page(reduced_motion="reduce")
    # Scroll timelines advance on browser refreshes, outside the script clock.
    page.context.add_init_script("window.repaint=requestAnimationFrame.bind(window)")
    page.context.add_init_script(JOURNEY)
    page.clock.install()
    page.set_default_timeout(5500)
    return page


def check_frontier_phone(browser, url):
    findings_journey(browser, url, 320, 568)


def check_frontier_desktop(browser, url):
    findings_journey(browser, url, 1280, 820)


def check_launch_motion(page):
    # Sample every 8 ms, keeping every 16 ms pose and its midpoint.
    # The faster lift-off bends the planet path within one 60 Hz frame.
    # The axis-aligned height catches a sudden reversal of the ship's bank
    # even when the underlying SVG scale is perfectly differentiable.
    page.clock.pause_at(page.evaluate('Date.now()/1000 + 1'))
    try:
        path=page.evaluate("""async()=>{
          const monitor=journeyProbe()
          monitor.controls()
          const frames=[monitor.pose()]
          const camera=document.querySelector('.planetCamera')
          const drawings=document.querySelectorAll('.planet,.launchScene :is(.cab,.gantry,.mapFrame,.cable)')
          const map=document.querySelector('.starMap')
          if(map&&map.clientWidth>map.parentElement.clientWidth)
            throw Error('Trail texture exceeds the rail')
          const title=document.querySelector('.launchTitle')
          const root=document.querySelector('#frontier'), base=root.scrollTop
          const panel=document.querySelector('.stations')
          const landing=document.querySelector('.findingStream .landing')
          const craft=document.querySelector('.ship,.cab')
          const vehicle=document.querySelector('.vehicle')
          const controls=[title,document.querySelector('.begin')]
          const layers=controls.map(e=>getComputedStyle(e).transform)
          const path=[]
          controls[1].click()
          const effects=document.getAnimations().filter(a=>a.id==='departure')
          const duration=effects[0]?.effect.getTiming().duration
          if(!effects.length || !Number.isFinite(duration) || !effects.every(a=>
            a.timeline===document.timeline && a.effect.getTiming().duration===duration &&
            a.startTime===effects[0].startTime))throw Error('Expected a shared native departure clock')
          if(map){
            const motion=effects.filter(a=>a.effect.target===map.closest('.mapFrame'))
            if(motion.length!==1||motion[0].effect.getKeyframes().some(f=>!f.transform))
              throw Error('Road moves on independent transform tracks')
          }
          const fade=effects.find(a=>a.effect.target.closest('.landing')&&
            a.effect.getKeyframes().some(f=>'opacity' in f))?.effect.target
          if(!fade?.contains(landing.querySelector('header'))||
              ![...landing.querySelectorAll('button')].every(b=>fade.contains(b))||
              Math.abs(fade.getBoundingClientRect().bottom-fade.lastElementChild.getBoundingClientRect().bottom)>1)
            throw Error('Reading fade includes empty space or misses content')
          for(const star of panel.querySelectorAll('.starlight circle')){
            const ink=getComputedStyle(star)
            if(+ink.opacity!==1||+ink.fillOpacity<=0)
              throw Error('Compositing a star instead of painting its fill')
          }
          const dock=document.querySelector('.findDock')
          // An opacity effect of its own makes the invisible flame request
          // its first raster while the ship is already changing bearing.
          const flame=document.querySelector('.exhaust')
          // A combined fill and stroke would require a temporary
          // transparency group as the first exhaust appears.
          if(flame && (getComputedStyle(flame).fill!=='none' || getComputedStyle(flame).stroke==='none'))
            throw Error('Exhaust must fade as one stroke')
          if(flame && effects.some(a=>a.effect.target===flame &&
              a.effect.getKeyframes().some(frame=>'opacity' in frame)))
            throw Error('Independent exhaust raster at lift-off')
          const corners=effects.filter(a=>dock.contains(a.effect.target))
          if(corners.length!==1||corners[0].effect.target!==dock)
            throw Error('Separate control animations allocate textures at reveal')
          for(const a of effects)a.pause()
          // Chromium retiles at 1.5 screen pixels per texture
          // pixel. Leave room for layout rounding in either axis.
          function withinBudget(drawing){
            const texture=drawing.getBoundingClientRect(), style=getComputedStyle(drawing)
            return Math.max(texture.width/parseFloat(style.width),
              texture.height/parseFloat(style.height))<1.49
          }
          const trail=map?.querySelector('.trail')
          const clip=map?.querySelector('#travelled rect')
          const planets=map?.querySelector('.waypoints'), levels=new Set()
          function sample(time){
            for(const a of effects)a.currentTime=time
            frames.push(monitor.pose())
            if(root.scrollTop!==base)throw Error('Native scroll competed with the camera')
            const far=+getComputedStyle(panel.querySelector('.starlight svg:last-child')).opacity
            const heading=+getComputedStyle(title).opacity
            if((time===0&&far<=0)||(heading===0&&far>0)||(heading>0.2&&heading<0.8&&!(far>0&&far<heading)))
              throw Error('Stars cover the reading column or lost the title fade')
            const ink=+getComputedStyle(dock.querySelector('.findSearch')).opacity
            const backing=+getComputedStyle(dock.querySelector('.stops'),'::before').opacity
            if(ink!==backing||time===0&&ink!==0||time===duration&&ink!==1)
              throw Error('Corner reveals diverged from the camera')
            const m=craft.getScreenCTM()
            const box=craft.getBoundingClientRect()
            const lens=camera.getBoundingClientRect()
            if(map&&!withinBudget(map))throw Error('Trail needs new tiles at '+time+'ms')
            if(trail){
              const group=getComputedStyle(planets)
              if(+group.opacity!==1 || group.fillOpacity!==group.strokeOpacity)
                throw Error('Waypoints require a common fill and stroke fade')
              levels.add(group.fillOpacity)
              // Moving the road and undoing its movement inside the
              // aperture gives the right endpoint but repaints the path.
              const matrix=e=>new DOMMatrixReadOnly(getComputedStyle(e).transform)
              const edge=matrix(clip).f
              const road=trail.getScreenCTM()
              if(!matrix(trail).isIdentity||!matrix(trail.parentElement).isIdentity||
                 Math.abs(road.f+edge*road.d-m.f)>1)
                throw Error('Moving path or detached clip at '+time+'ms')
            }
            for(const drawing of drawings)if(!withinBudget(drawing))
              throw Error(drawing.classList+' needs new tiles at '+time+'ms')
            path.push({time, scale:Math.hypot(m.a,m.b),
              fades:controls.map((e,i)=>{
                const style=getComputedStyle(e)
                if(style.transform!==layers[i] || style.filter!=='none' || style.maskImage!=='none')
                  throw Error('Departure must only change title and button opacity')
                return +style.opacity
              }),
              pan:parseFloat(getComputedStyle(vehicle).translate),
              scroll:panel.getBoundingClientRect().bottom-landing.getBoundingClientRect().bottom,
              reading:+getComputedStyle(landing.querySelector('.arrival')).opacity,
              height:box.height, width:box.width, x:m.e,
              top:lens.top, centre:lens.left+lens.width/2, zoom:lens.width,
              hidden:getComputedStyle(title).visibility==='hidden'})
          }
          for(let t=0;t<duration;t+=8)sample(t)
          sample(duration)
          if(map && levels.size<3)throw Error('Missing gradual planet reveal')
          // Return to the full zoom before the craft lifts off.
          const peak=Math.max(...path.map(p=>p.zoom))
          const time=path.find(p=>p.zoom>=peak*.999).time
          for(const a of effects)a.currentTime=time
          if(drawings.length<2)throw Error('Missing camera surfaces')
          for(const drawing of drawings){
            drawing.style.setProperty('--density','1')
            if(withinBudget(drawing))throw Error('Missed tile replacement on '+drawing.classList)
            drawing.style.removeProperty('--density')
          }
          for(const a of effects)a.currentTime=duration
          for(const a of effects)a.finish()
          // Sample the first native scroll frame and its successor. The
          // scroll timeline must never flash the old pose at the handoff.
          for(let i=0;i<2;i++){
            await new Promise(repaint)
            frames.push(monitor.pose())
          }
          monitor.check('departure and handoff',frames)
          monitor.trip()
          return path
        }""")
        scheduled_launch(path[-1]['time'], one_screen(page))
        assert all(0 < b['time']-a['time'] <= 8 for a,b in zip(path,path[1:]))
        assert abs(path[-1]['scroll'])<1 and path[-1]['reading']==1
        # Rounding the camera with scrollTop used to leave the last
        # refreshes stationary even with perfectly punctual callbacks.
        tail=[r['pan'] for r in path[-4:]]
        assert tail[0]>tail[1]>tail[2]>=tail[3]==0, ('Premature landing',tail)
        # The compositor budget checks re-rasterisation independently.
        assert max(row['zoom'] for row in path)>path[0]['zoom']
        peak=max(row['scale'] for row in path)
        early=[row['scale'] for row in path if row['time']<=100]
        assert max(early)>1.005*path[0]['scale'], 'Delayed zoom'
        hold=[row for row in path if row['scale']>=.9999*peak]
        assert hold[-1]['time']-hold[0]['time']>=.075*path[-1]['time'] and hold[0]['x']-hold[-1]['x']>10, hold

        # During the zoom the top of the camera can surge while scrollTop
        # remains smooth. Compare actual CSS pixels on the same frames.
        frames=list(zip(path,path[1:]))
        scroll=max(a['scroll']-b['scroll'] for a,b in frames)
        pan=[(b['time'],a['top']-b['top']) for a,b in frames if b['time']<=hold[0]['time']]
        speed=max(step for _,step in pan)
        assert speed<=1.33*scroll, ('Camera surge',speed,scroll)
        hidden=next(r['time'] for r in path if r['hidden'])
        fades=[]
        for channel in zip(*(r['fades'] for r in path)):
            assert channel[0]==1 and channel[-1]==0 and len(set(channel))>40
            assert all(0<=a-b<.05 for a,b in zip(channel,channel[1:])), 'Fade jumped or reversed'
            fades.append(path[channel.index(0)]['time'])
        assert len(fades)==2 and max(fades)==hidden, 'Title visibility and fade disagree'
        departure(path)
        departure_controls(path)
        # Until the lens begins braking, equal pan distances must buy
        # equal magnification. Inspect the two independent projections.
        start=path[0]
        span=hold[0]['zoom']-start['zoom']
        cruise=[r for r in path if r['zoom']-start['zoom']<=.8*span]
        end=cruise[-1]
        assert len(cruise)>20 and span>0
        for r in cruise:
            pan_fraction=(r['centre']-start['centre'])/(end['centre']-start['centre'])
            zoom_fraction=(r['zoom']-start['zoom'])/(end['zoom']-start['zoom'])
            assert abs(pan_fraction-zoom_fraction)<.01, ('Lens outran pan',r)

        # A diminishing scale can hide a broadside rebound. Neither
        # projected dimension may grow again, even over several frames.
        for axis in ('height','width'):
            smallest=math.inf
            for row in path:
                if row['time']>=hold[-1]['time']:
                    smallest=min(smallest,row[axis])
                    assert row[axis]<=smallest+.2, ('Hull rebound',axis,smallest,row)
        size=[row['height'] for row in path]
        steps=[b-a for a,b in zip(size,size[1:])]
        jerk=max(abs(a-b) for a,b in zip(steps,steps[1:]))
        assert jerk<.011*max(size), (jerk, size)
    finally:
        page.clock.resume()
    page.wait_for_function("()=>!document.querySelector('.stations.moving')")
    root=page.locator('#frontier')
    def reset():
        root.evaluate("e=>e.scrollTop=e.scrollHeight")
        page.wait_for_function("()=>+getComputedStyle(document.querySelector('.launchTitle')).opacity===1")
    reset()
    # Interrupt during the reveal. Derive the scroll to restore from the
    # reading's actual travel, independently of either camera timeline.
    moment=min(path,key=lambda r:abs(r['reading']-.5))
    for input_type in ('wheel','touchstart'):
        before,after=root.evaluate("""async(root,[time,input])=>{
          const q=s=>document.querySelector(s)
          const panel=q('.stations'), landing=q('.findingStream .landing'), craft=q('.ship,.cab')
          const monitor=journeyProbe()
          const base=root.scrollTop, origin=landing.getBoundingClientRect().bottom
          const pose=()=>{
            const m=craft.getScreenCTM(), card=landing.getBoundingClientRect()
            return {x:m.e,y:m.f,width:craft.getBoundingClientRect().width,
              scroll:root.scrollTop,reading:+getComputedStyle(landing.querySelector('.arrival')).opacity,top:card.top,
              altitude:card.bottom-origin}
          }
          const edits=[]
          for(const fn of ['addEventListener','removeEventListener']){
            root[fn]=function(type,...args){
              if(type==='touchstart'||type==='wheel')edits.push([fn,type])
              return EventTarget.prototype[fn].call(this,type,...args)
            }
          }
          // Step the passive details at the same times as the native camera.
          const pending=[], request=window.requestAnimationFrame
          const step=f=>{
            window.requestAnimationFrame=cb=>{
              const id=request.call(window,cb)
              pending.push(()=>{cancelAnimationFrame(id);cb(performance.now())})
              return id
            }
            try{f()}finally{window.requestAnimationFrame=request}
          }
          step(()=>q('.begin').click())
          const effects=document.getAnimations().filter(a=>a.id==='departure')
          const bands=[...panel.querySelectorAll('.skyBand')]
          const snapshot=()=>bands.map(b=>b.style.transform).join()
          const advance=t=>{
            for(const a of effects){a.pause();a.currentTime=t}
            step(()=>pending.splice(0).forEach(run=>run()))
          }
          const initial=snapshot()
          advance(time/2)
          if(snapshot()!==initial)throw Error('Moving hidden scenery')
          advance(time)
          if(q('.cab')&&snapshot()===initial)throw Error('Scenery did not join the departure')
          const before=pose(), start=monitor.pose()
          document.body.dispatchEvent(new WheelEvent('wheel',{bubbles:true,deltaY:1}))
          if(!panel.classList.contains('moving'))throw Error('Wheel outside the reader interrupted launch')
          const scroll=Object.getOwnPropertyDescriptor(Element.prototype,'scrollTop')
          const accesses=[]
          Object.defineProperty(root,'scrollTop',{configurable:true,
            get(){accesses.push('read');return scroll.get.call(root)},
            set(v){accesses.push('write');scroll.set.call(root,v)}
          })
          for(const a of effects)a.cancel=()=>{
            accesses.push('cancel')
            Animation.prototype.cancel.call(a)
          }
          root.dispatchEvent(input==='wheel'?new WheelEvent('wheel',{bubbles:true,deltaY:1}):
            new Event('touchstart',{bubbles:true}))
          delete root.scrollTop
          const commit=accesses.indexOf('write'), cancel=accesses.indexOf('cancel')
          if(commit<0||cancel<0||accesses.indexOf('read',commit)<0||
              accesses.slice(cancel).some(a=>a!=='cancel'))
            throw Error('Scroll forced layout after changing effects '+accesses)
          delete root.addEventListener
          delete root.removeEventListener
          if(edits.length)throw Error('Event regions changed in flight '+JSON.stringify(edits))
          await new Promise(repaint)
          const first=monitor.pose(), after=pose()
          if(panel.classList.contains('moving') || document.getAnimations().some(a=>a.id==='departure'))
            throw Error('Interrupted departure still active')
          if(before.scroll!==base)throw Error('Scroll moved before handoff')
          await new Promise(repaint)
          monitor.check('interruption',[start,first,monitor.pose()])
          return [before,after]
        }""",[moment['time'],input_type])
        assert .25<before['reading']<.75 and abs(before['reading']-after['reading'])<.015, (before,after)
        assert abs(before['scroll']-before['altitude']-after['scroll'])<=1, (before,after)
        assert all(abs(before[k]-after[k])<2 for k in ('x','y','width','top')), (before,after)
        reset()


@contextmanager
def direct_link(button):
    # Watch the whole trip. A wheel that opens and closes between sampled
    # frames would escape a check of the destination or midpoint alone.
    arrived=button.evaluate_handle("""link=>{
      const panel=document.querySelector('.stations')
      const {anchor,stop}=link.dataset
      const target=anchor?document.querySelector('[data-finding="'+CSS.escape(anchor)+'"]'):
        document.querySelector('[data-stage="'+stop+'"]')
      const changes=[]
      const opened=records=>records.some(r=>[...r.addedNodes].some(
        node=>node.matches?.('.stopWheel') || node.querySelector?.('.stopWheel')))
      const observer=new MutationObserver(records=>changes.push(...records))
      observer.observe(document.body,{childList:true,subtree:true})
      const probe=document.createElement('div')
      probe.className='stopWheel'
      panel.append(probe)
      probe.remove()
      if(!opened(observer.takeRecords()))throw Error('Missed a transient wheel')
      const edge=anchor?'top':'bottom'
      const aligned=()=>Math.abs(target.getBoundingClientRect()[edge]-panel.getBoundingClientRect()[edge])<2
      if(aligned())throw Error('Expected a different destination')
      return ()=>{
        changes.push(...observer.takeRecords())
        observer.disconnect()
        return !opened(changes) && target.isConnected && aligned()
      }
    }""")
    try:
        yield
        assert arrived.evaluate("check=>check()"), 'Reading link failed to reach its target directly'
    finally:
        arrived.dispose()


def check_planet_axes(page):
    # Check every body, excluding the paths for the rings and moons.
    assert page.locator('.starMap').evaluate("""svg=>{
      const bodies=[...svg.querySelectorAll('[data-star]')].map(star=>star.querySelector('.world .crust'))
      const proportional=body=>{
        if(!body || body.childElementCount!==1)return false
        const {width,height}=body.getBoundingClientRect()
        if(width<=0 || Math.min(width,height)<.8*Math.max(width,height))return false
        // A rotated ellipse can have a square screen box. Measure the
        // projected principal axes, including transforms on the shape.
        const shape=body.firstElementChild
        const {width:w,height:h}=shape.getBBox(), {a,b,c,d}=shape.getScreenCTM()
        const p=Math.hypot(w*a+h*d,w*b-h*c), q=Math.hypot(w*a-h*d,w*b+h*c)
        // The two singular values are |p-q|/2 and (p+q)/2.
        return p+q>0 && Math.abs(p-q)>=.8*(p+q)
      }
      if(!bodies.length || !bodies.every(proportional))return false
      const test=bodies[0].cloneNode(true)
      svg.append(test)
      try{
        test.setAttribute('transform','scale(1 .5)')
        if(proportional(test))return false
        test.setAttribute('transform','rotate(45) scale(1 .5)')
        return !proportional(test)
      }finally{test.remove()}
    }"""), 'Planet body outside the four-fifths bound'


def legend_groups(page):
    floors, groups, statuses=page.evaluate("""async()=>{
      const {floors,kindLabel,statuses}=await import('./elevator.js')
      const {levelKinds}=await import('./findings.js')
      return [floors, floors.map(floor=>levelKinds[floor].map(kindLabel)), statuses]
    }""")
    key=page.locator('.moduleLegend')
    ordered(key.locator('h4 + ul').evaluate_all(
        'uls=>uls.map(ul=>[...ul.children].map(li=>li.textContent))'),groups)
    ordered(key.locator('section:last-child ul:not(.discovery) li').all_text_contents(), statuses)
    assert key.locator('.discovery li').inner_text().strip()
    ordered(page.locator('[data-filter="status"] option:not([value=""])').all_text_contents(), statuses)
    return floors,statuses


def findings_journey(browser, url, w, h):
    page = frontier_page(browser)
    root = page.locator("#frontier")

    def layout():
        assert root.evaluate("e=>e.scrollWidth<=e.clientWidth+1"), (w, page.url, "overflow")

    def horizon():
        return root.evaluate("e=>e.getBoundingClientRect().bottom")

    def at_base():
        assert root.evaluate("e=>e.scrollTop>0 && Math.abs(e.scrollHeight-e.clientHeight-e.scrollTop)<2")
        assert page.locator('.vehicle[aria-hidden=true]').count()==1
        assert page.locator('.position').get_attribute('aria-expanded')=='false'
        assert page.locator('.position').is_hidden() and page.locator('#destinations').is_hidden()
        assert page.locator('.findSearch').is_hidden() and not page.locator('.openKey:visible').count()
        # The controls are sized before takeoff but cannot take focus.
        assert page.locator('.findDock').evaluate("""dock=>dock.inert &&
          !dock.querySelector('[popover]') &&
          dock.querySelector('.position').offsetHeight>0 && dock.querySelector('.findSearch').offsetHeight>0 &&
          [...dock.querySelectorAll('input,button')].every(el=>{
            el.focus({preventScroll:true})
            return el!==document.activeElement
          })""")
        layout()

    def launch_geometry(craft):
        # In a single camera move every distance from the horizon and
        # every dimension is multiplied by the very same scale.
        return page.evaluate("""craft=>{
          const box=s=>document.querySelector(s).getBoundingClientRect()
          const ground=box('.planet')
          const parts=craft==='.ship'?[craft,'.pad']:[craft,'.cable']
          const geometry=parts.flatMap(s=>{
            const b=box(s)
            return [b.x+b.width/2-ground.x-ground.width/2,b.y-ground.y,b.width,b.height]
          })
          return [ground.width,ground.height,...geometry]
        }""",craft)

    def check_launch(craft):
        check_surface(page,w,h)
        # Sample the actual visible layers through departure. A smooth
        # scrollTop can still hide a one-frame cut to the first reading.
        frames=root.evaluate("""async root=>{
          const find=s=>document.querySelector(s)
          const alpha=e=>{
            let a=1
            for(;e;e=e.parentElement){
              const s=getComputedStyle(e)
              if(s.visibility==='hidden'||s.display==='none')return 0
              a*=+s.opacity
              if(s.filter.startsWith('opacity('))a*=parseFloat(s.filter.slice(8))
            }
            return a
          }
          const stream=find('.findingStream'), landing=find('.landing'), dock=find('.findDock')
          const panel=find('.stations'), camera=find('.ship')&&find('.planetCamera')
          const h=panel.offsetHeight,base=root.scrollHeight-root.clientHeight
          const map=find('.mapFrame')
          const classes=panel.classList, toggle=classes.toggle
          let flights=0
          classes.toggle=function(key,...args){
            if(key==='flying')flights++
            return toggle.call(classes,key,...args)
          }
          const frames=[]
          for(let i=0;i<=20;i++){
            root.scrollTop=base-i*h/20
            await new Promise(repaint)
            // Group opacity makes WebKit rebuild every article in one
            // frame, even if the first landing is still transparent.
            if(alpha(stream)!==1)throw Error('Hidden reading stream during launch')
            if(landing.getBoundingClientRect().top>panel.getBoundingClientRect().top+2)
              throw Error('Reading above the first landing entered the launch')
            const cable=find('.cable')
            if(cable && (getComputedStyle(cable).maskImage!=='none' ||
               getComputedStyle(cable,'::before').borderImageSource==='none' ||
               getComputedStyle(cable,'::after').transform!=='none'))
              throw Error('Keep the cable on one layer with its upper rail fade')
            if(camera){
              const surface=getComputedStyle(find('.planet'))
              if(getComputedStyle(camera).filter!=='none'||surface.filter!=='none'||
                 !surface.willChange.includes('opacity')||!surface.willChange.includes('transform'))
                throw Error('Fade the prepared planet surface without filtering the camera')
            }
            if(+getComputedStyle(dock).opacity!==1)throw Error('Fading both corners as one layer')
            for(const edge of [getComputedStyle(dock.querySelector('.stops'),'::before'),
                               getComputedStyle(dock.querySelector('.findSearch'))]){
              if(edge.boxShadow!=='none' || !parseFloat(edge.outlineWidth))
                throw Error('Expected outlined dock controls without shadow passes')
            }
            // Preparing layers only at the moment of reveal causes a
            // cold first frame. Keep the rail fade stable through launch.
            if(map && (getComputedStyle(map).maskImage!=='none' ||
               getComputedStyle(find('.starMap')).maskImage!=='none' ||
               getComputedStyle(map.querySelector('.roadFade:has(>.starMap)')).maskImage==='none' ||
               map.querySelector('.roadFade .pilot')))
              throw Error('Fade the star road without masking the moving ship')
            if(map && ['.bank','.wanderer'].some(s=>!getComputedStyle(find(s)).willChange.includes('transform')))
              throw Error('Banking the ship can repaint the road')
            for(const c of dock.querySelectorAll('.findSearch,.position,.openKey')){
              if(!getComputedStyle(c).willChange.includes('opacity'))
                throw Error('Unprepared control surface '+c.className)
            }
            const visible=alpha(landing.querySelector('.arrival'))
            if(dock.inert){
              const targets=[...dock.querySelectorAll('.findSearch,.position,.openKey')]
              const backing=getComputedStyle(dock.querySelector('.stops'),'::before')
              if(targets.some(el=>alpha(el)>0) || +backing.opacity>0)
                throw Error('Inert controls visible during launch')
              if(targets.some(el=>getComputedStyle(el).visibility!=='hidden') ||
                 backing.visibility!=='hidden')throw Error('Hidden controls staged during launch')
            }
            if(!visible && getComputedStyle(landing).pointerEvents!=='none')
              throw Error('Invisible landing intercepts clicks')
            // The planet can rise as the camera pans. Its backing store
            // must still cover the bottom at the highest visible pose.
            const planet=find('.planet')
            if(alpha(planet)>0){
              const bounds=planet.getBoundingClientRect()
              if(bounds.bottom<innerHeight)throw Error('Cropped planet exposed the bottom of the sky')
              if(map && (bounds.left>0 || bounds.right<innerWidth))
                throw Error('Cropped planet exposed a side of the sky')
            }
            frames.push([alpha(planet),visible])
          }
          delete classes.toggle
          if(flights!==(map?0:1)||classes.contains('flying')!==!map)
            throw Error('Expected a single scenery change only on the lift, got '+flights)
          root.scrollTop=base
          await new Promise(repaint)
          return frames
        }""")
        # Only the ship leaves its pad on launch. The cab is still
        # connected to the visible surface when Carriers is readable.
        assert frames[0]==[1,0] and frames[-1]==[int(craft=='.cab'),1], frames
        def continuous(samples):
            for (a,b),(c,d) in zip(samples,samples[1:]):
                assert 0<=a-c<.29 and 0<=d-b<.29, (craft,samples)
        continuous(frames)
        reject(continuous, [frames[0],frames[-1]])
        if craft=='.ship':
            reject(continuous, [[1,0],[0,0]])
        # A smooth scroll is insufficient. Sample the rendered centre in
        # both directions, checking the handoff and the coupling itself.
        path=root.evaluate("""async(root,craft)=>{
          const h=root.querySelector('.stations').offsetHeight, base=root.scrollHeight-root.clientHeight
          const point=(s,y)=>new DOMPoint(0,y).matrixTransform(document.querySelector(s).getScreenCTM())
          const monitor=journeyProbe(), frames=[], path=[]
          // Retain the paired five-percent samples. On the way back also
          // follow every refresh of a two-second, one-screen scroll.
          for(let i=-20;i<=120;i++){
            root.scrollTop=base-(i<0?1+i/20:1-i/120)*h
            await new Promise(repaint)
            if(i>=0)frames.push(monitor.pose())
            const {x,y}=point(craft,0)
            if(craft==='.cab'){
              const c=point('.coupling',35), g=point('.gantry',-30)
              if(Math.hypot(c.x-g.x,c.y-g.y)>1)throw Error('Cab left the gantry during the pan')
              const foot=point('.gantry',0), horizon=point('.planet',0)
              if(Math.hypot(foot.x-horizon.x,foot.y-horizon.y)>1)throw Error('Floating gantry')
            }
            if(i<=0||i%6===0)path.push([x,y])
          }
          monitor.check('return',frames)
          return path
        }""",craft)
        for a,b in zip(path,reversed(path)):
            assert math.dist(a,b)<1, (craft,a,b)
        # No initial dip, pause, direction change or surge as the lens
        # reaches full zoom. Compare five-percent steps to the trip.
        steps=[math.dist(a,b) for a,b in zip(path[:20],path[1:])]
        span=math.dist(path[0],path[20])
        assert max(steps)<.115*span+1 and min(steps[8:12])>.055*span-1, (craft,path)
        assert all(b[1]<=a[1]+1 for a,b in zip(path[:20],path[1:])), (craft,path)
        before=launch_geometry(craft)
        root.evaluate("e=>e.scrollTop-=document.querySelector('.stations').offsetHeight*.25")
        page.wait_for_function("()=>getComputedStyle(document.querySelector('.launchTitle')).opacity<.6")
        after=launch_geometry(craft)
        ratio=after[0]/before[0]
        assert ratio>1.1 and page.locator('.planet').evaluate("el=>+getComputedStyle(el).opacity>0")
        assert all(abs(y-ratio*x)<1.1 for x,y in zip(before,after)), (craft,before,after)
        # At maximum zoom both visible hulls must still be on their docks.
        root.evaluate("e=>e.scrollTop=e.scrollHeight-e.clientHeight-document.querySelector('.stations').offsetHeight/2")
        page.wait_for_function("()=>+getComputedStyle(document.querySelector('.launchTitle')).opacity===0")
        full=launch_geometry(craft)
        assert full[0]>after[0] and all(abs(y-x*full[0]/before[0])<1.1 for x,y in zip(before,full))
        size=page.evaluate("""craft=>{
          function edge(selector,bottom=false){
            const e=document.querySelector(selector), b=e.getBBox()
            return new DOMPoint(0,b.y+(bottom?b.height:0)).matrixTransform(e.getScreenCTM()).y
          }
          const cab=craft==='.cab'
          const dock=cab?'.gantry':'.pad'
          if(Math.abs(edge(dock)-edge(cab?'.coupling':'.fins',true))>1 ||
            +getComputedStyle(document.querySelector('.planet')).opacity<.99)
            throw Error('Vehicle left its dock before full zoom')
          return cab?edge('.cabin',true)-edge('.cabin'):edge('.fins',true)-edge('.ship')
        }""",craft)
        root.evaluate("e=>e.scrollTop=e.scrollHeight")
        page.wait_for_function("()=>+getComputedStyle(document.querySelector('.launchTitle')).opacity===1")
        return size

    def travel(control):
        launch=control.evaluate("e=>e.matches('.begin')")
        if launch:
            check_launch_motion(page)
            start=page.locator('.planetCamera').bounding_box()['width']
        before = root.evaluate("e=>e.scrollTop")
        index=control.get_attribute("data-stop")
        height=page.locator(".stations").bounding_box()['height']
        if index:
            target=page.locator(f'[data-stage="{index}"]').bounding_box()
            distance=target["y"]+target["height"]-horizon()
            if abs(distance)>6*height:
                # Align the deadline to a refresh. Observe every frame
                # and keep the independent progress and midpoint checks.
                page.clock.pause_at(page.evaluate("Date.now()/1000 + 2"))
                try:
                    duration=3000
                    page.clock.run_for(page.evaluate("ms=>(16-(performance.now()+ms)%16)%16",duration))
                    control.click()
                    trace=page.evaluate_handle("ms=>journeyProbe().trace(ms)",duration)
                    previous=0
                    for step in range(1,11):
                        page.clock.run_for(duration//10)
                        progress=(root.evaluate("e=>e.scrollTop")-before)/distance
                        assert previous<progress<=previous+.14, (step,previous,progress)
                        page.evaluate("journeyProbe().requireStream()")
                        if step==5:
                            assert abs(progress-.5)<.01
                            assert page.locator(".stations.moving").count()==1
                            assert page.locator(".findingStream").count()==1
                            if control.evaluate("e=>e.matches('.nextStop')"):
                                assert not page.locator('.stopWheel').count()
                        previous=progress
                    trace.evaluate("check=>check()")
                    trace.dispose()
                    assert abs(previous-1)<.01
                    assert not page.locator(".stations.moving").count()
                finally:
                    page.clock.resume()
                return
        control.click()
        if launch:
            page.wait_for_function("""width=>document.querySelector('.stations.moving') &&
              document.querySelector('.planetCamera').getBoundingClientRect().width>width+2""",arg=start)
        else:
            page.wait_for_function("""y=>{
              const el=document.querySelector('#frontier')
              return document.querySelector('.stations.moving') && Math.abs(el.scrollTop-y)>2
            }""", arg=before)
        if control.evaluate("e=>e.matches('.begin,.nextStop')"):
            assert not page.locator('.stopWheel').count()
        # Exercise real departure frames and the cruise. Advance the browser
        # clock across long runs instead of sleeping through dozens of screens.
        if int(control.get_attribute("data-stop") or 0)>0:
            y = root.evaluate("e=>e.scrollTop")
            page.clock.fast_forward(800)
            page.wait_for_function("y=>document.querySelector('#frontier').scrollTop!==y",arg=y)
            assert abs(root.evaluate("e=>e.scrollTop")-before)>abs(y-before)
            page.clock.fast_forward(2250)
            assert not page.locator(".stations.moving").count()
        # Native launch also runs passive callbacks between painted poses.
        # Sample the actual cascade while the live gesture settles.
        page.wait_for_function("""()=>{
          journeyProbe().requireStream()
          return !document.querySelector('.stations.moving')
        }""")

    def choose(dest):
        lift.click()
        check_picker(page)
        before=root.evaluate("e=>e.scrollTop")
        dest.click()
        assert dest.get_attribute('aria-selected')=='true'
        assert root.evaluate("e=>e.scrollTop")==before
        page.locator('.wheelConfirm').click()
        page.wait_for_function("()=>!document.querySelector('.stopWheel,.stations.moving')")

    def jump(index):
        choose(page.locator(f'#destinations [data-stop="{index}"]'))
        page.wait_for_function("""i=>document.querySelector('#destinations [aria-current=true]').dataset.stop===i""",arg=str(index))
        assert lift.get_attribute("aria-expanded")=="false"
        bounds=page.locator(f'[data-stage="{index}"]').bounding_box()
        assert abs(bounds['y']+bounds['height']-horizon())<3, (index,bounds)
        layout()

    def to_stars():
        end=page.locator('#destinations button[data-end]:first-child')
        choose(end)
        page.wait_for_function("()=>document.querySelector('#frontier').scrollTop===0 && !document.querySelector('.moving')")
        assert end.get_attribute('aria-current')=='true'
        assert not page.locator('#destinations [data-stop][aria-current=true]').count()
        ending = end.evaluate("e=>[...e.childNodes].filter(n=>n.nodeType===3).map(n=>n.data).join('').trim()")
        assert ending and page.locator('.position b').inner_text()==ending
        if page.locator(".bifrost").count():
            assert abs(center()-w/2)<2
        else:
            assert abs(center()-sky["x"]-page.locator(".vehicle").bounding_box()["width"]/2)<2
        layout()

    def painted(layer):
        # Put a figure in the viewport, clear of the cab. A running
        # animation can report plausible positions under a hidden parent.
        page.emulate_media(reduced_motion="no-preference")
        page.wait_for_function("""()=>{
          const pair=[...document.querySelectorAll('.scenery.present .skyPlane')]
          return pair.length===2 && pair.every(plane=>+getComputedStyle(plane).opacity>.99 &&
            getComputedStyle(plane.querySelector('.flypast')).visibility==='visible' &&
            +getComputedStyle(plane.querySelector('.flypast')).opacity>.99 &&
            +getComputedStyle(plane.querySelector('.flypast svg')).opacity>.99)
        }""")
        if layer.get_attribute('data-sky')=='0':
            check_bird_motion(page)
        # Sample the real paint stack at a crossing. Removing the front
        # plane's elevation must put both flights behind the shaft.
        figures=layer.locator('.skyBand:first-child .flypast')
        assert figures.evaluate_all("""figures=>{
          const cable=document.querySelector('.cable')
          for(const el of [cable,...figures])el.style.pointerEvents='auto'
          const c=cable.getBoundingClientRect()
          const ahead=el=>{
            const a=el.getAnimations().find(a=>a instanceof CSSAnimation)
            a.pause()
            a.effect.updateTiming({delay:0})
            a.currentTime=a.effect.getTiming().duration*.5
            const r=el.getBoundingClientRect()
            const stack=document.elementsFromPoint(c.left+c.width/2,r.top+r.height/2)
            if(!stack.includes(el)||!stack.includes(cable))throw Error('Missed the shaft: '+el.className+' '+JSON.stringify([c,r,stack.map(x=>x.className)]))
            return stack.indexOf(el)<stack.indexOf(cable)
          }
          for(const f of figures){
            const fades=e=>getComputedStyle(e).transitionProperty.split(', ').includes('opacity')
            const ink=f.querySelector('use')
            const drawing=document.querySelector(ink.getAttribute('href'))
            const lines=[...drawing.querySelectorAll('path')]
            if(!lines.length || lines.some(p=>p.getAttribute('d').slice(1).includes('M')) ||
               +getComputedStyle(f).opacity!==1 ||
               +getComputedStyle(ink).opacity!==1 ||
               +getComputedStyle(ink).strokeOpacity!==(f.closest('.near') ? .4 : .36))
              throw Error('Expected individual strokes and tint inside the silhouette')
            const band=f.closest('.skyBand')
            if(!band.offsetHeight || band.offsetHeight!==f.offsetHeight)
              throw Error('Moving layer should be one silhouette high')
            if(fades(f.closest('.skyPlane')) || fades(f.querySelector('svg')) || !fades(f))
              throw Error('Expected only the silhouette to fade')
          }
          const [far,near]=figures, front=near.closest('.skyPlane')
          const depth=!ahead(far)&&ahead(near)
          front.style.zIndex='auto'
          const flat=!ahead(near)
          front.style.removeProperty('z-index')
          for(const el of [cable,...figures])el.style.removeProperty('pointer-events')
          return depth&&flat
        }""")
        drift=[flight(figure,layer) for figure in figures.all()]
        page.emulate_media(reduced_motion="reduce")
        return drift

    def flight(figure,layer):
        assert figure.evaluate("""el=>{
          for(const a of el.getAnimations({subtree:true})){
            a.pause()
            a.effect.updateTiming({delay:0})
            a.currentTime=a.effect.getTiming().duration*.28
          }
          const visible=e=>{
            let alpha=1
            for(let n=e;n;n=n.parentElement){
              const s=getComputedStyle(n)
              if(s.visibility!=='visible'||s.display==='none')return false
              alpha*=Number(s.opacity)
            }
            return alpha>=.35
          }
          const figures=[...el.parentElement.querySelectorAll('use')]
          if(figures.length!==1 || !figures.every(visible))return false
          const parent=el.closest('.skyPlane')
          parent.style.transition='none'
          parent.style.opacity='0'
          const hidden=!figures.some(visible)
          parent.style.removeProperty('opacity')
          const restored=figures.every(visible)
          parent.style.removeProperty('transition')
          return hidden&&restored
        }""")
        # Verify actual pixels too, so clipping or a blank symbol fails.
        box=figure.bounding_box()
        assert box['x']>0 and box['y']>0 and box['x']+box['width']<=w and box['y']+box['height']<=h
        def crop():
            return Image.open(BytesIO(page.screenshot(clip=box))).convert("RGB")
        shown=crop()
        figure.evaluate("e=>e.style.visibility='hidden'")
        delta=ImageChops.difference(shown,crop())
        assert sum(delta.convert("L").histogram()[9:])>8, (w,layer.get_attribute("data-sky"))
        figure.evaluate("e=>e.style.removeProperty('visibility')")
        # Freeze the flight, then move only the camera. Every figure must
        # descend past the cab, more slowly than a module, and retrace.
        drift=figure.evaluate("""async e=>{
          const root=document.querySelector('#frontier'), layer=e.closest('.skyPlane')
          const top=root.scrollTop, height=layer.clientHeight
          const move=async distance=>{
            await new Promise(resolve=>{
              root.addEventListener('scroll',resolve,{once:true})
              root.scrollTop=top-distance*height
            })
            return e.getBoundingClientRect()
          }
          const before=e.getBoundingClientRect()
          const after=await move(.25), travel=top-root.scrollTop
          if(!e.closest('.present') || Math.abs(after.x-before.x)>1)throw Error('Flight changed under pause')
          if(layer.closest('.scenery').dataset.sky==='0'){
            // On a long level one stretch must clear the rail and
            // another enter it. Neither is pinned to the viewport.
            const other=layer.lastElementChild
            const visible=band=>{
              const box=band.getBoundingClientRect(), frame=layer.getBoundingClientRect()
              return box.bottom>frame.top && box.top<frame.bottom
            }
            if(visible(other))throw Error('Second band already visible')
            await move(2)
            if(!e.closest('.present')||visible(e.parentElement)||!visible(other))
              throw Error('No passage into fresh scenery')
            await move(.25)
            if(Math.abs(e.getBoundingClientRect().y-after.y)>1)throw Error('Drift on return')
          }
          const back=await move(0)
          if(Math.hypot(back.x-before.x,back.y-before.y)>1)throw Error('Unexpected motion on return')
          return (after.y-before.y)/travel
        }""")
        return drift

    def scenery():
        assert page.locator(".stations").evaluate("""p=>{
          const layers=[...p.querySelectorAll('.scenery')]
          const motion=el=>getComputedStyle(el).animationName
          const [birds,clouds,planes,orbit,meteors]=layers.map(l=>l.querySelector('.flypast'))
          return layers.length===5 && layers.every(l=>{
            const pair=[...l.children]
            const state=l.classList.contains('present')?'running':'paused'
            if([...l.querySelectorAll('.flypast')].some(f=>getComputedStyle(f).animationPlayState!==state))return false
            return pair.length===2 && pair.every(plane=>plane.children.length===2 &&
              parseFloat(getComputedStyle(plane).transitionDuration)>0) &&
              [0,1].every(i=>new Set(pair.map(plane=>
                getComputedStyle(plane.children[i].firstElementChild).getPropertyValue('--direction'))).size===2)
          }) &&
             motion(birds.querySelector('svg'))==='bob' && motion(birds)==='swoop' && motion(planes)==='flight' && motion(clouds)==='pass' &&
             motion(orbit)==='orbit' && motion(meteors)==='fall'
        }""")
        # Inspect the live, independent layers, including motion on a real frame.
        assert page.locator(".stations").evaluate("""p=>{
          const figures=[...p.querySelectorAll('.present .flypast')]
          return figures.length===4 && figures.every(el=>{
            const rect=el.getBoundingClientRect(), style=getComputedStyle(el)
            const ink=getComputedStyle(el.querySelector('use'))
            const alpha=style.opacity*ink.opacity*ink.strokeOpacity
            return rect.width<innerWidth*.1 && alpha>0 && alpha<=.4 &&
              style.animationName!=='none' && parseFloat(style.animationDuration)>0 &&
              el.compareDocumentPosition(p.querySelector('.cab'))&Node.DOCUMENT_POSITION_FOLLOWING
          })
        }""")
        figure=page.locator('.present .flypast').first
        before=figure.bounding_box()['x']
        page.wait_for_function("x=>document.querySelector('.present .flypast').getBoundingClientRect().x!==x", arg=before)
        # Every path must cross the shaft, even while the cab rests.
        # Clip flights at the rail and wrap only beyond its edges.
        assert page.locator(".stations").evaluate("""p=>{
          const rail=p.querySelector('.vehicle').getBoundingClientRect()
          const {width}=rail
          const track=e=>{
            const a=e.getAnimations().find(a=>a instanceof CSSAnimation), {duration}=a.effect.getTiming()
            a.effect.updateTiming({delay:0})
            a.pause()
            const at=t=>{
              a.currentTime=duration*t
              const r=e.getBoundingClientRect()
              return {x:r.x+r.width/2,y:r.y+r.height/2}
            }
            if(e.matches('.meteor')){
              // Project the actual first stroke of the icon. Its forward
              // direction must agree with motion on both sides of the bend.
              const glyph=document.querySelector('#sky-meteor path')
              const facing=t=>{
                const before=at(t-.02), after=at(t+.02)
                at(t)
                const matrix=e.querySelector('svg').getScreenCTM()
                const tail=glyph.getPointAtLength(0).matrixTransform(matrix)
                const tip=glyph.getPointAtLength(18).matrixTransform(matrix)
                const dx=after.x-before.x,dy=after.y-before.y
                const x=tip.x-tail.x,y=tip.y-tail.y
                return (x*dx+y*dy)/(Math.hypot(x,y)*Math.hypot(dx,dy))
              }
              if(![.15,.5,.85].every(t=>facing(t)>.998))throw Error('Meteor streak leaves its path')
            }
            const path=[.05,.5,.95].map(at)
            const clip=e.closest('.skyPlane'), layer=clip.getBoundingClientRect()
            if(Math.abs(layer.left-rail.left)>1 || Math.abs(layer.right-rail.right)>1 ||
               getComputedStyle(clip).overflowX!=='hidden')
              throw Error('Scenery escaped the rail')
            const span=Math.abs(path[2].x-path[0].x)/width
            if(span<.85 || Math.abs(path[1].x-(rail.left+width/2))>width*.25)
              throw Error('Expected a full crossing: '+e.className)
            for(const t of [.001,.999]){
              at(t)
              const box=e.getBoundingClientRect()
              if(box.left<rail.right && box.right>rail.left)throw Error('Visible wrap: '+e.className)
            }
            return path.map(point=>point.y)
          }
          const [birds,clouds,planes,orbit,meteors]=[...p.querySelectorAll('.scenery')]
            .map(layer=>[0,1].flatMap(i=>[...layer.children].map(plane=>track(plane.children[i].firstElementChild))))
          const dy=([y,,z])=>z-y
          const arc=([y,m,z])=>m-(y+z)/2
          return [0,2].every(i=>[birds,planes].every(pair=>dy(pair[i])*dy(pair[i+1])<0) &&
            clouds.every(path=>Math.abs(dy(path))<Math.abs(dy(planes[i]))) &&
            arc(orbit[i])*arc(orbit[i+1])<0 && meteors.every(path=>dy(path)>0 && arc(path)<0) &&
            Math.abs(dy(meteors[i])-dy(meteors[i+1]))>1)
        }""")
        page.emulate_media(reduced_motion="reduce")
        page.wait_for_function("""()=>[...document.querySelectorAll('.flypast,.flypast svg')]
          .every(e=>getComputedStyle(e).animationName==='none' && getComputedStyle(e).visibility==='hidden')""")

    try:
        page.set_viewport_size(dict(width=w, height=h))
        page.emulate_media(color_scheme="light" if w==320 else "dark")
        fresh_document(page, url+f"?readings={w}#atlas")
        page.locator("#toFrontier").click()
        page.locator(".stations").wait_for()
        assert page.url.endswith("#frontier=mondrian")
        at_base()
        assert page.locator('[data-novel=false] .prior').count()
        assert page.locator('[data-novel=true]').count()
        assert not page.locator('.findFilters input[type=checkbox],[data-filter="universe"],[data-filter="stance"]').count()
        assert page.locator('.skyNode').count()==page.locator('[data-finding]').count()
        assert page.locator('.findingCards article').evaluate_all("""articles=>articles.every(a=>{
          const raised=[...a.children].filter(c=>+getComputedStyle(c).zIndex>2)
          return raised.length===1 && raised[0].contains(a.querySelector('h2')) &&
            raised[0].contains(a.querySelector('.findingPlace')) && !raised[0].contains(a.querySelector('.skyNode'))
        })"""), 'Group each reading above the shaft while its station stays behind'
        assert page.locator('.findingStream section .landing').evaluate_all("""landings=>{
          const layer=e=>getComputedStyle(e).zIndex
          const sky=+layer(document.querySelector('.stations'))
          return landings.length>1 && +layer(landings[0])>sky && landings.slice(1).every(stop=>
            layer(stop)==='auto' && getComputedStyle(stop).willChange==='auto' &&
            [...stop.children].every(el=>+layer(el)>sky))
        }"""), 'Raise the contents of each wheel destination without lifting a screen of empty space'
        assert set(page.locator('.skyNode').evaluate_all("xs=>xs.map(x=>x.dataset.dock)"))=={
            "module"}
        # The keyboard shortcut can start the ascent. The legend then
        # fits or scrolls, independent of the visible stop and filters.
        page.keyboard.press('/')
        assert page.get_by_label("Search findings").evaluate('el=>document.activeElement===el')
        assert page.locator('.position').is_visible()
        page.keyboard.press('Escape')
        guide=page.get_by_role("button",name="Module key",exact=True)
        key=page.locator(".moduleKey")
        guide.click()
        assert key.is_visible() and key.evaluate("""e=>{
          const r=e.getBoundingClientRect()
          return r.top>=0 && r.bottom<=innerHeight && e.scrollWidth<=e.clientWidth+1 &&
            (e.scrollHeight<=e.clientHeight || getComputedStyle(e).overflowY==='auto')
        }""")
        legend=key.locator('li').all_text_contents()
        # A station marks a level. Its module hulls follow in families,
        # including the corrections visible only on the Errata page.
        assert key.locator('.moduleLegend h4').evaluate_all("""headings=>{
            const stops=[...document.querySelectorAll('.landing header')]
            return headings.length===stops.length && headings.every((h,i)=>
                h.textContent.trim()===stops[i].querySelector('h2').textContent &&
                h.querySelector('svg').innerHTML===stops[i].querySelector('.levelStation').innerHTML)
        }""")
        floors,statuses=legend_groups(page)
        key.get_by_role("button",name="Close module key").click()
        assert key.is_hidden()
        root.evaluate("e=>e.scrollTop=e.scrollHeight")
        page.locator('.begin').wait_for()
        at_base()
        # Render each actual module at its displayed size, including its
        # transforms, strokes and theme. Compare ink rather than path names.
        assert page.evaluate("""statuses=>{
          const modules=[...document.querySelectorAll('.skyNode')]
          const canvas=document.createElement('canvas'), ctx=canvas.getContext('2d',{willReadFrequently:true})
          const width=canvas.width=Math.round(modules[0].getBoundingClientRect().width)
          const height=canvas.height=Math.round(modules[0].getBoundingClientRect().height)
          const bg=getComputedStyle(document.body).backgroundColor
          const grey=c=>c==='none'||c===bg||new Set(c.match(/[0-9]+/g)).size===1
          const raster=(svg,attachment)=>{
            ctx.fillStyle=bg
            ctx.fillRect(0,0,width,height)
            const paper=ctx.getImageData(0,0,1,1).data[0]
            for(const path of attachment?[svg.querySelectorAll('.fitting')[1]]:svg.querySelectorAll('path')){
              const s=getComputedStyle(path)
              if(!grey(s.stroke)||!grey(s.fill))throw Error('Coloured module')
              const d=new Path2D(path.getAttribute('d'))
              ctx.save()
              ctx.translate(width/2,height/2)
              ctx.scale(width/svg.viewBox.baseVal.width,height/svg.viewBox.baseVal.height)
              if(attachment)ctx.translate(-29,0)
              else for(const {matrix:m} of path.transform.baseVal)ctx.transform(m.a,m.b,m.c,m.d,m.e,m.f)
              if(s.fill!=='none'){ctx.fillStyle=s.fill;ctx.fill(d)}
              if(s.stroke!=='none'){
                ctx.lineWidth=parseFloat(s.strokeWidth)
                ctx.lineCap=s.strokeLinecap
                ctx.lineJoin=s.strokeLinejoin
                ctx.strokeStyle=s.stroke
                ctx.stroke(d)
              }
              ctx.restore()
            }
            const pixels=ctx.getImageData(0,0,width,height).data
            const mask=new Set()
            for(let i=0;i<pixels.length;i+=4)if(Math.abs(pixels[i]-paper)>90)mask.add(i)
            return mask
          }
          const distinguish=(masks,ratio)=>{
            for(const [i,a] of masks.entries())for(const b of masks.slice(0,i)){
              let difference=0
              for(const pixel of a)if(!b.has(pixel))difference++
              const union=difference+b.size
              const changed=2*union-a.size-b.size
              if(changed<20||changed<ratio*union)return false
            }
            return true
          }
          const fittings=new Map(modules.map(svg=>[svg.dataset.status,svg]))
          if(fittings.size!==statuses.length||!statuses.every(s=>fittings.has(s)))return false
          const signs=[...fittings.values()].map(svg=>raster(svg,true))
          return distinguish(signs,.4)&&!distinguish([...signs,signs[0]],.4)&&
            distinguish(modules.map(svg=>raster(svg,false)),.04)
        }""",statuses)
        # Rasterise the hulls alone. A different starting corner, direction
        # or string spelling of the very same contour cannot distinguish it.
        assert page.evaluate("""async()=>{
          const {dock}=await import('./stations.js')
          const {inventory}=await import('./findings.js')
          const canvas=document.createElement('canvas')
          canvas.width=canvas.height=72
          const ctx=canvas.getContext('2d'), root=document.createElement('div')
          ctx.scale(2,2)
          ctx.translate(18,18)
          const silhouettes=new Set()
          const {statuses}=await import('./elevator.js')
          for(const kind of new Set(inventory().map(r=>r.kind))){
            root.innerHTML=dock({kind,status:statuses[0],novel:true})
            ctx.clearRect(-18,-18,36,36)
            ctx.fill(new Path2D(root.querySelector('.hull').getAttribute('d')))
            const mask=ctx.getImageData(0,0,72,72).data.filter((_,i)=>i%4===3).map(a=>a>127).join('')
            if(silhouettes.has(mask)||!mask.includes('1'))return false
            silhouettes.add(mask)
          }
          return true
        }""")
        assert page.locator(".launchTitle h1").inner_text()=="Mondrian"
        assert page.locator(".begin").inner_text().strip() and page.locator(".begin").is_enabled()
        ordered(page.locator(".findingStream header h2").all_text_contents(),floors)
        lift=page.get_by_label("Jump to level")
        def center():
            box = page.locator(".vehicle").bounding_box()
            return box["x"]+box["width"]/2
        assert abs(center()-w/2)<2
        cab_height=check_launch(".cab")
        page.locator("#frontier").evaluate("e=>e.scrollTop-=document.querySelector('.stations').offsetHeight*.19")
        page.wait_for_function("()=>getComputedStyle(document.querySelector('.launchTitle')).visibility!=='hidden' && getComputedStyle(document.querySelector('.launchTitle')).opacity<1")
        assert page.locator(".launchTitle").evaluate("e=>+getComputedStyle(e).opacity>0")
        pill=page.locator(".begin")
        pill.hover()
        assert pill.evaluate("""e=>{
          const style=getComputedStyle(e)
          return e.matches(':hover') && +style.opacity>0 && style.color!==style.backgroundColor
        }""")
        assert page.locator(".findingStream .arrival").evaluate("e=>+getComputedStyle(e).opacity===0")
        page.locator("#frontier").evaluate("e=>e.scrollTop=e.scrollHeight")
        page.wait_for_function("()=>+getComputedStyle(document.querySelector('.launchTitle')).opacity===1")
        page.evaluate("window.firstArticle=document.querySelector('[data-finding]')")
        start=page.locator('.cab').bounding_box()
        sky=page.locator('.stations').bounding_box()
        assert start['y']+start['height']/2>sky['y']+sky['height']*.62
        page.emulate_media(reduced_motion="no-preference")
        travel(page.locator('.begin'))
        page.clock.fast_forward(3000)
        leave_gantry(page)
        assert page.locator('.position').is_visible()
        assert page.locator('.position b').inner_text()==page.locator(".findingStream header h2").first.inner_text()
        check_parked_wheel(page)
        page.locator(".position").click()
        check_picker(page)
        page.keyboard.press("Escape")
        page.wait_for_function("()=>!document.querySelector('.stopWheel')")
        assert page.locator('#destinations').is_hidden()
        assert page.locator('.cab').bounding_box()['width']>start['width']
        assert center()-sky['x']<sky['width']*.18
        check_press(page)
        check_stop_wheel(page)
        jump(len(floors)-1)
        high=page.locator('.cab').bounding_box()['y']
        # Jumping over a level no longer creates its animations. Visit
        # every sky before seeking all the paths in the same document.
        page.emulate_media(reduced_motion="reduce")
        for level in range(len(floors)):
            jump(level)
            assert page.locator(f'.scenery.present[data-sky="{level}"]:not([hidden])').count()==1
        page.emulate_media(reduced_motion="no-preference")
        scenery()
        jump(0)
        low=page.locator('.cab').bounding_box()['y']
        assert high+sky["height"]*.26<low
        depth=1
        scenes=set()
        for i in range(len(floors)):
            jump(i)
            layer=page.locator('.scenery.present')
            assert layer.get_attribute("data-sky")==str(i)
            far,near=painted(layer)
            assert 0<far<near<depth, (w,i,far,near,depth)
            depth=far
            scene=layer.locator('use').first.get_attribute('href')
            assert scene and scene not in scenes, (i,scene)
            scenes.add(scene)
            if i==len(floors)-1:
                assert page.locator('.starlight svg').last.evaluate("e=>+getComputedStyle(e).opacity===0")
                assert page.locator('.starlight svg').first.evaluate("e=>+getComputedStyle(e).opacity>.4")
            assert page.locator(f'[data-stage="{i}"] header h2').is_visible()
            section=page.locator(f'[data-stage="{i}"]')
            check_level_title(section)
            station=section.locator('.landing header .levelStation').bounding_box()
            module=section.locator('article .skyNode').first.bounding_box()
            assert station['width']>1.25*module['width'] and station['height']>module['height']
            assert abs(station['x']+station['width']/2-center())<2
            assert module['y']<station['y'] and station['y']>=sky['y']-1, (i,station,sky)
        # The camera stays put as the last module meets the cabin.
        jump(len(floors)-1)
        def docked():
            return page.evaluate("""()=>{
                const cab=document.querySelector('.cab').getBoundingClientRect()
                const node=[...document.querySelectorAll('.skyNode')].at(-1).getBoundingClientRect()
                const cable=document.querySelector('.cable')
                const scene=document.querySelector('.launchScene')
                if(getComputedStyle(scene).opacity!=='1'|| getComputedStyle(cable,'::after').opacity!=='1')
                    throw Error('Cabin or lower shaft faded out')
                return [cab.width,cab.x,node.x+node.width/2-cab.x-cab.width/2,
                  node.top-cab.bottom,node.bottom-document.querySelector('.stations').getBoundingClientRect().bottom,
                  +getComputedStyle(cable,'::before').opacity]
            }""")
        root.evaluate("e=>e.scrollTop=document.querySelector('.stations').offsetHeight")
        close=docked()
        assert close[-1]>.99
        # Rebuilding the letter masks during the approach stalled the
        # camera. Only resize may resample them.
        page.evaluate("""()=>{
          const ctx=CanvasRenderingContext2D.prototype
          window.readMask=ctx.getImageData
          window.readbacks=0
          ctx.getImageData=function(...args){
            window.readbacks++
            return readMask.apply(this,args)
          }
        }""")
        root.evaluate("e=>e.scrollTop/=2")
        page.wait_for_function("()=>+getComputedStyle(document.querySelector('.cable'),'::before').opacity<1")
        mid=docked()
        assert 0<mid[-1]<1 and abs(mid[0]-close[0])<1 and abs(mid[1]-close[1])<1, mid
        to_stars()
        width,x,dx,dy,overflow,upper=docked()
        assert upper==0 and abs(width-close[0])<1 and abs(x-close[1])<1
        assert abs(dx)<2 and abs(dy)<2 and overflow<=0, (dx,dy,overflow)
        assert page.evaluate("""()=>{
          CanvasRenderingContext2D.prototype.getImageData=readMask
          return readbacks
        }""")==0
        # On tap the actual stars disperse before the title resolves.
        question=page.locator(".starQuestion")
        notes=browser.publication()['findings']['notes']
        names=[note['headline'] for note in notes if note['basis']=='Question']
        def bright():
            return question.locator("canvas").evaluate("""c=>{
                const a=c.getContext('2d').getImageData(0,0,c.width,c.height).data
                let n=0
                for(let i=3;i<a.length;i+=4)if(a[i]>150)n++
                return n
            }""")
        title=question.locator(".questionTitle")
        path=question.locator(".questionPath")
        def progress(i, moving=False):
            # The single bright marker rests on the current point. When the
            # words have dispersed, it must be between the two inscriptions.
            assert path.evaluate("""(path,[index,count,moving])=>{
              const points=path.querySelectorAll('circle')
              const stars=path.querySelectorAll('.questionStar')
              if(points.length!==count || stars.length!==1)return false
              const star=stars[0].getBoundingClientRect()
              if(!star.width || !star.height || +getComputedStyle(stars[0]).opacity===0)return false
              const centre=e=>{
                const r=e.getBoundingClientRect()
                return [r.x+r.width/2,r.y+r.height/2]
              }
              const [x,y]=centre(stars[0]),[a,b]=centre(points[index])
              if(!moving)return Math.hypot(x-a,y-b)<1
              const [c,d]=centre(points[index+1]),t=(x-a)/(c-a)
              return t>0 && t<1 && Math.abs(y-(b+t*(d-b)))<1
            }""",[i,len(names),moving]), (w,i,moving,'question marker off its path')
        def inscription(i):
            assert bright()>100
            progress(i)
            text = title.text_content()
            def announced(label, position):
                assert text and label and label.startswith(text)
                progress = label[len(text):]
                assert [int(n) for n in re.findall(r"\d+", progress)] == [position, len(names)]
                assert re.search(r"\bnext\b", progress, re.I), progress
            label = question.get_attribute("aria-label")
            announced(label, i+1)
            reject(announced, label, i+2)
            reject(announced, text, i+1)
            return text
        page.emulate_media(reduced_motion="no-preference")
        assert path.evaluate("p=>!p.getAnimations({subtree:true}).length"), 'constellation animating while idle'
        seen=[inscription(0)]
        page.clock.pause_at(page.evaluate("Date.now()/1000 + 2"))
        try:
            question.click()
            page.clock.fast_forward(525)
            assert bright()<100
            progress(0,moving=True)
            page.clock.fast_forward(600)
            seen.append(inscription(1))
        finally:
            page.clock.resume()
            page.emulate_media(reduced_motion="reduce")
        # With reduced motion, keyboard activation switches instantly.
        # Check every remaining inscription and the wrap. An extra title
        # appended by the view cannot hide after the catalogue's last one.
        for i in range(2,len(names)):
            question.press("Enter")
            seen.append(inscription(i))
        assert sorted(seen)==sorted(names)
        question.press("Enter")
        assert inscription(0)==seen[0]
        jump(0)
        nearby=page.locator('[data-stage="0"] [data-anchor]').first
        with direct_link(nearby):
            nearby.click()
        assert page.evaluate("firstArticle.isConnected")
        assert page.locator(".stations").evaluate("e=>e.scrollLeft===0")
        assert abs(page.locator('.skyNode').first.bounding_box()['x']+page.locator('.skyNode').first.bounding_box()['width']/2-center())<2
        page.locator("#frontier").evaluate("e=>e.scrollTop-=e.scrollHeight*.04")
        page.wait_for_function("before=>document.querySelector('.cab').getBoundingClientRect().y<before",arg=low)
        for level in statuses:
            page.get_by_label("Status", exact=True).select_option(label=level)
            labels = page.locator(".findingMeta span").all_text_contents()
            assert labels and set(labels)=={level}, labels
            assert not page.locator(f'[data-dock]:not([data-status="{level}"])').count()
        page.get_by_label("Status", exact=True).select_option(label="Proved")
        guide.click()
        assert key.is_visible() and key.locator('li').all_text_contents()==legend
        page.keyboard.press('Escape')
        assert key.is_hidden()
        page.get_by_label("Search findings").fill("xyxzx")
        assert page.locator(".findTotal").text_content()=="1 finding"
        proof = page.locator('[data-finding="note/position-band"]')
        child=proof.locator('[data-child="note/left-regular"]')
        assert child.evaluate('e=>e.open') and "xyxzx" in child.locator("li").first.text_content()
        layout()
        proof.locator(".findingMeta a").click()
        page.locator(".findHead > a").wait_for()
        assert "#frontier=mondrian&finding=" in page.url and page.locator("article[data-finding]").count()==1
        assert page.locator('.findHead > a').get_attribute('href') == '#frontier=mondrian'
        page.keyboard.press('/')
        assert page.get_by_label('Search findings').evaluate('e=>e===document.activeElement')
        page.locator('.findTabs [href="#frontier=errata"]').click()
        example=page.locator("#frontier article").filter(has=page.locator("pre")).first
        assert example.locator("blockquote").text_content()
        assert example.locator(".findingSource").get_attribute("href").startswith("https:")
        layout()
        page.locator('.findTabs [href="#frontier=bifrost"]').click()
        page.locator('.findTabs [href="#frontier=bifrost"][aria-current]').wait_for()
        at_base()
        lift=page.get_by_label("Jump to milestone")
        milestones=page.evaluate("async()=>(await import('./findings.js')).journey.milestones.map(m=>m.title)")
        assert abs(center()-w/2)<2 and page.locator('.vehicle').bounding_box()['width']>=90
        for selector in ('.launchTitle', '.begin', '.ship'):
            box=page.locator(selector).bounding_box()
            assert abs(box['x']+box['width']/2-w/2)<2, (selector,box)
        ship_height=check_launch(".ship")
        assert abs(cab_height-ship_height)<2, (cab_height,ship_height)
        launch=page.locator('.ship').bounding_box()
        assert launch['y']>sky['y']+sky['height']*.5
        # The ship rests on the first planet's pad across aspect ratios.
        assert page.locator(".planet").evaluate("""planet=>{
          const box=selector=>document.querySelector(selector).getBoundingClientRect()
          // Match geometry without the stroke. Firefox includes stroke
          // widths in SVG client rectangles.
          const edges=selector=>{
            const e=document.querySelector(selector), b=e.getBBox(), m=e.getScreenCTM()
            const a=new DOMPoint(b.x,b.y).matrixTransform(m)
            const z=new DOMPoint(b.x+b.width,b.y+b.height).matrixTransform(m)
            return {left:a.x,top:a.y,right:z.x,bottom:z.y}
          }
          const pad=edges('.pad'), fins=edges('.ship .fins')
          return planet.dataset.planet===document.querySelector('[data-star="0"]').dataset.planet &&
            +getComputedStyle(planet).opacity===1 && box('.planet > circle:last-of-type').width>innerWidth &&
            pad.left<fins.left && pad.right>fins.right && Math.abs(pad.top-fins.bottom)<2 &&
            pad.bottom<box('.begin').top && +getComputedStyle(document.querySelector('.exhaust')).opacity===0
        }""")
        assert not page.locator('.trip').count()
        assert page.locator(".begin").inner_text().strip() and page.locator(".begin").is_enabled()
        assert page.locator('[data-milestone]').count()>1
        assert page.locator('[data-star]').count()==page.locator('[data-milestone]').count()
        assert 'Functor' in page.locator('[data-milestone="foundry"] .introduced').inner_text()
        assert page.evaluate("""async()=>{
          const {milestones}=(await import('./findings.js')).journey
          return milestones.every(({date},i)=>{
            const header=document.querySelector('[data-stage="'+i+'"] h2 time')
            const buttons=document.querySelectorAll('button[data-stop="'+i+'"]:is(.nextStop,#destinations button)')
            return !!header===!!date && buttons.length===(i?2:1) && [...buttons].every(b=>{
              const time=b.querySelector('time')
              return date ? time?.dateTime===date && time.textContent===header.textContent : !time
            })
          })
        }""")
        assert 'Changed definitions' not in root.inner_text()
        # The flown prefix is the part of the static road behind the
        # horizontal clip at the ship. Find its end on the actual path.
        def flown():
            return page.locator('.trail').evaluate("""trail=>{
              const aperture=trail.parentElement
              if(!getComputedStyle(aperture).clipPath.includes('#travelled'))
                throw Error('Untravelled road exposed')
              const clip=document.querySelector('#travelled rect')
              const edge=new DOMMatrixReadOnly(getComputedStyle(clip).transform).f
              const world=trail.getScreenCTM()
              const cut=new DOMPoint(0,edge).matrixTransform(aperture.getScreenCTM())
                .matrixTransform(world.inverse()).y
              let low=0, high=trail.getTotalLength()
              for(let i=0;i<28;i++){
                const mid=(low+high)/2
                if(trail.getPointAtLength(mid).y>cut)low=mid
                else high=mid
              }
              const tip=trail.getPointAtLength(low).matrixTransform(world)
              const craft=new DOMPoint().matrixTransform(document.querySelector('.wanderer .ship').getScreenCTM())
              if(Math.hypot(tip.x-craft.x,tip.y-craft.y)>=1)throw Error('Ship left trail')
              return low
            }""")
        check_parked_wheel(page)
        assert flown()<.001
        assert page.locator('.starMap').evaluate("""svg=>{
          return getComputedStyle(svg.querySelector('.beacon text')).display==='none' &&
             svg.querySelectorAll('.world').length===svg.querySelectorAll('[data-star]').length &&
             svg.querySelector('[data-star="0"][aria-current=step]')!==null
        }""")
        check_planet_axes(page)
        def ship_at_tip():
            flown()
            assert page.locator(".mapFrame").evaluate("""svg=>{
              const ship=svg.querySelector(".wanderer .ship")
              // The hull banks on its own small surface. A transform hint
              // on a group inside the moving chart still repaints the rail.
              const hull=ship.ownerSVGElement, chart=svg.querySelector('.trail').ownerSVGElement
              return hull!==chart && hull.clientWidth<chart.clientWidth && hull.clientHeight<chart.clientHeight &&
                ship.querySelector('circle').getBoundingClientRect().width>1 &&
                ship.querySelector('.exhaust').getBoundingClientRect().height>2 &&
                ship.getBoundingClientRect().height>14 && !svg.querySelector('.needle')
            }""")
        ship_at_tip()
        # No redraws of the trail while the camera alone is moving.
        page.locator(".trail").evaluate("""trail=>{
          window.writes=[]
          window.watch=new MutationObserver(records=>writes.push(...records))
          watch.observe(trail,{attributeFilter:['d']})
          document.querySelector('#frontier').scrollTop-=document.querySelector('.stations').offsetHeight*.25
        }""")
        page.wait_for_function("()=>+getComputedStyle(document.querySelector('.launchTitle')).opacity<1")
        assert page.evaluate("()=>!writes.length")
        root.evaluate("e=>e.scrollTop=e.scrollHeight-e.clientHeight-document.querySelector('.stations').offsetHeight/2")
        page.wait_for_function("()=>+getComputedStyle(document.querySelector('.launchTitle')).opacity===0")
        # The second half of the camera move used to overlap lift-off.
        # Compare the actual SVG contacts at full magnification.
        assert page.evaluate("""()=>{
          const pad=document.querySelector('.pad'),fins=document.querySelector('.fins')
          const edge=(el,y)=>new DOMPoint(0,y).matrixTransform(el.getScreenCTM())
          const a=edge(pad,pad.getBBox().y),b=edge(fins,fins.getBBox().y+fins.getBBox().height)
          return Math.hypot(a.x-b.x,a.y-b.y)<2 &&
            +getComputedStyle(pad.closest('.planet')).opacity>.99 &&
            +getComputedStyle(document.querySelector('.exhaust')).opacity<.01
        }""")
        ship_at_tip()
        assert sky['width']*.18<center()-sky['x']<sky['width']*.45
        def waypoint_opacity(expected):
            assert page.locator('.waypoints').evaluate('''(group,expected)=>{
              const stops=document.querySelectorAll('[data-star]')
              const painted=el=>{
                const s=getComputedStyle(el)
                return +s.fillOpacity===expected && +s.strokeOpacity===expected
              }
              return stops.length>0 && +getComputedStyle(group).opacity===1 && painted(group) &&
                [...stops].every(s=>s.parentElement===group && +getComputedStyle(s).opacity===1) &&
                [...group.querySelectorAll('circle,ellipse,path,polygon')].every(painted)
            }''', expected)
        waypoint_opacity(0)
        # Manual departure unlocks the same picker. Scrolling back to the
        # pad must dismiss its menu and take the picker out of tab order.
        root.evaluate("e=>e.scrollTop-=document.querySelector('.stations').offsetHeight*.4")
        page.locator('.position').click()
        check_picker(page)
        root.evaluate("e=>e.scrollTop=e.scrollHeight")
        page.wait_for_function("()=>+getComputedStyle(document.querySelector('.launchTitle')).opacity===1")
        at_base()
        page.emulate_media(reduced_motion="no-preference")
        travel(page.locator('.begin'))
        assert page.locator('.position').is_visible()
        assert page.locator('.position b').inner_text()==milestones[0]
        check_press(page)
        check_stop_wheel(page)
        ship_at_tip()
        waypoint_opacity(1)
        assert page.locator('.planet').is_hidden()
        assert page.locator('.exhaust').evaluate("e=>+getComputedStyle(e).opacity===1")
        flying=page.locator('.ship').bounding_box()
        # Reveal the opacity profile of the actual rail map on a solid
        # field, independent of which planets happen to cross its edges.
        probe=page.add_style_tag(content="""
          .starMap {background:red}
          .starMap .voyage,.pilot,.stops {visibility:hidden}
        """)
        try:
            rect=page.locator('.starMap').bounding_box()
            image=Image.open(BytesIO(page.screenshot(clip=rect))).convert('RGB')
            def ink(row):
                r,g,_=image.getpixel((image.width//2,int(image.height*row)))
                return r-g
            for rows in [(.01,.04,.15),(.99,.96,.85)]:
                edge,mid,inside=map(ink,rows)
                assert edge+40<mid<inside-40 and inside>245,(w,rows,edge,mid,inside)
        finally:
            probe.evaluate('style=>style.remove()')
        assert center()-sky['x']<sky['width']*.18
        assert flying['y']<launch['y'] and flying['width']<launch['width']
        before=page.locator('.wanderer').evaluate('e=>e.style.transform')
        # Scroll within a stage, away from both boundaries. Retrace the same
        # curve on the way back. Moving only at the next header would stall.
        y=root.evaluate("e=>e.scrollTop")
        extent=page.locator('[data-stage="0"]').bounding_box()['height']
        previous=before
        arcs=[]
        for fraction in (.3,.5,.7,.5,.3,0):
            root.evaluate("(e,y)=>e.scrollTop=y", arg=y-extent*fraction)
            page.wait_for_function("x=>document.querySelector('.wanderer').style.transform!==x",arg=previous)
            previous=page.locator('.wanderer').evaluate('e=>e.style.transform')
            arcs.append(flown())
            ship_at_tip()
        assert arcs[0]<arcs[1]<arcs[2] and arcs[3:5]==arcs[1::-1] and arcs[-1]<arcs[0]
        assert previous==before
        # A disclosure can change a stage's height without a scroll event.
        # The map must advance and return at the same viewport offset.
        root.evaluate("""e=>{
          const stage=e.querySelector('[data-stage="0"]')
          const d=document.createElement('details')
          d.id='test-disclosure'
          d.innerHTML='<summary>Details</summary><div style="height:100vh"></div>'
          d.open=true
          stage.append(d)
        }""")
        page.wait_for_function("x=>document.querySelector('.wanderer').style.transform!==x",arg=before)
        assert root.evaluate('e=>e.scrollTop')==y
        page.locator('#test-disclosure').evaluate('el=>el.remove()')
        page.wait_for_function("x=>document.querySelector('.wanderer').style.transform===x",arg=before)
        onward=page.locator('[data-stage="0"] .nextStop')
        with direct_link(onward):
            travel(onward)
        assert page.locator('.wanderer').evaluate('e=>e.style.transform')!=before
        assert page.locator('.position b').inner_text()==milestones[1]
        jump(2)
        ship_at_tip()
        assert page.locator('.position b').inner_text()==milestones[2]
        assert page.locator('[data-star="2"][aria-current=step]').count()
        assert not page.locator(".flypast,.mapKey").count()
        assert page.locator(".starlight circle").count()>200
        assert page.locator(".starlight svg").last.evaluate("e=>+getComputedStyle(e).opacity===0")
        assert "Depends on" not in root.inner_text()
        assert page.locator(".starMap .trail").evaluate("""p=>{
          const points=p.getAttribute("d").split(" C").map(c=>c.split(" ").at(-1).replace(/^[ML]/,"").split(",").map(Number))
          watch.disconnect()
          const edge=p.parentElement.getScreenCTM().f
          const m=p.getScreenCTM()
          const visible=points.filter(([x,y])=>new DOMPoint(x,y).matrixTransform(m).y>=edge-.01)
          return !writes.length && visible.length===4 && points.length===document.querySelectorAll('[data-star]').length+1 &&
            points.every(([x,y],i)=>!i||(y<points[i-1][1]&&x!==points[i-1][0]))
        }""")
        jump(page.locator('[data-stage]').count()-1)
        # Two controlled draws keep the fresh-sky check deterministic.
        page.evaluate("()=>{window.originalRandom=Math.random; Math.random=()=>.25}")
        # Keep references to the actual trail and planets across the pullback.
        voyage=page.locator('.starMap').evaluate_handle("""svg=>{
          const trail=svg.querySelector('.trail')
          return {trail,path:trail.getAttribute('d'),scale:Math.hypot(trail.getScreenCTM().a,trail.getScreenCTM().b),
                  planets:[...svg.querySelectorAll('[data-star]')]}
        }""")
        to_stars()
        assert page.locator('.starMap').evaluate("""(svg,{trail,path,scale,planets})=>{
          const box=svg.closest('.stations').getBoundingClientRect()
          const {top}=document.querySelector('.position').getBoundingClientRect()
          function visible(el){
            let b=el.getBoundingClientRect()
            if(el===trail){
              // A rotated bounding rectangle includes empty corners far
              // outside the actual stroke. Bound every cubic by all four
              // of its control points in screen space instead.
              const m=el.getScreenCTM()
              const points=el.getAttribute('d').slice(1).replaceAll('C','').split(' ').map(p=>{
                const [x,y]=p.split(',').map(Number)
                return new DOMPoint(x,y).matrixTransform(m)
              })
              const xs=points.map(p=>p.x),ys=points.map(p=>p.y)
              const left=Math.min(...xs),right=Math.max(...xs),bottom=Math.max(...ys),top=Math.min(...ys)
              b={left,right,top,bottom,width:right-left,height:bottom-top}
            }
            if(b.width<1||b.height<1||b.left<box.left||b.right>box.right||b.bottom>top||b.top<box.top)return false
            for(;el;el=el.parentElement){
              const s=getComputedStyle(el)
              if(!+s.opacity||s.visibility!=='visible'||s.display==='none')return false
            }
            return true
          }
          const bridge=svg.querySelector('.bridge'),glint=svg.querySelector('.sparkle')
          const caption=svg.querySelector('.beacon text')
          const tip=bridge.getPointAtLength(bridge.getTotalLength()).matrixTransform(bridge.getScreenCTM())
          const light=new DOMPoint().matrixTransform(glint.getScreenCTM())
          const stroke=getComputedStyle(bridge)
          // Each waypoint of the actual flown path must land on the
          // corresponding star when the course opens into the sky.
          const legs=trail.getAttribute('d').split(' C').slice(1)
          const linked=planets.every((planet,i)=>{
            const [x,y]=legs[i].split(' ').at(-1).split(',').map(Number)
            const end=new DOMPoint(x,y).matrixTransform(trail.getScreenCTM())
            const star=new DOMPoint().matrixTransform(planet.getScreenCTM())
            return Math.hypot(star.x-end.x,star.y-end.y)<1
          })
          return linked && getComputedStyle(trail.parentElement).clipPath==='none' && svg.querySelector('.trail')===trail && legs.length===planets.length &&
                 path.split(' C').length===planets.length+1 && visible(trail) &&
                 Math.hypot(trail.getScreenCTM().a,trail.getScreenCTM().b)<scale &&
                 planets.every(el=>svg.contains(el)&&visible(el.querySelector('.starlit'))) &&
                 visible(bridge) && +stroke.opacity<1 && stroke.strokeDasharray!=='none' &&
                 visible(glint) && Math.hypot(light.x-tip.x,light.y-tip.y)<2 &&
                 (matchMedia('(prefers-reduced-motion:reduce)').matches || glint.getAnimations().length>0) &&
                 visible(caption) && caption.textContent==="What's out there?" &&
                 caption.getBoundingClientRect().right<light.x
        }""",arg=voyage)
        def places():
            return page.locator('.starMap [data-star]').evaluate_all(
                "stars=>stars.map(e=>e.getAttribute('transform'))")
        first_sky=places()
        page.evaluate("()=>{Math.random=()=>.75}")
        root.evaluate("e=>e.scrollTop=document.querySelector('.stations').offsetHeight/4")
        page.wait_for_function("()=>+getComputedStyle(document.querySelector('.beyond')).opacity<.9")
        root.evaluate("e=>e.scrollTop=0")
        page.wait_for_function("()=>+getComputedStyle(document.querySelector('.beyond')).opacity===1")
        assert places()==first_sky
        # Rolling the same chart back restores the flight curve exactly.
        page.emulate_media(reduced_motion="reduce")
        jump(page.locator('[data-stage]').count()-1)
        assert page.locator('.starMap').evaluate("""(svg,{trail,path,planets})=>
            svg.querySelector('.trail')===trail && trail.getAttribute('d')===path &&
            planets.every(el=>svg.contains(el))""",arg=voyage)
        voyage.dispose()
        to_stars()
        page.evaluate("()=>{Math.random=originalRandom}")
        assert all(a!=b for a,b in zip(first_sky,places(),strict=True))
        page.emulate_media(reduced_motion="no-preference")
        jump(0)
        page.emulate_media(reduced_motion="reduce")
        assert not page.get_by_text('Show more',exact=True).count()
        page.locator(".findingPlace").first.click()
        page.locator("#explore").wait_for()
        assert "#orion=" in page.url and "selected=" in page.url
    finally:
        page.close()


def check_frontier_controls(browser, url):
    page = frontier_page(browser)
    try:
        page.emulate_media(color_scheme="dark")
        check_corners(page,url)
        check_mobile_globe(page,url)
        check_flight_search(page,url)
        check_wheel_header(page,url)
    finally:
        page.close()


def check_level_title(section):
    # A station used to float near the top of the screen independently
    # of its label. Keep them together and clear of the highest cab.
    gaps=section.evaluate("""section=>{
        const box=s=>section.querySelector('.landing header '+s).getBoundingClientRect()
        const hull=box('.levelStation'),title=box('h2'),description=box('p')
        const cab=document.querySelector('.cab').getBoundingClientRect()
        return [(title.top+title.bottom-hull.top-hull.bottom)/2,title.left-hull.right,
            description.left-title.left,description.top-title.bottom,cab.top-hull.bottom]
    }""")
    offset,gutter,indent,spacing,clearance=gaps
    assert abs(offset)<2 and 6<=gutter<=26 and abs(indent)<2 and 0<=spacing<=10 and clearance>=4, gaps


def leave_gantry(page):
    # Start alone brings the whole assembly to the left with Carriers
    # readable. No extra gesture should be needed to expose the selector.
    panel=page.locator('.stations')
    assert page.locator('.position').is_visible()
    assert page.locator('.position b').inner_text()==page.locator(".findingStream header h2").first.inner_text()
    docked="""p=>{
      const point=(s,y)=>new DOMPoint(0,y).matrixTransform(p.querySelector(s).getScreenCTM())
      const a=point('.gantry',-30),b=point('.coupling',35), sky=p.getBoundingClientRect()
      const cab=p.querySelector('.cab').getBoundingClientRect()
      const landing=p.parentElement.querySelector('.landing')
      return Math.hypot(a.x-b.x,a.y-b.y)<1 && Math.abs(a.x-sky.x-p.querySelector('.vehicle').offsetWidth/2)<1 &&
        p.querySelector('.gantry').getBoundingClientRect().bottom<=document.querySelector('.stops').getBoundingClientRect().top &&
        +getComputedStyle(landing.querySelector('.arrival')).opacity===1 && cab.right<=landing.getBoundingClientRect().left &&
        new DOMMatrixReadOnly(getComputedStyle(p.querySelector('.launchScene')).transform).a>1 &&
        getComputedStyle(p.querySelector('.cab')).transform==='none' &&
        !getComputedStyle(p.querySelector('.cab')).getPropertyValue('--zoom') &&
        p.closest('#frontier')===document.activeElement
    }"""
    assert panel.evaluate(docked)
    root=page.locator('#frontier')
    start=root.evaluate("e=>e.scrollTop")
    root.evaluate("e=>e.scrollTop-=e.querySelector('.stations').offsetHeight/4")
    page.wait_for_function("""()=>{
      const box=s=>document.querySelector(s).getBoundingClientRect()
      const point=s=>new DOMPoint().matrixTransform(document.querySelector(s).getScreenCTM())
      const foot=point('.gantry'),horizon=point('.planet')
      return box('.cab').bottom+10<box('.gantry').top &&
        Math.hypot(foot.x-horizon.x,foot.y-horizon.y)<1
    }""")
    root.evaluate("async(e,y)=>{e.scrollTop=y;await new Promise(repaint)}",start)
    assert panel.evaluate(docked)


def check_frontier_selectors(page, mode, width):
    # Measure the tip relative to the two ends after CSS transforms.
    direction="""el=>{
      const paths=el.querySelectorAll('svg path')
      if(paths.length!==1)return null
      const p=paths[0],point=t=>p.getPointAtLength(t*p.getTotalLength()).matrixTransform(p.getScreenCTM())
      const a=point(0),tip=point(.5),b=point(1)
      const dx=tip.x-(a.x+b.x)/2,dy=tip.y-(a.y+b.y)/2
      return dx>2 && Math.abs(dy)<1?'right':dy>2 && Math.abs(dx)<1?'down':null
    }"""
    assert page.locator('.position').evaluate(direction)=='right', (width,mode,'wheel chevron')
    if mode=='mondrian':
        assert page.locator('.findFilter').evaluate(direction)=='down', (width,'Status chevron')
        assert page.get_by_label('Status',exact=True).evaluate("""el=>{
          const s=getComputedStyle(el),ctx=document.createElement('canvas').getContext('2d')
          ctx.font=s.fontWeight+' '+s.fontSize+' '+s.fontFamily
          const longest=Math.max(...Array.from(el.options,o=>ctx.measureText(o.label).width))
          const icon=el.nextElementSibling.getBoundingClientRect(), box=el.getBoundingClientRect()
          const left=box.left+parseFloat(s.borderLeftWidth)+parseFloat(s.paddingLeft)
          const right=box.right-parseFloat(s.borderRightWidth)-parseFloat(s.paddingRight)
          // Measure the actual margins around the label and chevron together.
          return s.appearance==='none' && s.textAlign==='center' && s.textAlignLast==='center' &&
            Math.abs((left-box.left)-(box.right-icon.right))<1 &&
            right+4<=icon.left && longest<=right-left+1 &&
            document.elementFromPoint(icon.x+icon.width/2,icon.y+icon.height/2)===el
        }"""), (width,'Status needs a centred, unclipped label and clickable chevron')


def check_corners(page, url):
    def check_milestone():
        # A ring on the outside of a bend can reach the edge of the map.
        # Protect the whole road, even when a different planet is in view.
        assert page.locator('.bifrost').evaluate("""body=>{
          const rail=body.querySelector('.starMap').getBoundingClientRect()
          const sky=body.getBoundingClientRect()
          const text=body.querySelectorAll('.landing h2,.nearby,.nextStop,.findingCards article')
          return text.length && [...text].every(el=>{
            const r=el.getBoundingClientRect()
            return !r.width || (r.left-rail.right>=11.99 && sky.right-r.right>=11.99)
          })
        }"""), (w,h,'Bifrost reading too close to road or screen edge')
        gaps=page.evaluate("""()=>{
          const box=s=>document.querySelector(s).getBoundingClientRect()
          const margin=parseFloat(getComputedStyle(document.querySelector('.nextStop')).scrollMarginBottom)
          const bottom=box('.nextStop').bottom
          return [box('.landing header').top-box('.findHead').bottom,
                  box('.findSearch').top-bottom,box('#frontier').bottom+1-bottom-margin]
        }""")
        assert min(gaps)>=0, (w,h,'milestone hidden behind controls',gaps)

    # A populated, unfocused search must leave the selector clear.
    # The wheel takes their place until the reader commits or cancels.
    for w,h in ((320,568),(390,664),(568,320),(851,700),(1280,820),(1728,900)):
        page.set_viewport_size(dict(width=w,height=h))
        fresh_document(page,url+f"?corners={w}#frontier=mondrian")
        if w==320:
            # Wider system fonts can push the status filter to another row.
            page.add_style_tag(content='.findHead {font-family:"DejaVu Sans",sans-serif}')
        positions=[]
        for mode in ('mondrian','bifrost'):
            if mode=='bifrost':
                page.locator('.findTabs a[href="#frontier=bifrost"]').click()
                page.locator('.bifrost .begin').wait_for()
            page.locator('.begin').wait_for()
            assert page.locator('.findSearch').is_hidden() and not page.locator('.openKey:visible').count()
            if mode=='mondrian' and w==320:
                assert page.evaluate("""async()=>{
                  const root=document.querySelector('#frontier')
                  const h=document.querySelector('.stations').offsetHeight
                  const base=root.scrollHeight-root.clientHeight
                  const box=s=>document.querySelector(s).getBoundingClientRect()
                  const at=async i=>{
                    root.scrollTop=base-i*h/20
                    await new Promise(repaint)
                    const k=box('.openKey'),s=box('.findSearch')
                    if(!document.querySelector('.findDock').inert){
                      const p=box('.position')
                      if(document.querySelector('.position').offsetHeight!==document.querySelector('.openKey').offsetHeight)
                        throw Error('Resizing the level button forces layout during flight')
                      if(Math.abs(p.bottom-k.top)>.1 || Math.abs(k.bottom-s.bottom)>.1)throw Error('Detached controls')
                      return k.top-p.top
                    }
                    return 0
                  }
                  const up=[],back=[]
                  for(let i=0;i<=20;i++)up.push(await at(i))
                  const height=box('.findSearch').height
                  for(let i=20;i>=0;i--)back[i]=await at(i)
                  return up[0]===0 && up.at(-1)===height &&
                    new Set(up).size>2 && up.every((y,i)=>y===back[i] && (!i || y>=up[i-1]))
                }"""), 'Level must extend above Key and retract'
            # Inspect the reduced-motion jump in the click task itself.
            # Waiting for the next paint can miss a stale scroll timeline.
            if w==390:
                assert page.locator('.begin').evaluate('''b=>{
                  b.click()
                  const at=s=>+getComputedStyle(document.querySelector(s)).opacity
                  return at('.landing')===1 && at('.launchTitle')===0
                }'''), (mode,'instant jump still showing the pad')
            else:
                page.locator('.begin').click()
            if mode=='mondrian':
                leave_gantry(page)
            assert page.get_by_label('Status',exact=True).count()==int(mode=='mondrian')
            assert page.locator('.findingMeta span').count()
            search=page.get_by_label('Search findings')
            selector=page.locator('.position')
            selector.wait_for()
            check_frontier_selectors(page,mode,w)
            # The corners belong to the safe viewport, even when the
            # reading column is narrower. The button row stays put.
            corners=page.evaluate("""()=>{
              const box=s=>document.querySelector(s).getBoundingClientRect()
              const s=box('.findSearch'),style=getComputedStyle(document.body)
              const right=innerWidth-parseFloat(style.paddingRight)-s.right
              const bottom=innerHeight-parseFloat(style.paddingBottom)-s.bottom
              if(right<0 || right>16 || bottom<0 || bottom>10)return false
              const left=parseFloat(style.paddingLeft)+right
              const p=box('.position'),rail=box('.vehicle')
              if(Math.abs(p.left-left)>1 || p.width>rail.width || p.right>rail.right || box('.stops').bottom!==s.bottom)return false
              if(document.querySelector('.openKey')){
                const k=box('.openKey')
                if(Math.abs(k.left-left)>1 || k.top!==p.bottom || k.right!==p.right || k.right>=s.left)return false
              }
              return [left,s.top,s.right,s.bottom]
            }""")
            assert corners, (w,h,mode,'bottom corners')
            if mode=='mondrian':
                check_level_title(page.locator('[data-stage="0"]'))
                assert page.evaluate("""()=>{
                  const box=s=>document.querySelector(s).getBoundingClientRect()
                  const station=box('[data-stage="0"] .levelStation'),sky=box('.stations')
                  const tabs=box('.findTabs'),status=box('.findHead select')
                  return status.left>=tabs.right && status.top<tabs.bottom &&
                    station.top>=sky.top && station.bottom<=sky.bottom
                }"""), (w,h,'header wrapped or station clipped')
            else:
                check_milestone()
            # A link beneath the old reserved strip must still be visible
            # and hittable in the gap between the floating buttons.
            assert page.locator('#frontier').evaluate("""root=>{
              const rect=el=>el.getBoundingClientRect()
              const link=root.querySelector('.findingMeta a')
              const s=rect(root.querySelector('.findSearch'))
              const y=s.top+s.height/2, before=root.scrollTop
              root.scrollTop+=rect(link).top+rect(link).height/2-y
              const b=rect(link),x=b.left+b.width/2
              const hit=y>b.top && y<b.bottom && x<s.left && link.contains(document.elementFromPoint(x,y))
              root.scrollTop=before
              return hit
            }"""), (mode,w,'text clipped or blocked between controls')
            assert page.locator('.findSearch svg').is_visible()
            small=search.bounding_box()
            assert abs(small['width']-small['height'])<2
            search.click()
            assert search.bounding_box()['width']>small['width']*2
            search.evaluate('e=>e.blur()')
            assert search.bounding_box()==small
            if w in (320,568):
                # Scrub the real opening and closing animations. The glass
                # rolls with the leading edge, with no cut when the available
                # width is shorter than the full field.
                page.emulate_media(reduced_motion='no-preference')
                assert search.evaluate("""input=>{
                  const button=input.parentNode,lens=button.querySelector('svg')
                  function pose(){
                    const box=button.getBoundingClientRect(),icon=lens.getBoundingClientRect()
                    const matrix=new DOMMatrix(getComputedStyle(lens).transform)
                    return {x:box.left,right:box.right,centre:icon.left+icon.width/2,
                      radius:box.height/2,cos:matrix.a,sin:matrix.b,ink:+getComputedStyle(input).opacity}
                  }
                  function roll(direction){
                    const frames=[pose()]
                    if(direction<0)input.focus()
                    else input.blur()
                    const effects=[button,lens,input].map(el=>el.getAnimations()[0])
                    if(!effects.every(Boolean))return false
                    for(const a of effects)a.pause()
                    const duration=effects[0].effect.getTiming().duration
                    for(const t of [.25,.5,.75,1]){
                      for(const a of effects)a.currentTime=t*duration
                      frames.push(pose())
                    }
                    for(const a of effects)a.finish()
                    const from=frames[0],span=frames.at(-1).x-from.x
                    if(direction<0 && (frames[1].ink>0 || frames.at(-1).ink<1))return false
                    if(direction>0 && (frames[0].ink<1 || frames[2].ink>0))return false
                    return frames.every((b,i)=>{
                      const angle=direction*2*Math.PI*(b.x-from.x)/span
                      return Math.abs(b.right-from.right)<1 && Math.abs(b.centre-b.x-b.radius)<1 &&
                        (!i || direction*(b.x-frames[i-1].x)>1) &&
                        Math.abs(b.cos-Math.cos(angle))<.05 && Math.abs(b.sin-Math.sin(angle))<.05
                    })
                  }
                  return roll(-1)&&roll(1)
                }"""), (mode,w,'search unroll and return')
                page.emulate_media(reduced_motion='reduce')
            page.keyboard.press('/')
            assert search.evaluate("e=>e===document.activeElement && !e.value")
            search.fill("a")
            selector.wait_for()
            assert selector.evaluate("""button=>{
              const name=document.getElementById(button.getAttribute('aria-describedby'))
              const box=el=>el.getBoundingClientRect()
              const centre=el=>box(el).left+box(el).width/2
              const arrow=button.querySelector('svg[aria-hidden=true]')
              return button.getAttribute('aria-haspopup')==='dialog' &&
                document.getElementById(button.getAttribute('aria-controls'))?.contains(document.querySelector('#destinations')) &&
                arrow && box(arrow).width>=12 && box(arrow).left>=box(name).right-.1 &&
                box(arrow).right<=box(button).right && arrow.getBBox().height>0 &&
                name.textContent.trim() && Math.abs(centre(name)-centre(button))<1 &&
                box(name).height<=box(button).height+1
            }"""), (w,mode,'current stop should be centred and announced')
            search.evaluate("e=>e.blur()")
            box=page.evaluate("""()=>{
              const box=s=>document.querySelector(s).getBoundingClientRect()
              const p=box('.stops'),s=box('.findSearch'),r=box('#frontier')
              const bottom=box(document.querySelector('.openKey')?'.openKey':'.position')
              const frame=box('.launchFrame'),sky=box('.stations')
              if(['top','bottom','left','right'].some(side=>Math.abs(frame[side]-sky[side])>1))return false
              return s.width>2*s.height && p.right<s.left && p.left>=0 && s.right<=innerWidth &&
                bottom.top===s.top && p.bottom===s.bottom && p.bottom<=innerHeight && p.bottom<=r.bottom+1 && s.bottom<=r.bottom+1 &&
                [p.left,bottom.top,s.right,s.bottom]
            }""")
            assert box and all(abs(x-y)<1 for x,y in zip(box,corners)), (w,mode,box,corners)
            positions.append(box)
            selector.click()
            check_picker(page)
            page.keyboard.press('Escape')
            assert selector.is_visible() and search.input_value()=='a'
            if mode=='mondrian':
                guide=page.locator('.openKey')
                assert guide.inner_text().strip() and guide.is_enabled()
                guide.click()
                assert page.evaluate("""()=>{
                  const box=s=>document.querySelector(s).getBoundingClientRect()
                  const a=box('.position'),b=box('.openKey'),k=box('.moduleKey')
                  const left=box('.moduleLegend section'),right=box('.moduleLegend section:last-child')
                  const key=document.querySelector('.moduleKey')
                  key.scrollTop=key.scrollHeight
                  const close=box('.moduleKey button')
                  const last=box('.moduleLegend section:first-child ul:last-child li:last-child')
                  const hit=document.elementFromPoint(close.x+close.width/2,close.y+close.height/2)
                  return key.querySelector('button').contains(hit) &&
                    close.top>=k.top && close.bottom<=last.top && last.bottom<=k.bottom &&
                    Math.abs(a.bottom-b.top)<2 && a.left===b.left && b.bottom<=innerHeight &&
                    k.bottom<=a.top && k.top>=box('.findHead').bottom-1 && left.right<=right.left &&
                    getComputedStyle(document.querySelector('.findBody')).visibility==='hidden'
                }"""), w
                legend_groups(page)
                page.keyboard.press('Escape')
                selector.click()
                page.locator('#destinations [data-end]').click()
                page.locator('.wheelConfirm').click()
                assert page.locator('.starQuestion').evaluate("""q=>{
                  const cab=document.querySelector('.cab').getBoundingClientRect()
                  const stars=q.getBoundingClientRect()
                  const node=[...document.querySelectorAll('.skyNode')].at(-1).getBoundingClientRect()
                  const controls=document.querySelector('.stops').getBoundingClientRect()
                  return (stars.left>=cab.right || stars.bottom<=cab.top) && node.bottom<controls.top
                }"""), (w,h,'question, module or selector over dock')
                if w==390:
                    assert page.locator('.starQuestion').bounding_box()['width']==page.locator('.stations').bounding_box()['width']
                if h==320:
                    # Scrolling the hit target away from the floating row
                    # used to move the camera when tapping a question.
                    title=page.locator('.questionTitle').text_content()
                    page.locator('.starQuestion').click()
                    assert page.locator('.questionTitle').text_content()!=title
                    assert page.locator('#frontier').evaluate('e=>e.scrollTop===0')
        assert positions[0]==positions[1], (w,positions)
        if w==320:
            # A wider system font adds a line to Foundry on some runners.
            fresh_document(page,url+"?wide-type#frontier=bifrost")
            page.add_style_tag(content='.bifrost {font-family:"DejaVu Sans",sans-serif;letter-spacing:.5px}')
            page.locator('.begin').click()
            check_milestone()
            # Keep the source arrow on the line containing the revision.
            assert page.locator('.landing .findingSource').first.evaluate("""link=>{
              const run=link.firstChild, range=document.createRange()
              const arrow=run.data.indexOf('↗')
              range.setStart(run,run.data.slice(0,arrow).trimEnd().length-1)
              range.setEnd(run,arrow+1)
              return range.getBoundingClientRect().height < 1.5*parseFloat(getComputedStyle(link).lineHeight)
            }""")


def check_counts(page):
    report = page.evaluate(Path('test/count-pages.mjs').read_text())
    assert all(report[k] for k in ('issued', 'quotes', 'articles', 'comparisons')) and not report['errors'], report
    fresh_document(page, urljoin(page.url, 'licences.html'))
    page.wait_for_function("() => !!window.countAudit")
    errors = page.evaluate("() => {countAudit.flush(); return [...countAudit.errors.values()]}")
    assert not errors, errors
    print('Verified', report['issued'], 'count calls in the browser', flush=True)


def check_cube_wires(page):
    check_wires(page, "cube", 12)


def check_nested_wires(page):
    check_wires(page, "nested", 32)


# Each group starts with an independent session. Ordered page checks within
# a group can share a gesture sequence (e.g. entering Nested then inspecting it).
# Browser checks already create contexts with their own media and input options.
# Canonical order for focused runs and shards. The complete four-worker
# run can balance whole groups without changing this order for callers.
GROUPS = {
    "counts": (check_counts,),
    "frontier_controls": (check_frontier_controls,),
    "frontier_phone": (check_frontier_phone,),
    "frontier_desktop": (check_frontier_desktop,),

    "branches": (check_branches, check_hierarchy, check_orion_frame),
    "settings": (check_adjustments, check_settings_camera, check_desktop_editor,
                 check_overrides, check_view_dependencies, check_setting_samples),
    "catalogue": (check_atlas, check_catalogue, check_orion_sheet, check_inspector_actions),
    "coordinates": (check_coordinates,),

    "sheets": (check_sheet, check_sheet_clearance, check_title, check_preview),
    "camera": (check_clearance, check_cube_wires, check_compass, check_tip_targets, check_poles),
    "nested": (check_nested_wires, check_nested, check_nested_legibility, check_transparent_layers),
    "layout": (check_breakpoints, check_partial_overlap, check_overlaps, check_stage, check_small_controls),

    "selectors": (check_switches, check_switch_spring, check_slide),
    "appearance": (check_appearance, check_halos),
    "typography": (check_typography,),
    "formula": (check_disclosures, check_providers, check_formula),

    "feedback": (check_inspection, check_orbit_feedback, check_axis_feedback, check_feedback),
}


class AuditedBrowser:
    """Observe the actual DOM on every navigation, including short-lived popovers."""

    def __init__(self, browser, strict, publication):
        self.publication = publication
        self.browser = browser
        self.browser_type = browser.browser_type
        self.version = browser.version
        self.strict = strict
        self.errors = []
        self.probed = False

    def clean(self):
        assert not self.errors, self.errors

    def new_page(self, **kwargs):
        page = self.browser.new_page(**kwargs)
        # Checks that create their own context must not quietly succeed
        # if the application throws during a click or a later navigation.
        page.on('pageerror', lambda error: self.errors.append(str(error)))
        if not self.probed:
            self.probed=True
            # Exercise a genuine asynchronous exception before loading
            # any document. Only this precise fault may be consumed.
            with page.expect_event("pageerror",timeout=5000):
                page.evaluate("setTimeout(()=>{throw Error('uncaught browser control')},0)")
            reject(self.clean)
            assert len(self.errors)==1 and 'uncaught browser control' in self.errors[0], self.errors
            self.errors.clear()
        prefix = 'Count audit: '
        page.on('console', lambda msg: self.errors.append(msg.text) if msg.text.startswith(prefix) else None)
        page.add_init_script(script=f"globalThis.strictCounts = {json.dumps(self.strict)}")
        return page


def run_group(browser, url, engine, group, sizes, publication):
    browser = AuditedBrowser(browser, group == 'counts', publication)
    page = None
    command = f"python3 test/render.py {engine} --group {group}"
    try:
        for check in GROUPS[group]:
            case = check.__name__.removeprefix("check_")
            label = f"{engine}/{group}" + (f"/{case}" if case != group else "")
            if check is check_coordinates:
                # Only share a clean page. Check storage after each fresh
                # document, and give the next case a new context on failure.
                def coordinate(size):
                    nonlocal page
                    w, h = size
                    with timed(f"{label}/{w}x{h}", f"{command} --viewport {w}x{h}"):
                        if page is None:
                            page = browser.new_page(viewport=dict(width=w, height=h), reduced_motion="reduce")
                        try:
                            check(page, url, w, h)
                            browser.clean()
                        except Exception:
                            failed, page = page, None
                            failed.close()
                            raise
                run_all(sizes, coordinate)
                continue
            with timed(label, command):
                if len(signature(check).parameters) == 2:
                    check(browser, url)
                else:
                    if page is None:
                        page = browser.new_page(base_url=url, viewport=dict(width=1440, height=960),
                                                has_touch=True, reduced_motion="reduce")
                        # These checks load their own document after selecting
                        # the first viewport. Avoid loading the app twice.
                        if check not in (check_breakpoints, check_formula, check_switches):
                            load_cube(page, url)
                    check(page)
                browser.clean()
    finally:
        if page:
            page.close()
    browser.clean()


def run(engine, url, groups, sizes):
    # A worker tests one immutable archive. Read its independent reference
    # lazily, never sharing a page, observer or storage between groups.
    @cache
    def publication():
        return json.loads(Path("dist/catalogue.json").read_bytes())

    start = monotonic()
    browser = engine.launch(executable_path=os.getenv(engine.name.upper()))
    print(engine.name, browser.version, flush=True)
    try:
        run_all(groups, lambda group: run_group(browser, url, engine.name, group, sizes, publication))
    finally:
        browser.close()
    print(f"{engine.name} passed {len(groups)} groups in {monotonic()-start:.1f}s", flush=True)


def check_partition(groups):
    assert sorted(groups) == sorted(GROUPS), groups
    # The three journeys and the count walk each start a distinct worker.
    first = (check_counts, check_frontier_phone, check_frontier_desktop, check_frontier_controls)
    for check in first:
        name = check.__name__.removeprefix("check_")
        assert GROUPS.get(name) == (check,), check
        assert name in groups[:len(first)], name


def pool_order():
    # The count walk finishes early. Move settings into that worker and
    # leave sheets with the controls. Balance the last round on the
    # remaining critical paths. Never reorder checks within a group.
    groups = list(GROUPS)
    for a, b in (("settings", "sheets"), ("appearance", "formula")):
        i, j = groups.index(a), groups.index(b)
        groups[i], groups[j] = groups[j], groups[i]
    return groups


def main():
    parser = ArgumentParser(description=__doc__, allow_abbrev=False)
    engines = PLAYWRIGHT
    parser.add_argument("engine", nargs="?", choices=engines)
    worker_option(parser)
    parser.add_argument("--wait-for-workers", action="store_true", help=SUPPRESS)
    parser.add_argument("--shard", default="1/1", metavar="I/N",
                        help="run part I of N, distributing whole groups round-robin")
    parser.add_argument("--typography", action="store_true", help="alias for --group typography")
    parser.add_argument("--group", choices=tuple(GROUPS), action="append", default=[],
                        help="run a group, repeat to combine groups (default all)")
    parser.add_argument("--viewport", action="append", type=viewport, default=[],
                        help="select a coordinate matrix size, repeat for multiple sizes")
    args = parser.parse_args()
    groups = list(dict.fromkeys(args.group))
    if args.typography and "typography" not in groups:
        groups.append("typography")
    if args.viewport:
        if groups and "coordinates" not in groups:
            parser.error("--viewport applies to the coordinates group")
        groups = groups or ["coordinates"]
    full = not groups
    groups = groups or list(GROUPS)
    try:
        part, count = map(int, args.shard.split("/"))
    except ValueError:
        parser.error("--shard expects I/N")
    if not 1 <= part <= count <= len(groups):
        parser.error("--shard requires 1 <= I <= N <= number of selected groups")
    plan = pool_order()
    check_partition(plan)
    if full and count == 1 and args.workers == 4:
        groups = plan
    groups = groups[part - 1::count]
    sizes = [tuple(map(int, s.split("x"))) for s in dict.fromkeys(args.viewport)]

    selected = [args.engine] if args.engine else engines
    phases = {}
    failed = set()

    def check_budget(name):
        failed.add(name)
        performance(name, Path(__file__).parent)
        failed.remove(name)

    def check_engine(name):
        if args.wait_for_workers:
            worker_barrier()
        run_batches(groups, args.workers, partial(batch, name, sizes or VIEWPORTS), name)
        if name not in failed:
            print(f"Harness finished {name}", flush=True)

    # Run all applicable budgets before the first worker. Keep testing
    # workers and the other engines even after a failed budget.
    if full and part == 1:
        for name in BUDGETS:
            if name in selected:
                phases["budget " + name] = partial(check_budget, name)
    for name in selected:
        phases["workers " + name] = partial(check_engine, name)
    run_all(phases, lambda phase: phases[phase]())


def batch(name, sizes, groups):
    # Each process keeps its own Playwright driver and per-case faulthandler timer.
    with site(AuditedSite) as url, sync_playwright() as pw:
        run(getattr(pw, name), url, groups, sizes)


if __name__ == "__main__":
    main()
