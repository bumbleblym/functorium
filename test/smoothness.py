"""A paced 60 Hz compositor test, separate from the wall-clock budgets."""
from bisect import bisect_right
from math import isfinite
from time import monotonic, sleep

from browser import run_all
from timing import measurements, require


HZ = 60
PERIOD = 1000 / HZ
ACTIONS = ('launch', 'open', 'pick', 'confirm', 'reopen', 'cancel')


# One document clock for both the main thread and native effects. Sample
# the camera or the scale of the actual hull, not an elapsed-time variable.
# At the second landing the hull barely changes its vertical position.
TRIP = """async ()=>{
  const q=s=>document.querySelector(s)
  const frame=()=>new Promise(resolve=>requestAnimationFrame(resolve))
  const panel=q('.stations'), menu=q('#destinations'), picker=q('.position')
  const mark=name=>performance.mark('reference-'+name)
  const vessel=q('.wheelVessel'), camera=q('.vehicle'), landing=q('.landing')
  const scale=transform=>{
    const {a,b}=new DOMMatrixReadOnly(transform)
    return Math.hypot(a,b)
  }
  const send=type=>picker.dispatchEvent(new PointerEvent(type,{
    pointerType:'touch',pointerId:1,isPrimary:true,button:0,bubbles:true
  }))
  const poses={}
  await frame()
  for(const [name,sel] of [['launch','.begin'],['open','.position'],['pick','#destinations [data-stop="2"]'],
                           ['confirm','.wheelConfirm'],['reopen','.position'],['cancel','.wheelCancel']]){
    const button=q(sel)
    const opening=button===picker
    const snapshot=()=>name==='launch'?parseFloat(getComputedStyle(camera).translate):
      name==='pick'?menu.scrollTop:scale(getComputedStyle(vessel).transform)
    if(opening){
      mark(name+'-press')
      send('pointerdown')
      if(+getComputedStyle(picker,'::after').opacity!==1)throw Error('No press feedback')
      await frame()
      send('pointerup')
    }
    let start=opening?null:snapshot()
    mark(name+'-start')
    button.click()
    if(opening)start=scale(vessel.style.transform||getComputedStyle(vessel).transform)
    const series=poses[name]=[start]
    do{
      await frame()
      series.push(snapshot())
      if(name==='launch'){
        const preview=panel.classList.contains('moving')
        if((getComputedStyle(landing).pointerEvents==='none')!==preview)
          throw Error('Landing hit targets out of sync with the handoff')
      }
      if(series.length>240)throw Error('Did not settle '+name)
    }while(panel.classList.contains('moving')||menu.classList.contains('turning'))
    mark(name+'-end')
    await frame()
    await frame()
  }
  return poses
}"""


def finish_trace(page, session, done):
    session.send('Tracing.end')
    for _ in range(100):
        if done:
            break
        page.wait_for_timeout(50)
    assert done and not done[0].get('dataLossOccurred'), 'Incomplete frame trace'


def paced_ticks(count):
    # The document gets every exact vsync. Pace the external driver
    # from its last actual dispatch, including after a late capture.
    start = due = monotonic()
    for i in range(count):
        remaining = due - monotonic()
        if remaining > 0:
            sleep(remaining)
        sent = monotonic()
        yield start + i/HZ, sent
        due = sent + 1/HZ


def record(page):
    # A request waits for all compositor stages. Supply the same vsync to
    # rAF and native animations, even when the CDP client wakes late. Do
    # not count an acknowledgement or a JS callback as a displayed frame.
    session = page.context.new_cdp_session(page)
    tick = 'HeadlessExperimental.beginFrame'
    for _ in range(2):
        session.send(tick)
    events, done = [], []
    session.on('Tracing.dataCollected', lambda batch: events.extend(batch['value']))
    session.on('Tracing.tracingComplete', lambda event: done.append(event))
    session.send('Tracing.start', dict(categories='-*,blink.user_timing,devtools.timeline,'
                       'disabled-by-default-display.framedisplayed,disabled-by-default-devtools.timeline.frame'))
    page.evaluate('() => { window.trip = ('+TRIP+')() }')
    ticks, damage, images = [], [], []
    for at, dispatch in paced_ticks(5*HZ):
        ticks.append(dispatch*1e6)
        # Capture within this BeginFrame. A separate screenshot request
        # would advance Chrome and could miss a repeated presentation.
        result = session.send(tick, dict(frameTimeTicks=at*1000, interval=PERIOD,
                                         screenshot=dict(format='jpeg', quality=96)))
        damage.append(result['hasDamage'])
        images.append(result.get('screenshotData'))
    finish_trace(page, session, done)
    session.detach()
    poses = page.evaluate("""()=>Promise.race([trip,new Promise((_,reject)=>
      setTimeout(()=>reject(Error('Unfinished trip')),1000))])""")
    assert tuple(poses) == ACTIONS
    return events, ticks, damage, images, poses


def work(spans):
    # DevTools durations are inclusive. An input callback can contain
    # dispatch, JS and forced layout, and one Paint can contain another.
    assert spans, "Missing rendering work"
    total = end = 0
    for a,b in sorted(spans):
        total += max(0,b-max(a,end))
        end = max(end,b)
    return total/1000


