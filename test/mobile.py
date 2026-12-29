"""Real-clock mobile WebKit frame budgets on the packaged site."""
from io import BytesIO
from math import ceil
import os
from statistics import mean
from tempfile import TemporaryDirectory

from PIL import Image, ImageChops

from browser import run_all
from performance import enforce
from render import site, sync_playwright


# Measure callback arrivals, including time in the click handler, backing
# store allocation and the first refresh after the final DOM changes.
# Reading the inline pose doesn't force layout or a computed style update.
TRACE = """async selector=>{
  const q=s=>document.querySelector(s), panel=q('.stations'), menu=q('#destinations')
  const frame=()=>new Promise(resolve=>requestAnimationFrame(()=>resolve(performance.now())))
  const gaps=[], poses=new Set(), turning=()=>menu.classList.contains('turning')
  const moving=()=>panel.classList.contains('moving')
  const subject=q(selector==='.begin'?'.planetCamera':
    selector?.startsWith('#destinations')?'.wheelSky svg':'.wheelVessel')
  const button=selector && q(selector)
  const start=await frame()
  if(selector)button.click()
  const handler=performance.now()-start
  if(selector && !moving() && !turning())throw Error('No motion for '+selector)
  let previous=start
  do{
    const now=await frame()
    gaps.push(now-previous)
    previous=now
    if(now-start>4000)throw Error('Did not settle: '+selector)
    poses.add(subject.style.transform)
  }while(selector?moving()||turning():gaps.length<24)
  gaps.push((await frame())-previous)
  return {gaps,handler,poses:poses.size}
}"""


def budget(label, data):
    # WPE callbacks at 3x include software compositing. Bound each tap
    # separately, so a warm reopen cannot rescue an unresponsive first tap.
    gaps = data["gaps"]
    frames, poses, deadline = {"launch": (48, 24, 3000), "pick": (4, 3, 600)}.get(label, (12, 8, 900))
    if len(gaps) < frames or data["poses"] < poses:
        raise AssertionError((label, "missing motion", data))
    enforce(label + " worst gap", gaps, 200, fraction=1)
    enforce(label + " mean gap", [mean(gaps)], 50 if label == "pick" else 35)
    enforce(label + " elapsed", [sum(gaps)], deadline)


def cadence(direction, traces):
    # Sample both visits for each direction. A cold backing-store allocation
    # counts, as does the final paint on dismissing the menu.
    gaps = [gap for trace in traces for gap in trace["gaps"]]
    enforce(direction + " callback p90", gaps, 50)


def controls():
    def reject(check, *args):
        try:
            check(*args)
        except AssertionError:
            return
        raise AssertionError(("accepted timing regression", args))

    still = Image.new("RGB", (16, 16))
    reject(moved, still, still.copy())
    good = dict(gaps=[17]*29, poses=26)
    budget("open", good)
    cadence("opening", [good, good])
    reject(budget, "open", dict(good, poses=1))
    reject(budget, "launch", good)
    reject(budget, "open", dict(good, gaps=[37]*13))
    reject(budget, "close", dict(good, gaps=[18]*51))
    for i in (0, 14, 28):
        gaps = good["gaps"].copy()
        gaps[i] = 220
        reject(budget, "close", dict(good, gaps=gaps))
    reject(cadence, "opening", [good, dict(good, gaps=[60]*6+[17]*23)])


def moved(before, after):
    if ImageChops.difference(before, after).getbbox() is None:
        raise AssertionError("WebKit repeated the same painted pose")


