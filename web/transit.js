import { icon } from './icons.js'

// Integrate a symmetric velocity ramp so a reading accelerates and settles
// smoothly while keeping the same cruise speed.
export function glide(t){
  if(t>.5)return 1-glide(1-t)
  if(t>=.25)return (t-.125)*4/3
  const x=t*4
  return x**5*(7-x*(14-x*(10-2.5*x)))/3
}

const clamp=x=>Math.max(0,Math.min(1,x))
const ramp=t=>clamp(t)**2*(3-2*clamp(t))

// A native scroll view has half a window of padding at each end. The
// selected row is then just the nearest pitch, even during iOS bounce.
export function nearestStop(scroll,pitch,count){
  return Math.round(Math.max(0,Math.min(count-1,scroll/pitch)))
}

function pose(craft,sky){
  const {a,b,e,f}=craft.getScreenCTM()
  return {x:e-sky.left,y:f-sky.top,size:Math.hypot(a,b),angle:Math.atan2(b,a)}
}

const reduced=()=>matchMedia('(prefers-reduced-motion: reduce)').matches

// The jets share the wheel craft's coordinates and rotation. The cab
// has two side rails and the ship has one nozzle between its fins.
function ignite(hull,walk){
  const outlets=walk?[0]:[-19,19]
  const nozzle=walk?12:9
  const flame=`<path d="M-3 0Q-5 7 0 22Q5 7 3 0Z" opacity=".3"/>
    <path d="M-2 0Q-3 6 0 16Q3 6 2 0Z"/>
    <path fill="var(--bg)" d="M-1 0L0 9L1 0Z"/>`
  hull.insertAdjacentHTML('beforeend',`<g class="thrusters" fill="var(--accent)" stroke="none">
    ${outlets.map(x=>`<g transform="translate(${x} 0)">${flame}</g>`).join('')}</g>`)
  const jets=hull.lastElementChild
  return path(jets,sample(t=>{
    const strength=ramp(t*8)*ramp((.58-t)*3)
    return {transform:`translateY(${nozzle}px) scaleY(${strength})`,opacity:strength}
  }),false,'linear')
}

// Smoothstep is exactly a cubic with linear time. Use it once for the
// whole zoom. Curved fades and folds are sampled in zoom space.
const zoomMs=480
const ease='cubic-bezier(.333333,0,.666667,1)'
const sample=fn=>Array.from({length:49},(_,i)=>fn(i/48))

// Setting up a keyframe effect can itself cost a frame on a phone.
// Until play(), the animation is idle and leaves the parked pose alone.
function path(el,frames,reverse,easing=ease){
  const effect=new KeyframeEffect(el,frames,{
    duration:zoomMs,easing,fill:'both',direction:reverse?'reverse':'normal'
  })
  return {el,frames,animation:new Animation(effect,document.timeline)}
}

function row(d,spread,{hub,pitch}){
  const dist=Math.abs(d), depth=Math.min(1,dist/4)
  const edge=clamp((hub-dist*pitch*spread)/(.4*hub))
  const opacity=dist<.5?1:Math.max(.18,1-dist*.25)*spread*edge
  return {opacity,transform:`translateY(${-d*pitch*(1-spread)}px) rotateX(${depth*.95}rad) scale(${1-depth*.18})`}
}

