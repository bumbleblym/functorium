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
    image = Image.open(BytesIO(page.screenshot(scale="css"))).convert("RGB")
    pixels = image.load()

    # Read the violet excess on both sides, clear of the needle.
    # Median strips ignore individual stars. A solid disc gives a flat
    # profile or a single step instead of fading towards the row.
    def violet(at):
        column = round(x - (row - x) * at)
        return median(pixels[i, j][2] - pixels[i, j][1]
                      for i in range(column-1, column+2)
                      for j in range(round(y)+6, round(y)+15))

    for side in (-1, 1):
        glow = [violet(side * at) for at in (.55, .75, .98)]
        assert glow[0] > glow[1] > glow[2] and glow[0] - glow[2] >= 4, ("wheel glow", glow)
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
        assert edge < middle < inner and edge < inner * .3, ("wheel shaft", levels, edge, middle, inner)
