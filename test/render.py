"""Playwright regression checks against dist/. See ARCHITECTURE.md."""
from argparse import ArgumentParser
from contextlib import contextmanager
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
import os
from threading import Thread

from PIL import Image, ImageChops
from playwright.sync_api import sync_playwright


class Quiet(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


@contextmanager
def site():
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Quiet, directory="dist")) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            yield f"http://127.0.0.1:{server.server_port}/"
        finally:
            server.shutdown()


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


def check_nested(page):
    tensor = lambda name: page.locator(f'#selectors [data-axis="3"][data-value="{name}"]')
    active = page.locator("#vertices .chosen")
    for chart in ["operational", "categorical"]:
        if page.locator('.current .dial').get_attribute('data-system') != chart:
            page.locator('.current .dial').click()
        for layer, expected in [("Sum", "SumApply"), ("Product", "Apply")]:
            tensor(layer).click()
            assert active.count() == 1 and active.text_content() == expected
            assert page.locator("#skeleton circle.selected").count() == 1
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
      for (const [key, value] of [['inactive', 0], ['bridges', 'Hidden']]) {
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

    for width, height in [(320, 568), (568, 320), (390, 752), (844, 390)]:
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
        before_name = page.locator("#structureName").text_content()
        row = page.locator("#selectors .drum").bounding_box()
        system = lambda: page.locator("#chartPicker .current .dial").get_attribute("data-system")
        for direction in [1, -1]:
            original = system()
            x, y = row["x"] + row["width"]/2, row["y"]+row["height"]/2
            page.mouse.move(x,y)
            page.mouse.down()
            page.mouse.move(x+2,y+direction*58,steps=5)
            page.mouse.up()
            assert system() != original and geometry() == before and state() == "collapsed"
            assert page.locator("#structureName").text_content() == before_name
        page.locator("#sheetHandle").tap()
        assert state() == "half" and geometry() == before
        page.locator("#sheetHandle").press("ArrowUp")
        assert state() == "expanded" and geometry() == before
        page.locator("#sheetHandle").press("ArrowDown")
        assert state() == "half"
        handle = page.locator("#sheetHandle").bounding_box()
        x, y = handle["x"]+60, handle["y"]+15
        page.mouse.move(x,y)
        page.mouse.down()
        surface = page.locator("#sheet").bounding_box()
        page.mouse.move(x, y+56,steps=6)
        moved = page.locator("#sheet").bounding_box()
        assert moved["height"] == surface["height"] and abs(moved["y"] - surface["y"] - 56)<2
        page.mouse.up()
        assert state() == "collapsed" and geometry() == before
        page.locator("#viewToggle").tap()
        assert state() == "half" and geometry() == before
        assert page.locator("#sheet #viewPanel").is_visible()
        dismiss()
        assert page.evaluate("document.activeElement.id") == "viewToggle"
        target = page.locator('#selectors [data-axis="3"][aria-pressed=false]')
        target.press("Enter")
        assert state() == "collapsed" and geometry() == before
        assert page.locator("#sheetHandle").text_content() == page.locator("#structureName").text_content()
        page.locator("#vertices .chosen").press("Enter")
        assert state() == "half" and geometry() == before
        dismiss()
        assert page.evaluate('document.activeElement.matches("#vertices .chosen")')
        edge = page.locator('#geometry .hit[tabindex="0"]').first
        edge.press("Enter")
        assert state() == "half" and page.locator("#comparison").is_visible()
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
    assert state() == "half"
    assert page.locator('#sheetHandle').text_content() == page.locator('#structureName').text_content()
    dismiss()
    page.evaluate("""() => {
      document.querySelector('#vertices button:not([hidden]):not(.chosen)').click()
      document.querySelector('#drawing').dispatchEvent(new WheelEvent('wheel',{deltaY:10}))
    }""")
    page.locator('#drawing:not(.moving)').wait_for()
    assert state() == "collapsed"
    print("Latest selection and camera cancellation passed")


def check_switches(page):
    page.goto(page.url.split("#")[0] + "?switches")
    page.set_viewport_size({"width": 320, "height": 568})
    set_motion(page, reduced=False)
    page.locator("#vertices .chosen").wait_for()
    # Probe the actual clip paths at the join. At every sample each point
    # belongs to exactly one caption, even with two unequal word lengths.
    assert page.evaluate("""() => {
      const g = document.querySelector('#projectionPicker')
      const labels = [...g.querySelectorAll('button > span')]
      const box = g.getBoundingClientRect(), x = box.x + box.width/2, y = box.y + box.height/2
      const old = g.style.getPropertyValue('--position')
      for (const l of labels) l.style.pointerEvents='auto'
      try {
        for (const p of [.4,.5,.6]) {
          g.style.setProperty('--position',p)
          for (const d of [-13,-2,2,13]) {
            const hit = document.elementsFromPoint(x+d,y).filter(el=>labels.includes(el))
            if (hit.length!==1 || (p===.5 && hit[0]!==labels[Number(d<0)])) return false
          }
        }
        return true
      } finally {
        g.style.setProperty('--position',old)
        for (const l of labels) l.style.removeProperty('pointer-events')
      }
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
    # Sample a spring in flight and reverse it before it settles.
    assert page.evaluate("""async () => {
      const group = document.querySelector('#projectionPicker')
      const geometry = () => JSON.stringify([group,...group.querySelectorAll('svg,span')].map(
        node => node.getBoundingClientRect().toJSON()))
      const initial = geometry()
      const toggle = () => group.querySelector('[aria-pressed=false]').click()
      const position = () => +group.style.getPropertyValue('--position')
      const frame = () => new Promise(resolve=>requestAnimationFrame(resolve))
      toggle()
      for (let i=0; i<30 && position()<.2; i++) await frame()
      const p = position()
      if (p<=0 || p>=1 || geometry()!==initial) return false
      toggle()
      if (position()!==p) return false
      for (let i=0;i<90 && position()!==0;i++) {
        await frame()
        if (geometry()!==initial) return false
        if (![...group.querySelectorAll('span')].some(s=>+getComputedStyle(s).opacity>0)) return false
      }
      return position()===0 && document.querySelector('#operations').dataset.sheet==='collapsed'
    }""")
    set_motion(page, reduced=True)
    for width, height, short in [(320,568,True),(568,320,True),(1800,900,False)]:
        page.set_viewport_size(dict(width=width,height=height))
        variance = page.locator('.current [data-value=Contravariant]')
        variance.click()
        suffix = variance.locator('.suffix')
        assert suffix.is_visible() != short
        assert suffix.evaluate("s=>getComputedStyle(s).backgroundColor === 'rgba(0, 0, 0, 0)'")
        for selector in ["#projectionPicker", ".current .choice", ".tensors [data-dim='3']"]:
            group = page.locator(selector).first
            selected = group.locator("button[aria-pressed=true]")
            name = selected.get_attribute('aria-label')
            label = selected.locator(':scope > span').bounding_box()
            for fraction in [.03, .5, .97]:
                page.mouse.click(label["x"]+label["width"]*fraction,label["y"]+label["height"]/2)
                assert selected.get_attribute('aria-label') == name, (width,name,fraction)
        assert page.locator('#operations').get_attribute('data-sheet')=='collapsed' or width>1000
    print("Switch hit areas, responsive captions, cancellation and complementary wipes passed")


def check_drum(page):
    page.goto(page.url.split("#")[0] + "?drum")
    page.set_viewport_size({"width": 390, "height": 844})
    set_motion(page, reduced=False)
    page.locator("#vertices .chosen").wait_for()
    def settle():
        page.locator("#drawing:not(.moving)").wait_for(timeout=4500)
    def angle():
        return page.locator(".rotor").evaluate(
            "el => parseFloat(el.style.getPropertyValue('--angle'))")
    def tap_tip(kind):
        box = page.locator('.dial.peek > span' if kind=='peek' else '.current .dial > span').bounding_box()
        page.touchscreen.tap(box["x"]+box["width"]/2, box["y"]+box["height"]/2)
    def chart():
        return page.locator(".current .dial").get_attribute("data-system")
    def pose():
        return page.locator("#drawing").evaluate("e=>[e.dataset.pose,e.dataset.zoom,e.dataset.radius]")
    before = pose()
    assert page.locator(".rotor").count() == 1
    # A real tap should change only that bit, never the angle or sheet.
    for expected in ["Divise", "Apply"]:
        page.locator('.current [data-axis="1"][aria-pressed=false]').tap()
        settle()
        assert page.locator("#structureName").text_content() == expected
        assert angle() == 0 and chart() == "operational" and pose() == before
        assert page.locator("#operations").get_attribute("data-sheet") == "collapsed"
    tap_tip('peek')
    settle()
    assert angle() == -45 and chart() == "categorical", (angle(),chart())
    tap_tip('dial')
    settle()
    assert angle() == 0 and chart() == "operational"
    # Direct reversal on a value must not click it or select a different operation.
    b = page.locator('.current [data-axis="1"][aria-pressed=false]').bounding_box()
    x, y = b["x"]+b["width"]/2, b["y"]+b["height"]/2
    page.mouse.move(x, y)
    page.mouse.down()
    tensor = page.locator('.tensors').bounding_box()
    for offset in [-14,-28,-42,-58,-78,-42,-12,12,28,49,64,0]:
        expected = "categorical" if abs(offset) > 29 else "operational"
        page.mouse.move(x, y+offset, steps=4)
        page.evaluate("new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve)))")
        assert chart() == expected and abs(angle()+offset*.78)<4, (angle(),offset,chart())
        # Count projected heading strips inside the aperture, including
        # those on neighbouring planes. Neither turn direction may double them.
        headings = page.locator('#chartPicker').evaluate("""el => {
          const {top,bottom} = el.getBoundingClientRect()
          return [...el.querySelectorAll('[data-chart=categorical] .headings')].filter(h => {
            const r = h.getBoundingClientRect()
            return r.height > 0 && r.top < bottom && r.bottom > top && +getComputedStyle(h).opacity > 0
          }).length
        }""")
        assert headings <= 1 and page.locator('.tensors').bounding_box() == tensor, (offset,headings)
    page.mouse.up()
    settle()
    assert page.locator("#structureName").text_content() == "Apply" and pose() == before
    assert page.locator("#operations").get_attribute("data-sheet") == "collapsed"
    page.locator(".current .dial").press("ArrowDown")
    page.wait_for_function("parseFloat(document.querySelector('.rotor').style.getPropertyValue('--angle')) > 0")
    assert 0 < angle() < 45, angle()
    page.keyboard.press("ArrowUp")
    settle()
    assert angle() == 0
    page.mouse.move(x,y)
    page.mouse.wheel(0, 100)
    page.wait_for_function("document.querySelector('.current').dataset.chart === 'categorical'")
    settle()
    assert angle() == 45
    set_motion(page, reduced=True)
    def scroll(deltas):
        page.locator("#chartPicker").evaluate("""(el, values) => {
          for (const deltaY of values)
            el.dispatchEvent(new WheelEvent('wheel',{deltaY,cancelable:true,bubbles:true}))
        }""", deltas)
    # One large trackpad flick, followed immediately by a fresh impulse
    # and a deliberate reversal. Each contributes exactly one step.
    scroll([-6, -38, -136, -118, -98, -70, -42, -18, -4, -1])
    assert angle() == 0
    scroll([-12, -91, -65, -22, -5])
    assert angle() == -45
    scroll([3, 24, 109, 91, 62, 30, 3])
    assert angle() == 0 and pose() == before
    # WebKit may report correct DOM boxes but flatten composed 3D planes.
    # Confirm each of the eight active faces actually contributes pixels.
    clip = page.locator("#chartPicker").bounding_box()
    def capture():
        return Image.open(BytesIO(page.screenshot(clip=clip))).convert("RGB")

    for key, sign in [("ArrowDown",1), ("ArrowUp",-1)]:
        start = angle()
        for i in range(10):
            page.locator(".current .dial").press(key)
            assert angle() == start + (i+1)*45*sign
            if sign == 1 and i < 8:
                front = capture()
                hide = page.add_style_tag(content=".current .choice { visibility:hidden }")
                diff = ImageChops.difference(front, capture()).convert("L")
                hide.evaluate("s => s.remove()")
                assert sum(diff.histogram()[4:]) > 200, ("missing drum face", angle())
            assert pose() == before
    assert page.locator("#operations").get_attribute("data-sheet") == "collapsed"
    print("Drum previews, rotation, reversal, wheel, keyboard and repeated turns passed")


def check_coordinates(browser, url):
    """Visit all 16 states with single-bit moves, in both coordinate systems."""
    for width, height in [(320, 568), (568, 320), (390, 760), (844, 390), (1440, 900)]:
        for projection in ["cube", "nested"]:
            # Fresh documents keep the exhaustive, unpaced matrix below
            # WebKit's history write limit. No mocking of shared routes.
            page = browser.new_page(viewport=dict(width=width,height=height), reduced_motion="reduce")
            errors = []
            page.on("pageerror", lambda error: errors.append(str(error)))
            page.goto(url)
            page.locator("#vertices .chosen").wait_for()
            page.evaluate("document.fonts.ready")
            page.locator(f'[data-projection={projection}]').click()
            for chart in ["operational","categorical"]:
                if page.locator(".current .dial").get_attribute("data-system") != chart:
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
                      const drum = $('#chartPicker')
                      if (!level(dial,$('.current .choice')) || !level(tensor,$('.tensors .choice')) ||
                          !level(peek,$('.current .headings')) || $('.readout') ||
                          Math.abs(box(peek).height/box(drum).height - 1/3)>.08) return 'row alignment'
                      for (const part of ['svg','span']) {
                        const left = el => box(el.querySelector(part)).left
                        if ([dial,peek].some(el=>Math.abs(left(el)-left(tensor))>1)) return 'row '+part
                      }
                      if (peek.parentElement === dial.parentElement || all('.rotor .dial').length !== 8 ||
                          [dial,peek].some(el => (getComputedStyle(el.querySelector('.chartSuffix')).display !== 'none')
                            !== (box(drum).width >= 330))) return 'responsive chart names'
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
                        if (layout()!==before || $('#operations').dataset.sheet!=='collapsed') return 'shift or sheet '+name.dataset.point
                        if ($('#structureName').textContent!==name.textContent) return 'identity'
                        for (const b of all('#projectionPicker button,[data-axis]')) {
                          const caption = b.querySelector('span')
                          const active = b.getAttribute('aria-pressed')==='true'
                          if (!b.title || b.title !== b.getAttribute('aria-label') || !b.querySelector('svg')) return 'icon '+b.outerHTML
                          if (+getComputedStyle(caption).opacity !== Number(active)) return 'caption '+b.title
                          const hit = (x,y) => document.elementFromPoint(x,y)?.closest('button')
                          const label = box(caption), target = box(b), cy = target.y+target.height/2
                          const icon = box(b.querySelector('svg'))
                          if (hit(icon.x+icon.width/2,cy)!==b) return 'icon hit '+b.title
                          if (active && (label.left < target.left+3 || label.right>target.right-3 ||
                              [label.left+1,label.right-1,target.left+3,target.right-3].some(x=>hit(x,cy)!==b)))
                            return 'caption hit or padding '+b.title+' '+[label.left-target.left,target.right-label.right]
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
            assert not errors, errors
            page.close()
    print("All 16 operations in both charts, projections and themes at five sizes passed")


def run(engine, url):
    browser = engine.launch(executable_path=os.getenv(engine.name.upper()))
    print(engine.name, browser.version)
    page = browser.new_page(viewport={"width": 1440, "height": 960}, has_touch=True, reduced_motion="reduce")
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.goto(url)
    page.locator("#vertices .chosen").wait_for()
    page.evaluate("document.fonts.ready")
    check_wires(page, "cube", 12)
    check_poles(page)
    check_wires(page, "nested", 32)
    check_nested(page)
    check_transparent_layers(page)
    check_sheet(page)
    check_switches(page)
    check_drum(page)
    assert not errors, errors
    page.close()
    check_coordinates(browser, url)
    browser.close()


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    engines = ("firefox", "chromium", "webkit")
    parser.add_argument("engine", nargs="?", choices=engines)
    selected = parser.parse_args().engine
    with site() as url, sync_playwright() as pw:
        for name in ([selected] if selected else engines):
            run(getattr(pw, name), url)
