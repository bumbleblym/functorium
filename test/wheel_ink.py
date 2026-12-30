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
    # Paint the actual vector at the original texture budget. Reject
    # stacked or gapped halves, missing paint and clipped edges.
    assert page.locator('.wheelGlow').evaluate("""async glow=>{
      const {width,height}=glow.viewBox.baseVal
      const halves=glow.querySelectorAll('svg')
      if(!(width>0 && height>0 && width*height<=256*256) ||
         glow.querySelectorAll('circle').length!==1 ||
         glow.querySelectorAll('radialGradient').length!==1 ||
         glow.querySelectorAll('use').length!==2 || halves.length!==2)return false
      const [left,right]=halves
      if(left.x.baseVal.value!==0 || left.width.baseVal.value!==right.x.baseVal.value ||
         Math.abs(right.x.baseVal.value+right.width.baseVal.value-width)>.001 ||
         ![...halves].every(h=>getComputedStyle(h).overflow==='hidden'))return false
      const drawing=glow.cloneNode(true)
      drawing.removeAttribute('style')
      drawing.setAttribute('width',width)
      drawing.setAttribute('height',height)
      const image=new Image()
      image.src='data:image/svg+xml,'+encodeURIComponent(new XMLSerializer().serializeToString(drawing))
      await image.decode()
      if(image.naturalWidth!==width || image.naturalHeight!==height)return false
      const canvas=document.createElement('canvas')
      canvas.width=width
      canvas.height=height
      const ctx=canvas.getContext('2d')
      ctx.drawImage(image,0,0)
      const clear=y=>ctx.getImageData(0,y,width,1).data.every((v,i)=>i%4!==3 || v<=1)
      return clear(0) && clear(height-1) && !clear(height/2)
    }"""), 'Expected one bounded halo fading out before both edges'
    # Exercise both palettes at each size without disturbing the saved
    # preference or activating controls outside the wheel.
    toggle = "()=>document.documentElement.classList.toggle('light')"
    def capture():
        image = Image.open(BytesIO(page.screenshot(scale="css"))).convert("RGB")
        geometry=(x,y,row,top,bottom,shaft)
        painted(image, *geometry)
        # Remove the violet channel, then the shaft. Each fault should
        # reach the corresponding ink check on the original screenshot.
        red,green,_=image.split()
        for missing,reason in [(Image.merge("RGB",(red,green,green)), "wheel glow"),
                               (image.copy(), "wheel shaft")]:
            if reason=="wheel shaft":
                if not shaft:
                    continue
                missing.paste((0,0,0),(round(x)-8,round(top),round(x)+9,round(bottom)))
            try:
                painted(missing, *geometry)
            except AssertionError as error:
                assert error.args[0][0]==reason, error
            else:
                raise AssertionError("Accepted missing "+reason)

    capture()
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
