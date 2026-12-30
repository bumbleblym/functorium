"""Real-clock mobile WebKit frame budgets on the packaged site."""
from contextlib import contextmanager, nullcontext
from io import BytesIO
from itertools import accumulate
from math import ceil
import os
from pathlib import Path
from statistics import mean
from tempfile import TemporaryDirectory
from time import monotonic

from PIL import Image, ImageChops

from browser import run_all
import comparison
import display
import reference
from outliers import REFRESH_MS, Outliers, recurring, verify, controls as outlier_controls
from performance import HANDOFF_INTERVALS, LAUNCH_DEADLINE_MS, complete_launch, enforce, frame_work, one_screen
from timing import measurements, require
from webprocess import accounting, costs, measure, page_thread
from render import site, sync_playwright


# Measure callback arrivals, including time in the click handler, backing
# store allocation and the first refresh after the final DOM changes.
# Web Animations change the computed transforms without touching the
# inline style. Sample the actual camera for the whole launch.
TRACE = """async selector=>{
  const q=s=>document.querySelector(s), panel=q('.stations'), menu=q('#destinations')
  let tick
  const frame=()=>new Promise(resolve=>requestAnimationFrame(t=>{tick=t;resolve(performance.now())}))
  const gaps=[], poses=[], turning=()=>menu.classList.contains('turning')
  const moving=()=>panel.classList.contains('moving')
  const subject=q(selector==='.begin'?'.launchScene':
    selector?.startsWith('#destinations')?'.wheelSky svg':'.wheelVessel')
  const button=selector && q(selector)
  const zoom=selector && subject.matches('.wheelVessel')
  const dock=selector==='.begin' && q('.findDock'), phases={}
  const pose=()=>zoom||dock?getComputedStyle(subject).transform:subject.style.transform
  const landing=dock && q('.findingStream .landing')
  const camera=dock && new DOMMatrixReadOnly(pose())
  const start=await frame(), epoch=Date.now(), ticks=[tick]
  // Opening writes the camera's current pose before playback. Returning
  // starts at the selected close-up. Neither needs a synchronous reflow.
  const from=zoom && subject.style.transform
  if(selector)button.click()
  const initial=selector==='.position'?subject.style.transform:from
  if(zoom && !initial)throw Error('Missing initial transform: '+selector)
  const origin=zoom && new DOMMatrixReadOnly(initial)
  let motion=null, firstChange=null
  const handler=performance.now()-start
  if(selector && !moving() && !turning())throw Error('No motion for '+selector)
  let previous=start, callbacks=0
  do{
    const now=await frame()
    callbacks++
    // Two callbacks can share a timestamp on WebKit's millisecond clock.
    // A second one earns neither a frame nor a pose. Keep the raw
    // callback index for the two-callback zoom deadline.
    const advanced=now!==previous
    if(advanced)gaps.push(now-previous)
    previous=now
    if(now-start>4000)throw Error('Did not settle: '+selector)
    if(dock){
      if(getComputedStyle(button).visibility==='hidden')phases.departed??=now-start
      if(panel.classList.contains('flying'))phases.flights??=now-start
      if(phases.reading===undefined && +getComputedStyle(landing.querySelector('.arrival')).opacity>0)
        phases.reading=Math.max(0,gaps.length-1)
      if(!dock.inert)phases.controls??=now-start
    }
    const transform=pose()
    if(advanced){
      ticks.push(tick)
      poses.push(transform)
    }
    if(dock && motion===null && Math.abs(new DOMMatrixReadOnly(transform).a-camera.a)>.000001){
      firstChange=callbacks
      motion=now-start
    }
    if(zoom && motion===null){
      const at=new DOMMatrixReadOnly(transform)
      if(Math.abs(Math.hypot(at.a,at.b)-Math.hypot(origin.a,origin.b))>.0001)
        firstChange??=callbacks
      if(Math.hypot(at.e-origin.e,at.f-origin.f)>.5)motion=now-start
    }
  }while(selector?moving()||turning():gaps.length<24)
  let end
  do{end=await frame();callbacks++}while(end===previous)
  gaps.push(end-previous)
  ticks.push(tick)
  // Decode the existing reads after the final callback, without any
  // additional style flushes. The last refresh has no sampled transform.
  const point=m=>[Math.hypot(m.a,m.b),m.e,m.f]
  const path=zoom||dock?[point(origin||camera),...poses.map(t=>point(new DOMMatrixReadOnly(t)))]:null
  return {start:epoch,gaps,handler,motion,firstChange,phases,ticks,path,
          poses:new Set(poses).size,coincident:callbacks-gaps.length}
}"""


# Withhold the application's animation callbacks. The probe alone still
# receives native refreshes. During the first part of departure the hull
# remains centred over its pad, and the first reading travels towards it.
INDEPENDENT = """async ()=>{
  const q=s=>document.querySelector(s), native=window.requestAnimationFrame
  const frame=()=>new Promise(resolve=>native.call(window,resolve))
  const pose=()=>({
    hull:q('.cab,.ship').getScreenCTM().e,
    planet:q('.planet').getScreenCTM().e,
    camera:new DOMMatrixReadOnly(getComputedStyle(q('.launchScene')).transform).a,
    landing:q('.landing').getBoundingClientRect().bottom,
    sky:q('.starlight').getBoundingClientRect().top
  })
  await frame()
  const poses=[pose()], reveal=[]
  window.requestAnimationFrame=()=>0
  try{
    q('.begin').click()
    const start=await frame()
    let now=start
    while(now-start<550){
      now=await frame()
      poses.push(pose())
    }
    while(q('.stations').classList.contains('moving')){
      if((await frame())-start>3000)throw Error('Launch requires application callbacks')
      const ink=+getComputedStyle(q('.arrival')).opacity
      if(ink>0 && ink<1)reveal.push({...pose(),ink})
    }
  }finally{
    window.requestAnimationFrame=native
  }
  return {poses,reveal}
}"""


def independent(poses):
    # Count joint motion on distinct frames. A moving backdrop cannot
    # conceal a ship, planet or reading stuck at the initial pose.
    for p in poses:
        assert abs(p["hull"] - p["planet"]) < 1, ("separated from pad", p)
    moving = sum(all(y[k] > x[k] for k in ("camera", "landing", "sky")) and
                 all(y[k] < x[k] for k in ("hull", "planet"))
                 for x, y in zip(poses, poses[1:]))
    assert moving >= 4, ("launch waits for application frame callbacks", moving, poses)


def reading(reveal):
    assert len(reveal) >= 4, ('missing reading transition', reveal)
    for a,b in zip(reveal,reveal[1:]):
        assert b["ink"] > a["ink"] and b["landing"] > a["landing"], ('stalled text', a, b)
        assert b["planet"] < a["planet"] and b["hull"] < a["hull"], ('stalled pan', a, b)