def keyframes(browser, profile, url, mode):
    # Start with an empty driver cache. Exercise real paints at known
    # poses, including the first reading, before timing a fresh document.
    # On Linux llvmpipe otherwise compiles shaders in the middle of a trip.
    page = browser.new_page(**profile, reduced_motion="no-preference")
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    try:
        page.clock.install()
        page.goto(url + "#frontier=" + mode)
        page.locator(".begin").wait_for()
        page.evaluate("document.fonts.ready")
        page.clock.pause_at(page.evaluate("Date.now()/1000 + 2"))

        def paint():
            return Image.open(BytesIO(page.screenshot(scale="css"))).convert("RGB")

        def poses(selector, deltas):
            page.locator(selector).evaluate("b=>b.click()")
            previous = None
            for elapsed in deltas:
                page.clock.fast_forward(elapsed)
                image = paint()
                if previous is not None:
                    moved(previous, image)
                previous = image

        poses(".begin", [1200, 520, 620])
        poses(".position", [16, 195, 450])
        poses('#destinations [data-stop="2"]', [100, 180])
        poses(".wheelConfirm", [120, 400])
        assert page.locator('#destinations [aria-current=true]').get_attribute("data-stop") == "2"
        assert not errors, errors
        print("WebKit painted launch, wheel, selection and return", mode, flush=True)
    finally:
        page.close()


def visit(page, url, mode):
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.goto(url + "#frontier=" + mode)
    page.locator(".begin").wait_for()
    page.evaluate("document.fonts.ready")
    scale = page.evaluate("devicePixelRatio")
    assert scale == 3, scale
    print(f"WebKit {mode} {page.viewport_size} DPR {scale}", flush=True)

    def sample(name, selector):
        trace = page.evaluate(TRACE, selector)
        gaps = trace["gaps"]
        p90 = sorted(gaps)[ceil(.9*len(gaps))-1]
        print(f"{mode} {name} frames={len(gaps)} poses={trace['poses']} "
              f"handler={trace['handler']}ms mean={mean(gaps):.1f}ms "
              f"p90={p90}ms peak={max(gaps)}ms gaps={gaps}", flush=True)
        return trace

    sample("idle", None)
    launch = sample("launch", ".begin")
    opening = sample("open", ".position")
    pick = sample("pick", '#destinations [data-stop="2"]')
    close = sample("confirm", ".wheelConfirm")
    reopen = sample("reopen", ".position")
    cancel = sample("cancel", ".wheelCancel")
    assert page.locator('#destinations [aria-current=true]').get_attribute("data-stop") == "2"
    assert page.locator(".position").get_attribute("aria-expanded") == "false"
    actions = dict(launch=launch, open=opening, pick=pick, confirm=close, reopen=reopen, cancel=cancel)
    directions = dict(ascent=[launch], opening=[opening, reopen], closing=[close, cancel])
    run_all([*actions, *directions], lambda name:
            budget(name, actions[name]) if name in actions else cadence(name, directions[name]))

    # Prove the real sampler includes a synchronous stall *before* the
    # first requestAnimationFrame. Keep this out of the measured visits.
    page.evaluate("""() => document.querySelector('.position').addEventListener('click', ()=>{
      const until=performance.now()+225
      while(performance.now()<until){}
    }, {capture:true, once:true})""")
    slow = page.evaluate(TRACE, ".position")
    assert slow["gaps"][0] >= 225 and slow["handler"] >= 225, slow
    try:
        budget("open", slow)
    except AssertionError as error:
        if "worst gap" not in str(error):
            raise
    else:
        raise AssertionError("accepted a blocked WebKit opening")
    assert not errors, errors


if __name__ == "__main__":
    controls()
    with (site() as url, sync_playwright() as pw, TemporaryDirectory() as cache,
          pw.webkit.launch(env={**os.environ, "MESA_SHADER_CACHE_DIR": cache}) as browser):
        profile = pw.devices["iPhone 13"]
        journeys = ["mondrian", "bifrost"]
        run_all(journeys, lambda mode: keyframes(browser, profile, url, mode))

        def check(mode):
            page = browser.new_page(**profile, reduced_motion="no-preference")
            try:
                visit(page, url, mode)
            finally:
                page.close()
        run_all(journeys, check)
    print("Mobile WebKit budgets passed", flush=True)
