"""Check the painted wheel at rest in both journeys."""
from io import BytesIO
from statistics import median

from PIL import Image


def check_wheel_ink(page):
    x, y, row, top, bottom, shaft = page.evaluate("""()=>{
      const q=s=>document.querySelector(s)
      const sky=q('.wheelSky').getBoundingClientRect()
      const hull=q('.wheelVessel').getScreenCTM()
      const row=q('#destinations [aria-selected=true]').getBoundingClientRect()
      return [hull.e,hull.f,row.left,sky.top,sky.bottom,!!q('.mondrian')]
    }""")
    # Exercise both palettes at each size without disturbing the saved
    # preference or activating controls outside the wheel.
    toggle = "()=>document.documentElement.classList.toggle('light')"
    def capture():
        image = Image.open(BytesIO(page.screenshot(scale="css"))).convert("RGB")
        painted(image, x, y, row, top, bottom, shaft)

    capture()
    # Hide real artwork and repeat exactly the same screenshot check.
    for selector, reason in [(".wheelGlow", "wheel glow"), (".wheelRails", "wheel shaft")]:
        if not shaft and selector==".wheelRails":
            continue
        fault=page.add_style_tag(content=selector+" {display:none!important}")
        try:
            capture()
        except AssertionError as error:
            assert error.args[0][0]==reason, error
        else:
            raise AssertionError("Accepted missing "+reason)
        finally:
            fault.evaluate("e=>e.remove()")

    page.evaluate(toggle)
    try:
        capture()
    finally:
        page.evaluate(toggle)


def painted(image, x, y, row, top, bottom, shaft):
    pixels = image.load()

    # Read the violet excess on both sides, clear of the needle.
    # Median strips ignore individual stars. A solid disc gives a flat
    # profile or a single step instead of fading towards the row.
    def violet(at):
        column = round(x + at * (x if at < 0 else row - x))
        return median(pixels[i, j][2] - pixels[i, j][1]
                      for i in range(column-1, column+2)
                      for j in range(round(y)+6, round(y)+15))

    for side in (-1, 1):
        glow = [violet(side * at) for at in (.55, .75, .98)]
        assert glow[0] > glow[1] > glow[2] and glow[0] - glow[2] >= 4, ("wheel glow", glow)
        assert glow[0] >= 16, ("weak wheel glow", glow)
    assert violet(-.98) >= 4 and violet(.98) <= 3, "glow lost at edge or leaking onto row"
    # A stack of translucent discs can have the right total ink but
    # leave steps across the dark sky. Follow the outer fade by pixel.
    strip = [violet(-i/x) for i in range(round(.55*x), round(x)-1)]
    assert max(abs(a-b) for a,b in zip(strip, strip[1:])) <= 3, ("glow band", strip)
    if not shaft:
        return

    # Measure the rail's contrast with its immediate surroundings.
    def contrast(at):
        level = round(top + at * (bottom - top))

        def line(j):
            ink = [pixels[i, j][1] for i in range(round(x)-7, round(x)+8)]
            return max(ink) - min(ink)

        return median(line(j) for j in range(level-3, level+4))

    for levels in ((.02, .13, .25), (.98, .83, .68)):
        edge, middle, inner = map(contrast, levels)
        assert edge < middle < inner and inner >= 30 and edge < inner * .3, ("wheel shaft", levels, edge, middle, inner)
