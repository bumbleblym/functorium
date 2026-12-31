"""A paced 60 Hz compositor test, separate from the wall-clock budgets."""
from bisect import bisect_right
from math import ceil, cos, isfinite, pi
from time import monotonic, sleep

from browser import run_all
from timing import measurements, require


HZ = 60
PERIOD = 1000 / HZ
ACTIONS = ('launch', 'open', 'pick', 'confirm', 'reopen', 'cancel')


def delivery(action, gaps, *, hz, feedback, motion, missed):
    assert gaps and all(isfinite(d) and d > 0 for d in gaps), (action, gaps)
    period = 1000 / hz
    p95 = sorted(gaps)[ceil(len(gaps)*.95)-1]
    peak = max(gaps)
    assert 0 <= feedback <= period, (action, 'press', feedback)
    assert 0 < motion <= 2*period, (action, 'first movement', motion)
    assert p95 <= 1.2*period, (action, 'p95', p95)
    assert not missed and peak < 1.5*period, (action, 'missed refresh', missed, peak)
    return p95, peak


# One document clock for both the main thread and native effects. Sample
# the camera or the scale of the actual hull, not an elapsed-time variable.
# At the second landing the hull barely changes its vertical position.
TRIP = """async ()=>{
  const q=s=>document.querySelector(s)
  const frame=()=>new Promise(resolve=>requestAnimationFrame(resolve))
  const panel=q('.stations'), menu=q('#destinations'), picker=q('.position')
  const mark=name=>performance.mark('reference-'+name)
  const vessel=q('.wheelVessel'), camera=q('.vehicle')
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


def focus_scope(page):
    # Changing modal focus once invalidated every SVG in the reading.
    # Trace separately so invalidation instrumentation never affects CPU
    # samples. Exercise the previous selector against the same live DOM.
    session = page.context.new_cdp_session(page)
    events, done = [], []
    session.on('Tracing.dataCollected', lambda batch: events.extend(batch['value']))
    session.on('Tracing.tracingComplete', lambda event: done.append(event))

    def invalidations():
        events.clear()
        done.clear()
        session.send('Tracing.start', dict(categories=
            '-*,disabled-by-default-devtools.timeline.invalidationTracking'))
        page.evaluate("""()=>{
          const button=document.querySelector('.position')
          button.click()
          document.querySelector('.wheelCancel').click()
        }""")
        finish_trace(page,session,done)
        changes = [e['args']['data']['nodeName'] for e in events
                   if e['name']=='StyleInvalidatorInvalidationTracking' and 'nodeName' in e['args']['data']]
        assert changes, 'No invalidation tracking events'
        return [node for node in changes if 'skyNode' in node]

    page.emulate_media(reduced_motion='reduce')
    page.evaluate("document.querySelector('.position').focus()")
    assert not invalidations(), 'Opening invalidated the reading artwork'
    page.add_style_tag(content='.findSearch:is(:focus-within,:has(input:not(:placeholder-shown))) svg{rotate:-1turn}')
    assert invalidations(), 'Broad search selector missed by invalidation control'
    session.detach()


def paced_ticks(count, now=monotonic, pause=sleep):
    # The document gets every exact vsync. Pace the external driver
    # from its last actual dispatch, including after a late capture.
    start = due = now()
    for i in range(count):
        remaining = due - now()
        if remaining > 0:
            pause(remaining)
        sent = now()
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
    assert a in shown and b in shown, (name, 'missing endpoint')
    press = marks.get(name+'-press')
    if name in ('open','reopen'):
        assert press==a-1 and press in shown, (name,'no press frame')
    samples = [i for i in range(a,b+1) if i in shown]
    missed = [i-a for i in range(a,b+1) if i not in shown]
    first = next((i-a for i in samples if poses[i-a]!=poses[0]), None)
    assert first, (name, 'stationary')
    costs = [cpu[i] for i in range(press if press is not None else a,b+1)]
    assert all(isfinite(t) and t>0 for t in costs), (name,'missing CPU time')
    wall = [(shown[y]-shown[x])/1000 for x,y in zip(samples,samples[1:])]
    assert all(t>0 for t in wall), (name,'unordered swaps')
    delivery(name, [(y-x)*PERIOD for x,y in zip(samples,samples[1:])],
             hz=HZ, feedback=PERIOD if press is not None else 0, motion=first*PERIOD, missed=missed)
    # The driver supplies the presentation ticks. Only actual CPU
    # consumption depends on machine speed.
    require(max(costs)<=PERIOD, (name,'over-budget main thread',max(costs),costs.index(max(costs))))
    continuity(name, poses)
    print(f'{name} {len(samples)} presented, {len(missed)} missed, motion {first} ticks, '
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


def controls():
    # A blank or static surface can have perfect timestamps. Exercise
    # each failure separately, including an isolated missed wheel frame.
    def reject(fn, *args, **kwargs):
        try:
            fn(*args, **kwargs)
        except AssertionError:
            return
        raise AssertionError(('accepted a frame regression',args,kwargs))

    # One capture takes over four refreshes. The next fast captures must
    # stay paced and Chromium must still see every consecutive timestamp.
    clock = 0
    def advance(delay):
        nonlocal clock
        clock += delay
    virtual, actual = [], []
    for at, sent in paced_ticks(6, lambda: clock, advance):
        virtual.append(at)
        actual.append(sent)
        advance(.07 if len(actual) == 2 else .001)
    assert virtual == [i/60 for i in range(6)]
    assert all(y-x >= 1/60-1e-9 for x,y in zip(actual, actual[1:])), actual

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
    assert work([(10,110),(50,60),(10,70),(170,180),(90,120)])==.12
    reject(work, [])
    reject(painted, 'cancel', ['a','b','b','c'])
    reject(painted, 'open', ['a',None,'b'])
    for hz in (60, 120):
        tick = 1000/hz
        def try_trace(gaps, feedback=tick, motion=tick):
            delivery('launch', gaps, hz=hz, feedback=feedback, motion=motion, missed=0)
        steady = [tick]*120
        try_trace(steady)
        reject(try_trace, [2*tick, *steady])
        reject(delivery, 'launch', steady, hz=hz, feedback=tick, motion=tick, missed=1)
        reject(try_trace, steady, 2*tick)
        reject(try_trace, steady, tick, 3*tick)
        reject(try_trace, [3*tick, *steady])
        reject(try_trace, [1.3*tick]*8+steady)

    # Independent smooth paths, both directions, at different lengths.
    for n in (22, 37):
        poses = [1-cos(i*pi/n) for i in range(n+1)]
        continuity('open', poses)
        continuity('cancel', poses[::-1])
        mid = n//2
        for i in (mid-1, mid, mid+1):
            reject(continuity, 'open', [*poses[:i], *poses[i+1:]])
        for value in (poses[mid-2], poses[mid-1], float('nan')):
            reject(continuity, 'open', [*poses[:mid], value, *poses[mid+1:]])
        reject(continuity, 'open', list(range(n)))
        reject(continuity, 'open', [0, 1, 6, 9, 10])
        reject(continuity, 'open', [0, 1, 5, 9, 10])
        reject(continuity, 'open', [0, 4, 6, 9, 10])
        reject(continuity, 'confirm', [0, 1, 4, 6, 10])
    marks = {'open-press':0, 'open-start':1, 'open-end':len(poses)}
    swaps = {i:i*PERIOD*1000 for i in range(len(poses)+1)}
    costs = dict.fromkeys(swaps, 3)
    for lost in (0,1,15,len(poses)):
        reject(assess, 'open', poses, marks, {i:t for i,t in swaps.items() if i!=lost}, costs)
    reject(assess, 'open', poses, marks, {**swaps, 15:swaps[14]}, costs)
    for bad in (0, float('nan'), float('inf'), PERIOD+1):
        reject(assess, 'open', poses, marks, swaps, {**costs, 15:bad})
    reject(assess, 'open', [0]*len(poses), marks, swaps, costs)
    # Preserve a monotone run of distinct poses but make one jump twice
    # as large, at both the old and the new number of ticks.
    for count in (77, 125):
        track = [i/count for i in range(count+1)]
        track[41] += 1/count
        track[42] += .5/count
        ticks = {i:i*PERIOD*1000 for i in range(len(track))}
        reject(assess, 'launch', track, {'launch-start':0, 'launch-end':count}, ticks, dict.fromkeys(ticks, 3))
    frozen = poses[:14]+poses[13:14]+poses[15:]
    reject(assess, 'open', frozen, marks, swaps, costs)
    reject(assess, 'pick', frozen, {'pick-start':1,'pick-end':len(poses)}, swaps, costs)


def reference(pw, origin):
    controls()
    def journey(mode):
        with pw.chromium.launch(args=['--enable-begin-frame-control',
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
                assess(key, poses[key], *data)
                a,b = data[0][key+'-start'], data[0][key+'-end']
                if key in ('open','reopen','confirm','cancel'):
                    painted(key, images[a:b+1])
                if key in ('open','reopen'):
                    painted(key+' press', images[a-2:a])
            run_all(ACTIONS, check)
            if mode=='mondrian':
                focus_scope(page)

    run_all(('mondrian','bifrost'), journey)


if __name__ == '__main__':
    from render import site, sync_playwright
    with site() as origin, sync_playwright() as pw:
        reference(pw, origin)
