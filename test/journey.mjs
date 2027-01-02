// Follow the drawing throughout a trip. The first landing can fade
// independently and the wheel can cover it, including on confirmation.
export const JOURNEY = `window.journeyProbe=()=>{
  const q=s=>document.querySelector(s)
  const stream=q('.findingStream'), panel=q('.stations'), root=q('#frontier')
  const vehicle=q('.cab,.ship'), planet=q('.planet'), reading=stream.querySelector('.landing')
  function visible(){
    if(!stream.isConnected || !stream.getClientRects().length)return false
    // The wheel can intercept hit tests. The column beneath it should
    // still span the entire sky, within the viewport and scroll clips.
    const column=stream.getBoundingClientRect(), sky=panel.getBoundingClientRect()
    let left=0, top=0, right=innerWidth, bottom=innerHeight, clipped=false
    for(let el=stream;el;el=el.parentElement){
      const s=getComputedStyle(el)
      if(s.display==='none'||s.visibility!=='visible'||s.contentVisibility==='hidden'||
          +s.opacity!==1||filterAlpha(s)<1)return false
      if(s.clipPath!=='none'||s.clip!=='auto')clipped=true
      if(s.overflowX==='visible'&&s.overflowY==='visible')continue
      const box=el.getBoundingClientRect()
      if(s.overflowX!=='visible'){
        left=Math.max(left,box.left+el.clientLeft)
        right=Math.min(right,box.left+el.clientLeft+el.clientWidth)
      }
      if(s.overflowY!=='visible'){
        top=Math.max(top,box.top+el.clientTop)
        bottom=Math.min(bottom,box.top+el.clientTop+el.clientHeight)
      }
    }
    // A clip may be harmless. Probe both ends and the centre of the
    // actual column under any overlays, including the wheel.
    if(clipped){
      const x=column.left+column.width/2
      for(const y of [sky.top+2,sky.top+sky.height/2,sky.bottom-2])
        if(!document.elementsFromPoint(x,y).includes(stream))return false
    }
    // A fractional scroll offset can round to either side of an edge.
    return column.width>1 && sky.height>1 &&
      column.left>=left-1 && column.right<=right+1 &&
      Math.max(top,column.top)<=sky.top+1 && Math.min(bottom,column.bottom)>=sky.bottom-1
  }
  function requireStream(){
    if(!visible())throw Error('Hidden reading stream during travel')
  }
  function point(el){
    const m=el.getScreenCTM()
    return [m.e,m.f]
  }
  function pose(hull=vehicle){
    requireStream()
    const card=reading.getBoundingClientRect()
    return {reading:[card.left,card.bottom],vehicle:point(hull),
      planet:getComputedStyle(planet).visibility==='visible'?point(planet):null}
  }

  // The samples are equally spaced in time or scroll distance. A one-frame
  // displacement of d pixels puts the middle point d pixels off its chord.
  // Allow three CSS pixels for curvature and integral scrollTop rounding.
  function check(phase,frames){
    for(let i=1;i<frames.length-1;i++)for(const key of Object.keys(frames[i])){
      const a=frames[i-1][key], b=frames[i][key], c=frames[i+1][key]
      if(!a||!b||!c)continue  // The planet has left the frame.
      const error=Math.hypot(...b.map((x,k)=>x-(a[k]+c[k])/2))
      if(!(error<=3))throw Error(phase+' '+key+' position jump '+JSON.stringify({i,a,b,c,error}))
    }
  }
  // Apply real, transient CSS faults. This also checks that the selected
  // element and the coordinate system still describe the visible ink.
  function change(el,property,value,read){
    const old=el.style.cssText
    el.style.setProperty(property,value,'important')
    try{return read()}finally{el.style.cssText=old}
  }
  function reject(reason,observe){
    try{observe()}catch(error){
      if(error.message.includes(reason))return
      throw error
    }
    throw Error('Missed '+reason)
  }
  // A compositor opacity track can show the right alpha yet run ahead
  // of the first text tiles. At the first visible sample, hold the style
  // reveal at zero and require the ink to wait for it.
  function firstInk(){
    const arrival=reading.querySelector('.arrival')
    const opacity=()=>+getComputedStyle(arrival).opacity
    const ink=opacity()
    if(!(ink>0 && ink<1))throw Error('Missing first reading fade')
    function coupled(){
      if(change(arrival,'--reading-reveal',0,opacity)!==0)
        throw Error('Reading opacity independent of style reveal')
    }
    coupled()
    // Recreate the direct fade at the same alpha on the real landing.
    const direct=arrival.animate({opacity:[0,1]},1000)
    try{
      direct.pause()
      direct.currentTime=1000*ink
      reject('Reading opacity independent of style reveal',coupled)
    }finally{direct.cancel()}
    if(opacity()!==ink)throw Error('Reading fade did not recover')
  }
  function controls(){
    const still=pose()
    change(stream,'clip-path','inset(0)',pose)
    change(stream,'filter','opacity(100%)',pose)
    for(const [el,key,value] of [[stream,'opacity','0'],[stream,'translate','120vw 0'],
      [stream,'filter','brightness(1) opacity(0)'],
      [stream,'translate','0 110%'],[stream,'clip-path','inset(100%)'],
      [stream.parentElement,'clip-path','inset(100%)']])
      reject('Hidden reading stream',()=>change(el,key,value,pose))
    for(const [key,el] of [['vehicle',vehicle],['planet',q('.planetCamera')],['reading',stream]]){
      const shifted=change(el,'translate','0 12px',pose)
      reject(key+' position jump',()=>check('control',[still,shifted,pose()]))
    }
  }

  function filterAlpha(style){
    if(style.filter==='none')return 1
    let k=1
    for(const [,n,pct] of style.filter.matchAll(/opacity\\(([.0-9]+)(%?)\\)/g))
      k*=Number(n)/(pct?100:1)
    return k
  }
  function alpha(el){
    let a=1
    for(;el;el=el.parentElement){
      const s=getComputedStyle(el)
      if(s.visibility!=='visible'||s.display==='none')return 0
      a*=s.opacity*filterAlpha(s)
    }
    return a
  }
  // Use the actual lens, landing travel and visible thrust as landmarks.
  // A new easing curve or duration should preserve their order.
  function scene(){
    requireStream()
    return {zoom:q('.planetCamera').getBoundingClientRect().width,
      altitude:reading.getBoundingClientRect().bottom-panel.getBoundingClientRect().bottom,
      surface:alpha(planet),thrust:alpha(q('.exhaust')),ink:alpha(reading.querySelector('.arrival'))}
  }
  async function sequence(path,seek){
    const ship=vehicle.matches('.ship')
    const final=path.at(-1)
    function endpoints(first,last){
      if(first.surface!==1 || first.ink!==0 || last.ink!==1 || (!ship && last.surface!==1))
        throw Error('Wrong ink at the ends of the launch '+JSON.stringify({ship,first,last}))
    }
    endpoints(path[0],final)
    if(seek){
      // Even a subpixel miss on the scroll clock must not leave an
      // almost opaque reading composited over the destination.
      const short=change(reading.querySelector('.arrival'),'opacity',.999998,scene)
      reject('Wrong ink',()=>endpoints(path[0],short))
    }
    gradual(path)
    const peak=Math.max(...path.map(p=>p.zoom))
    const settled=path.findIndex(p=>peak-p.zoom<1)
    if(settled<=0)throw Error('Missing launch zoom')
    // Start leaves the cab docked through Carriers. Its lift-off
    // begins with the next scroll, sampled separately in leaveGantry.
    if(ship){
      const burn=path.findIndex(p=>p.thrust>0)
      await shipFade(path,settled,burn,(path[settled].altitude+final.altitude)/2,seek)
    }
  }
  function gradual(path){
    for(let i=1;i<path.length;i++){
      const fade=path[i-1].surface-path[i].surface, reveal=path[i].ink-path[i-1].ink
      if(!(0<=fade && fade<.29 && 0<=reveal && reveal<.29))
        throw Error('Sudden or reversed fade')
    }
  }
  async function shipFade(path,settled,departure,halfway,seek){
    if(path.at(-1).surface!==0)throw Error('Planet still visible after lift-off')
    const middle=path.findIndex(p=>p.altitude>=halfway)
    if(departure<=settled)throw Error('Missing departure after zoom')
    if(middle<=departure)throw Error('Vehicle still docked at half travel')
    const a=path[middle-1], b=path[middle]
    const fraction=(halfway-a.altitude)/(b.altitude-a.altitude)
    // Interpolate only between the two samples straddling half travel.
    function landmarks(docked,start,left,right){
      if(docked.surface<.99)throw Error('Planet faded while docked')
      if(!(start.surface<.99 && start.surface>.5))
        throw Error('Planet must be fading at departure')
      const ink=left.surface+fraction*(right.surface-left.surface)
      if(!(Math.abs(ink-.5)<.06))throw Error('Expected half ink midway through lift-off: '+ink)
    }
    landmarks(path[settled],path[departure],a,b)
    if(!seek)return
    async function fault(i,opacity){
      await seek(i)
      return change(planet,'opacity',opacity,scene)
    }
    const early=await fault(settled,.7), held=await fault(departure,1)
    const left=await fault(middle-1,.8), right=await fault(middle,.8)
    reject('while docked',()=>landmarks(early,path[departure],a,b))
    reject('at departure',()=>landmarks(path[settled],held,a,b))
    reject('half ink',()=>landmarks(path[settled],path[departure],left,right))
  }

  async function leaveGantry(){
    const gantry=q('.gantry'), start=root.scrollTop
    const gap=()=>gantry.getBoundingClientRect().top-vehicle.getBoundingClientRect().bottom
    const docked=gap()
    // Scroll past the top of the gantry, the last part to leave the screen.
    const step=(innerHeight-gantry.getBoundingClientRect().top)/12
    function attached(){
      const [x,y]=point(planet), [gx,gy]=point(gantry)
      if(Math.hypot(x-gx,y-gy)>=1)throw Error('Gantry detached from surface')
      if(alpha(planet)!==1 || alpha(gantry)!==1)throw Error('Faded during scroll')
      // The cab also moves in the viewport. Measure their separation,
      // allowing for the docking threshold and fractional screen pixels.
      if(Math.abs(gap()-docked-(start-root.scrollTop))>3)
        throw Error('Gantry did not recede with the scroll')
    }
    async function sample(i){
      root.scrollTop=start-step*i
      await new Promise(repaint)
      attached()
      return {...scene(),gap:gap()}
    }
    const path=[]
    for(let i=0;i<=14;i++){
      path.push(await sample(i))
      if(i===0)reject('Faded during scroll',()=>change(gantry,'opacity',0,attached))
      // Reproduce both fading together while still perfectly aligned.
      if(i===6)reject('Faded during scroll',()=>change(planet,'opacity',.5,
        ()=>change(gantry,'opacity',.5,attached)))
    }
    gradual(path)
    if(!path.slice(1,6).some(p=>p.gap>10))throw Error('Cab still docked at half travel')
    if(gantry.getBoundingClientRect().top<innerHeight || point(planet)[1]<innerHeight)
      throw Error('Gantry and planet did not scroll off screen')
    for(const i of [6,0])await sample(i)
  }

  // Advance the application's passive details with its native effects.
  // Simulate each frame at every tested width, including desktop.
  async function scan(){
    const request=window.requestAnimationFrame, queue=[]
    try{
      window.requestAnimationFrame=fn=>queue.push(fn)
      q('.begin').click()
      const effects=document.getAnimations().filter(a=>a.id==='departure')
      const duration=effects[0].effect.getTiming().duration
      for(const effect of effects)effect.pause()
      const seek=time=>{
        for(const effect of effects)effect.currentTime=time
        for(const fn of queue.splice(0))fn(performance.now())
      }
      const steps=Math.ceil(duration/16), path=[]
      for(let i=0;i<=steps;i++){
        seek(duration*i/steps)
        path.push(scene())
        if(i===Math.floor(steps/2)){
          const style=document.createElement('style')
          style.textContent='.stations.moving ~ .findingStream {visibility:hidden!important}'
          document.head.append(style)
          try{reject('Hidden reading stream',scene)}finally{style.remove()}
        }
      }
      await sequence(path,i=>seek(duration*i/steps))
      seek(0)
      root.dispatchEvent(new Event('touchstart'))
    }finally{window.requestAnimationFrame=request}
  }

  // Drive the real direct-link callback without advancing unrelated page
  // timers. Read the transition into motion as well as every 16 ms step.
  function trip(){
    const link=reading.querySelector('.nextStop,[data-anchor]')
    const origin=root.scrollTop, frames=[pose()]
    const native=requestAnimationFrame, pending=[]
    try{
      window.requestAnimationFrame=f=>pending.push(f)
      const start=performance.now()
      link.click()
      frames.push(pose())
      for(let t=16;pending.length&&t<=3200;t+=16){
        for(const callback of pending.splice(0))callback(start+t)
        frames.push(pose())
      }
    }finally{window.requestAnimationFrame=native}
    if(frames.length<40||root.scrollTop===origin||panel.classList.contains('moving'))
      throw Error('Missed direct travel')
    check('direct travel',frames)
  }

  // Record every refresh of the clock-driven long trip, including
  // between progress checkpoints. Register after the click so the
  // application's callback has already advanced the scene each time.
  function trace(duration){
    const start=performance.now(), frames=[pose()]
    let previous=start, fault
    function sample(now){
      if(now-previous>16)throw Error('Missed travel frame at '+(previous-start)+' ms')
      previous=now
      frames.push(pose())
      // Capture a real one-frame displacement between checkpoints.
      if(!fault&&now-start>=duration/3)
        fault={index:frames.length-1,frame:change(stream,'translate','0 12px',pose)}
      if(now-start<duration)requestAnimationFrame(sample)
    }
    requestAnimationFrame(sample)
    return ()=>{
      if(previous-start!==duration)throw Error('Incomplete long travel')
      check('long travel',frames)
      frames[fault.index]=fault.frame
      reject('reading position jump',()=>check('long travel control',frames))
    }
  }

  // Inspect each native wheel motion once, keeping its clock where the
  // keyboard, confirmation and cancellation checks expect to find it.
  let lead
  function wheel(animations){
    requireStream()
    const hull=q('.wheelCraft')
    if(!hull||!animations.length||lead===animations[0])return
    lead=animations[0]
    const times=animations.map(a=>a.currentTime), frames=[]
    try{
      for(let t=0;t<lead.effect.getTiming().duration;t+=16){
        for(const a of animations)a.currentTime=t
        frames.push(pose(hull))
      }
    }finally{animations.forEach((a,i)=>a.currentTime=times[i])}
    check('wheel',frames)
  }
  return {pose,check,controls,firstInk,change,trip,trace,wheel,requireStream,alpha,scene,sequence,scan,leaveGantry}
}`

