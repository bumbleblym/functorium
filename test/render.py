"""Playwright regression checks against dist/. See ARCHITECTURE.md."""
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
            x, y = row["x"] + row["width"]/2, row["y"]+10
            page.mouse.move(x,y)
            page.mouse.down()
            page.mouse.move(x+direction*65,y+2,steps=4)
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
    page.emulate_media(reduced_motion="no-preference")
    # Wait for existing MediaQueryList listeners to receive the change.
    page.evaluate("new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))")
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
    check_wires(page, "nested", 32)
    check_nested(page)
    check_sheet(page)
    assert not errors, errors
    browser.close()


if __name__ == "__main__":
    with site() as url, sync_playwright() as pw:
        for engine in [pw.firefox, pw.chromium, pw.webkit]:
            run(engine, url)