// Reserve the native list and its sky once per itinerary. Moving a list
// from the dock into the scene on click forces WebKit to lay out the
// reading, the controls and the entire wheel together.
export function prepareWheel(panel,menu,picker,walk){
  const wheel=document.createElement('div')
  wheel.className='wheelFrame'
  wheel.id='destinationPicker'
  wheel.setAttribute('role','dialog')
  wheel.setAttribute('aria-modal','true')
  wheel.setAttribute('aria-hidden','true')
  wheel.setAttribute('aria-label',walk?'Choose a milestone':'Choose a level')
  wheel.innerHTML=`<div class="wheelSky" aria-hidden="true"></div>
    <svg class="wheelVessel" viewBox="-40 -40 80 80" aria-hidden="true" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"></svg>
    <div class="wheelTrack"><div class="wheelNeedle"></div></div>
    <div class="wheelActions">
      <button class="wheelCancel" aria-label="Cancel">${icon('close')}</button>
      <button class="wheelConfirm">${icon('check')} Confirm</button>
    </div>`
  const backdrop=wheel.firstElementChild
  const field=panel.querySelector('.starlight svg').cloneNode(true)
  field.removeAttribute('style')
  backdrop.append(field)
  // The unbanked hull is identical on every visit to this itinerary.
  const hull=wheel.querySelector('.wheelVessel')
  const craft=panel.querySelector(walk?'.ship':'.cab')
  const body=craft.cloneNode(true)
  body.removeAttribute('transform')
  if(walk)hull.style.color='var(--accent)'
  for(const part of [body,...body.querySelectorAll('[class]')])part.removeAttribute('class')
  hull.append(...(walk?[body]:body.children))

  const track=wheel.querySelector('.wheelTrack')
  track.append(menu)
  menu.hidden=false
  panel.append(wheel)

  // Resolve inherited row dimensions with the reading, not on the
  // first tap. Only the vehicle and picker poses depend on scrolling.
  const geometry={}
  const options=[...menu.querySelectorAll('button:enabled')]
  const current=()=>options.findIndex(b=>b.getAttribute('aria-current')==='true')
  const needle=wheel.querySelector('.wheelNeedle')
  const actions=wheel.querySelector('.wheelActions')
  const details=options.map(option=>option.querySelectorAll('data,time,small'))
  for(const option of options)option.setAttribute('aria-selected','false')
  let selected,plan,pending
  function select(i){
    if(i===selected)return
    if(selected!==undefined){
      options[selected].setAttribute('aria-selected','false')
      for(const label of details[selected])label.style.opacity=''
    }
    selected=i
    options[i].setAttribute('aria-selected','true')
    menu.setAttribute('aria-activedescendant',options[i].id)
  }
  function bearing(at){
    field.style.transform=`translateY(${(at/options.length-.5)*145}px)`
  }
  // Preserve the native snap targets. Only fold the visible rows and
  // one neighbour on each side, even on the full milestone list.
  function rows(at,visit){
    const reach=Math.ceil(geometry.hub/geometry.pitch)+1
    for(const [j,b] of options.entries()){
      const d=j-at
      if(Math.abs(d)<=reach){
        if(!b.style.willChange)b.style.willChange='transform, opacity'
        visit(b,d)
      }
      else if(b.style.opacity!=='0'||b.style.transform){
        b.style.willChange=b.style.transform=''
        b.style.opacity=0
      }
    }
  }
  function roll(at){
    bearing(at)
    rows(at,(b,d)=>Object.assign(b.style,row(d,1,geometry)))
  }
  function park(){
    select(current())
    menu.scrollTop=selected*geometry.pitch
    bearing(selected)
    plan=undefined
  }
  function measure(sky){
    const width=Math.min(780,sky.width),height=sky.height-64
    const axis=sky.width/2-width*.29
    const hub=height/2
    // Draw at the largest size to avoid enlarging a rasterised thumbnail.
    const size=Math.min(width*.35,height*.67,290)/(walk?50:80)
    const radius=size*40
    hull.style.width=hull.style.height=2*radius+'px'
    const pitch=Math.round(Math.max(48,Math.min(74,height/6)))
    wheel.style.setProperty('--pitch',pitch+'px')
    wheel.style.setProperty('--axis',axis+'px')
    wheel.style.setProperty('--hub',hub+'px')
    Object.assign(geometry,{width,axis,hub,size,radius,pitch})
  }
  // Read both moving anchors together after the camera settles. If a
  // tap interrupts a scroll, use the current positions instead.
  function layout(reverse=false){
    const sky=panel.getBoundingClientRect()
    const outer=pose(craft,sky)
    const button=picker.getBoundingClientRect()
    const {width,axis,hub,size,radius,pitch}=geometry
    const dx=button.left+button.width/2-(sky.left+sky.width/2+width*.185)
    const dy=button.top+button.height/2-(sky.top+hub)
    const scale=Math.min(1,button.height/pitch,button.width/(width*.55))
    const atStars=walk&&options[selected].hasAttribute('data-end')
    const vehicle=z=>{
      const r=1-z, x=outer.x*r+axis*z, y=outer.y*r+hub*z
      const transform=`translate(${x-radius}px,${y-radius}px) rotate(${outer.angle*r}rad) scale(${outer.size/size*r+z})`
      return {transform,opacity:atStars?z:1}
    }
    const paths=[
      [hull,[vehicle(0),vehicle(1)]],
      [track,[{transform:`translate(${dx}px,${dy}px) scale(${scale})`},{transform:'translate(0px,0px) scale(1)'}]],
      [backdrop,sample(z=>({opacity:ramp(z*2)}))],
      [actions,sample(z=>({opacity:ramp((z-.4)/.6)}))]
    ]
    for(const el of [needle,...details[selected]])paths.push([el,[{opacity:0},{opacity:1}]])
    rows(selected,(b,d)=>{
      if(d===0)Object.assign(b.style,row(0,1,geometry))
      else paths.push([b,sample(z=>row(d,ramp((z-.28)/.72),geometry))])
    })
    return paths.map(([el,frames])=>path(el,frames,reverse))
  }
  function prepare(){
    cancelAnimationFrame(pending)
    if(!plan){
      plan=layout()
      for(const {el,frames} of plan)Object.assign(el.style,frames[0])
    }
    return plan
  }
  function moved(available,scrolling=false){
    plan=undefined
    cancelAnimationFrame(pending)
    // A continuing scroll cancels this before it can build a new set
    // of effects. A tap during the scroll takes the synchronous path.
    function whenIdle(){
      if(panel.isConnected&&!panel.classList.contains('choosing'))prepare()
    }
    if(available)pending=requestAnimationFrame(scrolling?()=>{
      pending=requestAnimationFrame(whenIdle)
    }:whenIdle)
  }
  return {geometry,measure,current,park,moved,prepare,layout,select,roll,bearing,options}
}