# Reverse through the reading reveal without delivering scroll events.
# A native reading can move at twice the rate of a JS camera. Check
# consecutive frames, including the surface as it returns into view.
RETURN = """async ()=>{
  const q=s=>document.querySelector(s), root=q('#frontier')
  const frame=()=>new Promise(requestAnimationFrame)
  const base=root.scrollHeight-root.clientHeight, h=q('.stations').clientHeight
  root.scrollTop=base-h
  await frame()
  const block=e=>e.stopImmediatePropagation()
  root.addEventListener('scroll',block,true)
  const poses=[]
  try{
    for(let i=18;i>=0;i--){
      root.scrollTop=base-h*i/20
      await frame()
      poses.push({
        x:q('.ship,.cab').getScreenCTM().e,
        ground:q('.planet').getScreenCTM().e,
        sky:q('.starlight').getBoundingClientRect().top,
        reading:q('.landing').getBoundingClientRect().bottom,
        ink:+getComputedStyle(q('.arrival')).opacity
      })
    }
  }finally{root.removeEventListener('scroll',block,true)}
  return poses
}"""


def returning(poses):
    assert len(poses)==19 and poses[0]['ink']>.7 and poses[-1]['ink']==0, poses
    for a,b in zip(poses,poses[1:]):
        assert a['x']<b['x'] and a['ground']<b['ground'], ('stalled camera',a,b)
        assert a['sky']>b['sky'] and a['reading']>b['reading'], ('stalled reading',a,b)
        if a['ink']>0:
            assert 0<a['ink']-b['ink']<.29, ('reading jump',a,b)


# Probe a cancellable touch separately, after the timed trip. No pressed
# style, screenshot or additional activation can prime a cold opening.
PRESS = """async ()=>{
  const picker=document.querySelector('.position')
  const {x,y,width,height}=picker.getBoundingClientRect()
  const fire=type=>picker.dispatchEvent(new PointerEvent(type,{
    pointerType:'touch',pointerId:1,isPrimary:true,button:0,bubbles:true,
    clientX:x+width/2,clientY:y+height/2
  }))
  const opacity=()=>+getComputedStyle(picker,'::after').opacity
  const frame=()=>new Promise(r=>requestAnimationFrame(()=>r(performance.now())))
  const before=opacity()
  const start=await frame()
  fire('pointerdown')
  const down=opacity(), response=performance.now()-start
  const callback=(await frame())-start
  const held=opacity()
  fire('pointercancel')
  return {response,callback,opacity:[before,down,held,opacity()],open:picker.getAttribute('aria-expanded')}
}"""


# A gap approaching three refreshes at phone density is visible
# even when a smaller backing store makes it disappear.
def watch(observations, action, midpoint, gap, *, cruising=False):
    observations.watch(action, midpoint, gap, trigger=45,
                       confirm=30 if cruising else 45)


def feedback(data, observations=None):
    assert data["opacity"] == [0, 1, 1, 0] and data["open"] == "false", data
    # WebKit can report zero milliseconds for a synchronous style change.
    observations = observations or Outliers(strict=True)
    assert data["response"] <= data["callback"] and data["callback"] > 0, data
    observations.once("press", "response", data["response"], 16, i=0)
    observations.once("press", "callback", data["callback"], 50, i=0)
    watch(observations, "press", data["callback"]/2, data["callback"])


def continuous(start, end, commits):
    # A lone buffer can be a queued frame from before the callback.
    # Require two inside it and bound every piece including the ends.
    inside = [t for t in commits if start < t < end]
    return len(inside) >= 2 and all(b-a < 30 for a, b in zip([start, *inside], [*inside, end]))


def bracketed(start, end, commits):
    # Include the complete intervals containing each edge. A partial
    # trace, or a slow frame straddling the callback, proves nothing.
    return (continuous(start, end, commits) and commits[0] <= start and commits[-1] >= end
            and all(b-a < 30 for a, b in zip(commits, commits[1:]) if a < end and b > start))


def wall(label, gaps, observations, *, commits=(), callbacks=None, path=None):
    assert gaps, (label, "no frames")
    submitted = callbacks is not None
    action = label + " display" if submitted else label
    opening = label in ("open", "reopen")
    zoom = opening or label in ("confirm", "cancel")
    elapsed = 0
    for i, gap in enumerate(gaps):
        observations.frame(action, gaps, i, 80)
        if opening and i == 0:
            observations.frame(action, gaps, i, 55, "tap to first buffer" if submitted else "tap to first callback")
        # The middle of the zoom should only need transform and opacity.
        # A buffered frame can arrive a fraction of a millisecond
        # after the click. Use the same two callback boundaries on
        # both clocks, regardless of the number of queued buffers.
        midpoint = elapsed + gap/2
        cruising = zoom and (sum(callbacks[:2]) <= midpoint < sum(callbacks[:-2])
                             if submitted else 2 <= i < len(gaps)-2)
        if cruising:
            observations.frame(action, gaps, i, 59, "moving gap")
        # Native movement can continue across a missed page callback.
        # Keep the callback budgets as well as the independent display
        # checks. A pair of late callbacks alone cannot identify a train
        # of slow paints. JS-driven scrolling still needs every tick.
        # Only attribute a long callback to a visual stall if it
        # wasn't spanned by multiple on-time native submissions.
        # Keep every page peak, warning, CPU and cadence check intact.
        # The camera runs on a native timeline too. Keep both ends
        # and the handoff on the callback clock. A stationary camera
        # or even one slow overlapping buffer invalidates attribution.
        flying = (label == "launch" and path is not None and 2 <= i < len(gaps)-2
                  and 45 <= gap < 60 and path[i] != path[i+1]
                  and bracketed(elapsed, elapsed + gap, commits))
        if not (flying or (cruising and continuous(elapsed, elapsed + gap, commits))):
            watch(observations, action, midpoint, gap, cruising=cruising)
        else:
            observations.watch(action, midpoint, gap, trigger=4*REFRESH_MS, confirm=30)
        # A shorter cruise callback can corroborate a cruise stall.
        # It cannot identify a repeat at the tap or handoff when the
        # camera advanced and the compositor kept delivering on time.
        # Keep the independent display and cross-density checks intact.
        if not submitted and cruising:
            observations.interior.add((action, midpoint))
            if (30 <= gap < 45 and path is not None and path[i] != path[i+1]
                    and bracketed(elapsed, elapsed + gap, commits)):
                observations.interior_only.add((action, midpoint))
        # Track every adjacent pair in a slow zoom, including the tap
        # and handoff. Match the time between them on independent visits.
        # A single slow callback is not itself a train.
        if zoom and i and not commits:
            observations.watch(action + ' consecutive gaps', elapsed, min(gaps[i-1], gap))
        onset = cruising and gaps[i-1] < 30 <= gap
        if flying or onset or gap >= (45 if cruising else 60):
            observations.warn(action, midpoint)
            if onset and gap < 45 and bracketed(elapsed, elapsed + gap, commits):
                observations.delivered.add((action, midpoint))
        elapsed += gap


def motion_samples(label, data, minimum):
    # TRACE appends a final refresh without sampling another pose. A slow
    # clock can leave too few samples, but repeated or missing motion still
    # fails at the available resolution, even on a diagnostic run.
    available = len(data["gaps"]) - 1
    poses = data["poses"]
    assert type(poses) is int and max(2, min(minimum, available)) <= poses <= available, (label, "missing motion", data)
    require(poses >= minimum, (label, "too few measured poses", poses, minimum))


