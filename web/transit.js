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
  return t=>{
    const strength=ramp(t*8)*ramp((.58-t)*3)
    jets.setAttribute('transform',`translate(0 ${nozzle}) scale(1 ${strength})`)
    jets.style.opacity=strength
  }
}

// Reserve the native list and its sky once per itinerary. Moving a list
// from the dock into the scene on click forces WebKit to lay out the
// reading, the controls and the entire wheel together.
export function prepareWheel(panel,menu,walk){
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
  // At rest the invisible list already has the correct scroll offset.
  // Moving it as it opens forces WebKit to lay out the whole scene.
  function park(){
    menu.scrollTop=current()*geometry.pitch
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
  return {geometry,measure,options,current,park}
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
  const craft=panel.querySelector(walk?'.ship':'.cab')
  const {geometry,options}=itinerary
  const current=itinerary.current()
  const track=menu.parentElement, wheel=track.parentElement
  const backdrop=wheel.firstElementChild, field=backdrop.firstElementChild
  const needle=wheel.querySelector('.wheelNeedle')
  const actions=wheel.querySelector('.wheelActions')
  const hull=wheel.querySelector('.wheelVessel')
  let selected=current, pitch, zoom=0, closing=false, motion, tap
  let outer, width, axis, hub, size, radius, dx, dy, scale, atStars
  function layout(){
    const sky=panel.getBoundingClientRect()
    outer=pose(craft,sky)
    atStars=walk&&menu.querySelector('[aria-current=true]').hasAttribute('data-end')
    const button=picker.getBoundingClientRect()
    ;({width,axis,hub,size,radius,pitch}=geometry)
    dx=button.left+button.width/2-(sky.left+sky.width/2+width*.185)
    dy=button.top+button.height/2-(sky.top+hub)
    scale=Math.min(1,button.height/pitch,button.width/(width*.55))
  }

  function select(i){
    selected=i
    for(const [j,b] of options.entries())b.setAttribute('aria-selected',String(i===j))
    menu.setAttribute('aria-activedescendant',options[i].id)
  }

  function bearing(at){
    field.style.transform=`translateY(${(at/options.length-.5)*145}px)`
  }
  function roll(at){
    const spread=ramp((zoom-.28)/.72)
    // Leave every snap target in the scroll layout. Fold only the
    // visible rows and one neighbour past each end of the window.
    const reach=Math.ceil(hub/pitch)+1
    for(const [j,b] of options.entries()){
      const d=j-at
      if(Math.abs(d)>reach){
        if(b.style.opacity!=='0'||b.style.transform){
          b.style.transform=''
          b.style.opacity=0
        }
        continue
      }
      const dist=Math.abs(d)
      const fade=Math.max(.18,1-dist*.25)
      // Fold the edge fade into the row's own opacity. A mask on the
      // entire scrolling list requires an extra pass at device scale.
      const edge=clamp((hub-dist*pitch*spread)/(.4*hub))
      b.style.opacity=dist<.5?1:fade*spread*edge
      const depth=Math.min(1,dist/4)
      // Leave the actual scroll targets evenly spaced and snap to them.
      // Fold their contents in towards the selected name on the way out.
      b.style.transform=`translateY(${-d*pitch*(1-spread)}px) rotateX(${depth*.95}rad) scale(${1-depth*.18})`
    }
  }

  function draw(value){
    zoom=value
    backdrop.style.opacity=ramp(zoom*2)
    actions.style.opacity=ramp((zoom-.4)/.6)
    const r=1-zoom
    const x=outer.x*r+axis*zoom
    const y=outer.y*r+hub*zoom
    hull.style.transform=`translate(${x-radius}px,${y-radius}px) rotate(${outer.angle*r}rad) scale(${outer.size/size*r+zoom})`
    if(walk)hull.style.opacity=atStars?zoom:1
    track.style.transform=`translate(${dx*r}px,${dy*r}px) scale(${scale*r+zoom})`
    needle.style.opacity=zoom
    // Only the central label stays visible through the entire zoom.
    options[selected].style.setProperty('--open',zoom)
    roll(selected)
  }

  function animate(to,changed=false){
    cancelAnimationFrame(motion)
    const from=zoom
    // The first visible pose needs a new backing store on mobile WebKit.
    // Start the opening ramp on that frame, so a late first paint cannot
    // advance the label and hull part way across the screen.
    let start=to?undefined:performance.now()
    const ms=reduced()?0:480*Math.abs(to-from)
    const burn=ms&&changed?ignite(hull,walk):null
    panel.classList.add('moving')
    function tick(now){
      if(!panel.isConnected)return
      start??=now
      const t=ms?clamp((now-start)/ms):1
      draw(from+(to-from)*ramp(t))
      burn?.(t)
      if(t<1)motion=requestAnimationFrame(tick)
      else {
        panel.classList.remove('moving')
        if(closing)remove(true)
        else menu.scrollTop=selected*pitch
      }
    }
    if(ms&&to){
      draw(from)
      motion=requestAnimationFrame(tick)
    }else tick(start??performance.now())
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
    const from=menu.scrollTop, distance=i*pitch-from
    const start=performance.now()
    function tick(now){
      const t=clamp((now-start)/205)
      const top=from+distance*ramp(t)
      menu.scrollTop=top
      if(t<1)tap=requestAnimationFrame(tick)
      else interrupt()
      bearing(top/pitch)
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
    if(!tap)select(nearestStop(menu.scrollTop,pitch,options.length))
    interrupt()
    if(!commit)select(current)
    else land(options[selected])
    layout()
    panel.classList.add('moving')
    menu.scrollTop=selected*pitch
    animate(0,commit&&current!==selected)
  }
  function remove(restore=false){
    cancelAnimationFrame(motion)
    interrupt()
    panel.classList.remove('moving')
    wheel.classList.remove('stopWheel')
    panel.classList.remove('choosing')
    hull.classList.remove('wheelCraft')
    hull.querySelector('.thrusters')?.remove()
    wheel.onclick=wheel.onkeydown=null
    for(const b of options)b.style.removeProperty('--open')
    menu.onscroll=menu.onwheel=menu.ontouchstart=menu.onpointerdown=null
    picker.setAttribute('aria-expanded','false')
    guard.abort()
    if(restore)picker.focus({preventScroll:true})
    else {
      if(wheel.contains(document.activeElement))document.activeElement.blur()
      itinerary.park()
    }
    wheel.setAttribute('aria-hidden','true')
    done()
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
  layout()
  bearing(selected)
  picker.setAttribute('aria-expanded','true')
  panel.classList.add('moving','choosing')
  wheel.classList.add('stopWheel')
  wheel.removeAttribute('aria-hidden')
  hull.classList.add('wheelCraft')
  select(current)
  menu.onscroll=()=>{
    if(tap||closing||zoom!==1)return
    const top=menu.scrollTop
    const nearest=nearestStop(top,pitch,options.length)
    if(nearest!==selected)select(nearest)
    bearing(top/pitch)
    roll(top/pitch)
  }
  menu.onwheel=menu.ontouchstart=menu.onpointerdown=interrupt
  const guard=guardWheel(wheel,menu)
  // Apply the first pose before focus asks WebKit to resolve layout.
  animate(1)
  menu.focus({preventScroll:true})
  return {remove,resize(){
    interrupt()
    layout()
    menu.scrollTop=selected*pitch
    draw(zoom)
  }}
}
