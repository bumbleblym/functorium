"""Loopback performance contract on the built site. Run outside the worker pool."""
import os
from bisect import bisect_left, bisect_right
from math import ceil, isfinite

from outliers import Outliers, REFRESH_MS, SEVERE_MS, recurring, verify
from timing import frame_target, measurements, require


# Responsiveness includes the tap, handoff and final presentation.
LAUNCH_DEADLINE_MS = 1600


def one_screen(page):
    return page.evaluate("""async()=>{
      const height=document.querySelector('.stations').clientHeight
      return (await import('./stations.js')).duration(height,height)
    }""")


def scheduled_launch(duration, expected):
    assert abs(duration-expected) <= REFRESH_MS, ('Launch differs from one screen', duration, expected)


def complete_launch(elapsed, expected):
    # Real callbacks can straddle the start and end of the animation.
    # Allow one refresh of clock alignment, and charge any extra time
    # to the separate responsiveness budget.
    assert elapsed >= expected-REFRESH_MS, ('Incomplete launch (ms)', elapsed, expected)


def deadline(label, elapsed, limit):
    assert isfinite(elapsed) and elapsed > 0, (label, elapsed)
    require(elapsed <= limit, f"{label} {elapsed:.1f} ms exceeds {limit} ms")
    return round(elapsed, 1)


def frame_p90(label, gaps, limit):
    # Even a visible freeze can be invisible at the 90th percentile.
    check_screen_intervals(label, gaps)
    assert all(t > 0 for t in gaps), (label, gaps)
    value = sorted(gaps)[ceil(.9*len(gaps))-1]
    frame_target(value <= limit, f"{label} p90 {value:.1f} ms exceeds {limit} ms")
    return round(value, 1)


def frame_mean(label, gaps, limit):
    # Individual intervals have already passed the peak and validity checks.
    value = sum(gaps) / len(gaps)
    frame_target(value <= limit, f"{label} mean gap {value:.1f} ms exceeds {limit} ms")


def motion_samples(label, poses, available, minimum, *, native=False):
    # A slow observer can see fewer poses than the target. In that case
    # every available sample must be distinct, with at least two in all.
    assert (type(poses) is int and max(2, min(minimum, available)) <= poses <= available), (
        label, "missing motion", poses, available, minimum)
    if not native:
        frame_target(poses >= minimum, (label, "too few measured poses", poses, minimum))


def draw_count(label, draws, dropped, minimum):
    # An intact compositor trace can record a real stall instead of
    # delivering frames. A truncated or empty sample is never timing data.
    assert len(draws) >= 2 and len(draws) + dropped >= minimum, (
        label, 'incomplete draw evidence', len(draws), dropped)
    frame_target(len(draws) >= minimum, (label, 'too few draws', len(draws), minimum))


def wheel_budget(label, start, draws, end, observations=None, *, dropped=0):
    # Include both terminal gaps, even if the first pose is late.
    times=[start,*draws,end]
    draw_count(label, draws, dropped, 12)
    gaps = [(b-a)/1000 for a,b in zip(times,times[1:])]
    if observations is not None:
        for i, gap in enumerate(gaps):
            observations.frame(label, gaps, i, 60)
            observations.watch(label, (times[i]-start)/1000 + gap/2, gap)
    return frame_p90(label, gaps, 35)


# Include the callback spanning the change and the next three draws.
# The old pose can still be in flight before commit, raster and presentation.
HANDOFF_INTERVALS = 4


def transition_gap(label, draws, mark, observations=None):
    # A percentile over the launch misses even a multi-frame freeze.
    first = bisect_left(draws, mark) - 1
    stop = first + HANDOFF_INTERVALS
    assert 0 <= first and stop < len(draws), (label, 'transition outside trace')
    gaps = [(b-a)/1000 for a,b in zip(draws,draws[1:])]
    # Keep the actual draw index. The controls and selector can expose
    # the same delayed frame, either side of the same mark.
    if observations is None:
        observations = Outliers(strict=True)
    for j in range(first, stop):
        observations.frame(label, gaps, j, 30)
    return round(max(gaps[first:stop]), 1)


def check_screen_intervals(label, intervals):
    # The renderer can be idle during a compositor freeze. Keep this
    # ceiling on every sample, including confirmation visits.
    assert intervals and all(isfinite(t) and t >= 0 for t in intervals), (label, intervals)
    peak = max(intervals)
    require(peak < SEVERE_MS, (label, 'severe wall stall', peak))