def budget(label, data, observations=None):
    # WPE callbacks at 3x include software compositing. Bound each tap
    # separately, so a warm reopen cannot rescue an unresponsive first tap.
    gaps = data["gaps"]
    elapsed = sum(gaps)
    # Require the complete one-screen flight and at least one sample
    # per two refreshes. A fixed count changes the rate with duration.
    if label == "launch":
        frames, poses, deadline = ceil(elapsed/(2*REFRESH_MS)), 24, LAUNCH_DEADLINE_MS
    else:
        frames, poses, deadline = (4, 3, 600) if label == "pick" else (12, 8, 900)
    # A blocked click can also leave too little of the shared timeline
    # for the minimum pose count. Report its original cause first.
    observations = observations or Outliers(strict=True)
    # The recording ends at the last callback, not an extra submission.
    commits = list(accumulate(data.get("display", ())))[:-1]
    wall(label, gaps, observations, commits=commits, path=data.get("path"))
    if "display" in data:
        delivered = data["display"]
        assert abs(sum(delivered) - elapsed) < .001, (label, "partial display trace")
        wall(label, delivered, observations, callbacks=gaps)
        if label == "launch":
            require(len(commits) >= frames, (label, "too few submitted frames", len(commits), frames))
    if label == "launch":
        complete_launch(elapsed, data["oneScreen"])
    motion_samples(label, data, poses)
    if len(gaps) < frames:
        require(label == "launch" and "display" in data and isinstance(observations, comparison.Visit)
                and observations.rate(gaps), (label, "too few measured frames", len(gaps), frames))
    if label in ("launch", "open", "reopen", "confirm", "cancel"):
        assert data["motion"] is not None, (label, "stationary craft", data)
        enforce(label + " first movement", [data["motion"]], 100 if label == "launch" else 130)
        assert data["firstChange"] in (1, 2), (label, "late zoom", data)
    # The Linux WPE loop includes software raster and presentation
    # waits. Charge a single expensive frame even on a fast trip.
    frame_work(label, data["cpu"], len(gaps))
    if label == "launch":
        # The callback noticing the reveal can precede the commit
        # and the first draw of the new layer by separate refreshes.
        index = data["phases"]["reading"]
        assert 0 < index and index + HANDOFF_INTERVALS <= len(gaps), ("missing reading crossing", data)
        for i in range(index, index + HANDOFF_INTERVALS):
            observations.frame(label, gaps, i, 75, "reading reveal")
    if label != "launch":
        enforce(label + " mean gap", [mean(gaps)], 50 if label == "pick" else 35)
    enforce(label + " elapsed", [elapsed], deadline)
    return observations.warnings.get(label, [])


def cadence(direction, traces):
    # Sample both visits for each direction. A cold backing-store allocation
    # counts, as does the final paint on dismissing the menu.
    gaps = [gap for trace in traces for gap in trace["gaps"]]
    enforce(direction + " callback p90", gaps, 50)


def trip(sample, cold):
    sample("idle", None)
    actions = {
        "launch": sample("launch", ".begin"),
        "open": sample("open", ".position"),
        "pick": sample("pick", '#destinations [data-stop="2"]'),
        "confirm": sample("confirm", ".wheelConfirm"),
    }
    if not cold:
        actions["reopen"] = sample("reopen", ".position")
        actions["cancel"] = sample("cancel", ".wheelCancel")

    return actions


def check_trip(sample, cold, observations=None):
    actions = trip(sample, cold)
    # Never pool across processes or journeys. Only a warm visit has
    # a second opening and return to include in the direction percentiles.
    directions = {} if cold else dict(
        ascent=[actions["launch"]],
        opening=[actions["open"], actions["reopen"]],
        closing=[actions["confirm"], actions["cancel"]])

    def check(name):
        if name in actions:
            budget(name, actions[name], observations)
        else:
            cadence(name, directions[name])

    run_all([*actions, *directions], check)


def run_visits(launch, check, *, report=print, compare=None):
    journeys = ("mondrian", "bifrost")
    cold = [[("cold", mode)] for mode in journeys]
    warm = [(stage, mode) for stage in ("keyframes", "warm") for mode in journeys]

    @contextmanager
    def fresh():
        # A new context alone doesn't isolate GPU resources or disk shaders.
        # Fix software raster concurrency across the Linux runners.
        # The default depends on affinity, even on the same machine.
        # Keep Mesa's normal LLVM optimisation passes in cold and warm
        # visits, even if the invoking shell selected the quick JIT.
        with (TemporaryDirectory() as mesa, TemporaryDirectory() as xdg,
              launch(env={**os.environ, "MESA_SHADER_CACHE_DIR": mesa, "XDG_CACHE_HOME": xdg,
                          # Six tiles cover the phone instead of twelve,
                          # without changing the backing store or scale.
                          "WEBKIT_LAYERS_TILE_SIZE": "768x768",
                          "GALLIVM_PERF": "", "LP_NUM_THREADS": "4", "WEBKIT_SKIA_CPU_PAINTING_THREADS": "4",
                          "WEBKIT_SKIA_GPU_PAINTING_THREADS": "2"}) as browser):
            yield browser

    candidates = []

    def process(visits):
        with fresh() as browser:
            def measure_visit(pair):
                stage, mode = pair
                if stage == "keyframes":
                    check(browser, stage, mode)
                    return
                previous, repeated = {}, {}

                def sample():
                    if not previous:
                        obs = check(browser, stage, mode)
                    else:
                        # Never reuse a cold process, context or disk cache.
                        with (fresh() if stage == "cold" else nullcontext(browser)) as other:
                            obs = check(other, stage, mode, repeat=True)
                    # The independent raster probe can agree with either
                    # visit. Keep both original midpoints, with no averaging
                    # or transitive widening of the matching window.
                    if compare is not None:
                        candidates.append(obs)
                    current = obs.confirmations
                    for first, second in ((previous, current), (current, previous)):
                        for action, times in recurring(first, second).items():
                            if times:
                                repeated.setdefault(action, []).extend(times)
                    for action in obs.measured:
                        previous.setdefault(action, []).extend(obs.confirmations.get(action, []))
                    return obs

                verify(stage + " " + mode, sample, report=report,
                       defer=comparison.defer if compare is not None else None)
                # Smaller isolated cruise gaps can also recur on a
                # smaller surface. Only this additional check needs 1×.
                # No comparison can overrule a phone-density failure.
                if repeated:
                    with (fresh() if stage == "cold" else nullcontext(browser)) as other:
                        probe = check(other, stage, mode, repeat=True, scale=1)
                    assert probe.measured == previous.keys(), (stage, mode, probe.measured)
                    common = recurring(repeated, probe.confirmations)
                    report(stage, mode, '3x repeats', repeated, 'also at 1x', common, flush=True)
                    require(not any(common.values()), (stage, mode, 'cross-density stall', common))

            run_all(visits, measure_visit)

    run_all([*cold, warm], process)
    # Complete all absolute checks, including the independent 1× check,
    # before preparing a reference. Never retry the candidate.
    pending = [v for v in candidates if v.pending()]
    if pending:
        compare(fresh, pending)