// Keep the reading painted while the picker is modal. Making the whole
// stream inert on every tap invalidates thousands of nodes in WebKit.
// The wheel covers the sky and the reading. Guard the surrounding chrome
// and programmatic focus too, from the first pose until the last.
function guardWheel(wheel,menu){
  const guard=new AbortController()
  function outside(e){
    if(wheel.contains(e.target))return
    e.preventDefault()
    e.stopImmediatePropagation()
    if(e.type==='focus')menu.focus({preventScroll:true})
  }
  for(const type of ['focus','pointerdown','click','auxclick'])
    document.addEventListener(type,outside,{capture:true,signal:guard.signal})
  return guard
}

// The listbox travels with the close-up. Preview and current location
// stay independent until confirmation, including on a partial ascent.
export function stopWheel(panel,menu,picker,walk,itinerary,land,done){
  const {geometry,options,layout,roll,bearing}=itinerary
  const current=itinerary.current()
  const wheel=menu.closest('.wheelFrame')
  const actions=wheel.querySelector('.wheelActions')
  const hull=wheel.querySelector('.wheelVessel')
  let selected=current, closing=false, motion=[], tap
  function select(i){
    selected=i
    itinerary.select(i)
  }

  // Give every surface the same document timeline. A change of destination
  // or viewport replaces the paths, never the elapsed part of the zoom.
  function stopMotion(){
    for(const animation of motion)animation.cancel()
    motion=[]
  }
  function animate(paths,changed=false,elapsed=0){
    stopMotion()
    const ms=reduced()?0:zoomMs
    function finish(){
      for(const {el,frames} of paths)Object.assign(el.style,frames.at(closing?0:-1))
      stopMotion()
      panel.classList.remove('moving')
      if(closing)remove(true)
      else if(!tap){
        menu.scrollTop=selected*geometry.pitch
        if(selected!==current)roll(selected)
      }
    }
    if(ms<=elapsed){finish();return}
    panel.classList.add('moving')
    motion=paths.map(p=>p.animation)
    if(changed)motion.push(ignite(hull,walk).animation)
    for(const a of motion){
      a.play()
      if(elapsed)a.currentTime=elapsed
    }
    const lead=motion[0]
    lead.finished.then(()=>{if(motion[0]===lead)finish()},()=>{})
  }
  function interrupt(){
    cancelAnimationFrame(tap)
    tap=undefined
    menu.classList.remove('turning')
  }
  function pick(i){
    if(i<0||i>=options.length||closing)return
    interrupt()
    select(i)
    menu.focus({preventScroll:true})
    const {pitch}=geometry
    const from=menu.scrollTop, distance=i*pitch-from
    const start=performance.now()
    function tick(now){
      const t=clamp((now-start)/205)
      const top=from+distance*ramp(t)
      menu.scrollTop=top
      if(t<1)tap=requestAnimationFrame(tick)
      else interrupt()
      roll(top/pitch)
    }
    if(distance&&!reduced()){
      menu.classList.add('turning')
      tap=requestAnimationFrame(tick)
    }else menu.scrollTop=i*pitch
  }
  function close(commit){
    if(closing)return
    closing=true
    const {pitch}=geometry
    const elapsed=motion.length?zoomMs-motion[0].currentTime:0
    if(!tap)select(nearestStop(menu.scrollTop,pitch,options.length))
    interrupt()
    if(!commit)select(current)
    else land(options[selected])
    panel.classList.add('moving')
    menu.scrollTop=selected*pitch
    bearing(selected)
    animate(layout(true),commit&&current!==selected,elapsed)
  }
  function remove(restore=false){
    stopMotion()
    interrupt()
    panel.classList.remove('moving')
    wheel.classList.remove('stopWheel')
    panel.classList.remove('choosing')
    hull.classList.remove('wheelCraft')
    hull.querySelector('.thrusters')?.remove()
    wheel.onclick=wheel.onkeydown=null
    menu.onscroll=menu.onwheel=menu.ontouchstart=menu.onpointerdown=null
    picker.setAttribute('aria-expanded','false')
    guard.abort()
    if(restore)picker.focus({preventScroll:true})
    else {
      if(wheel.contains(document.activeElement))document.activeElement.blur()
    }
    wheel.setAttribute('aria-hidden','true')
    done()
    itinerary.park()
    itinerary.moved(true)
  }
  wheel.onclick=e=>{
    const b=e.target.closest('button')
    if(b&&menu.contains(b))pick(options.indexOf(b))
    else if(b)close(b.classList.contains('wheelConfirm'))
    else menu.focus({preventScroll:true})
  }
  const controls=[menu,...actions.querySelectorAll('button')]
  wheel.onkeydown=e=>{
    if(e.key==='Tab'){
      const step=e.shiftKey?-1:1
      const i=controls.indexOf(e.target)
      controls[(i+step+controls.length)%controls.length].focus({preventScroll:true})
    }else if(e.key==='Escape')close(false)
    else if(e.target!==menu)return
    else if(e.key==='ArrowUp')pick(selected-1)
    else if(e.key==='ArrowDown')pick(selected+1)
    else if(e.key==='Home')pick(0)
    else if(e.key==='End')pick(options.length-1)
    else if(e.key==='Enter'||e.key===' ')close(true)
    else return
    e.preventDefault()
    e.stopPropagation()
  }
  const paths=itinerary.prepare()
  picker.setAttribute('aria-expanded','true')
  panel.classList.add('moving','choosing')
  wheel.classList.add('stopWheel')
  wheel.removeAttribute('aria-hidden')
  hull.classList.add('wheelCraft')
  menu.onscroll=()=>{
    if(tap||closing||motion.length)return
    const {pitch}=geometry
    const top=menu.scrollTop
    const nearest=nearestStop(top,pitch,options.length)
    if(nearest!==selected)select(nearest)
    roll(top/pitch)
  }
  menu.onwheel=menu.ontouchstart=menu.onpointerdown=interrupt
  const guard=guardWheel(wheel,menu)
  // Apply the first pose before focus asks WebKit to resolve layout.
  animate(paths)
  menu.focus({preventScroll:true})
  return {remove,resize(){
    interrupt()
    menu.scrollTop=selected*geometry.pitch
    const elapsed=motion[0]?.currentTime??zoomMs
    hull.querySelector('.thrusters')?.remove()
    animate(layout(closing),closing&&current!==selected,elapsed)
  }}
}