def launch_hitches(label, intervals, observations):
    # Use elapsed time from the click, not frame number. A dropped
    # frame shifts every later index. Record even isolated stalls.
    elapsed = 0
    late = []
    for gap in intervals:
        if gap >= 30:
            late.append(elapsed + gap/2)
            observations.watch(label, late[-1], gap)
        elapsed += gap
    print(label, 'peak gap', round(max(intervals), 1), 'ms, at least 30 ms at',
          [round(t) for t in late], 'ms', flush=True)
    return late


def frame_intervals(events, kind, start, end):
    """Elapsed and on-CPU milliseconds between ticks of the same thread."""
    previous = {}
    frames = [e for e in events if e['name'] == kind and start <= e['ts'] <= end]
    for frame in sorted(frames, key=lambda e: e['ts']):
        thread = frame['pid'], frame['tid']
        before = previous.get(thread)
        previous[thread] = frame
        if before is None:
            continue
        cpu = None
        if 'tts' in before and 'tts' in frame:
            cpu = (frame['tts'] - before['tts']) / 1000
        yield (before['ts'] - start) / 1000, (frame['ts'] - before['ts']) / 1000, cpu


def frame_work(label, times, count=None):
    # A single busy frame matters even when the surrounding frames are
    # fast. Never substitute elapsed time for a missing CPU clock.
    assert count is None or len(times)==count, (label, "incomplete work trace")
    assert times and all(t is not None and isfinite(t) and t >= 0 for t in times), (label, times)
    peak = max(times)
    require(peak < 30, (label, "stalled thread", peak, times.index(peak)))


def rendering(events, start, end, label=None):
    # Two successive BeginMainThreadFrame timestamps include unrelated
    # work between refreshes. Measure the same rendering events as the
    # controlled compositor. Include the input frame containing the mark.
    from smoothness import work
    ticks = sorted((e["ts"], e["pid"], e["tid"]) for e in events
                   if e["name"] == "BeginMainThreadFrame")
    assert ticks and len({tick[1:] for tick in ticks}) == 1, "Ambiguous renderer clock"
    _, pid, tid = ticks[0]
    spans = [[] for _ in ticks]
    times = [tick[0] for tick in ticks]
    for event in events:
        if event["tid"] == tid and event["pid"] == pid and event.get("tdur", 0)>0:
            index = bisect_right(times, event["ts"])-1
            if index >= 0:
                at = event["tts"]
                spans[index].append((at, at+event["tdur"]))
    first = max(0,bisect_right(times,start)-1)
    costs = [work(row) for row in spans[first:bisect_right(times,end)]]
    if label and max(costs) >= 30:
        target = first + costs.index(max(costs))
        tasks = sorted((e["tdur"]/1000, e.get("name", "unknown")) for e in events
                       if e["tid"] == tid and e["pid"] == pid and e.get("tdur", 0) > 0
                       and bisect_right(times, e["ts"]) == target+1)
        print(label, "stalled renderer, longest inclusive tasks (CPU ms)", tasks[-4:], flush=True)
    return costs


def report_frames(label, events, start, end):
    # Read the existing trace after stopping it. CPU on one thread excludes
    # work on other threads and waits for presentation or scheduling.
    for kind in ('BeginMainThreadFrame', 'DrawFrame'):
        intervals = list(frame_intervals(events, kind, start, end))
        if not intervals:
            continue
        peak = max(gap for _, gap, _ in intervals)
        for at, gap, cpu in intervals:
            if gap > 30 or gap == peak:
                cost = 'unavailable' if cpu is None else f'{cpu:.1f} ms'
                print(f'{label} {kind} at {at:.1f} ms, wall {gap:.1f} ms, thread CPU {cost}', flush=True)