# A complete one-screen launch at a nominal 60 Hz, with the reading
# entering about two thirds of the way through.
LAUNCH_FRAMES = 77


def isolation_control():
    # A fast warm pass must never rescue an isolated cold hitch.
    caches, visits = set(), []

    def launch(*, env):
        assert env["WEBKIT_LAYERS_TILE_SIZE"] == "768x768"
        assert env["GALLIVM_PERF"] == ""
        assert env["LP_NUM_THREADS"] == env["WEBKIT_SKIA_CPU_PAINTING_THREADS"] == "4"
        assert env["WEBKIT_SKIA_GPU_PAINTING_THREADS"] == "2"
        for key in ("MESA_SHADER_CACHE_DIR", "XDG_CACHE_HOME"):
            directory = Path(env[key])
            assert directory not in caches and not any(directory.iterdir())
            caches.add(directory)
        return nullcontext(len(caches)//2)

    def check(process, stage, mode):
        visits.append((process, stage, mode))

        def sample(name, selector):
            gaps = [17] * (LAUNCH_FRAMES if name == "launch" else 29)
            if stage == "cold" and name == ("launch" if mode == "mondrian" else "open"):
                # Exceed the maximum but stay within the mean, elapsed
                # time, frame and pose counts and p90 budgets.
                gaps[len(gaps)//2 if name == "launch" else 0] = 201
            return dict(gaps=gaps, cpu=[2]*len(gaps), oneScreen=LAUNCH_FRAMES*REFRESH_MS, phases=dict(reading=50), poses=len(gaps)-1, firstChange=1, motion=34)

        if stage != "keyframes":
            obs = Outliers()
            check_trip(sample, stage == "cold", obs)
            return obs

    try:
        run_visits(launch, check)
    except* AssertionError as failures:
        assert len(failures.exceptions) == 2
        for failure, label in zip(failures.exceptions, ("launch", "open")):
            assert failure.subgroup(lambda e: str(e).startswith(label + " worst gap"))
    else:
        raise AssertionError("cold WebKit hitch hidden by warm visits")
    assert visits == [(1, "cold", "mondrian"), (2, "cold", "bifrost"),
                      (3, "keyframes", "mondrian"), (3, "keyframes", "bifrost"),
                      (3, "warm", "mondrian"), (3, "warm", "bifrost")], visits

    caches.clear()
    visits.clear()

    def missed(process, stage, mode, repeat=False):
        visits.append((process, stage, mode))
        if stage != "keyframes":
            obs = Outliers()
            obs.frame("open", [17 if repeat else 56], 0, 55)
            return obs

    run_visits(launch, missed, report=lambda *a, **kw: None)
    # Reproduce a cold miss without reusing caches, and a warm miss
    # without restarting the process that painted the keyframes.
    assert visits == [
        *((i, "cold", "mondrian") for i in (1, 2, 3)),
        *((i, "cold", "bifrost") for i in (4, 5, 6)),
        (7, "keyframes", "mondrian"), (7, "keyframes", "bifrost"),
        *([(7, "warm", "mondrian")] * 3), *([(7, "warm", "bifrost")] * 3)], visits

    # Three refresh clocks. The second visit agrees independently
    # with both neighbours, even though the endpoints do not match.
    def drift(order, *, fails=True):
        clocks = iter(order)
        def shifted(process, stage, mode, repeat=False, scale=3):
            if stage == 'keyframes':
                return
            obs = Outliers()
            gaps = [17]*29
            if stage == 'cold' and mode == 'mondrian':
                i = next(clocks)
                if i is not None:
                    gaps[i] = 34
            wall('open', gaps, obs)
            return obs
        try:
            run_visits(launch, shifted, report=lambda *a, **kw: None)
        except* AssertionError as errors:
            assert fails and errors.subgroup(lambda e: 'cross-density stall' in str(e)), errors
        else:
            assert not fails, ('lost a matching visit', order)
        assert not list(clocks)
    drift([4, 6, None, 8])
    drift([6, 4, None, 8])
    drift([4, 6, None, 10], fails=False)

    # Recurring pauses count at phone density even with an idle
    # page thread and a flawless low-resolution comparison.
    def contrast(action, at, stall, low=17):
        caches.clear()
        visits.clear()

        def sample(process, stage, mode, repeat=False, scale=3):
            visits.append((process, stage, mode, scale))
            if stage == 'keyframes':
                return
            obs = Outliers()
            gap = (low if scale == 1 else stall) if stage == 'cold' and mode == 'mondrian' else 17
            if action == 'press':
                feedback(dict(opacity=[0,1,1,0], response=0, callback=gap, open='false'), obs)
            else:
                i = at + (2 if repeat and action == 'launch' else 0)
                gaps = [17]*(LAUNCH_FRAMES if action == 'launch' else 29)
                gaps[i] = gap
                budget(action, dict(gaps=gaps, poses=len(gaps)-1, cpu=[0]*len(gaps),
                                    oneScreen=LAUNCH_FRAMES*REFRESH_MS, phases=dict(reading=50), motion=34, firstChange=1), obs)
            return obs

        try:
            run_visits(launch, sample, report=lambda *a, **kw: None)
        except* AssertionError as errors:
            assert errors.subgroup(lambda e: 'recurring wall stall' in str(e)), errors
        else:
            raise AssertionError(('excused a recurring 3× stall', action, stall))
        cold = [p for p,s,m,d in visits if s=='cold' and m=='mondrian']
        assert len(set(cold)) == len(cold) == 2, visits
        assert all(d==3 for p,s,m,d in visits), visits

    for name, at in [('launch', 0), ('launch', 50), ('open', 1), ('confirm', 28), ('press', 0)]:
        contrast(name, at, 45)
    contrast('open', 1, 59, 45)


def opening_control(cold, delayed):
    # Keep the handler fast and delay only the first callback of one
    # opening. All general motion budgets still pass, even for that tap.
    def sample(name, selector):
        gaps = [17] * (LAUNCH_FRAMES if name == "launch" else 29)
        if name == delayed:
            gaps[0] = 56
        return dict(gaps=gaps, cpu=[2]*len(gaps), oneScreen=LAUNCH_FRAMES*REFRESH_MS, phases=dict(reading=50), handler=1, poses=len(gaps)-1, firstChange=1, motion=gaps[0]+17)

    try:
        check_trip(sample, cold)
    except* AssertionError as failures:
        failure, = failures.exceptions
        assert str(failure).startswith(delayed + " tap to first callback"), failure
    else:
        raise AssertionError(("accepted late first callback", cold, delayed))


def processors(cpuinfo):
    # The same hosted image can use different CPU generations. Never use
    # the model to choose limits or decide which samples to keep.
    return sorted({v.strip() for line in cpuinfo.splitlines()
                   for k, _, v in [line.partition(':')] if k.strip() == 'model name' and v.strip()})


def controls():
    assert processors("processor : 1\nmodel name : A\nmodel name : B\nmodel name : A") == ["A", "B"]
    assert processors("model : 23") == []
    display.controls()
    comparison.controls()
    reference.controls()
    outlier_controls()
    isolation_control()
    opening_control(True, "open")
    opening_control(False, "open")
    opening_control(False, "reopen")

    def reject(check, *args):
        try:
            check(*args)
        except AssertionError:
            return
        raise AssertionError(("accepted timing regression", args))

    # Only a hosted probe/candidate push may consult a deployed ancestor.
    env = dict(GITHUB_EVENT_NAME="push", GITHUB_ACTIONS="true", GITHUB_SHA="abc", GITHUB_REF_NAME="probe/abc")
    assert eligible(env) and eligible(dict(env, GITHUB_REF_NAME="candidate/abc"))
    for change in (dict(GITHUB_EVENT_NAME="pull_request"), dict(GITHUB_ACTIONS="false"),
                   dict(GITHUB_REF_NAME="candidate/def"), dict(GITHUB_REF_NAME="main")):
        assert not eligible(dict(env, **change))

    # Reproduce a 36-callback, 67-submission flight. A faster main
    # rejects the candidate. Removing either clock or delaying the page
    # thread must still fail without consulting the reference.
    def flight(n=36, buffers=67, work=2):
        obs = comparison.Visit("cold", "bifrost")
        data = dict(gaps=[1332/n]*n, display=[1332/(buffers+1)]*(buffers+1),
                    poses=n-1, motion=37, firstChange=1, oneScreen=1280,
                    phases=dict(reading=20), cpu=[work]*n)
        budget("launch", data, obs)
        return obs
    missed = flight()
    assert missed.pending() and not flight(41).pending()
    reject(lambda: missed.compare(dict(launch=dict(gaps=[31]*43)), report=lambda *a, **kw: None))
    reject(flight, 33)
    reject(flight, 36, 39)
    reject(flight, 36, 67, 30)

    def recurring_control(display_gap=17):
        visits = []
        def sample():
            v = comparison.Visit("warm", "mondrian")
            v.data["open"] = dict(gaps=[17, 48, 17, 17])
            v.watch("open", 41, 48, trigger=45)
            v.watch("open display", 41, display_gap, trigger=45)
            visits.append(v)
            return v
        verify("control", sample, defer=comparison.defer, report=lambda *a, **kw: None)
        assert len(visits) == 3 and all(v.pending() for v in visits)
    recurring_control()
    reject(recurring_control, 45)

    # The same wall gaps may hide different motion. Distinguish a
    # stalled pose followed by a jump from a late callback after a jump.
    sample = dict(gaps=[23,31,43,1,17], ticks=[0,17,34,84,101,118],
                  path=[(x,0,0) for x in (1,2,3,3,4)],
                  cpu=[2]*5, wait=[1]*5, work=[80]*5)
    held = list(motion_trace(sample))
    assert [r[0] for r in held]==[0,1,2,3]
    assert held[2][1:4]==(43,50,(3,0,0)) and held[3][1:4]==(1,17,(4,0,0))
    sample["path"][3] = (4,0,0)
    jumped = list(motion_trace(sample))
    assert jumped[2]!=held[2] and jumped[3]==held[3]
    reject(list, motion_trace(dict(sample, ticks=sample["ticks"][:-1])))

    poses = [dict(hull=80-i, planet=80-i, camera=1+i/100, landing=30+i, sky=i) for i in range(12)]
    independent(poses)
    for key in poses[0]:
        reject(independent, [{**p, key: poses[0][key]} for p in poses])

    reveal = [dict(hull=80-i, planet=80-i, landing=30+i, ink=i/12) for i in range(1,12)]
    reading(reveal)
    for key in reveal[0]:
        held = [*reveal]
        held[2] = {**held[2], key:held[1][key]}
        reject(reading, held)

    descent = [dict(x=i,ground=i,sky=-i,reading=-i,ink=max(0,1-i/5)) for i in range(19)]
    returning(descent)
    for key in descent[0]:
        held = [*descent]
        held[2] = {**held[2], key:held[1][key]}
        reject(returning, held)

    def opening(*visits):
        stream = iter(visits)

        def sample():
            trace = next(stream)
            obs = Outliers()
            budget("open", trace, obs)
            return obs

        verify("WebKit control", sample, report=lambda *a, **kw: None)
        if list(stream):
            raise RuntimeError("Unchecked confirmation")

    fast = dict(gaps=[17]*29, cpu=[2]*29, poses=26, firstChange=1, motion=34)
    delayed = dict(fast, gaps=[93, *fast["gaps"][1:]])
    # The reported warm opening and its shorter second visit. A
    # recurrence at the tap or during cruise costs two lost refreshes
    # even though neither single interval crosses the peak limit.
    def train(*gaps):
        return dict(fast, gaps=[*gaps,*fast["gaps"][len(gaps):]])
    # A display stall with on-time callbacks is a real miss. Conversely
    # two 34 ms callbacks can straddle four on-time submissions.
    def delivered(*start):
        return dict(fast, display=[*start, *fast["gaps"][sum(start)//17:]])
    reject(opening, delivered(34,34), delivered(34,34))
    reject(opening, delivered(51), delivered(51))
    reject(opening, delivered(136))
    reject(opening, dict(fast, display=[17]*28))
    reject(opening, dict(train(51), display=[17]*31), dict(train(51), display=[17]*31))
    # Queued pre-click work does not move the start of cruise.
    # A gap starting after callback two must be detected either way.
    for delivered_at_tap in ([1,21,37], [22,37]):
        obs = Outliers()
        wall("open", [*delivered_at_tap,17,37,17,17], obs, callbacks=[22,37,17,37,17,17])
        assert obs.warnings == {"open display": [94.5]}, obs.warnings
    assert continuous(64, 109, [66, 88, 110])
    for commits in ([86], [64, 87], [82, 112], [65, 95], [65, 73]):
        assert not continuous(64, 109, commits)
    # Cover a slow callback with timely submissions. One new frame,
    # a 30 ms hole or a CPU overrun still fails.
    split = dict(train(17,17,51), display=[17]*31)
    opening(split, split, delivered())
    reject(opening, split, split, split)
    # Replay the cold 38 ms callback. Buffer commits at 49 and 68 ms
    # fall inside it, with 26 and 19 ms on the edges. All three visits
    # must independently show delivery, including the entire edge gaps.
    def coalesced(*initial):
        return dict(train(21,26,38,8), display=[*initial,23,*([17]*24)])
    uninterrupted = coalesced(2,21,26,19,19)
    opening(uninterrupted, uninterrupted, uninterrupted)
    for missing in (coalesced(2,21,23,21,20), coalesced(2,17,30,19,19),
                    coalesced(2,21,26,8,30)):
        for i in range(3):
            visits = [uninterrupted]*3
            visits[i] = missing
            reject(opening, *visits)
    for parts in ([26,25], [30,6,15]):
        stalled = dict(split, display=[17,17,*parts,*([17]*26)])
        reject(opening, stalled, stalled)
    reject(opening, dict(split, cpu=[0,0,30]+[0]*26))
    smooth = dict(train(34,34), display=[17]*31)
    opening(smooth)
    reject(opening, train(35,41,40), train(34,40,19))
    reject(opening, train(34,38,37), train(32,40,38))
    # Two cold zooms stalled on their third callback while freezing
    # the scene. A 44 ms repeat can confirm a 45 ms cruise hitch.
    reject(opening, train(25,27,45), train(27,28,44))
    # A 49 ms tap and a third callback at 51–91 ms have midpoints
    # within the matching window. Only the cruise has the 30 ms rule.
    # Native submissions at 53 and 73 ms bracket an advancing pose.
    def third(gap=40, edge=26, moving=True):
        data = train(24,27,gap)
        path = list(range(len(data['gaps'])))
        if not moving:
            path[3] = path[2]
        display = [edge,53-edge,20,20] + [17]*25
        display.append(sum(data['gaps'])-sum(display))
        return dict(data, display=display, path=path)
    tap = dict(train(49), display=[49]+[17]*28)
    opening(tap, third(), delivered())
    opening(third(), tap, delivered())
    reject(opening, tap, third(45))
    reject(opening, tap, third(edge=23))
    reject(opening, tap, third(moving=False))
    reject(opening, tap, third(), tap)
    reject(opening, dict(train(24,27,45), display=[25,25,29,22]+[17]*25+[12]), third())
    for i in (0, 8, 27):
        delayed_pair = train(*([17]*i), 30, 30)
        reject(opening, delayed_pair, fast, delayed_pair)
        opening(delayed_pair, fast, fast)
    opening(train(35,41,40), fast, fast)
    opening(delayed, fast, fast)
    reject(opening, delayed, fast, delayed)
    reject(opening, delayed, dict(fast, cpu=[30]+[2]*28))
    reject(opening, delayed, dict(fast, poses=1))
    reject(opening, dict(fast, gaps=[17]*10+[120]+[17]*18))

    still = Image.new("RGB", (16, 16))
    reject(moved, still, still.copy())
    press = dict(opacity=[0, 1, 1, 0], open="false", response=0, callback=17)
    feedback(press)
    reject(feedback, dict(press, opacity=[0, 0, 1, 0]))
    reject(feedback, dict(press, opacity=[0, 1, 1, 1]))
    reject(feedback, dict(press, opacity=[0, 1, 0, 0]))
    reject(feedback, dict(press, open="true"))
    reject(feedback, dict(press, response=17))
    reject(feedback, dict(press, callback=51))
    good = fast
    budget("open", good)
    for label in ("open", "reopen"):
        budget(label, dict(good, gaps=[55, *good["gaps"][1:]], motion=72))
    # A responsive handler and many frames do not prove prompt motion.
    for label in ("open", "reopen", "confirm", "cancel"):
        reject(budget, label, dict(good, firstChange=3))
        reject(budget, label, dict(good, motion=None))
        reject(budget, label, dict(good, motion=136))
    # One slow frame in an otherwise healthy trace. The same elapsed
    # gap can also come from queuing the thread or waiting for the GPU.
    # 12+8 process ticks and four stolen ticks, independently of the
    # page thread, even for a command name with a closing parenthesis.
    assert accounting("23 (web ) page) S " + "0 "*10 + "12 8 2 3",
                      "cpu 10 20 30 40 50 60 70 4 16 17", 250) == (80,16)
    assert list(costs([(0,0,0),(10,4,2),(70,64,2),(90,64,6)],5,[5,60,10])) == [
        (2,1),(60,0),(0,2)]
    for action in ("launch", "open", "pick", "confirm", "reopen", "cancel"):
        n=LAUNCH_FRAMES if action=="launch" else 29
        for i in (0,n//2,n-1):
            gaps=[17]*n
            fast=dict(good, gaps=gaps, poses=n-1, cpu=[3]*n, oneScreen=LAUNCH_FRAMES*REFRESH_MS, phases=dict(reading=50))
            budget(action, fast)
            delayed=gaps.copy()
            delayed[i]=81
            reject(budget, action, dict(fast, gaps=delayed))
            for stall in (30,60):
                cpu=fast["cpu"].copy()
                cpu[i]=stall
                reject(budget, action, dict(fast, cpu=cpu))
    # Give the page no CPU cost at all. A single missed refresh
    # mid-zoom must be detected, including on an otherwise fast trip.
    def recurrence(late, repeat):
        def samples():
            for warnings in (late, repeat(), repeat()):
                obs = Outliers()
                obs.warnings = warnings
                yield obs
        verify("control", samples().__next__, report=lambda *a, **kw: None)

    for action in ("open", "confirm", "reopen", "cancel"):
        for stall in (30, 45, 59):
            late = {action: budget(action, dict(good, cpu=[0]*29, gaps=[17]*14+[stall]+[17]*14))}
            assert late[action] == [14*17+stall/2]
            reject(recurrence, late, lambda:late)
            recurrence(late, lambda:{action:[late[action][0]+80]})
        reject(budget, action, dict(good, cpu=[0]*29, gaps=[17]*14+[60]+[17]*14))
    launch=dict(good, gaps=[17]*LAUNCH_FRAMES, cpu=[2]*LAUNCH_FRAMES, poses=LAUNCH_FRAMES-1, oneScreen=LAUNCH_FRAMES*REFRESH_MS, phases=dict(reading=50))
    budget("launch", launch)
    # A complete shortened launch at two refreshes per callback is
    # legitimate. A clipped trace with as many samples is not.
    def flight(n, gap):
        return dict(launch, gaps=[gap]*n, cpu=[2]*n, poses=n-1, phases=dict(reading=n*2//3))
    budget("launch", flight(46, 29))
    budget("launch", dict(flight(65, 17), oneScreen=1100))
    reject(budget, "launch", dict(flight(76, 17), oneScreen=1500))
    reject(budget, "launch", flight(48, 17))
    reject(budget, "launch", flight(39, 34))
    # A full-speed animation can still spend an extra 800 ms in transit.
    reject(budget, "launch", dict(launch, gaps=[17]*122, poses=121, cpu=[2]*122))
    # The silhouette fade can finish on the last presentation, after
    # every moving pose was delivered. Charge that wait even with a
    # fast handler and the ordinary isolated-peak policy enabled.
    for gap in (132, 141):
        gaps = [*launch["gaps"][:-1], gap]
        reject(budget, "launch", dict(launch, gaps=gaps), Outliers())
    # A cold launch with a 74 ms wait followed by a shorter one
    # in the same phase of a new visit. No main-thread time involved.
    def launch_replay(first, second):
        def sample(gap, i):
            obs = Outliers()
            gaps = launch["gaps"].copy()
            gaps[i] = gap
            budget("launch", dict(launch, gaps=gaps, cpu=[0]*len(gaps)), obs)
            return obs
        visits = iter([sample(first,70), sample(second,71), sample(17,70)])
        verify("launch", visits.__next__, report=lambda *a, **kw: None)
    reject(launch_replay, 74, 54)
    reject(launch_replay, 54, 74)

    # Two mid-flight callbacks span two timely submissions each, as
    # at 648–694 and 666–711 ms in the Bifrost flight. Require movement
    # and complete buffer intervals on both sides of the callback.
    def crossing(gap, parts, *, index=30, moving=True):
        n = len(launch['gaps'])
        gaps = [17]*n
        gaps[index] = gap
        path = list(range(n))
        if not moving:
            path[index+1] = path[index]
        return dict(launch, path=path, gaps=gaps,
                    display=[17]*(index-1)+parts+[17]*(n-index-2))
    def depart(*records):
        visits = iter(records)
        def sample():
            obs = Outliers()
            budget("launch", next(visits), obs)
            return obs
        verify("launch", sample, report=lambda *a, **kw: None)
    steady = dict(launch, display=launch["gaps"])
    clean = crossing(46, [20,15,29,16])
    depart(clean, crossing(45, [19,15,29,16]), steady)
    for delayed in (crossing(46, [20,15,29,16], moving=False),
                    crossing(46, [20,15,29,16], index=1),
                    crossing(46, [20,15,30,15]),
                    crossing(46, [16,19,29,16]),
                    crossing(60, [20,18,19,20,17])):
        reject(depart, delayed, delayed, steady)
    reject(depart, clean, clean, clean)
    reject(budget, "launch", dict(launch, display=[sum(launch['gaps'])/31]*31))
    for i in (50,51,52,53):
        gaps=launch["gaps"].copy()
        gaps[i]=77
        reject(budget, "launch", dict(launch, gaps=gaps))
    for late in (dict(motion=None),dict(motion=101),dict(firstChange=3)):
        reject(budget, "launch", dict(launch, **late))
    cadence("opening", [good, good])
    reject(budget, "open", dict(good, poses=1))
    reject(budget, "open", dict(good, poses=len(good["gaps"])))
    # A short trace with motion can still fail the hosted sampling floor.
    reject(budget, "open", dict(good, gaps=[17]*7, poses=6, cpu=[2]*7))
    reject(budget, "open", dict(good, gaps=[17]*10, poses=9, cpu=[2]*10))
    reject(budget, "launch", dict(good, oneScreen=LAUNCH_FRAMES*REFRESH_MS))
    reject(budget, "open", dict(good, gaps=[37]*13, cpu=[2]*13, poses=12))
    reject(budget, "close", dict(good, gaps=[18]*51, cpu=[2]*51))
    reject(budget, "cancel", dict(good, gaps=[17]*28+[121]))
    reject(budget, "cancel", dict(good, cpu=[1]*28))
    for i in (0, 14, 28):
        gaps = good["gaps"].copy()
        gaps[i] = 220
        reject(budget, "close", dict(good, gaps=gaps))
    reject(cadence, "opening", [good, dict(good, gaps=[60]*6+[17]*23)])


def moved(before, after):
    if ImageChops.difference(before, after).getbbox() is None:
        raise AssertionError("WebKit repeated the same painted pose")


def keyframes(browser, profile, url, mode):
    from render import wheel_clock

    # Only the warm run shares this driver cache.
    page = browser.new_page(**profile, reduced_motion="no-preference")
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    try:
        page.clock.install()
        page.goto(url + "#frontier=" + mode)
        page.locator(".begin").wait_for()
        page.evaluate("document.fonts.ready")
        page.clock.pause_at(page.evaluate("Date.now()/1000 + 2"))

        step = wheel_clock(page)

        def paint():
            return Image.open(BytesIO(page.screenshot(scale="css"))).convert("RGB")

        def poses(selector, deltas):
            page.locator(selector).evaluate("b=>b.click()")
            previous = None
            for elapsed in deltas:
                step(elapsed)
                image = paint()
                if previous is not None:
                    moved(previous, image)
                previous = image

        # Observe the pan, the reading reveal and the settled launch.
        poses(".begin", [720, 320, 400])
        poses(".position", [16, 195, 450])
        poses('#destinations [data-stop="2"]', [100, 180])
        poses(".wheelConfirm", [120, 400])
        assert page.locator('#destinations [aria-current=true]').get_attribute("data-stop") == "2"
        assert not errors, errors
        print("WebKit painted launch, wheel, selection and return", mode, flush=True)
    finally:
        page.close()


def clock_control(page):
    # Replay the warm reopening that exposed the duplicate timestamp.
    # Keep every positive gap, including the stall preceding a burst.
    replay = [33, 21, 18, 0, 16, 16, 16, 201, 0, *([16]*20)]
    result = page.evaluate("""async gaps=>{
      const request=window.requestAnimationFrame
      const now=performance.now
      let tick=0, timeline=0
      window.requestAnimationFrame=f=>{tick+=gaps.shift()??16;f(timeline+=17)}
      performance.now=()=>tick
      try{return await (""" + TRACE + """)(null)}
      finally{window.requestAnimationFrame=request;performance.now=now}
    }""", [0,*replay])
    assert result["coincident"]==2 and result["gaps"]==[g for g in replay if g][:25], result
    # Keep the browser clock separate from callback arrival. A skipped
    # zero interval joins two timeline steps, even beside a real stall.
    ticks = result["ticks"]
    assert len(ticks)==26 and ticks[4]-ticks[3]==34 and ticks[7]-ticks[6]==17, ticks
    try:
        budget("reopen", result)
    except AssertionError as error:
        assert "worst gap" in str(error), error
    else:
        raise AssertionError("accepted a stall between coincident callbacks")


def stall_control(page, thread, action, selector):
    # Stall exactly one real refresh at the first reading or mid-zoom.
    # Require the web clock itself to catch it, independently of the
    # wall-time maximum, pose count and any other failed check.
    inject = """async selector=>{
      const begin=performance.now()
      let fired=false
      function stall(){
        const ready=selector==='.begin'?+getComputedStyle(document.querySelector('.arrival')).opacity>0:
          performance.now()-begin>190
        if(!ready)return requestAnimationFrame(stall)
        const until=performance.now()+60
        while(performance.now()<until){}
        fired=true
      }
      requestAnimationFrame(stall)
      const trace=await (""" + TRACE + """)(selector)
      if(!fired)throw Error('Control missed the moving frame')
      return trace
    }"""
    slow = measure(thread, lambda: page.evaluate(inject, selector))
    assert max(slow["gaps"]) >= 60, slow
    try:
        frame_work(action, slow["cpu"], len(slow["gaps"]))
    except AssertionError as error:
        assert "stalled thread" in str(error), error
    else:
        raise AssertionError(("missed live 60 ms stall", action, slow))


def motion_trace(data):
    # A long gap can be followed by a compressed callback. Pair wall
    # arrival with the rAF timestamp and the actual computed transform.
    # Neither clock counts displayed frames. WPE's screencast would add
    # image capture and acknowledgement work to each measured frame.
    gaps, ticks, path = data["gaps"], data["ticks"], data["path"]
    assert len(ticks) == len(gaps) + 1 and len(path) == len(gaps), "Incomplete motion trace"
    # Show the tap, each slow interval and the next callback. Include
    # the page thread and whole process for the very same intervals.
    for i, gap in enumerate(gaps):
        if i >= 3 and max(gap, gaps[i-1]) < 30:
            continue
        pose = path[i+1] if i+1 < len(path) else None
        yield (i, gap, ticks[i+1]-ticks[i], pose, data["cpu"][i], data["wait"][i], data["work"][i])


def motion_report(data):
    for i, gap, step, pose, cpu, wait, work in motion_trace(data):
        point = "handoff" if pose is None else "{:.5f}@({:.2f},{:.2f})".format(*pose)
        yield f"{i} {gap:.1f}/{step:.1f} {point} {cpu:.1f}/{wait:.1f}/~{work:.0f}"


def visit(page, url, mode, stage, repeat, scale, screen, *, candidate=False, baseline=False):
    cold = stage == "cold"
    if baseline:
        stage = "published " + stage
    if repeat:
        stage = ("replay " if scale == 3 else "density check ") + stage
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.goto(url + "#frontier=" + mode)
    page.locator(".begin").wait_for()
    page.evaluate("document.fonts.ready")
    assert page.evaluate("devicePixelRatio") == scale, scale
    print(f"WebKit {stage} {mode} {page.viewport_size} DPR {scale}", flush=True)

    script = TRACE
    if baseline:
        # Earlier releases faded the whole landing. This read only
        # timestamps its entrance. The candidate must have .arrival.
        script = TRACE.replace("landing.querySelector('.arrival')", "landing.querySelector('.arrival') ?? landing")
    expected = one_screen(page)
    thread = page_thread()

    def sample(name, selector):
        trace = measure(thread, lambda: page.evaluate(script, selector))
        if name != "idle":
            trace["display"] = screen.report(f"{stage} {mode} {name}", trace)
        gaps = trace["gaps"]
        p90 = sorted(gaps)[ceil(.9*len(gaps))-1]
        motion = "" if trace["motion"] is None else f"motion={trace['motion']}ms zoomTick={trace['firstChange']} "
        if name == "launch":
            peak = gaps.index(max(gaps))
            trace["oneScreen"] = expected
            phases = trace["phases"].copy()
            if "reading" in phases:
                phases["reading"] = sum(gaps[:phases["reading"]+1])
            print(f"{stage} {mode} launch phases in ms {phases} "
                  f"peak interval {sum(gaps[:peak])} to {sum(gaps[:peak+1])}", flush=True)
        cpu, wait = trace["cpu"], trace["wait"]
        peak = gaps.index(max(gaps))
        print(f"{stage} {mode} {name} web thread CPU peak {max(cpu):.1f}ms at {cpu.index(max(cpu))}, "
              f"worst wall frame {peak}: CPU {cpu[peak]:.1f}ms, runnable wait {wait[peak]:.1f}ms, "
              f"whole web process ~{trace['work'][peak]:.0f} CPU ms, "
              f"machine steal ~{trace['steal'][peak]:.0f} CPU ms", flush=True)
        print(f"{stage} {mode} {name} frames={len(gaps)} poses={trace['poses']} "
              f"coincident={trace['coincident']} handler={trace['handler']}ms first={gaps[0]}ms {motion}mean={mean(gaps):.1f}ms "
              f"p90={p90}ms peak={max(gaps)}ms gaps={gaps} epochMs={trace['start']}", flush=True)
        if name not in ("idle", "pick"):
            print(f"{stage} {mode} {name} callback wall/rAF ms scale@(x,y) CPU/wait/process ms",
                  " | ".join(motion_report(trace)), flush=True)
        return trace

    if baseline:
        actions = trip(sample, cold)
        assert not errors, errors
        return actions

    observations = comparison.Visit("cold" if cold else "warm", mode) if candidate else Outliers()

    def measured(name, selector):
        trace = sample(name, selector)
        if candidate:
            observations.data[name] = trace
        return trace
    check_trip(measured, cold, observations)
    assert page.locator('#destinations [aria-current=true]').get_attribute("data-stop") == "2"
    assert page.locator(".position").get_attribute("aria-expanded") == "false"
    press = page.evaluate(PRESS)
    print(f"{stage} {mode} press {press}", flush=True)
    feedback(press, observations)
    if cold or repeat:
        assert not errors, errors
        return observations

    with measurements(enabled=False):
        live_controls(page, thread)
    assert not errors, errors
    return observations


def live_controls(page, thread):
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
    page.reload()
    page.locator(".begin").wait_for()
    page.evaluate("document.fonts.ready")
    flight = page.evaluate(INDEPENDENT)
    independent(flight['poses'])
    reading(flight['reveal'])
    returning(page.evaluate(RETURN))
    clock_control(page)
    stall_control(page, thread, "launch", ".begin")
    stall_control(page, thread, "open", ".position")


def against_main(fresh, pending, profile, screen):
    start = monotonic()
    revision = reference.build()
    root = Path(os.environ["RUNNER_TEMP"]) / "reference"
    assert (root / "revision.txt").read_text().strip() == revision
    with site(directory=root) as base:
        def match(browser, v):
            stage, mode = v.journey
            page = browser.new_page(**profile, reduced_motion="no-preference")
            try:
                actions = visit(page, base, mode, stage, False, 3, screen, baseline=True)
                for action in {name for name, _ in v.slow} | ({"launch"} if v.pace else set()):
                    comparison.reference(action, actions[action])
                v.compare(actions)
            finally:
                page.close()

        try:
            for v in pending:
                if v.journey[0] == "cold":
                    with fresh() as browser:
                        match(browser, v)
            warm = [v for v in pending if v.journey[0] == "warm"]
            if warm:
                with fresh() as browser:
                    for mode in ("mondrian", "bifrost"):
                        keyframes(browser, profile, base, mode)
                    for v in warm:
                        match(browser, v)
        finally:
            print(f"WebKit comparison with {revision} including setup {monotonic()-start:.1f}s", flush=True)


def eligible(env):
    return (env.get("GITHUB_ACTIONS") == "true" and env.get("GITHUB_EVENT_NAME") == "push"
            and env.get("GITHUB_REF_NAME") in {f"{branch}/{env['GITHUB_SHA']}" for branch in ("probe","candidate")})


if __name__ == "__main__":
    controls()
    print("WebKit host", processors(Path("/proc/cpuinfo").read_text()) or os.uname().machine,
          len(os.sched_getaffinity(0)), "available CPUs", flush=True)
    with site() as url, sync_playwright() as pw:
        profile = pw.devices["iPhone 13"]

        screen = display.Display(pw.webkit)

        enabled = eligible(os.environ)

        def check(browser, stage, mode, repeat=False, scale=3):
            if stage == "keyframes":
                keyframes(browser, profile, url, mode)
                return
            page = browser.new_page(**dict(profile, device_scale_factor=scale), reduced_motion="no-preference")
            try:
                return visit(page, url, mode, stage, repeat, scale, screen, candidate=enabled and scale == 3)
            finally:
                page.close()

        with measurements():
            def compare(fresh, pending):
                against_main(fresh, pending, profile, screen)
            run_visits(screen.launch, check, compare=compare if enabled else None)
    print("Mobile WebKit budgets complete", flush=True)
