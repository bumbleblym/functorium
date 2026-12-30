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

const reduced=()=>matchMedia('(prefers-reduced-motion: reduce)').matches

// The jets share the wheel craft's coordinates and rotation. The cab
// has two side rails and the ship has one nozzle between its fins.
function thrusters(hull,walk){
  const outlets=walk?[0]:[-19,19]
  const nozzle=walk?12:9
  // Cut the bright centre out of the surrounding ink. Each point
  // then fades once without compositing an intermediate nozzle image.
  const outer='M-3 0Q-5 7 0 22Q5 7 3 0Z'
  const inner='M-2 0Q-3 6 0 16Q3 6 2 0Z'
  const core='M-1 0L0 9L1 0Z'
  const flame=`<path d="${outer}${inner}" fill="color-mix(in srgb,var(--accent) 30%,transparent)"/>
    <path d="${inner}${core}"/>
    <path fill="var(--bg)" d="${core}"/>`
  hull.insertAdjacentHTML('beforeend',`<g class="nozzles" style="--nozzle:${nozzle}px" fill-opacity="0" fill-rule="evenodd" fill="var(--accent)" stroke="none">
    ${outlets.map(x=>`<g style="--outlet:${x}px">${flame}</g>`).join('')}</g>`)
  const burn=(offset,strength)=>({offset,easing:ease,'--thrust':strength})
  // Rise, hold and exhaust. After the burn the jets stay dark.
  return [hull.lastElementChild,[burn(0,0),burn(1/8,1),burn(.58-1/3,1),burn(.58,0),burn(1,0)]]
}

// Smoothstep is exactly a cubic with linear time. Effect easing drives
// the whole zoom. Each fold or fade eases within its part of that zoom.
const zoomMs=480
const cubic=(a,b)=>`cubic-bezier(${1/3},${a},${2/3},${b})`
const ease=cubic(0,1)

function apply(el,frame){
  if('opacity' in frame)el.style.opacity=frame.opacity
  if('transform' in frame)el.style.transform=frame.transform
}

function row(d,spread,{hub,pitch}){
  const dist=Math.abs(d), depth=Math.min(1,dist/4)
  const edge=clamp((hub-dist*pitch*spread)/(.4*hub))
  const opacity=dist<.5?1:Math.max(.18,1-dist*.25)*spread*edge
  // The wheel is orthographic. Project each tilted row directly onto
  // its plane so a label never needs a 3D compositing context.
  const scale=1-depth*.18
  return {opacity,transform:`translateY(${-d*pitch*(1-spread)}px) scale(${scale},${scale*Math.cos(depth*.95)})`}
}

// When a row crosses the edge, its opacity rises and then falls.
// Split the fade where its centre enters and leaves the edge band.
// Match the value and slope at the boundaries with cubic easing.
function fold(d,geometry){
  const start=.28
  const closed=row(d,0,geometry), open=row(d,1,geometry)
  const ratio=Math.abs(d)*geometry.pitch/geometry.hub
  if(ratio>=1)return []
  const move=[closed,{...closed,offset:start,easing:ease},open]
  if(ratio<=.6)return [move]
  const time=s=>.5-Math.sin(Math.asin(1-2*s)/3)
  const offset=t=>start+(1-start)*t
  const a=time(.6/ratio), b=1
  const peak=row(d,.6/ratio,geometry).opacity
  const slope=t=>6*t*(1-t)
  const rate=t=>slope(t)*(1-2*ratio*ramp(t))/.4
  const scale=(b-a)/3/(ramp(b)*clamp((1-ratio*ramp(b))/.4)-ramp(a))
  const up=cubic(0,1-a*slope(a)/(3*ramp(a)))
  const down=cubic(scale*rate(a),1-scale*rate(b))
  return [move.map(({opacity,...frame})=>frame),[
    {opacity:0},{offset:start,opacity:0,easing:up},
    {offset:offset(a),opacity:peak,easing:down},
    {offset:1,opacity:open.opacity}
  ]]
}

// Use the same radial paint as the planet's atmosphere. The two
// halves share a centre at the craft but have different horizontal
// radii. Clip them at that centre so the ink is never stacked.
function paintHalo(glow,left,right){
  const width=Math.round(left+right)
  if(width<=0)return
  glow.style.width=width+'px'
  const axis=256*Math.round(left)/width
  const [near,far]=glow.querySelectorAll('svg')
  near.setAttribute('width',axis)
  far.setAttribute('x',axis)
  far.setAttribute('width',256-axis)
}

