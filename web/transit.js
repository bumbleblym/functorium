// The reading keeps moving in one direction, even when the dial
// swings past its mark. Integrate a symmetric velocity ramp to keep
// the original cruise speed and leave less distance for the last frames.
export function glide(t){
  if(t>.5)return 1-glide(1-t)
  if(t>=.25)return (t-.125)*4/3
  const x=t*4
  return x**5*(7-x*(14-x*(10-2.5*x)))/3
}

const clamp=x=>Math.max(0,Math.min(1,x))
const smooth=t=>t*t*(3-2*t)
const ramp=t=>smooth(clamp(t))

// Coordinates are positions in the enabled menu, including The stars.
// The two-stop swing turns around on the next real detent, if any.
export function turn(from,to,count){
  const distance=to-from
  if(Math.abs(distance)<2)return
  const beyond=to+Math.sign(distance)
  if(Math.abs(distance)===2 && beyond>=0 && beyond<count)
    return t=>from+(beyond-from)*ramp((t-.07)/.58)+(to-beyond)*ramp((t-.65)/.25)
  return t=>from+distance*ramp((t-.07)/.78)
}

function pose(craft,sky){
  const {a,b,e,f}=craft.getScreenCTM()
  return {x:e-sky.left,y:f-sky.top,size:Math.hypot(a,b),angle:Math.atan2(b,a)}
}

export function stopWheel(panel,menu,destination,walk){
  const options=[...menu.querySelectorAll('button:enabled')].reverse()
  const from=options.findIndex(button=>button.getAttribute('aria-current')==='true')
  const to=options.indexOf(destination)
  if(from<0||to<0)return
  const turnAt=turn(from,to,options.length)
  if(!turnAt)return

  const craft=panel.querySelector(walk?'.ship':'.cab')
  const sky=panel.getBoundingClientRect()
  const start=pose(craft,sky)
  const width=Math.min(740,sky.width)
  const controls=parseFloat(getComputedStyle(panel).getPropertyValue('--dock'))
  const height=sky.height-Math.min(controls,sky.height*.36)
  const centre=[sky.width/2-width*.24,height/2]
  // Rasterise at the largest size. Enlarging a small composited SVG
  // otherwise pixelates the outline and the windows.
  const size=Math.min(width*.4,height*.76,300)/(walk?50:80)
  const radius=size*40
  const pitch=Math.max(34,Math.min(64,height/5))
  const wheel=document.createElement('div')
  wheel.className='stopWheel'
  wheel.setAttribute('aria-hidden','true')
  wheel.innerHTML=`<div class="wheelSky"></div><div class="wheelTrack">
    <div class="wheelNeedle"></div><div class="wheelRoll"></div></div>
    <svg class="wheelCraft" viewBox="-40 -40 80 80" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"></svg>`
  const skyLayer=wheel.firstElementChild
  const field=panel.querySelector('.starlight svg').cloneNode(true)
  field.removeAttribute('style')
  skyLayer.append(field)
  const roll=wheel.querySelector('.wheelRoll')
  const track=roll.parentElement
  const icon=wheel.querySelector('.wheelCraft')
  icon.style.width=icon.style.height=2*radius+'px'
  const body=craft.cloneNode(true)
  body.removeAttribute('transform')
  if(walk)icon.style.color='var(--accent)'
  for(const part of [body,...body.querySelectorAll('[class]')])part.removeAttribute('class')
  icon.append(...(walk?[body]:body.children))
  wheel.style.setProperty('--hub',centre[1]+'px')
  wheel.style.setProperty('--axis',centre[0]+'px')
  const rows=options.map(option=>{
    const row=document.createElement('div')
    row.dataset.index=option.dataset.stop??'end'
    const number=option.querySelector('data')
    if(number)row.append(number.cloneNode(true))
    const label=(option.querySelector('strong')?.firstChild??option.lastChild).textContent.trim()
    row.append(document.createTextNode(label))
    roll.append(row)
    return row
  })
  let end
  const shown=new Set()
  function draw(t){
    // Match the live hull at departure and again during the pullback.
    // In cruise the ship can bank behind the steady close-up.
    const outer=t<=.8?start:(end??=pose(craft,sky))
    // The lettering rolls at equal intervals regardless of article length.
    const at=turnAt(t)
    const edge=Math.min(t,1-t)
    const zoom=ramp(edge/.20)
    skyLayer.style.opacity=ramp(edge/.065)
    track.style.opacity=ramp((edge-.065)/.065)
    field.style.transform=`translateY(${(to>from?1:-1)*(glide(t)-.5)*150}px)`
    for(const i of shown)if(Math.abs(i-at)>3){
      rows[i].style.visibility=''
      shown.delete(i)
    }
    for(let i=Math.max(0,Math.ceil(at-3));i<=Math.min(rows.length-1,at+3);i++){
      shown.add(i)
      const row=rows[i],d=at-i
      const arc=d*.47
      const y=Math.sin(arc)*pitch/.47
      const depth=1-Math.cos(arc)
      row.style.visibility='visible'
      row.style.transform=`translate(${depth*pitch*.66}px,calc(-50% + ${y}px)) rotateX(${arc}rad) scale(${1-depth*.3})`
      row.style.opacity=(1-Math.abs(d)/3)**1.5
    }

    const x=outer.x+(centre[0]-outer.x)*zoom
    const y=outer.y+(centre[1]-outer.y)*zoom
    const scale=outer.size/size*(1-zoom)+zoom
    icon.style.transform=`translate(${x-radius}px,${y-radius}px) rotate(${outer.angle*(1-zoom)}rad) scale(${scale})`
    if(walk)icon.style.opacity=options[t<.5?from:to].hasAttribute('data-end')?zoom:1
  }
  draw(0)
  panel.append(wheel)
  // Complete the rail motion behind the wheel before the pullback.
  // This keeps the returning ship from banking through the last few
  // planets during the zoom, even on the longest route.
  return {draw,rail:t=>glide(clamp((t-.065)/(.8-.065))),remove:()=>wheel.remove()}
}