def presentations(events, damage, label="control"):
    # A screenshot can create a swap with no new app content. Conversely
    # a presentation can be timestamped after the next CDP command. Match
    # Chromium's own layer tree and sequence across all rendering stages.
    def key(event):
        return event['args']['layerTreeId'], event['args']['frameSeqId']
    requested = sorted(key(e) for e in events if e['name']=='BeginFrame')
    draws = {key(e) for e in events if e['name']=='DrawFrame'}
    swaps = sorted(e['ts'] for e in events if e['name']=='Display::FrameDisplayed')
    presented = set()
    incomplete = set()
    for event in events:
        if event['name']=='PipelineReporter' and event['ph']=='b':
            r = event['args']['frame_reporter']
            if r['state']=='STATE_PRESENTED_ALL' and r['has_missing_content']:
                incomplete.add((r['layer_tree_host_id'],r['frame_sequence']))
            if r['state']=='STATE_PRESENTED_ALL' and not r['has_missing_content']:
                presented.add((r['layer_tree_host_id'],r['frame_sequence']))
    assert len(set(requested))==len(requested)==len(damage)==len(swaps), 'Incomplete display trace'
    assert len({layer for layer,_ in requested})==1, 'Ambiguous compositor source'
    if incomplete-presented:
        print(label, "missing tiles at ticks", [i for i,k in enumerate(requested) if k in incomplete-presented], flush=True)
    shown = {i:swaps[i] for i,k in enumerate(requested) if damage[i] and k in draws and k in presented}
    if label != "control" and shown:
        first, last = min(shown), max(shown)
        for i, k in enumerate(requested):
            if first < i < last and i not in shown:
                print(label, "incomplete tick", i, "damage/draw/presented", damage[i],
                      k in draws, k in presented, flush=True)
    return shown


def frames(events, ticks, damage):
    # Use real dispatch times for the renderer tasks, which are synchronous
    # with the BeginFrame command even when display feedback is delayed.
    marks, main = {}, {}
    for event in events:
        name = event['name']
        i = bisect_right(ticks, event['ts'])-1
        if name.startswith('reference-'):
            marks[name.removeprefix('reference-')] = i
        if name=='BeginMainThreadFrame':
            main[i] = event['tid']
    # Account for all measured main-thread tasks. Gaps between events
    # are unattributed and remain in the independent wall intervals.
    spans = {i:[] for i in main}
    for event in events:
        i = bisect_right(ticks, event['ts'])-1
        if event['tid']==main.get(i) and event.get('tdur',0)>0:
            start = event['tts']
            spans[i].append((start,start+event['tdur']))
    costs = {i:work(v) for i,v in spans.items() if v}
    lag = [(t-ticks[0])/1000-i*PERIOD for i,t in enumerate(ticks)]
    print(f'Peak driver delay {max(lag):.1f} ms at tick {lag.index(max(lag))}', flush=True)
    for i,value in costs.items():
        if value>PERIOD:
            tasks = [(e['tdur']/1000,e['name']) for e in events if
                     e['tid']==main[i] and e.get('tdur') and bisect_right(ticks,e['ts'])==i+1]
            print(f'Overrun at tick {i}, dispatch delay {lag[i]:.1f} ms, '
                  f'longest inclusive tasks {sorted(tasks, reverse=True)[:4]}', flush=True)
    return marks, presentations(events, damage, "Phone"), costs


def assess(name, poses, marks, shown, cpu):
    a,b = marks[name+'-start'], marks[name+'-end']
    assert b-a+1==len(poses) and len(poses)>3, (name,a,b,len(poses))
    press = marks.get(name+'-press')
    if name in ('open','reopen'):
        assert press==a-1 and press in shown, (name,'no press frame')
    samples = range(a,b+1)
    missed = [i-a for i in range(a,b+1) if i not in shown]
    assert not missed, (name, 'missing presentations', missed)
    first = next((i-a for i in samples if poses[i-a]!=poses[0]), None)
    assert first and first <= 2, (name, 'first movement', first)
    costs = [cpu[i] for i in range(press if press is not None else a,b+1)]
    assert all(isfinite(t) and t>0 for t in costs), (name,'missing CPU time')
    wall = [(shown[y]-shown[x])/1000 for x,y in zip(samples,samples[1:])]
    assert all(t>0 for t in wall), (name,'unordered swaps')
    # The driver supplies the presentation ticks. Only actual CPU
    # consumption depends on machine speed.
    require(max(costs)<=PERIOD, (name,'over-budget main thread',max(costs),costs.index(max(costs))))
    continuity(name, poses)
    print(f'{name} {len(samples)} presented, motion {first} ticks, '
          f'render CPU peak {max(costs):.1f} ms, swap wall peak {max(wall):.1f} ms', flush=True)