function lightWheel(sky,shaft){
  const glow=document.createElementNS('http://www.w3.org/2000/svg','svg')
  glow.setAttribute('class','wheelGlow')
  glow.setAttribute('viewBox','0 0 256 256')
  glow.setAttribute('preserveAspectRatio','none')
  glow.innerHTML=`<defs>
    <radialGradient id="halo">
      <stop stop-color="#9952ff" stop-opacity=".26"/>
      <stop offset=".32" stop-color="#9952ff" stop-opacity=".21"/>
      <stop offset=".72" stop-color="#9952ff" stop-opacity=".06"/>
      <stop offset="1" stop-color="#9952ff" stop-opacity="0"/>
    </radialGradient>
    <circle id="aura" r="127" cy="128" fill="url(#halo)"/>
  </defs>
  <svg viewBox="-100 0 100 256" preserveAspectRatio="none"><use href="#aura"/></svg>
  <svg viewBox="0 0 127 256" preserveAspectRatio="none"><use href="#aura"/></svg>`
  if(shaft){
    const rails=document.createElement('div')
    rails.className='wheelRails'
    sky.append(rails)
  }
  sky.append(glow)
  return glow
}

// Reserve the native list and its sky once per itinerary. Moving a list
// from the dock into the scene on click forces WebKit to lay out the
// reading, the controls and the entire wheel together.
export function prepareWheel(panel,menu,picker,walk){
  const wheel=document.createElement('div')
  wheel.className='wheelFrame'
  wheel.id='destinationPicker'
  wheel.setAttribute('role','dialog')
  wheel.setAttribute('aria-hidden','true')
  wheel.setAttribute('aria-label',walk?'Choose a milestone':'Choose a level')
  // Only the hull and jets use this texture. Allow room for the
  // fins or side nozzles and keep rotation about the vehicle origin.
  const halfWidth=walk?18:26
  wheel.innerHTML=`<div class="wheelSky" aria-hidden="true"></div>
    <svg class="wheelVessel" viewBox="-${halfWidth} -40 ${2*halfWidth} 80" aria-hidden="true" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"></svg>
    <div class="wheelTrack"><div class="wheelNeedle"></div></div>
    <div class="wheelActions">
      <button class="wheelCancel" aria-label="Cancel">${icon('close')}</button>
      <button class="wheelConfirm">${icon('check')} Confirm</button>
    </div>`
  const backdrop=wheel.firstElementChild
  const glow=lightWheel(backdrop,!walk)
  const field=panel.querySelector('.starlight svg').cloneNode(true)
  field.removeAttribute('style')
  // Each star is a single fill. Bake its dimming into the paint so the
  // wheel only has to composite the fading sky, not individual stars.
  for(const star of field.children){
    star.setAttribute('fill-opacity',.26*star.getAttribute('fill-opacity'))
  }
  glow.before(field)
  // The unbanked hull is identical on every visit to this itinerary.
  const hull=wheel.querySelector('.wheelVessel')
  const craft=panel.querySelector(walk?'.ship':'.cab')
  const body=craft.cloneNode(true)
  body.removeAttribute('transform')
  // Both journeys fade the same full sky. Give WebKit one surface
  // for the stars and halo before the first tap. The much smaller
  // craft can join it when the close-up begins.
  backdrop.classList.add('prepared')
  if(walk)hull.style.color='var(--accent)'
  for(const part of [body,...body.querySelectorAll('[class]')])part.removeAttribute('class')
  hull.append(...(walk?[body]:body.children))

  const jets=thrusters(hull,walk)
  const track=wheel.querySelector('.wheelTrack')
  track.append(menu)
  menu.hidden=false
  panel.after(wheel)

  // Resolve inherited row dimensions with the reading, not on the
  // first tap. Only the vehicle and picker poses depend on scrolling.
  const geometry={}
  const options=[...menu.querySelectorAll('button:enabled')]
  const current=()=>options.findIndex(b=>b.getAttribute('aria-current')==='true')
  const needle=wheel.querySelector('.wheelNeedle')
  const actions=wheel.querySelector('.wheelActions')
  const details=options.map(option=>option.querySelectorAll('data,time,small'))
  for(const option of options){
    option.setAttribute('aria-selected','false')
    option.style.opacity=0
  }
  let selected,outer,reveal
  let first=0,last=-1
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
  // Preserve all native snap targets. Fold only rows that reach
  // the open wheel. Rows beyond the rim would fade in from zero
  // and back out, first needing a texture mid-zoom on return.
  function retain(at,to=at){
    const {reach}=geometry
    const left=Math.max(0,Math.ceil(Math.min(at,to)-reach))
    const right=Math.min(options.length-1,Math.floor(Math.max(at,to)+reach))
    for(let i=first;i<=last;i++){
      if(i<left||i>right){
        options[i].classList.remove('inReach')
        options[i].style.transform=''
        options[i].style.opacity=0
      }
    }
    for(let i=left;i<=right;i++){
      if(i<first||i>last)options[i].classList.add('inReach')
    }
    first=left
    last=right
  }
  function rows(at,visit){
    for(let i=first;i<=last;i++)visit(options[i],i-at)
  }
  // Reserve both rims once for a short roll. For a keyboard jump
  // beyond the next window keep the sliding range bounded as usual.
  function reserve(at,to){
    if(Math.abs(to-at)>2*geometry.reach)return false
    retain(at,to)
    return true
  }
  function roll(at,reserved=false){
    bearing(at)
    if(!reserved)retain(at)
    rows(at,(b,d)=>Object.assign(b.style,row(d,1,geometry)))
  }
  // The row curves depend on pitch and distance from the parked
  // selection. Leave their prepared animations idle until the first tap.
  function curves(d){
    const {folds}=geometry
    if(!folds.has(d))folds.set(d,fold(d,geometry))
    return folds.get(d)
  }
  // The hull and track start at the current scroll pose. All fades
  // have known endpoints, even before the first tap on the picker.
  const prepare=(el,frames)=>new Animation(
    new KeyframeEffect(el,frames,{duration:zoomMs,fill:'both',easing:ease}),document.timeline)
  function dissolve(el,frames=[{opacity:0},{opacity:1}]){
    return [el,frames,prepare(el,frames)]
  }
  // Stay translucent throughout the zoom. A fully opaque second half
  // makes the compositor uncover the entire reading midway back.
  // The controls follow the reverse curve. Neither surface leaves
  // the composition while the vehicle is still in flight.
  const fade=(a,b)=>[{opacity:0,easing:cubic(a,b)},{opacity:1}]
  const fades=[dissolve(backdrop,fade(.85,.9)),
    dissolve(actions,fade(.1,.15)),dissolve(needle)]
  const labels=new Map()
  function labelFades(){
    if(!labels.has(selected))labels.set(selected,Array.from(details[selected],el=>dissolve(el)))
    return labels.get(selected)
  }
  const parked=new Map()
  let prepared,curvesAtRest
  function park(){
    select(current())
    // These ink levels belong to the folded pose. Apply them with
    // the rows so the first tap only positions the two moving objects.
    for(const [el,frames] of [...fades,...labelFades()])apply(el,frames[0])
    menu.scrollTop=selected*geometry.pitch
    bearing(selected)
    // Cancelling leaves the selection and all its row paths unchanged.
    const changed=prepared!==selected||curvesAtRest!==geometry.folds
    if(changed)parked.clear()
    retain(selected)
    rows(selected,(b,d)=>{
      apply(b,row(d,0,geometry))
      if(changed&&d)for(const path of curves(d))
        parked.set(path,prepare(b,path))
    })
    prepared=selected
    curvesAtRest=geometry.folds
  }
  function measure(sky){
    const width=Math.min(780,sky.width),height=sky.height-64
    const axis=sky.width/2-width*.29
    const hub=height/2
    const left=axis+sky.left
    wheel.style.setProperty('--edge',sky.left+'px')
    if(geometry.axis!==axis||geometry.width!==width||geometry.left!==left)paintHalo(glow,left,width*.2)
    // Keep all four edges on whole pixels as the sky fades.
    const halo=Math.round(Math.min(sky.height*.62,480))
    glow.style.height=halo+'px'
    glow.style.top=Math.round(hub-halo/2)+'px'
    // Draw at the largest size to avoid enlarging a rasterised thumbnail.
    const size=Math.min(width*.35,height*.67,290)/(walk?50:80)
    hull.style.width=2*halfWidth*size+'px'
    hull.style.height=80*size+'px'
    const pitch=Math.round(Math.max(48,Math.min(74,height/6)))
    wheel.style.setProperty('--pitch',pitch+'px')
    wheel.style.setProperty('--axis',axis+'px')
    wheel.style.setProperty('--hub',hub+'px')
    // The selector grows from the bottom, so this edge stays fixed
    // even when the level button is folded into Key.
    const box=picker.getBoundingClientRect()
    const button={x:box.left+box.width/2-sky.left,y:box.bottom-sky.top,
      height:picker.offsetHeight,width:box.width}
    // Keep the rim neighbour folded at rest even when its centre
    // lands just outside the viewport on a short phone.
    const reach=Math.ceil(hub/pitch)
    const folds=hub===geometry.hub&&pitch===geometry.pitch?geometry.folds:new Map()
    Object.assign(geometry,{width,left,axis,hub,size,pitch,reach,button,
      dx:button.x-sky.width/2-width*.185,folds})
  }
  // The camera projects the craft on every move. A tap during a scroll
  // starts at that pose without measuring the scene or scheduling work.
  function project(craft,visible){
    outer=craft
    reveal=visible
  }
  function layout(opening=false){
    const {width,axis,hub,size,pitch,dx,button}=geometry
    const height=button.height*(walk?1:reveal)
    const dy=button.y-height/2-hub
    const scale=Math.min(1,height/pitch,button.width/(width*.55))
    const atStars=walk&&options[selected].hasAttribute('data-end')
    const vehicle=(x,y,angle,scale,opacity)=>({
      transform:`translate(${x-halfWidth*size}px,${y-40*size}px) rotate(${angle}rad) scale(${scale})`,
      opacity
    })
    const paths=[
      [hull,[vehicle(outer.x,outer.y,outer.angle,outer.size/size,atStars?0:1),vehicle(axis,hub,0,1,1)]],
      [track,[{transform:`translate(${dx}px,${dy}px) scale(${scale})`},{transform:'translate(0px,0px) scale(1)'}]],
    ]
    if(opening)for(const [el,frames] of paths)apply(el,frames[0])
    paths.push(...fades,...labelFades())
    if(!opening)retain(selected)
    rows(selected,(b,d)=>{
      if(d===0){
        if(!opening)apply(b,row(0,1,geometry))
        return
      }
      for(const frames of curves(d)){
        const ready=parked.get(frames)
        paths.push([b,frames,ready?.effect.target===b?ready:undefined])
      }
    })
    return paths
  }
  return {geometry,measure,current,park,project,layout,select,reserve,roll,bearing,options,jets,backdrop}
}

