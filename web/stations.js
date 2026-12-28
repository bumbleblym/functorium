import issued from './planets.json' with { type: 'json' }

// Profile silhouettes live in the scenery layer, separate from the shaft.
const icons={
 bird:'M2 16L9 17Q16 10 25 14L30 12L35 14L30 15Q26 20 19 20L14 27L16 20L9 19L2 21L6 18Z M12 16Q8 7 3 5Q14 5 21 14',
 cloud:'M9 23a5 5 0 1 1 0-10 8 8 0 0 1 15-2 6 6 0 0 1 3 12ZM6 27H17M20 27H25',
 plane:'M2 8H6L12 15H26Q30 15 34 19Q33 21 27 21H21L11 26H7L13 21H8L2 17H5ZM17 12L13 9H9L14 15M25 18H26M21 18H22M17 18H18',
 satellite:'M12 14L20 8L26 16L18 22ZM15 10L10 3L3 8L8 15ZM24 21L29 28L36 23L31 16ZM11 19A7 7 0 0 0 18 27ZM12 25L7 29M7 25L11 30',
 meteor:'M2 5Q16 7 29 19M11 12Q20 14 26 20M29 16L31 20L35 22L31 24L29 29L27 24L22 22L27 20Z'
}
const trace='stroke="currentColor" fill="none" stroke-linejoin="round" stroke-linecap="round"'
export const symbols='<svg class="stationSymbols" aria-hidden="true">'+Object.entries(icons).map(([k,d])=>
  '<symbol id="sky-'+k+'" viewBox="0 0 36 32"><path '+trace+' stroke-width="1.65" d="'+d+'"/></symbol>').join('')+'</svg>'
export function dock(row){
  return `<svg class="skyNode" aria-hidden="true" data-dock="module" data-status="${row.status}" viewBox="0 0 40 40" ${trace} stroke-width="1.6">
    <path fill="var(--bg)" d="M15 3H25V9H15ZM15 31H25V37H15ZM9 9H31L36 15V25L31 31H9L4 25V15Z"/>
    <path d="M11 13H29V27H11ZM20 13V27M6 18V22M34 18V22"/>
    <path stroke-width="2.5" d="M16 17V19M24 17V19"/></svg>`
}
const range=(n,fn)=>Array.from({length:n},(_,i)=>fn(i)).join('')
// Fixed integer arithmetic keeps every detail stable through builds and
// insertion of new stops. Coordinates do not encode editorial metadata.
function seed(key){
  let n=2166136261
  for(const ch of key)n=Math.imul(n^ch.codePointAt(0),16777619)
  return ()=>((n=Math.imul(n,1664525)+1013904223)>>>0)/4294967296
}
const random=seed('deep sky')
const stars=range(354,()=>`<circle cx="${(random()*100).toFixed(2)}%" cy="${(random()*100).toFixed(2)}%" r="${random()<.09?1.38:.66}" opacity="${(.2+random()*.8).toFixed(2)}"/>`)
const scenery=Object.keys(icons).map((kind,i)=>
  `<div class="scenery" aria-hidden="true" data-sky="${i}">${range(2,j=>
    `<div class="flypast ${kind}${(i+j)%2?' reverse':''}" style="--height:${j?69-i*4:21+i*3}%;--delay:${j?-2:-6}s">
      <svg viewBox="0 0 36 32"><use href="#sky-${kind}"/></svg></div>`)}</div>`).join('')
