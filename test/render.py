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
    lines = page.locator("#geometry line").evaluate_all(
        "ls => ls.filter(l => +l.style.opacity > 0).map(l => l.id)"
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
        hide = page.add_style_tag(content=f'#skeleton use[href="#{line}"] {{ display:none }}')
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
        page.locator(f"[data-system={chart}]").click()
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


def run(engine, url):
    browser = engine.launch(executable_path=os.getenv(engine.name.upper()))
    print(engine.name, browser.version)
    page = browser.new_page(viewport={"width": 1440, "height": 960}, reduced_motion="reduce")
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.goto(url)
    page.locator("#vertices .chosen").wait_for()
    page.evaluate("document.fonts.ready")
    check_wires(page, "cube", 12)
    check_wires(page, "nested", 32)
    check_nested(page)
    assert not errors, errors
    browser.close()


if __name__ == "__main__":
    with site() as url, sync_playwright() as pw:
        for engine in [pw.firefox, pw.chromium, pw.webkit]:
            run(engine, url)