def continuity(name, poses):
    """Measure the shape of the trip independently of its duration and curve."""
    assert all(isfinite(x) for x in poses) and poses[0]!=poses[-1], (name, poses)
    progress = [(x-poses[0])/(poses[-1]-poses[0]) for x in poses]
    if name in ('launch','pick'):
        # Bound launch speed relative to the average over this journey.
        # The easing ramps briefly then cruises just above that average.
        # A two-frame leap in the cruise is always a discontinuity.
        limit = 1.5/(len(progress)-1) if name=='launch' else .18
        # Native list scroll rounds to whole pixels at the two ends.
        for x,y in zip(progress,progress[1:]):
            assert y>=x and (x in (0,1) or y>x), (name,'stalled or reversed',x,y)
            assert y-x <= limit, (name,'jump',x,y)
        return
    # Each fixed-clock tick should advance the zoom. Express its speed
    # in multiples of the mean. A doubled step or a sudden change by
    # a whole average step would be a visible cut in either direction.
    speeds = [(y-x)*(len(poses)-1) for x,y in zip(progress, progress[1:])]
    assert all(0 < v < 2 for v in speeds), (name, 'stall, reversal or jump', speeds)
    assert max(speeds[0], speeds[-1]) < 1, (name, 'abrupt endpoint', speeds)
    assert all(abs(x-y) < 1 for x,y in zip(speeds, speeds[1:])), (name, 'jerk', speeds)


def painted(name, images):
    assert len(images)>1 and all(images), (name,'missing capture')
    for i,(x,y) in enumerate(zip(images,images[1:])):
        assert x!=y, (name,'repeated image',i)


def inspect_action(key, series, data, images):
    a,b = data[0][key+'-start'], data[0][key+'-end']
    checks = {'presentation': lambda: assess(key, series, *data)}
    if key in ('launch','open','reopen','confirm','cancel'):
        checks['pixels'] = lambda: painted(key, images[a:b+1])
    if key in ('open','reopen'):
        checks['press'] = lambda: painted(key+' press', images[a-2:a])
    run_all(checks, lambda name: checks[name]())


def check_receipts():
    # A callback or a receipt from a different frame must never count
    # as delivery of a missing image.
    frame = dict(args=dict(layerTreeId=7, frameSeqId=12))
    report = dict(layer_tree_host_id=7, frame_sequence=12, state='STATE_PRESENTED_ALL',
                  has_missing_content=False)
    def receipt(**changes):
        return dict(name='PipelineReporter', ph='b', args=dict(frame_reporter={**report, **changes}))
    display = [dict(name='BeginFrame', **frame), dict(name='Display::FrameDisplayed', ts=15)]
    draw = dict(name='DrawFrame', **frame)
    assert presentations([*display, draw, receipt()], [True])=={0:15}
    assert not presentations([*display, receipt()], [True])
    for wrong in (receipt(layer_tree_host_id=6), receipt(frame_sequence=13),
                  receipt(has_missing_content=True), receipt(state='STATE_NO_UPDATE_DESIRED')):
        assert not presentations([*display, draw, wrong], [True])
    # A missing receipt must not hide whether the captured pixels
    # also stalled. Diagnose both faults even on the same tick.
    series = [0, 1, 2, 3]
    marks = {'launch-start': 0, 'launch-end': 3}
    try:
        inspect_action('launch', series, (marks, {0:1, 1:2, 3:4}, {}),
                       ['pad','rising','rising','reading'])
    except ExceptionGroup as e:
        assert [err.args for err in e.exceptions] == [
            (('launch', 'missing presentations', [2]),),
            (('launch', 'repeated image', 1),)]
    else:
        raise AssertionError('Lost a launch failure')
    # A moving computed pose can still give us the previous screenshot.
    try:
        painted('launch', ['pad','rising','rising','reading'])
    except AssertionError as e:
        assert e.args == (('launch','repeated image',1),)
    else:
        raise AssertionError('Repeated launch capture accepted')
    assert work([(10,110),(50,60),(10,70),(170,180),(90,120)])==.12


def reference(pw, origin):
    check_receipts()
    def journey(mode):
        # Keep just one frame in flight on the controlled timeline.
        # The next main frame must wait for the pending tree to activate.
        # The separate real-time probe keeps Chromium's usual scheduling.
        with pw.chromium.launch(args=['--enable-begin-frame-control',
                                      '--disable-main-frame-before-activation',
                                      '--run-all-compositor-stages-before-draw']) as browser:
            page = browser.new_page(viewport=dict(width=390,height=664), is_mobile=True,
                                    has_touch=True, reduced_motion='no-preference')
            errors = []
            page.on('pageerror', lambda e: errors.append(str(e)))
            page.goto(origin+'#frontier='+mode)
            page.locator('.begin').wait_for(state='attached')
            page.evaluate('document.fonts.ready')
            print('Controlled compositor', mode, HZ, 'Hz', flush=True)
            events, ticks, damage, images, poses = record(page)
            assert not errors, errors
            data = frames(events, ticks, damage)
            @measurements()
            def check(key):
                inspect_action(key, poses[key], data, images)
            run_all(ACTIONS, check)

    run_all(('mondrian','bifrost'), journey)


if __name__ == '__main__':
    from render import site, sync_playwright
    with site() as origin, sync_playwright() as pw:
        reference(pw, origin)