def compositor(page, mode, journey, guard):
    # The animation clock advances even on frames which never get drawn.
    # Track actual compositor draws and paints of the large static assets.
    cdp = page.context.new_cdp_session(page)
    root = cdp.send('DOM.getDocument')['root']['nodeId']
    layers, events, done = {}, [], []

    def layer(selector):
        node = cdp.send('DOM.querySelector', dict(nodeId=root, selector=selector))
        return cdp.send('DOM.describeNode', node)['node']['backendNodeId']

    fields = (layer('.starlight svg'), layer('.starlight svg+svg'))
    planet = layer('.planet')
    craft = layer('.cab' if mode == 'mondrian' else '.starMap')

    trail = layer('.trail') if mode=='bifrost' else None
    artwork={fields[0]:'sky',fields[1]:'sky',planet:'planet',craft:'vehicle',layer('.findSearch'):'search'}

    artwork.update({layer('.launchTitle'):'title',layer('.begin'):'start'})
    if mode=='mondrian':
        artwork[layer('.cable')]='cable'
    artwork[layer('.wheelVessel')]='wheel hull'

    def update(tree):
        for item in tree.get('layers', []):
            node = item.get('backendNodeId')
            if (node in artwork or (trail and node==trail)) and item['drawsContent']:
                layers[item['layerId']] = item

    cdp.on('LayerTree.layerTreeDidChange', update)
    cdp.send('LayerTree.enable')
    cdp.on('Tracing.dataCollected', lambda batch: events.extend(batch['value']))
    cdp.on('Tracing.tracingComplete', lambda e: done.append(e))
    cdp.send('Tracing.start', dict(categories='-*,blink.user_timing,devtools.timeline,disabled-by-default-devtools.timeline.frame'))

    def finish():
        cdp.send('Tracing.end')
        for _ in range(100):
            if done:
                break
            page.wait_for_timeout(50)
        cdp.detach()
        assert done and not done[0].get('dataLossOccurred'), 'Incomplete compositor trace'
        marks = {e['name']: e['ts'] for e in events if e['name'].startswith('flight-')}
        for name, start in marks.items():
            if name.endswith('-start'):
                prefix = name.removesuffix('-start')
                if prefix+'-end' in marks:
                    report_frames(mode+' '+prefix.removeprefix('flight-'), events, start, marks[prefix+'-end'])
        return marks

    def check(phases, marks):
        observations = Outliers()
        native = ['launch', 'wheel-open', 'wheel-close']
        if 'scenery' in phases:
            native.append('scenery')
        for phase in native:
            start, end = (marks['flight-'+phase+s] for s in ('-start', '-end'))
            cpu = rendering(events, start, end, (mode, phase))
            print(mode, phase, 'render CPU peak', round(max(cpu), 1), 'ms', flush=True)
            frame_work((mode, phase, 'renderer'), cpu)
            frame_work((mode, phase, 'compositor'),
                       [cpu for _, _, cpu in frame_intervals(events, 'DrawFrame', start, end)])
        def losses(a, b):
            return sum(e['name']=='DroppedFrame' and a<=e['ts']<=b for e in events)

        for phase in phases:
            a, b = (marks['flight-'+phase+s] for s in ('-start', '-end'))
            draws = sorted(e['ts'] for e in events if e['name']=='DrawFrame' and a<=e['ts']<=b)
            gaps = [(y-x)/1000 for x,y in zip(draws, draws[1:])]
            dropped = losses(a,b)
            draw_count((mode,phase), draws, dropped, 25)
            whole = [(draws[0]-a)/1000, *gaps, (b-draws[-1])/1000]
            delivery(mode, phase, whole, observations)
            if phase == 'launch':
                complete_launch((b-a)/1000, one_screen(page))
            print(mode, phase, 'draw p90', frame_p90(mode+' '+phase+' draw', gaps, 35), 'ms',
                  'dropped', dropped, flush=True)
            if phase=='travel':
                # The whole journey also includes the preview scroll. A
                # smooth preview or return must not mask a slow opening.
                for direction in ('open','close'):
                    start=marks['flight-wheel-'+direction+'-start']
                    end=marks['flight-wheel-'+direction+'-end']
                    assert a<=start<end<=b
                    inside=[d for d in draws if start<d<end]
                    label=mode+' wheel '+direction
                    cost = wheel_budget(label,start,inside,end,observations,dropped=losses(start,end))
                    print(label,'draw p90',cost,'ms',flush=True)
            if phase=='launch':
                previous = a
                for event in ('departure','reading','controls','selector'):
                    if event=='selector' and mode=='bifrost':
                        # Its single control starts with the rest of the dock.
                        continue
                    mark = marks['flight-'+event]
                    assert previous < mark < b, (mode, 'out of order', event)
                    previous = mark
                    peak = transition_gap('transition', draws, mark, observations)
                    print(mode, event, 'peak draw gap', peak, 'ms', flush=True)
        for node,label in artwork.items():
            surfaces = [l for l in layers.values() if l['backendNodeId']==node]
            assert surfaces, (mode, 'unisolated', label)
            paints = sum(l['paintCount'] for l in surfaces)
            # Reuse the sky, planet and both hulls throughout motion. The moving trail needs paint,
            # but its raster surface must fit in the rail during flight.
            if node!=craft or mode=='mondrian':
                assert paints<=8, (mode, 'repainted static artwork', label, paints)
            else:
                # A bounded map is insufficient if the renderer also
                # promotes a many-screen trail into its own texture.
                surfaces.extend(l for l in layers.values() if l['backendNodeId']==trail)
                rail = page.locator('.vehicle').bounding_box()
                assert all(l['width']<=rail['width']+2 and l['height']<=rail['height']+2 for l in surfaces), surfaces
            print(mode, label, 'paints', paints, flush=True)
        return observations
    try:
        phases = page.evaluate(journey, dict(check=guard))
    except Exception as failure:
        # A trajectory assertion can fire after the phase ended. Keep its
        # trace and never let a diagnostic error replace the first failure.
        try:
            finish()
        except Exception as diagnostic:
            failure.add_note(f'Collecting compositor trace failed: {diagnostic}')
        raise
    marks = finish()
    # The preview scroll is driven by the page. Charge its own callbacks
    # separately from the two native zooms on either side of it.
    preview = phases.pop('preview')
    poses = phases.pop('poses')
    assert poses.keys() == phases.keys(), (mode, 'missing position samples')
    for phase, times in phases.items():
        # The wheel is stationary during selection. Its final callback
        # records removal, so it has no hull to sample.
        available = len(times) - (len(preview)+1 if phase == 'travel' else 0)
        motion_samples((mode, phase), poses[phase], available, 32, native=phase in ('launch', 'travel'))
    observations = check(phases, marks)
    callback_budget(mode, 'preview', preview)
    return phases, observations