// The page clock owns rAF but leaves the document timeline running.
// Seek the actual effects at each simulated presentation, including
// the first (possibly delayed) frame of a newly opened wheel.
export async function wheelClock(page) {
  const advance = await page.evaluateHandle(()=>{
      const monitor=window.journeyProbe?.()
      const proto=Animation.prototype
      const native=Object.getOwnPropertyDescriptor(proto,'startTime')
      // rAF timestamps and the document clock have the same origin.
      // Playwright advances only the former. Expose that clock to the
      // roll and translate starts back into native timeline coordinates.
      const timeline=document.timeline
      const frameTime=performance.now.bind(performance)
      const nativeTime=Object.getOwnPropertyDescriptor(AnimationTimeline.prototype,'currentTime').get
      Object.defineProperty(timeline,'currentTime',{get:frameTime,configurable:true})
      // Preserve the actual start time, including a mid-flight reversal.
      // Driver latency between commands must not advance native time.
      Object.defineProperty(proto,'startTime',{...native,set(start){
        if(this.id==='departure'||this.effect?.target?.closest('.wheelFrame')){
          native.set.call(this,nativeTime.call(timeline)-(frameTime()-start))
          const position=this.currentTime
          this.pause()
          this.currentTime=position
        }else native.set.call(this,start)
      }})
      return elapsed=>{
        if(elapsed===null){
          delete timeline.currentTime
          Object.defineProperty(proto,'startTime',native)
          return
        }
        const wheel=document.querySelector('.wheelFrame')
        const departure=document.getAnimations().filter(a=>a.id==='departure')
        const effects=wheel.getAnimations({subtree:true})
        monitor?.wheel(effects)
        for(const a of [...departure,...effects]){
          const timing=a.effect.getTiming()
          const next=a.currentTime+elapsed
          if(next>=timing.duration)a.finish()
          else a.currentTime=next
        }
      }
    })
  return async elapsed => {
    if (elapsed !== null) await page.clock.fastForward(elapsed)
    await advance.evaluate((advance, ms) => advance(ms), elapsed)
    if (elapsed === null) await advance.dispose()
  }
}
