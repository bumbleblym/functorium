"""Rendered Frontier geometry, independently of the real-time frame budgets."""

# Positions are taken from the drawing, never from the animation's inputs.
# The stream is always opaque. Its first landing can fade independently and
# the wheel can cover it, including when confirming a new scroll position.
JOURNEY = """window.journeyProbe=()=>{
  const q=s=>document.querySelector(s)
  const stream=q('.findingStream'), panel=q('.stations'), root=q('#frontier')
  const vehicle=q('.cab,.ship'), planet=q('.planet'), reading=stream.querySelector('.landing')
  function visible(){
    if(!stream.isConnected || !stream.getClientRects().length)return false
    for(let el=stream;el;el=el.parentElement){
      const s=getComputedStyle(el)
      if(s.display==='none'||s.visibility!=='visible'||s.contentVisibility==='hidden'||
          +s.opacity!==1||s.filter!=='none')return false
    }
    return true
  }
  function requireStream(){
    if(!visible())throw Error('Hidden reading stream during travel')
  }
  function point(el){
    const m=el.getScreenCTM()
    return [m.e,m.f]
  }
  function pose(){
    requireStream()
    const card=reading.getBoundingClientRect()
    return {reading:[card.left,card.bottom],vehicle:point(vehicle),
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
  function controls(){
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
    const still=pose()
    reject('Hidden reading stream',()=>change(stream,'opacity','0',pose))
    for(const [key,el] of [['vehicle',vehicle],['planet',q('.planetCamera')],['reading',stream]]){
      const shifted=change(el,'translate','0 12px',pose)
      reject(key+' position jump',()=>check('control',[still,shifted,pose()]))
    }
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
        requireStream()
        frames.push({vehicle:point(hull)})
      }
    }finally{animations.forEach((a,i)=>a.currentTime=times[i])}
    check('wheel',frames)
  }
  return {pose,check,controls,trip,wheel,requireStream}
}"""
