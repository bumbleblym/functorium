"""Real-clock mobile WebKit frame budgets on the packaged site."""
from contextlib import contextmanager, nullcontext
from io import BytesIO
from itertools import accumulate
from bisect import bisect_left
from math import ceil, isfinite
import os
from pathlib import Path
from statistics import mean
from tempfile import TemporaryDirectory

from PIL import Image, ImageChops

from browser import run_all
import display
from outliers import REFRESH_MS, Outliers, recurring, verify, controls as outlier_controls
from performance import HANDOFF_INTERVALS, LAUNCH_DEADLINE_MS, complete_launch, enforce, frame_work, one_screen
from timing import measurements, require
from webprocess import accounting, costs, measure, native_costs, page_thread
from render import site, sync_playwright


# Decode only after the last frame. Keep the observations in the order
# they arrived, including a clock tick shared by two callbacks.
PATH = """({zoom,initial,frames})=>{
  const origin=new DOMMatrixReadOnly(initial)
  const point=m=>[Math.hypot(m.a,m.b),m.e,m.f]
  const path=[point(origin)]
  let motion=null, firstChange=null, previous=0
  for(let i=0;i<frames.length;i++){
    const [elapsed,transform]=frames[i], m=new DOMMatrixReadOnly(transform)
    const p=point(m)
    if(elapsed!==previous)path.push(p)
    previous=elapsed
    if(zoom){
      if(Math.abs(p[0]-path[0][0])>.0001)firstChange??=i+1
      if(Math.hypot(m.e-origin.e,m.f-origin.f)>.5)motion??=elapsed
    }else if(Math.abs(m.a-origin.a)>.000001){
      firstChange??=i+1
      motion??=elapsed
    }
  }
  return {motion,firstChange,path}
}"""