const planet=home=>`<svg class="planet" ${home?`data-planet="${issued[home]}"`:''} preserveAspectRatio="none" viewBox="-500 -120 1000 300" aria-hidden="true" ${trace}>
  <defs><radialGradient id="air"><stop offset=".94" stop-color="currentColor" stop-opacity=".03"/>
  <stop offset=".956" stop-color="currentColor" stop-opacity=".26"/><stop offset="1" stop-color="currentColor" stop-opacity="0"/></radialGradient>
  <linearGradient id="earth" x2="0" y2="1"><stop stop-color="currentColor" stop-opacity=".23"/><stop offset=".86" stop-color="currentColor" stop-opacity="0"/></linearGradient>
  <clipPath id="limb"><circle cy="920" r="920"/></clipPath></defs>
  <circle cy="920" r="963" fill="url(#air)" stroke="none"/>
  <path d="M-490 131A942 942 0 0 1 490 131" opacity=".24" stroke-dasharray="1 5"/>
  <g clip-path="url(#limb)"><rect x="-500" width="1000" height="180" stroke="none" fill="var(--bg)"/>
    <rect x="-500" width="1000" height="180" stroke="none" fill="url(#earth)"/>
    <g stroke-width=".6" opacity=".34">${range(19,i=>`<path d="M${(i-9)*54} -10Q${(i-9)*73} 90 ${(i-9)*75} 200"/>`)}
    ${range(12,i=>`<path d="M-500 ${145+i*i*1.4}Q0 ${-145+i*i*1.37} 500 ${145+i*i*1.4}"/>`)}</g>
  </g><circle cy="920" r="920" stroke-width="1.6"/>
  ${home?`<path class="pad" fill="var(--bg)" stroke-width="2" d="M-47 0H47L55 7H-55Z"/>`:
  `<g fill="var(--bg)"><path d="M-38 1H38L33-3H-33ZM-24-3L-3-61H3L24-3ZM-10-3L-3-79H3L10-3Z"/>
  <path d="M-6-19H6L-5-31H5L-4-43H4L-3-54H3M-14-3V-10H14V-3M-32-3L-5-39M32-3L5-39"/></g>`}
</svg>`
export function sky(home){
  return `<svg class="starlight" aria-hidden="true" fill="currentColor">${stars}</svg>
    ${planet(home)}${home?'':scenery}`
}
export function elevator(){
  return `<div class="cable"></div><svg class="cab" viewBox="-28 -48 56 96" ${trace} aria-hidden="true">
    <path d="M-6-26V-35H6V-26M-6 26V35H6V26M-2-46H2M-2 46H2"/>
    <path fill="var(--bg)" stroke-width="1.6" d="M-14 20V-20L-5-30H5L14-20V20L5 30H-5Z"/>
    <path d="M-14-13H14M-14 13H14M-8 22H8M-8-22H8M-19 9V-9M19 9V-9"/>
    <path stroke="var(--accent)" stroke-width="2" d="M-6 5L0-1L6 5M-6-2L0-8L6-2"/></svg>`
}

export function course(stops){
  let y=0
  return stops.map(({id},i)=>{
    const next=seed('orbit/'+id)
    if(i)y-=104+Math.round(next()*30)
    return [(i%2?1:-1)*(19+Math.round(next()*7)),y]
  })
}