def layer_guard(page, mode):
    # Probe the real styles even if a cheap mask happens to pass the
    # timing budget. Keep mutations outside the compositor trace.
    return page.locator('.stations').evaluate_handle("""(panel,mode)=>{
      const sky=panel.querySelector('.starlight')
      const camera=panel.querySelector(mode==='mondrian'?'.cab':'.mapFrame')
      const surfaces=[panel,sky,...sky.children,...panel.querySelectorAll(
        '.launchFrame,.scenery,.skyPlane,.skyBand,.starQuestion,.starQuestion canvas')]
      const masked=el=>getComputedStyle(el).maskImage!=='none'
      const moving=new Set()
      const promoted=()=>getComputedStyle(camera).willChange.split(',').some(p=>p.trim()==='transform')
      function reject(element,property,value,accepted){
        const old=element.style.cssText
        element.style.setProperty(property,value,'important')
        try{
          if(accepted())throw Error('Accepted a regression in '+property)
        }finally{element.style.cssText=old}
      }
      return (phase,controls=false)=>{
        // The wheel brings its own sky. The trail can have an edge fade
        // in the narrow rail, but must lose it as the map widens.
        const extra=panel.parentElement.querySelectorAll('.stopWheel,.wheelSky,.wheelSky svg,.starMap,.roadFade:has(.wide),.mapFrame,.pilot')
        const clear=()=>!surfaces.some(masked)&&![...extra].some(masked)
        if(!clear())throw Error('Masked Frontier sky during '+mode+' '+phase)
        if(!promoted())throw Error('Missing '+mode+' transform hint during '+phase)
        if(panel.classList.contains('moving'))moving.add(phase)
        if(controls){
          if(mode==='mondrian'){
            const hinted=el=>getComputedStyle(el).willChange.includes('transform')
            const bands=[...panel.querySelectorAll('.skyBand')]
            const current=band=>!!band.closest('.present')
            if(!bands.length||bands.some(band=>hinted(band)!==current(band)))
              throw Error('Incorrect sky band layers during '+phase)
            if(phase==='docked'){
              // Catch both losing a moving layer and keeping every level
              // on the compositor after it passes out of view.
              const correct=()=>bands.every(band=>hinted(band)===current(band))
              reject(bands.find(current),'will-change','auto',correct)
              reject(bands.find(band=>!current(band)),'will-change','transform',correct)
              const backing=getComputedStyle(document.querySelector('.stops'),'::before')
              if(!backing.willChange.includes('transform')||!backing.willChange.includes('opacity'))
                throw Error('Missing level background layer hints')
            }
          }
          if(phase==='arrival'&&(!moving.has('launch')||!moving.has('travel')))
            throw Error('Layer check missed motion during launch or travel')
          const mask='linear-gradient(to right,black,transparent)'
          reject(sky,'mask-image',mask,clear)
          for(const el of panel.parentElement.querySelectorAll('.wheelSky,.starQuestion:not([inert]),.starMap.wide'))
            reject(el,'mask-image',mask,clear)
          reject(camera,'will-change','auto',promoted)
        }
      }
    }""",mode)


def check_ending(page, guard):
    # Bifrost deliberately expands the map beyond the rail here. Retain
    # the in-flight raster bound by finishing its trace before the pullback.
    page.evaluate("""async check=>{
      const root=document.querySelector('#frontier'), panel=root.querySelector('.stations')
      const frame=()=>new Promise(requestAnimationFrame)
      check('arrival',true)
      // Try a mask scoped to the wheel while its sky is mounted.
      root.querySelector('.position').click()
      check('opening',true)
      root.querySelector('.wheelCancel').click()
      for(const part of [.75,.25,0]){
        root.scrollTop=panel.clientHeight*part
        root.dispatchEvent(new Event('scroll'))
        await frame()
        check(part?'pullback':'ending',true)
      }
      if(!root.querySelector('[data-end][aria-current=true]')||
         !panel.querySelector('.starQuestion:not([inert]),.starMap.wide'))
        throw Error('Layer check missed the ending')
    }""",guard)