// The picker covers the sky and reading. Both headers stay interactive.
// Using inert on the whole stream would restyle thousands of nodes on
// every opening in WebKit. Hide the covered siblings from assistive
// technology and intercept their activation within the reading pane.
function guardWheel(wheel,menu,cancel){
  const guard=new AbortController()
  // Keyboard focus can be on either header or the page itself. Escape
  // belongs to the open wheel, while list navigation stays local.
  document.addEventListener('keydown',e=>{
    if(e.key!=='Escape')return
    e.preventDefault()
    e.stopPropagation()
    cancel()
  },{capture:true,signal:guard.signal})
  const covered=[...wheel.parentElement.children].filter(el=>el!==wheel)
  function outside(e){
    e.preventDefault()
    e.stopImmediatePropagation()
    if(e.type==='focus')menu.focus({preventScroll:true})
  }
  for(const el of covered){
    el.setAttribute('aria-hidden','true')
    for(const type of ['focus','pointerdown','click','auxclick'])
      el.addEventListener(type,outside,{capture:true,signal:guard.signal})
  }
  return ()=>{
    guard.abort()
    for(const el of covered)el.removeAttribute('aria-hidden')
  }
}

// The listbox travels with the close-up. Preview and current location
// stay independent until confirmation, including on a partial ascent.
export function stopWheel(panel,menu,picker,walk,itinerary,land,done){
  const {geometry,options,layout,roll,bearing,jets}=itinerary
  const current=itinerary.current()
  const wheel=menu.closest('.wheelFrame')
  const actions=wheel.querySelector('.wheelActions')
  const hull=wheel.querySelector('.wheelVessel')
  let selected=current, closing=false, motion=[], tap
  function select(i){
    if(selected===i)return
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
      // Snap a gesture during opening before any style changes. A scroll
      // write after restoring snap forces layout even at the same offset.
      const settling=!closing&&!tap
      if(settling && menu.scrollTop!==selected*geometry.pitch)
        menu.scrollTop=selected*geometry.pitch
      // roll writes the open pose once, including both rim neighbours.
      for(const [el,frames] of paths){
        if(settling && el.parentElement===menu)continue
        apply(el,frames.at(closing?0:-1))
      }
      stopMotion()
      // Restore even the unanimated rim neighbour before turning
      // snap back on. A folded target can steal the centre.
      if(settling)roll(selected)
      panel.classList.remove('moving')
      if(closing)remove(true)
    }
    if(ms<=elapsed){finish();return}
    const direction=closing?'reverse':'normal'
    const origin=document.timeline.currentTime-elapsed
    if(changed)jets[0].classList.add('thrusters')
    function run([el,frames,ready],burn=false){
      const animation=ready??new Animation(new KeyframeEffect(el,frames,{
        duration:ms,fill:'both',direction:burn?'normal':direction,easing:burn?'linear':ease
      }),document.timeline)
      if(ready&&ready.effect.getTiming().direction!==direction)ready.effect.updateTiming({direction})
      animation.startTime=origin
      motion.push(animation)
    }
    for(const path of paths)run(path)
    if(changed)run(jets,true)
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
    // Read the snap position before changing selection or focus. Either
    // change can make a subsequent scroll read resolve layout mid-tap.
    // A delayed click handler can run after the next frame's timestamp.
    // Measure the roll from the same clock as its animation callbacks.
    const start=document.timeline.currentTime
    const {pitch}=geometry
    const from=menu.scrollTop, distance=i*pitch-from
    interrupt()
    select(i)
    if(document.activeElement!==menu)menu.focus({preventScroll:true})
    const moving=distance!==0&&!reduced()
    const reserved=moving&&itinerary.reserve(from/pitch,i)
    function tick(now){
      const t=clamp((now-start)/205)
      const top=from+distance*ramp(t)
      menu.scrollTop=top
      if(t<1)tap=requestAnimationFrame(tick)
      else interrupt()
      roll(top/pitch,reserved&&t<1)
    }
    if(moving){
      menu.classList.add('turning')
      tap=requestAnimationFrame(tick)
    }else menu.scrollTop=i*pitch
  }
  function close(commit){
    if(closing)return
    closing=true
    const {pitch}=geometry
    const elapsed=motion.length?zoomMs-motion[0].currentTime:0
    const top=menu.scrollTop
    if(!tap)select(nearestStop(top,pitch,options.length))
    interrupt()
    if(!commit)select(current)
    // A scroll write forces layout. Snap a partial roll before updating
    // the reading, and leave an already centred native list alone.
    if(top!==selected*pitch)menu.scrollTop=selected*pitch
    if(commit)land(options[selected])
    panel.classList.add('moving')
    bearing(selected)
    animate(layout(),commit&&current!==selected,elapsed)
  }
  function remove(restore=false){
    stopMotion()
    interrupt()
    panel.classList.remove('moving')
    wheel.classList.remove('stopWheel')
    panel.classList.remove('choosing')
    hull.classList.remove('wheelCraft')
    itinerary.backdrop.classList.remove('prepared')
    jets[0].classList.remove('thrusters')
    wheel.onclick=wheel.onkeydown=null
    menu.onscroll=menu.onwheel=menu.ontouchstart=menu.onpointerdown=null
    picker.setAttribute('aria-expanded','false')
    unguard()
    if(restore)picker.focus({preventScroll:true})
    else {
      if(wheel.contains(document.activeElement))document.activeElement.blur()
    }
    wheel.setAttribute('aria-hidden','true')
    done()
    itinerary.park()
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
      // Shift+Tab from the list returns to the preceding header.
      // Tab after Confirm skips the reading below the picker.
      if(i+step<0)return
      const next=controls[i+step]??document.querySelector('.top a')
      next.focus({preventScroll:true})
    }else if(e.target!==menu)return
    else if(e.key==='ArrowUp')pick(selected-1)
    else if(e.key==='ArrowDown')pick(selected+1)
    else if(e.key==='Home')pick(0)
    else if(e.key==='End')pick(options.length-1)
    else if(e.key==='Enter'||e.key===' ')close(true)
    else return
    e.preventDefault()
    e.stopPropagation()
  }
  const paths=layout(true)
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
  const unguard=guardWheel(wheel,menu,()=>close(false))
  // Apply the first pose before focus asks WebKit to resolve layout.
  animate(paths)
  menu.focus({preventScroll:true})
  return {remove,resize(){
    interrupt()
    menu.scrollTop=selected*geometry.pitch
    const elapsed=motion[0]?.currentTime??zoomMs
    jets[0].classList.remove('thrusters')
    animate(layout(),closing&&current!==selected,elapsed)
  }}
}