export function duration(distance,height){
  // Both ordinary hops and dissolves finish within three seconds.
  const screens=Math.abs(distance)/Math.max(1,height)
  return Math.min(3000,900+380*screens)
}
export function ease(x){
  if(x>.5)return 1-ease(1-x)
  if(x>=.25)return (x-.125)*4/3
  const t=4*x
  return t*t*t*(1-t/2)/3
}
// For long jumps spend 480 ms dissolving between the ends of two
// three-screen stretches. No intervening screen needs to be rendered.
export function passage(distance,height,t){
  const reach=3*height*Math.sign(distance)
  if(Math.abs(distance)<=6*height)return {offset:distance*ease(t)}
  const leg=.42
  if(t<leg)return {offset:reach*ease(t/leg)}
  if(t>1-leg)return {offset:distance-reach*ease((1-t)/leg)}
  return {offset:distance-reach,from:reach,opacity:1-ease((t-leg)/(1-2*leg))}
}
// The pad and the bottoms of consecutive landings are the waypoints.
// Follow the whole intervening scroll distance, even across a long article.
// Allow for pixel rounding at the ends of a programmatic jump.
export function bearing(offsets){
  const i=Math.max(0,offsets.findLastIndex(y=>y<=1))
  if(offsets[i]>=-1||i===offsets.length-1)return i
  return i-offsets[i]/(offsets[i+1]-offsets[i])
}
// The vocabulary is discrete so that a planet is recognisable at rail
// size. Planet size and drawing order never establish distinctness.
const bodies=[
  '<circle r="19"/>',
  '<ellipse rx="22" ry="18"/>',
  '<polygon points="-20,-3 -12,-16 3,-20 15,-13 20,4 11,18 -6,17 -17,10"/>'
]
const surfaces=[
  '<path stroke-width="3" d="M-12-4Q-10-10-4-12"/>',
  '<path stroke-width="5" d="M-15-3Q0 4 15-3"/>',
  '<circle cx="-7" cy="-6" r="5"/><circle cx="6" cy="5" r="6"/><circle cx="9" cy="-8" r="2"/>',
  '<path stroke-width="2.5" d="M-12-10Q0-6 12-10M-16-3Q0 1 16-3M-14 5Q0 10 14 5"/>',
  '<path fill="currentColor" d="M-12-6L-6-12L5-13L11-7L3-3L5 3L-4 13L-5 3Z"/>'
]
const orbits=[[],[28],[-28],[0,0]]
const ringStep=1+Math.max(...orbits.map(r=>r.length))
// Persist new slots with node build.mjs --planets. Keep even retired
// milestones' slots reserved. A batch of new IDs has no preferred order.
export function allocate(stops,known=issued){
  const slots=new Map(Object.entries(known))
  let next=1+Math.max(-1,...slots.values())
  for(const id of stops.map(s=>s.id).sort())if(!slots.has(id))slots.set(id,next++)
  return Object.fromEntries(slots)
}
// Encode the permanent slot. The surface is a check digit: a change in
// one of the three digits changes it too. Higher places extend *both*
// the moon and ring counts.
export function world(id,slots=issued){
  const index=slots[id]
  const shape=index%bodies.length
  const orbit=Math.floor(index/bodies.length)%orbits.length
  const row=Math.floor(index/(bodies.length*orbits.length))
  const band=Math.floor(row/surfaces.length)
  const moons=(row+shape+orbit)%surfaces.length+band*surfaces.length
  const body=bodies[shape],surface=surfaces[(shape+orbit+moons)%surfaces.length]
  const rings=orbits[orbit].concat(Array(band*ringStep).fill(0))
  const hoop=side=>rings.map((tilt,i)=>{
    const r=33-12*i/rings.length
    return `<path transform="rotate(${tilt})" stroke-width="2.4" d="M-${r} 0A${r} ${9-8*i/rings.length} 0 0 ${side} ${r} 0"/>`
  }).join('')
  // Spread satellites along two polar arcs, clear of the rings.
  const moon=i=>{
    const side=i%2?-1:1,n=Math.ceil((moons-i%2)/2)
    const x=side*34*((Math.floor(i/2)+.5)/n-.5)
    return `<circle cx="${x}" cy="${side*Math.sqrt(33**2-x*x)}" r="${Math.min(4.6,14/n)}"/>`
  }
  return `<g class="world" stroke-width="2.5">
    ${hoop(1)}<g class="crust" fill="var(--bg)">${body}</g>
    <g class="surface" transform="scale(1 ${body===bodies[1] ? .85 : 1})">${surface}</g>
    ${hoop(0)}
    <g class="moons" fill="currentColor" stroke="none">${range(moons,moon)}</g>
  </g>`
}
export function road(stops,points){
  const slots=allocate(stops)
  return `<svg class="starMap" viewBox="-110 -275 220 550" ${trace} aria-hidden="true">
    <g class="chartStars"><path class="trail" stroke="var(--accent)" stroke-dasharray="3 6" stroke-width="2.5"/>
    ${stops.map(({id},i)=>{
      const [x,y]=points[i]
      return `<g data-star="${i}" data-planet="${slots[id]}" transform="translate(${x+Math.sign(x)*48} ${y})">${world(id,slots)}</g>`
    }).join('')}</g>
    <g class="wanderer">
      <g class="ship" fill="var(--bg)" stroke-width="2.8">
        <path class="exhaust" d="M-3 13L0 23L3 13"/>
        <path class="fins" fill="currentColor" d="M-6 0Q-14 3-14 14L-6 9H6L14 14Q14 3 6 0Z"/>
        <path d="M0-22Q-12-10-6 10H6Q12-10 0-22Z"/>
        <circle cy="-5" r="3.6" fill="currentColor" stroke="none"/>
      </g>
    </g></svg>`
}
export function navigate(svg,points,progress){
  // Lift off from the centre. Each cubic has vertical tangents at the
  // waypoints and linear altitude. Split the active cubic at t (de
  // Casteljau), so its prefix, tip and tangent all describe the same flight.
  let x=0,y=140,angle=0,path=`M${x},${y}`
  for(let j=0;j<progress;j++){
    const [a,b]=points[j],t=Math.min(1,progress-j)
    const dx=a-x,dy=b-y
    path+=` C${x},${y+dy*t/3} ${x+dx*t*t},${y+2*dy*t/3}`
    x+=dx*t*t*(3-2*t)
    y+=dy*t
    angle=Math.atan2(6*t*(1-t)*dx,-dy)*180/Math.PI
    path+=` ${x},${y}`
  }
  const chart=svg.querySelector('.chartStars')
  const shift=progress<1?0:-y
  chart.setAttribute('transform',`translate(0 ${shift})`)
  chart.querySelector('.trail').setAttribute('d',path)
  svg.querySelector('.wanderer').setAttribute('transform',
    `translate(${x} ${y+shift}) scale(${1+2*Math.max(0,1-progress)})`)
  svg.querySelector('.ship').setAttribute('transform',`rotate(${angle})`)
}