def delivery(mode, phase, intervals, observations):
    # The complete draw trace includes the partial intervals before
    # the first draw and after the last one, up to the CDP phase marks.
    check_screen_intervals((mode, phase, 'draw'), intervals)
    if phase == 'launch':
        deadline(mode+' launch elapsed', sum(intervals), LAUNCH_DEADLINE_MS)
        launch_hitches(mode+' draw', intervals, observations)
    if phase == 'travel':
        deadline(mode+' selector elapsed', sum(intervals), 3000)


def callback_budget(mode, phase, samples):
    label = mode+' '+phase+' callback'
    assert samples and all(isfinite(t) and t > 0 for t in samples), (label, samples)
    # Native camera, wheel and scenery motion continues between callbacks.
    # Only the scripted lift, parallax and preview depend on these ticks.
    if phase in ('launch', 'travel', 'scenery'):
        p90 = sorted(samples)[ceil(.9*len(samples))-1]
        print(label, 'diagnostic p90', round(p90, 1), 'ms, peak', round(max(samples), 1), 'ms', flush=True)
    else:
        print(label, 'p90', frame_p90(label, samples, 35), 'ms', flush=True)


def check_journeys(browser, url):
    # Drive real departures and the longest jump. Record wall intervals
    # through paint scheduling, including the frames where scenery changes.
    for mode in ("mondrian", "bifrost"):
        journey = """async ({check})=>{
          const find=s=>document.querySelector(s)
          const panel=find('.stations'), root=find('#frontier'),mode=find('.mondrian')?'mondrian':'bifrost'
          const next=()=>new Promise(done=>requestAnimationFrame(()=>done(performance.now())))
          await next()
          await next()
          // Count only landing reads. A second pass after reflow is fine.
          const stages=[...root.querySelectorAll('[data-stage]')]
          let reads=0
          for(const stage of stages){
            const rect=stage.getBoundingClientRect.bind(stage)
            stage.getBoundingClientRect=()=>{reads++;return rect()}
          }
          const first=stages[0].querySelector('.landing'), dock=find('.findDock'), title=find('.launchTitle')
          const pad=first.getBoundingClientRect().bottom, stop=panel.getBoundingClientRect().bottom
          const destination=stages.at(-1).dataset.stage
          const preview=[], poses={}
          async function sample(button,phase){
            const choosing=phase==='travel'
            let picked=false,confirmed=false
            let departing=true, selector=false, reading=false, controls=false
            const positions=new Set(), times=[], ramp=[]
            const start=root.scrollTop
            const star=find('.present .meteor'), band=find('.present .skyBand')
            const step=phase==='parallax'?panel.clientHeight/96:0
            let then=await next()
            reads=0
            performance.mark('flight-'+phase+'-start')
            if(choosing)performance.mark('flight-wheel-open-start')
            if(button)button.click()
            do {
              if(phase==='lift')root.scrollTop=start-panel.clientHeight*(times.length+1)/96
              if(step)root.scrollTop-=step
              const now=await next()
              if(picked&&!confirmed)preview.push(now-then)
              times.push(now-then)
              then=now
              check(phase)
              if(phase==='launch'){
                // The reading moves on a native transform. Native scroll
                // takes over at the landing, with the same displacement.
                ramp.push(first.getBoundingClientRect().bottom-pad)
                // Observe the changes themselves. Their time depends on
                // the real scroll geometry and the frames the browser ran.
                if(departing&&getComputedStyle(title).visibility==='hidden'){
                  departing=false
                  performance.mark('flight-departure')
                }
                if(!selector && mode==='mondrian' && +getComputedStyle(find('.position')).opacity>0){
                  selector=true
                  performance.mark('flight-selector')
                }
                if(!reading&&+getComputedStyle(first.querySelector('.arrival')).opacity>0){
                  reading=true
                  performance.mark('flight-reading')
                }
                if(!controls&&!dock.inert){
                  controls=true
                  performance.mark('flight-controls')
                }
              }
              if(choosing){
                const hull=find('.wheelCraft')
                if(!hull){
                  performance.mark('flight-wheel-close-end')
                  break
                }
                if(!picked||confirmed)positions.add(hull.getScreenCTM().a)
                if(!confirmed&&root.scrollTop!==start)throw Error('A preview moved the reading')
                if(!panel.classList.contains('moving')){
                  const menu=find('#destinations')
                  if(!picked){
                    performance.mark('flight-wheel-open-end')
                    menu.querySelector('[data-stop="'+destination+'"]').click()
                    picked=true
                  }else if(!menu.classList.contains('turning')){
                    if(menu.querySelector('[aria-selected=true]').dataset.stop!==destination)
                      throw Error('The preview missed the last stop')
                    confirmed=true
                    performance.mark('flight-wheel-close-start')
                    find('.wheelConfirm').click()
                  }
                }
              }else if(phase==='launch')positions.add(ramp.at(-1))
              else positions.add(button||phase==='lift'?root.scrollTop:step?band.getBoundingClientRect().y:star.getBoundingClientRect().x)
            } while(choosing?times.length<240:button?panel.classList.contains('moving'):times.length<48)
            if(choosing&&(!confirmed||find('.stopWheel')))
              throw Error('The selector did not settle')
            performance.mark('flight-'+phase+'-end')
            if(ramp.length){
              // Compare distance with elapsed time, independently of refresh rate.
              const total=times.reduce((a,b)=>a+b), distance=ramp.at(-1)
              if(Math.abs(pad+distance-stop)>2 || Math.abs(start-root.scrollTop-distance)>2)
                throw Error('The reading did not hand off to native scroll at the first landing')
              let elapsed=0, takeoff=false, approach=false
              for(const [i,ms] of times.entries()){
                const t=(elapsed+=ms)/total, p=ramp[i]/distance
                if(t>.10 && t<.21 && p<t*.72)takeoff=true
                if(t>.79 && t<.90 && 1-p<(1-t)*.72)approach=true
              }
              if(!takeoff || !approach)
                throw Error('Abrupt departure or arrival '+JSON.stringify({total,distance,takeoff,approach,times,ramp}))
            }
            poses[phase]=positions.size
            if(reads>stages.length*2)throw Error('Measured landings during travel: '+reads)
            return times
          }
          const launch=await sample(find('.begin'),'launch')
          const lift=find('.cab')?await sample(null,'lift'):null
          if(dock.inert||!find('.position').checkVisibility({visibilityProperty:true,opacityProperty:true}))
            throw Error('Failed to reach the first stop')
          const travel=await sample(find('.position'),'travel')
          if(destination!==find('#destinations [aria-current=true]').dataset.stop)
            throw Error('Did not reach the last stop')
          if(!find('.scenery'))return {launch,travel,preview,poses}
          const layer=find('.present')
          if(!layer.querySelector('.meteor')||getComputedStyle(layer).maskImage!=='none')
            throw Error('Expected shooting stars without a full-screen mask')
          const scenery=await sample(null,'scenery')
          return {launch,lift,travel,preview,poses,scenery,parallax:await sample(null,'parallax')}
        }"""
        def sample():
            # A confirmation must include both wheel directions as well
            # as every launch transition. A fresh page starts at the dock.
            with browser.new_page(viewport=dict(width=1280, height=820), reduced_motion="no-preference") as page:
                page.goto(url + '#frontier=' + mode)
                page.locator('.begin').wait_for()
                guard = layer_guard(page, mode)
                page.evaluate("check=>check('docked',true)", guard)
                traces, observations = compositor(page, mode, journey, guard)
                for phase in ("lift","scenery","parallax"):
                    assert (phase in traces) == (mode == "mondrian")
                check_ending(page, guard)
                for phase, samples in traces.items():
                    callback_budget(mode, phase, samples)
                return observations

        verify(mode+' journey', sample)