# Measure callback arrivals, including time in the click handler, backing
# store allocation and the first refresh after the final DOM changes.
# Web Animations change the computed transforms without touching the
# inline style. Sample the actual camera for the whole launch.
TRACE = """async (selector,styleFor=el=>getComputedStyle(el))=>{
  const q=s=>document.querySelector(s), panel=q('.stations'), menu=q('#destinations')
  let tick
  const frame=()=>new Promise(resolve=>requestAnimationFrame(t=>{tick=t;resolve(performance.now())}))
  const turning=()=>menu.classList.contains('turning')
  const moving=()=>panel.classList.contains('moving')
  const subject=q(selector==='.begin'?'.launchScene':
    selector?.startsWith('#destinations')?'.wheelSky svg':'.wheelVessel')
  const button=selector && q(selector)
  const zoom=selector && subject.matches('.wheelVessel')
  const dock=selector==='.begin' && q('.findDock'), phases={}
  // Computed styles are live. Reuse the handle, reading the transform
  // at every refresh without forcing any additional geometry reads.
  let style
  const pose=()=>(style??=(zoom||dock?styleFor(subject):subject.style)).transform
  const departure=dock && styleFor(button)
  const arrival=dock && styleFor(q('.findingStream .landing .arrival'))
  const frames=[], camera=dock && pose()
  const start=await frame(), epoch=Date.now(), firstTick=tick
  // Opening writes the camera's current pose before playback. Returning
  // starts at the selected close-up. Neither needs a synchronous reflow.
  const from=zoom && subject.style.transform
  if(selector)button.click()
  const initial=selector==='.position'?subject.style.transform:from
  if(zoom && !initial)throw Error('Missing initial transform: '+selector)
  const handler=performance.now()-start
  if(selector && !moving() && !turning())throw Error('No motion for '+selector)
  let previous=start, advances=0
  do{
    const now=await frame()
    if(now!==previous)advances++
    previous=now
    if(now-start>4000)throw Error('Did not settle: '+selector)
    if(dock){
      if(phases.departed===undefined && departure.visibility==='hidden')phases.departed=now-start
      if(panel.classList.contains('flying'))phases.flights??=now-start
      if(phases.reading===undefined && +arrival.opacity>0)
        phases.reading=Math.max(0,advances-1)
      if(!dock.inert)phases.controls??=now-start
    }
    frames.push([now-start,pose(),tick])
  }while(selector?moving()||turning():advances<24)
  let end, callbacks=frames.length
  do{end=await frame();callbacks++}while(end===previous)
  // Project one raw trace after handoff. Two callbacks at the same
  // timestamp still reach PATH but only one earns a gap and a pose.
  const gaps=[], ticks=[firstTick], poses=new Set()
  let last=0
  for(const [elapsed,transform,stamp] of frames){
    if(elapsed===last)continue
    gaps.push(elapsed-last)
    ticks.push(stamp)
    poses.add(transform)
    last=elapsed
  }
  gaps.push(end-previous)
  ticks.push(tick)
  const result=zoom||dock?(""" + PATH + """)({zoom,initial:camera||initial,frames}):
    {motion:null,firstChange:null,path:null}
  return {start:epoch,gaps,handler,...result,phases,ticks,
          poses:poses.size,coincident:callbacks-gaps.length}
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


def wall(label, gaps, observations, *, display=True):
    """Check the submitted frames, or the ticks that drive a scripted roll."""
    action = label + " display" if display else label
    opening = label in ("open", "reopen")
    zoom = opening or label in ("confirm", "cancel")
    elapsed = 0
    for i, gap in enumerate(gaps):
        observations.frame(action, gaps, i, 80)
        if opening and i == 0:
            observations.frame(action, gaps, i, 55, "tap to first buffer")
        # Classify the first two and last two intervals on this clock.
        # A late page callback must not move a native frame out of cruise.
        cruising = zoom and 2 <= i < len(gaps)-2
        midpoint = elapsed + gap/2
        if cruising:
            observations.frame(action, gaps, i, 59, "moving gap")
        watch(observations, action, midpoint, gap, cruising=cruising)
        if zoom and i:
            observations.watch(action + ' consecutive gaps', elapsed, min(gaps[i-1], gap))
        if (cruising and gaps[i-1] < 30 <= gap) or gap >= (45 if cruising else 60):
            observations.warn(action, midpoint)
        elapsed += gap


def motion_samples(label, data, minimum, *, native=False):
    # The final refresh carries no pose. Check distinct motion at the
    # available resolution even if native delivery outpaces callbacks.
    available = len(data["gaps"]) - 1
    poses = data["poses"]
    assert type(poses) is int and max(2, min(minimum, available)) <= poses <= available, (label, "missing motion", data)
    if not native:
        require(poses >= minimum, (label, "too few measured poses", poses, minimum))


def budget(label, data, observations=None):
    observations = observations or Outliers(strict=True)
    callbacks = data["gaps"]
    assert callbacks and all(isfinite(g) and g > 0 for g in callbacks), (label, "bad callback trace")
    frame_work(label, data["cpu"], len(callbacks))

    # Head and tail cover the tap and handoff but neither is a buffer.
    delivered = data.get("display")
    assert delivered and len(delivered) >= 3, (label, "missing display trace")
    elapsed = sum(delivered)
    assert abs(elapsed - sum(callbacks)) < .001, (label, "partial display trace")
    wall(label, delivered, observations)
    # Preserve the complete native clock above. A buffer submitted
    # before the handler returned cannot establish the tap response.
    if label in ("open", "reopen") and delivered[0] < data.get("handler", 0):
        times = list(accumulate(delivered[:-1]))
        index = bisect_left(times, data["handler"])
        assert index < len(times), (label, "no post-handler submission")
        observations.once(label + " display", "tap to first post-handler buffer", times[index], 55, i=index)
    if label == "pick":
        # Scrolling the wheel to a preview runs in JavaScript.
        wall(label, callbacks, observations, display=False)
        motion_samples(label, data, 3)
        require(len(callbacks) >= 4, (label, "too few measured frames", len(callbacks)))
        enforce(label + " mean gap", [mean(callbacks)], 50)
        enforce(label + " elapsed", [elapsed], 600)
        return

    launch = label == "launch"
    motion_samples(label, data, 24 if launch else 8, native=True)
    assert data["motion"] is not None and data["motion"] > 0 and data["firstChange"], (label, "stationary craft", data)
    frames = ceil(elapsed/(2*REFRESH_MS)) if launch else 12
    require(len(delivered)-1 >= frames, (label, "too few submitted frames", len(delivered)-1, frames))
    if launch:
        complete_launch(elapsed, data["oneScreen"])
        # The page identifies the reveal. Check the delivery interval
        # spanning that observation and the following three intervals.
        reading = data["phases"]["reading"]
        assert 0 <= reading < len(callbacks)-1, ("missing reading crossing", data)
        at = sum(callbacks[:reading+1])
        index = bisect_left(list(accumulate(delivered)), at)
        assert index + HANDOFF_INTERVALS <= len(delivered), ("incomplete reading crossing", data)
        for i in range(index, index + HANDOFF_INTERVALS):
            observations.frame(label + " display", delivered, i, 75, "reading reveal")
    else:
        enforce(label + " display mean gap", [mean(delivered)], 35)
    enforce(label + " elapsed", [elapsed], LAUNCH_DEADLINE_MS if launch else 900)


def cadence(direction, traces):
    gaps = [gap for trace in traces for gap in trace["display"]]
    enforce(direction + " display p90", gaps, 50)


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


def run_visits(launch, check, *, report=print):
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
        # Keep cold shader compilation in the interval, but isolate the
        # resulting cache writes from the shared runner filesystem.
        with (TemporaryDirectory(dir="/dev/shm") as mesa, TemporaryDirectory(dir="/dev/shm") as xdg,
              launch(env={**os.environ, "MESA_SHADER_CACHE_DIR": mesa, "XDG_CACHE_HOME": xdg,
                          # Six tiles cover the phone instead of twelve,
                          # without changing the backing store or scale.
                          "WEBKIT_LAYERS_TILE_SIZE": "768x768",
                          "GALLIVM_PERF": "", "LP_NUM_THREADS": "4", "WEBKIT_SKIA_CPU_PAINTING_THREADS": "4",
                          "WEBKIT_SKIA_GPU_PAINTING_THREADS": "2"}) as browser):
            yield browser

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
                    current = obs.confirmations
                    for first, second in ((previous, current), (current, previous)):
                        for action, times in recurring(first, second).items():
                            if times:
                                repeated.setdefault(action, []).extend(times)
                    for action in obs.measured:
                        previous.setdefault(action, []).extend(obs.confirmations.get(action, []))
                    return obs

                verify(stage + " " + mode, sample, report=report)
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


# A complete one-screen launch at a nominal 60 Hz, with the reading
# entering about two thirds of the way through.
LAUNCH_FRAMES = 77


def isolation_control():
    # A fast warm pass must never rescue an isolated cold hitch.
    caches, visits = set(), []

    def fresh_caches(env, used):
        assert env["GALLIVM_PERF"] == "", "shader compilation was disabled or simplified"
        for key in ("MESA_SHADER_CACHE_DIR", "XDG_CACHE_HOME"):
            directory = Path(env[key])
            assert directory.parent == Path("/dev/shm"), "cold cache using runner disk"
            assert directory not in used and not any(directory.iterdir())
            used.add(directory)

    def launch(*, env):
        fresh_caches(env, caches)
        for used in (caches.copy(), set()):
            # Reject both a reused empty directory and a previously
            # unseen directory that already contains a shader.
            if not used:
                (Path(env["MESA_SHADER_CACHE_DIR"]) / "compiled").touch()
            try:
                fresh_caches(env, used)
            except AssertionError:
                pass
            else:
                raise AssertionError("accepted reused or prefilled shader caches")
        return nullcontext(len(caches)//2)

    def check(process, stage, mode):
        visits.append((process, stage, mode))

        def sample(name, selector):
            gaps = [17] * (LAUNCH_FRAMES if name == "launch" else 29)
            if stage == "cold" and name == ("launch" if mode == "mondrian" else "open"):
                # Exceed the maximum but stay within the mean, elapsed
                # time, frame and pose counts and p90 budgets.
                gaps[len(gaps)//2 if name == "launch" else 0] = 201
            return dict(display=gaps, gaps=gaps, cpu=[2]*len(gaps), oneScreen=LAUNCH_FRAMES*REFRESH_MS, phases=dict(reading=50), poses=len(gaps)-1, firstChange=1, motion=34)

        if stage != "keyframes":
            obs = Outliers()
            check_trip(sample, stage == "cold", obs)
            return obs

    try:
        run_visits(launch, check)
    except* AssertionError as failures:
        assert len(failures.exceptions) == 2
        for failure, label in zip(failures.exceptions, ("launch", "open")):
            assert failure.subgroup(lambda e: str(e).startswith(label + " display worst gap"))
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

    # The first and third native starts from the hosted regression agree.
    # The clean intervening visit cannot erase the first observation.
    starts = iter([46.0, 24.2, 48.2])
    def delayed_start():
        obs = Outliers()
        wall("launch", [next(starts)] + [17]*(LAUNCH_FRAMES-1), obs)
        return obs
    try:
        verify("cold launch", delayed_start, report=lambda *a, **kw: None)
    except AssertionError as failure:
        assert "recurring wall stall" in str(failure) and not list(starts), failure
    else:
        raise AssertionError("accepted repeated late first buffers")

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
                budget(action, dict(display=gaps, gaps=gaps, poses=len(gaps)-1, cpu=[0]*len(gaps),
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
    # Keep the handler fast and delay only the first submission of one
    # opening. All general motion budgets still pass, even for that tap.
    def sample(name, selector):
        gaps = [17] * (LAUNCH_FRAMES if name == "launch" else 29)
        if name == delayed:
            gaps[0] = 56
        return dict(display=gaps, gaps=gaps, cpu=[2]*len(gaps), oneScreen=LAUNCH_FRAMES*REFRESH_MS, phases=dict(reading=50), handler=1, poses=len(gaps)-1, firstChange=1, motion=gaps[0]+17)

    try:
        check_trip(sample, cold)
    except* AssertionError as failures:
        failure, = failures.exceptions
        assert str(failure).startswith(delayed + " display tap to first buffer"), failure
    else:
        raise AssertionError(("accepted late first buffer", cold, delayed))


def processors(cpuinfo):
    # The same hosted image can use different CPU generations. Never use
    # the model to choose limits or decide which samples to keep.
    return sorted({v.strip() for line in cpuinfo.splitlines()
                   for k, _, v in [line.partition(':')] if k.strip() == 'model name' and v.strip()})


def controls():
    assert processors("processor : 1\nmodel name : A\nmodel name : B\nmodel name : A") == ["A", "B"]
    assert processors("model : 23") == []
    display.controls()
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
    # One slow frame in an otherwise healthy trace. The same elapsed
    # gap can also come from queuing the thread or waiting for the GPU.
    # 12+8 process ticks and four stolen ticks, independently of the
    # page thread, even for a command name with a closing parenthesis.
    assert accounting("23 (web ) page) S " + "0 "*10 + "12 8 2 3",
                      "cpu 10 20 30 40 50 60 70 4 16 17", 250) == (80,16)
    assert list(costs([(0,0,0),(10,4,2),(70,64,2),(90,64,6)],5,[5,60,10])) == [
        (2,1),(60,0),(0,2)]
    # The slow buffer starts between callbacks. Charging it the first
    # callback's CPU would hide the work after that callback returned.
    example = dict(start=0, gaps=[10, 30], display=[5, 35])
    assert native_costs(example, [(0,0,0),(10,4,2),(40,10,4)], [(0,0,0),(40,80,0)]) == [
        ((2,1),(10,0)), ((8,3),(70,0))]
    def record(gaps, *, callbacks=None):
        callbacks = gaps if callbacks is None else callbacks
        return dict(gaps=callbacks, display=gaps, cpu=[2]*len(callbacks), poses=len(callbacks)-1,
                    motion=callbacks[0], firstChange=1, oneScreen=1280,
                    phases=dict(reading=len(callbacks)*2//3))

    # Callback-only misses must not even schedule a confirmation. Replay
    # the warm Mondrian reports with continuous native submissions.
    fast = record([17]*29)
    for gap in (34, 47, 35, 121):
        ticks = [20,24,gap,5]+[17]*25
        opening(record([sum(ticks)/30]*30, callbacks=ticks))
    sparse = record([17]*29, callbacks=[493/6]*6)
    opening(dict(sparse, motion=164, firstChange=3))
    reject(budget, "open", dict(sparse, poses=1))
    reject(budget, "open", dict(fast, poses=len(fast['gaps'])))
    reject(budget, "open", dict(fast, display=None))
    # A previous animation submitted a buffer during the click. Neither
    # that buffer nor the tail can prove the wheel answered the tap.
    stale = record([4, 53] + [17]*26)
    budget("open", dict(stale, handler=2))
    reject(budget, "open", dict(stale, handler=9))
    reject(budget, "open", dict(fast, display=[17]*28))
    reject(budget, "open", dict(fast, cpu=[2]*28))
    reject(budget, "open", dict(fast, display=[17]*27+[0,34]))
    reject(budget, "open", record([17]*10))
    reject(budget, "open", record([37]*14))
    reject(budget, "confirm", record([18]*51))
    reject(cadence, "opening", [fast, record([60]*6+[17]*23)])

    # Delays only on the delivery clock, including the two consecutive
    # opening intervals that exposed the original Bifrost hitch.
    def delivered(*first):
        gaps = [*first]+[17]*(29-len(first))
        return record(gaps, callbacks=[sum(gaps)/29]*29)
    opening(delivered(93), fast, fast)
    reject(opening, delivered(93), fast, delivered(93))
    reject(opening, delivered(120))
    reject(opening, delivered(32.1,32.5), delivered(32.6,30.1))
    reject(opening, delivered(25,27,45), delivered(27,28,44))
    for i in (0,8,27):
        pair = delivered(*([17]*i),30,30)
        opening(pair,fast,fast)
        reject(opening,pair,fast,pair)
    for action in ("open","confirm","reopen","cancel"):
        reject(budget, action, dict(fast, motion=None))
        reject(budget, action, dict(fast, firstChange=None))
        reject(budget, action, delivered(17,17,60))
        for gap in (30,45,59):
            obs = Outliers()
            budget(action, delivered(17,17,gap), obs)
            assert obs.warnings[action+" display"] == [34+gap/2]
    # JavaScript drives the roll, so either clock can expose a stall.
    reject(budget, "pick", record([17]*29, callbacks=[121]+[372/28]*28))
    reject(budget, "pick", record([51]*8))
    reject(budget, "pick", record([17]*36))
    reject(budget, "pick", record([17]*3))

    for action in ("launch", "open", "pick", "confirm", "reopen", "cancel"):
        n = LAUNCH_FRAMES if action=="launch" else 29
        for i in (0,n//2,n-1):
            ok = record([17]*n)
            budget(action, ok)
            slow = ok["display"].copy()
            slow[i] = 81
            reject(budget, action, record(slow, callbacks=[sum(slow)/n]*n))
            for stall in (30,60):
                cpu = ok["cpu"].copy()
                cpu[i] = stall
                reject(budget, action, dict(ok, cpu=cpu))

    # 36 callbacks can sample 67 submitted frames. Holding the time
    # fixed, too few deliveries, a late handoff and lost poses fail.
    launch = record([1332/68]*68, callbacks=[37]*36)
    budget("launch", launch)
    reject(budget, "launch", dict(launch, display=[1332/40]*40))
    # A slow penultimate callback at handoff still fails even when
    # the compositor continues supplying buffers throughout the gap.
    tail = record([1301/70]*70, callbacks=[25]*47+[18,54,54])
    budget("launch", tail)
    reject(budget, "launch", dict(tail, cpu=[2]*48+[30.5,2]))
    reject(budget, "launch", dict(launch, motion=None))
    reject(budget, "launch", dict(launch, oneScreen=1500))
    reject(budget, "launch", record([17]*122))
    budget("launch", dict(record([17]*65), oneScreen=1100))
    for i in range(50,54):
        ticks = [17]*LAUNCH_FRAMES
        ticks[i] = 77
        data = record(ticks, callbacks=[17]*76+[77])
        data["phases"]["reading"] = 50
        reject(budget, "launch", data)
    for gap in (132,141):
        reject(budget, "launch", record([17]*76+[gap]), Outliers())

    def launch_replay(first, second):
        visits = iter([(first,70), (second,71)])
        def sample():
            gap,i = next(visits)
            delivered = [17]*LAUNCH_FRAMES
            delivered[i] = gap
            obs = Outliers()
            budget("launch", record(delivered), obs)
            return obs
        verify("launch", sample, report=lambda *a, **kw: None)
    reject(launch_replay, 74, 54)
    reject(launch_replay, 54, 74)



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
    # Translation alone cannot establish a zoom. Scale can start on a
    # later callback with the very same timestamp, without earning a pose.
    def decode(changed):
        return page.evaluate(PATH, dict(zoom=True,initial="scale(1)",frames=[
            [17,"translateX(2px)"],[17,changed],[36,"translateX(3px)"]]))
    moved = decode("scale(2)")
    assert (moved["motion"],moved["firstChange"],len(moved["path"])) == (17,2,3), moved
    assert decode("translateX(2px)")["firstChange"] is None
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
    # The clock retained a severe delay. Only a JavaScript-driven
    # action charges a callback interval as a frame.
    try:
        wall("pick", result["gaps"], Outliers(strict=True), display=False)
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
      const seen=new Set()
      function lookup(el){
        if(seen.has(el))throw Error('Repeated style lookup during sampling')
        seen.add(el)
        return getComputedStyle(el)
      }
      const trace=await (""" + TRACE + """)(selector,lookup)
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


def visit(page, url, mode, stage, repeat, scale, screen):
    cold = stage == "cold"
    if repeat:
        stage = ("replay " if scale == 3 else "density check ") + stage
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.goto(url + "#frontier=" + mode)
    page.locator(".begin").wait_for()
    page.evaluate("document.fonts.ready")
    assert page.evaluate("devicePixelRatio") == scale, scale
    print(f"WebKit {stage} {mode} {page.viewport_size} DPR {scale}", flush=True)

    expected = one_screen(page)
    thread = page_thread()

    def sample(name, selector):
        label = f"{stage} {mode} {name}"
        trace = measure(thread, lambda: page.evaluate(TRACE, selector),
                        delivery=None if name == "idle" else lambda row: screen.report(label, row))
        if name != "idle":
            buffers = trace["display"]
            peak = buffers.index(max(buffers))
            for i in dict.fromkeys([0, peak]):
                (cpu, wait), (work, steal) = trace["nativeCosts"][i]
                print(f"{label} WPE interval {i} {buffers[i]:.1f}ms, page CPU {cpu:.1f}ms, "
                      f"runnable wait {wait:.1f}ms, whole web process ~{work:.0f} CPU ms, "
                      f"machine steal ~{steal:.0f} CPU ms", flush=True)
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
              f"slowest callback {peak}: CPU {cpu[peak]:.1f}ms, runnable wait {wait[peak]:.1f}ms, "
              f"whole web process ~{trace['work'][peak]:.0f} CPU ms, "
              f"machine steal ~{trace['steal'][peak]:.0f} CPU ms", flush=True)
        print(f"{stage} {mode} {name} callbacks={len(gaps)} poses={trace['poses']} "
              f"coincident={trace['coincident']} handler={trace['handler']}ms first={gaps[0]}ms {motion}mean={mean(gaps):.1f}ms "
              f"p90={p90}ms peak={max(gaps)}ms gaps={gaps} epochMs={trace['start']}", flush=True)
        if name not in ("idle", "pick"):
            print(f"{stage} {mode} {name} callback wall/rAF ms scale@(x,y) CPU/wait/process ms",
                  " | ".join(motion_report(trace)), flush=True)
        return trace

    observations = Outliers()
    check_trip(sample, cold, observations)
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
    slow = measure(thread, lambda: page.evaluate(TRACE, ".position"))
    assert slow["gaps"][0] >= 225 and slow["handler"] >= 225, slow
    try:
        frame_work("open", slow["cpu"], len(slow["gaps"]))
    except AssertionError as error:
        if "stalled thread" not in str(error):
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


if __name__ == "__main__":
    controls()
    print("WebKit host", processors(Path("/proc/cpuinfo").read_text()) or os.uname().machine,
          len(os.sched_getaffinity(0)), "available CPUs", flush=True)
    with site() as url, sync_playwright() as pw:
        profile = pw.devices["iPhone 13"]

        screen = display.Display(pw.webkit)

        def check(browser, stage, mode, repeat=False, scale=3):
            if stage == "keyframes":
                keyframes(browser, profile, url, mode)
                return
            page = browser.new_page(**dict(profile, device_scale_factor=scale), reduced_motion="no-preference")
            try:
                return visit(page, url, mode, stage, repeat, scale, screen)
            finally:
                page.close()

        with measurements():
            run_visits(screen.launch, check)
    print("Mobile WebKit budgets complete", flush=True)