def transition_controls():
    # One dropped draw can straddle two marks. It is isolated only if
    # both fresh launches meet every transition deadline.
    def exercise(*visits):
        sequence = iter(visits)

        def sample():
            intervals = next(sequence)
            check_screen_intervals('control', intervals)
            draws = [0]
            for ms in intervals:
                draws.append(draws[-1] + ms*1000)
            observations = Outliers()
            for mark in (10_000, 20_000):
                transition_gap('transition', draws, mark, observations)
            return observations

        verify('control', sample, report=lambda *a, **kw: None)
        if list(sequence):
            raise RuntimeError('Missing launch confirmation')

    steady = [17]*5
    one = [17, 33, 17, 17, 17]
    exercise(one, steady, steady)
    for visits in [(one, one), (one, steady, [17, 17, 33, 17, 17]),
                   ([17, 33, 33, 17, 17],), ([120, 17, 17, 17, 17],),
                   (one, steady, [17, 17, 17, 17, 120])]:
        try:
            exercise(*visits)
        except AssertionError:
            continue
        raise AssertionError(('accepted repeated or severe Chromium stalls', visits))


def budget_controls():
    transition_controls()
    # Both faster and slower travel are valid. A launch-only delay
    # or a trace cut short at the old pace must still fail.
    for pace in (1100, 1500):
        scheduled_launch(pace, pace)
        complete_launch(pace, pace)
    for check, actual, expected in [(scheduled_launch, 1300, 1100),
                                    (scheduled_launch, 1300, 1500),
                                    (complete_launch, 1300, 1500)]:
        try:
            check(actual, expected)
        except AssertionError:
            continue
        raise AssertionError(('Ignored one-screen travel time', actual, expected))

    # A smooth launch can still take an extra 800 ms. Keep independent
    # elapsed budgets for the launch and the selector trip.
    for phase, good, late in [('launch', 64, 104), ('travel', 150, 151)]:
        delivery('control', phase, [20]*good, Outliers())
        try:
            delivery('control', phase, [20]*late, Outliers())
        except AssertionError:
            pass
        else:
            raise AssertionError(('Accepted overlong trip', phase))
    # A delayed observer should neither reject native motion nor cause
    # another visit. The same wall gaps on the draw clock or during a
    # script-driven scroll still fail. Malformed clocks always fail.
    delayed = [121, 43, 44] + [17]*12
    for phase in ('launch', 'travel', 'scenery'):
        callback_budget('control', phase, delayed)
        try:
            delivery('control', phase, delayed, Outliers())
        except AssertionError as error:
            assert 'severe wall stall' in str(error)
        else:
            raise AssertionError(('accepted a severe native stall', phase))
    for phase in ('lift', 'parallax', 'preview'):
        for gaps in (delayed, [40]*12):
            try:
                callback_budget('control', phase, gaps)
            except AssertionError:
                continue
            raise AssertionError(('accepted a delayed scroll', phase))
    for samples in ([], [0], [float('nan')]):
        try:
            callback_budget('control', 'launch', samples)
        except AssertionError:
            continue
        raise AssertionError(('accepted an invalid callback trace', samples))

    # A callback may start before a click mark or finish after the
    # final mark. Charge nested work once and keep both endpoints.
    def tick(ts, name="BeginMainThreadFrame", cost=0):
        return dict(ts=ts, tts=ts, tdur=cost, name=name, pid=1, tid=2)
    events = [tick(0), tick(1,"FireAnimationFrame",30_000), tick(12,"Layout",700),
              tick(50_000), tick(51_000,"Paint",60_000)]
    assert rendering(events, 10, 52_000) == [30,60]
    for stall in (30, 60, None):
        try:
            frame_work('one stalled frame', [2]*74 + [stall] + [2]*45)
        except AssertionError:
            continue
        raise AssertionError(('accepted an isolated stall or incomplete trace', stall))
    # A single scheduling hitch must not hide a sustained regression.
    for check, sample, limit in [(deadline, 1501, 1500), (frame_p90, [16]*8+[36]*2, 35),
                                 (frame_p90, [60]*10, 50), (frame_p90, [17]*47+[120], 50)]:
        try:
            check('negative control', sample, limit)
        except AssertionError:
            continue
        raise AssertionError("Accepted an over-budget trace")

    # A single lost refresh anywhere can escape the percentile. A busy
    # runner delaying unrelated frames must not look phase-locked.
    steady = [1000/60]*120
    def lose(i):
        gaps = steady[:i] + [2000/60] + steady[i+2:]
        frame_p90('control', gaps, 35)
        return {'draw': launch_hitches('control', gaps, Outliers())}
    for i in (0, 35, 93, 118):
        first = lose(i)
        shifted = {'draw': [first['draw'][0]+12]}
        assert recurring(recurring(first, shifted), first)['draw']
        assert not recurring(first, {'draw': [first['draw'][0]+80]})['draw']

    # Two lost frames in one direction still pass the combined budget.
    for slow in ([40]*2+[16]*16, [16]*16+[40]*2):
        frame_p90('combined control',slow+[16]*42,35)
        draws=[sum(slow[:i])*1000 for i in range(1,len(slow))]
        try:
            wheel_budget('direction control',0,draws,sum(slow)*1000)
        except AssertionError:
            continue
        raise AssertionError('Accepted a slow wheel transition')

    # A single delayed first, middle or final draw never affects
    # p90 on this trip. Confirm each direction on a separate trace.
    def wheel_visit(at):
        gaps = [17]*28
        if at is not None:
            gaps[at] = 45
        draws = [sum(gaps[:i])*1000 for i in range(1,len(gaps))]
        obs = Outliers()
        wheel_budget('open', 0, draws, sum(gaps)*1000, obs)
        return obs
    for i, j in ((0, 0), (0, 2), (14, 14), (14, 16), (27, 27)):
        visits = iter([wheel_visit(i), wheel_visit(None), wheel_visit(j)])
        try:
            verify('control', visits.__next__, report=lambda *a, **kw: None)
        except AssertionError as error:
            assert 'recurring wall stall' in str(error), error
        else:
            raise AssertionError(('Ignored repeated wheel stall', i))

    # One missed draw and the two- and three-frame freezes from the
    # phone recording all fit comfortably inside the whole-flight p90.
    draws = list(range(0, 2000000, 16667))
    for i, skip in ((60, 1), (60, 2), (61, 3), (62, 1), (63, 1)):
        stalled = draws[:i]+draws[i+skip:]
        frame_p90('launch', [(b-a)/1000 for a,b in zip(stalled,stalled[1:])], 35)
        try:
            transition_gap('reading', stalled, draws[60]-1000)
        except AssertionError:
            continue
        raise AssertionError('Accepted a freeze at the first reading')


@measurements()
def check_budget(browser, url):
    errors = []
    for name, path, ready in [('Atlas', '#atlas', '#vertices .chosen'),
                               ('Gemini', '#gemini=1', '#gemini .cSection'),
                               ('Orion', '#orion=functor', '#nodes .node')]:
        page = browser.new_page(viewport=dict(width=1280, height=800))
        page.on('pageerror', lambda e: errors.append(str(e)))
        page.add_init_script("""window.painted=new Promise(done=>addEventListener('load',()=>
          requestAnimationFrame(()=>requestAnimationFrame(()=>done(performance.now())))))""")
        page.goto(url + path)
        load = page.evaluate('window.painted')
        assert page.locator(ready).first.is_visible(), name
        print(name, 'navigation through paint', deadline(name, load, 1500), 'ms', flush=True)
        if name != 'Orion':
            page.close()

    page.click('#layerPicker [data-layer=proposed]')
    page.click('#in')
    page.evaluate("window.kept = document.querySelector('#details h1')")
    page.mouse.move(350, 375)
    page.mouse.down()
    # Keep input and clocks in the page. Wall intervals between rAF callbacks
    # include the browser's style, layout and paint scheduling after each event.
    frames = """async pan=>{
      const frame=()=>new Promise(r=>requestAnimationFrame(()=>r(performance.now())))
      const canvas=document.querySelector('#canvas'), plane=document.querySelector('#plane')
      const positions=new Set(), times=[], work=[], viewNames=new Set()
      const views=['#toGemini','#toOperations','#toOrion']
      let start=await frame()
      for(let i=0;i<48;i++){
        if(pan){
          canvas.dispatchEvent(new PointerEvent('pointermove',{pointerId:1,buttons:1,
            clientX:350+Math.sin(i/8)*100,clientY:375+Math.sin(i/5)*100}))
          positions.add(plane.style.transform)
        } else {
          const view=document.querySelector(views[i%views.length])
          view.click()
          if(view.getAttribute('aria-current')!=='true')throw Error('Inactive view '+view.id)
          viewNames.add(view.id)
        }
        work.push(performance.now()-start)
        const end=await frame()
        times.push(end-start)
        start=end
      }
      if(pan ? positions.size<40 : viewNames.size!==3) throw Error('No camera or view changes')
      return [times,work]
    }"""
    for label, pan, limit in [('pan', True, 35), ('switch', False, 50)]:
        times, work = page.evaluate(frames, pan)
        if pan:
            page.mouse.up()
        slow = times.index(max(times))
        print(label, 'peak frame', round(times[slow], 1), 'ms, handler in that frame',
              round(work[slow], 1), 'ms, handler p90', round(sorted(work)[43], 1), 'ms', flush=True)
        print(label, 'frame p90', frame_p90(label, times, limit), 'ms', flush=True)
    assert page.evaluate("window.kept === document.querySelector('#details h1')"), "Unchanged inspector was rebuilt"
    assert not errors, errors
    page.close()
    check_journeys(browser, url)


if __name__ == '__main__':
    from render import site, sync_playwright
    from browser import run_all
    from smoothness import reference

    def desktop():
        budget_controls()
        with pw.chromium.launch(executable_path=os.getenv("CHROMIUM")) as engine:
            print("Chromium budget", engine.version, f"pid={os.getpid()}", flush=True)
            check_budget(engine, origin)

    with site() as origin, sync_playwright() as pw:
        checks = {"desktop": desktop, "phone": lambda: reference(pw, origin)}
        run_all(checks, lambda name: checks[name]())
