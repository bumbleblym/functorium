import modules from './modules.json' with { type: 'json' }
import issued from './planets.json' with { type: 'json' }

// Profile silhouettes live in the scenery layer, separate from the shaft.
const icons={
 bird:['M2 16L9 17Q16 10 25 14L30 12L35 14L30 15Q26 20 19 20L14 27L16 20L9 19L2 21L6 18Z','M12 16Q8 7 3 5Q14 5 21 14'],
 cloud:['M9 23a5 5 0 1 1 0-10 8 8 0 0 1 15-2 6 6 0 0 1 3 12Z','M6 27H17','M20 27H25'],
 plane:['M2 8H6L12 15H26Q30 15 34 19Q33 21 27 21H21L11 26H7L13 21H8L2 17H5Z','M17 12L13 9H9L14 15','M25 18H26','M21 18H22','M17 18H18'],
 satellite:['M12 14L20 8L26 16L18 22Z','M15 10L10 3L3 8L8 15Z','M24 21L29 28L36 23L31 16Z','M11 19A7 7 0 0 0 18 27Z','M12 25L7 29','M7 25L11 30'],
 meteor:['M1 16H23','M9 12L21 14','M9 20L21 18','M29 10L31 14L35 16L31 18L29 22L27 18L23 16L27 14Z']
}
const trace='stroke="currentColor" fill="none" stroke-linejoin="round" stroke-linecap="round"'
// Keep disconnected strokes separate on first paint, including a
// destination reached through the wheel while the sky is still fading.
export const symbols='<svg class="stationSymbols" aria-hidden="true">'+Object.entries(icons).map(([k,lines])=>
  `<symbol id="sky-${k}" viewBox="0 0 36 32" ${trace} stroke-width="1.65">${lines.map(d=>`<path d="${d}"/>`).join('')}</symbol>`).join('')+'</svg>'
// A hull and its window identify the kind even without the side fittings.
// The legend and the devices on the shaft share the same drawings.
const hulls={
  Observation:['M0-14A14 14 0 1 1 0 14A14 14 0 1 1 0-14Z','M0-7A7 7 0 1 1-7 0A7 7 0 0 1 0-7M0-2V2'],
  Law:['M-10-13H10L14-9V9L10 13H-10L-14 9V-9Z','M-6-3H6M-6 3H6'],
  Class:['M0-16L14-8V8L0 16L-14 8V-8Z','M-6-3L0-6L6-3V3L0 6L-6 3ZM-6-3L0 0L6-3M0 0V6'],
  Implication:['M-14-9H0V-15L16 0L0 15V9H-14Z','M-7 0H6M1-5L6 0L1 5'],
  Separator:['M-14-14H14L8 0L14 14H-14L-8 0Z','M0-2L-5-7M0-2L5-7M0 2L-5 7M0 2L5 7'],
  Parallel:['M-9-15H14L9-2H-14ZM-9 2H14L9 15H-14Z','M-5-8H5M-5 8H5'],
  LawClaim:['M-14-13H14L11 0L14 13H-14L-11 0Z','M-6-3H6M-6 3H6M0-7V7'],
  ClassErratum:['M-14-13H14V2Q14 11 0 17Q-14 11-14 2Z','M-6 6L6-6M-6-5H-5M5 5H6'],
  LawErratum:['M-14-13H6L14-5V13H-14Z','M-6 6L6-6M-6-5H-5M5 5H6']
}
// Aim for different silhouettes and amounts of ink at phone size:
// grid, round instrument, solid fins, open fork.
const fittings={
  Proved:'M21-12H37V12H21ZM29-12V12M21-4H37M21 4H37',
  Checked:'M29-9A9 9 0 1 1 29 9A9 9 0 0 1 29-9ZM25 0L28 3L33-3',
  Argued:'M22-1L36-12V-1ZM22 2H36V12Z',
  Conjectured:'M21 0H28M34-11L26 0L34 11M32-11H36M32 11H36'
}
const hull=kind=>{
  const [outline,window]=hulls[kind]
  return `<path class="hull" fill="var(--bg)" d="${outline}"/><path d="${window}"/>`
}
export const statuses=Object.keys(fittings)
const fitting=(status,transform='')=>
  `<path class="fitting" transform="${transform}" fill="${status==='Argued'?'currentColor':'var(--bg)'}" d="${fittings[status]}"/>`
const badge='<path class="rediscovery" fill="currentColor" stroke="var(--bg)" d="M18-33L20-26L27-24L20-22L18-15L16-22L9-24L16-26Z"/>'

// Choose two end pieces and a pose for the arms. Any two assignments
// differ in at least two of these three features, even among findings
// with exactly the same hull, status and rediscovery marking.
const caps=[
  'M-7-10V-20A7 7 0 0 1 7-20V-10ZM-7-19H7',
  'M-4-10V-26H4V-10ZM-8-26H8M-10-21H10',
  'M-4-10V-19H4V-10ZM-12-25H12V-19H-12ZM-5-25V-19M5-25V-19',
  'M-8-10V-24H-3V-17H3V-24H8V-10ZM-5-24V-29M5-24V-29',
  'M-9-10V-18L0-29L9-18V-10ZM-8-18H8',
  'M-4-10V-21H4V-10ZM-11-21H11L6-27H-6ZM0-27V-31'
]
const poses=[[0,0],[-7,-7],[7,7],[-7,7],[7,-7],[0,8]]
const fleets=new WeakMap()
const moduleGroup=r=>r.kind+'/'+r.status
// Only new findings compete for free slots. Each hull and fitting has
// its own pool, including the slots of any findings since retired.
export function allocateModules(rows,known=modules){
  const result={...known}
  const capacity=caps.length**2
  for(const [group,batch] of Map.groupBy(rows.values(),moduleGroup)){
    const slots=new Map(Object.entries(known[group]??{}))
    const taken=new Set(slots.values())
    if(taken.size!==slots.size || [...taken].some(n=>!Number.isInteger(n)||n<0||n>=capacity))
      throw Error('Invalid module reservations for '+group)
    for(const r of batch.sort((a,b)=>a.id<b.id?-1:a.id>b.id?1:0)){
      if(slots.has(r.id))continue
      if(taken.size===capacity)throw Error('More module designs needed for '+group)
      const random=seed(JSON.stringify([r.floor,r.universe,r.stance,r.subject,r.id]))
      let slot=Math.floor(random()*capacity)
      while(taken.has(slot))slot=(slot+1)%capacity
      taken.add(slot)
      slots.set(r.id,slot)
    }
    result[group]=Object.fromEntries(slots)
  }
  return result
}
export function dock(row,rows=new Map([[row.id,row]])){
  if(!fleets.has(rows))fleets.set(rows,allocateModules(rows))
  const slot=fleets.get(rows)[moduleGroup(row)][row.id]
  const top=slot%caps.length, bottom=Math.floor(slot/caps.length)
  const arms=poses[(top+bottom)%poses.length].map((y,i)=>
    `<path class="arm" d="M0 0L${i?21:-21} ${y}"/>`+fitting(row.status,(i||row.status==='Checked')?`translate(${i?0:-58} ${y})`:`translate(0 ${y}) scale(-1 1)`)).join('')
  return `<svg class="skyNode" aria-hidden="true" data-dock="module" data-status="${row.status}" viewBox="-40 -34 80 68" ${trace} stroke-width="2">
    <path class="cap" fill="var(--bg)" d="${caps[top]}"/>
    <path class="cap" fill="var(--bg)" transform="scale(1 -1)" d="${caps[bottom]}"/>
    ${arms}${hull(row.kind)}${row.novel?'':badge}</svg>`
}

export function moduleKey(levelKinds,label){
  const sample=(name,paths,box)=>`<li><svg viewBox="${box}" aria-hidden="true" ${trace} stroke-width="2">${paths}</svg>${name}</li>`
  const groups=Object.entries(levelKinds).map(([level,kinds])=>
    `<h4>${station(level,'keyStation')}${level}</h4>
    <ul>${kinds.map(k=>sample(label(k),hull(k),'-22 -18 44 36')).join('')}</ul>`).join('')
  return `<aside class="moduleKey" id="moduleKey" popover aria-labelledby="keyHeading">
    <div><h2 id="keyHeading">Module key</h2>
    <button popovertarget="moduleKey" popovertargetaction="hide" aria-label="Close module key">×</button></div>
    <div class="moduleLegend"><section><h3>Hulls by level</h3>${groups}
    </section><section><h3>Fitting by status</h3><ul>${statuses.map(k=>sample(k,fitting(k),'12 -14 34 28')).join('')}</ul>
    <ul class="discovery">${sample('Reproduces an earlier result',badge,'1 -37 34 26')}</ul>
    <p>Winged stations mark levels. Hulls identify kinds of findings.</p>
    <p>Corrections appear in Errata.</p></section></div></aside>`
}

// Each station has a pair of wings around a larger version of the
// module at its centre. The two kinds of edge share a transfer station.
const stations={
  Carriers:['Observation',`
    <path fill="var(--panel)" d="M0-36A36 36 0 0 1 0 36H-1V27H0A27 27 0 0 0 0-27H-1V-36Z"/>
    <path d="M10-14L19-23M10 14L19 23M13-33L10-25M13 33L10 25M29-20L22-15M29 20L22 15"/>
    <path fill="var(--bg)" d="M18-4H53L57 0L53 4H18ZM39-13H47V13H39Z"/>
    <path stroke="var(--text)" d="M43-8V-5M43 5V8"/>`],
  Laws:['Law',`
    <path fill="var(--panel)" d="M15-4H55V4H15ZM26-31H53V31H26Z"/>
    <path d="M26-18H53M26-6H53M26 6H53M26 18H53M35-31V31M44-31V31"/>
    <path stroke="var(--text)" d="M26 0H53M26-35H53M26 35H53"/>`],
  // Paint each cell separately. Stroking the compound honeycomb on
  // first reveal stalls WebKit even at low pixel density.
  Classes:['Class',`
    <g fill="var(--panel)">
      <path d="M14-13L4-19V-31L14-37L24-31V-19"/>
      <path d="M14 13L4 19V31L14 37L24 31V19"/>
      <path d="M35 13L46 19L56 13V0"/>
      <path d="M35-13L46-19L56-13V0L46 6L35 0"/>
      <path d="M14 0V-13L24-19L35-13V0"/>
      <path d="M14 0L24-6L35 0V13L24 19L14 13Z"/>
    </g>
    <path stroke="var(--text)" d="M11-26L14-28L17-26V-23L14-21L11-23ZM11 26L14 28L17 26V23L14 21L11 23ZM43 0H48"/>`],
  Edges:['Separator',`
    <path fill="var(--panel)" d="M11-7L32-19L40-13L17 0L40 13L32 19L11 7Z"/>
    <path stroke="var(--text)" d="M29-14L46-29M45-29H47V-27M29 14L46 29M45 29H47V27"/>
    <path fill="var(--panel)" d="M23-35Q20-5 52-9ZM23 35Q20 5 52 9Z"/>
    <path d="M17-29L11-24M17 29L11 24M46-37Q55-34 57-24M46 37Q55 34 57 24"/>`],
  Parallels:['Parallel',`
    <path fill="var(--panel)" d="M18-4H56V4H18ZM25-30H33V30H25ZM41-22H49V22H41Z"/>
    <path fill="var(--bg)" d="M5-27H37L42-21L37-15H5ZM5 27H37L42 21L37 15H5ZM36-18H55V-9H36ZM36 18H55V9H36Z"/>
    <path stroke="var(--text)" d="M14-21H28M14 21H28M44-13H48M44 13H48"/>`]
}
export function station(level,style='levelStation'){
  const [kind,wing]=stations[level]
  return `<svg class="${style}" aria-hidden="true" viewBox="-60 -43 120 86" ${trace} stroke-width="2">
    <path fill="var(--bg)" d="M-6-40H6V40H-6ZM-10-34H10V-29H-10ZM-10 34H10V29H-10Z"/>
    ${wing}<g transform="scale(-1 1)">${wing}</g><g transform="scale(1.32)">${hull(kind)}</g></svg>`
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
const field=n=>range(n,()=>`<circle cx="${(random()*100).toFixed(2)}%" cy="${(random()*100).toFixed(2)}%" r="${random()<.09?1.38:.66}" fill-opacity="${(.2+random()*.8).toFixed(2)}"/>`)
const stars=[field(96),field(258)].map(dots=>`<svg fill="currentColor">${dots}</svg>`).join('')
// Alternate two stretches of sky. Stagger their paths so that a new
// stretch does not look like a copy of the one passing below.
const scenery=Object.keys(icons).map((kind,i)=>
  `<div class="scenery" hidden aria-hidden="true" data-sky="${i}">${range(2,j=>
    `<div class="skyPlane${j?' near':''}">${range(2,band=>
      `<div class="skyBand" style="--height:${j?69-i*4:21+i*3}%"><div class="flypast ${kind}${(i+j+band)%2?' reverse':''}"
        style="--delay:-${(j?2:6)+band*5}s">
        <svg viewBox="0 0 36 32"><use href="#sky-${kind}"/></svg></div></div>`)}</div>`)}</div>`).join('')
// Both journeys use the same horizon. The atmosphere ends at −43
// and only the upper part of the globe reaches the viewport.
export const planet=home=>`<svg class="planet" ${home?`data-planet="${issued[home]}"`:''} preserveAspectRatio="none" viewBox="-500 -60 1000 450" aria-hidden="true" ${trace}>
  <defs><radialGradient id="air"><stop offset=".94" stop-color="currentColor" stop-opacity=".03"/>
  <stop offset=".956" stop-color="currentColor" stop-opacity=".26"/><stop offset="1" stop-color="currentColor" stop-opacity="0"/></radialGradient>
  <linearGradient id="earth" x2="0" y2="1"><stop stop-color="currentColor" stop-opacity=".23"/><stop offset="1" stop-color="currentColor" stop-opacity=".04"/></linearGradient>
  <clipPath id="limb"><circle cy="920" r="920"/></clipPath></defs>
  <circle cy="920" r="963" fill="url(#air)" stroke="none"/>
  <path d="M-490 131A942 942 0 0 1 490 131" opacity=".24" stroke-dasharray="1 5"/>
  <g clip-path="url(#limb)"><rect x="-500" width="1000" height="1130" stroke="none" fill="var(--bg)"/>
    <rect x="-500" width="1000" height="1130" stroke="none" fill="url(#earth)"/>
    <g stroke-width=".6" opacity=".34">${range(19,i=>`<path d="M${(i-9)*54} -10Q${(i-9)*165} 582 ${(i-9)*170} 1130"/>`)}
    ${range(27,i=>`<path d="M-500 ${145+i*i*1.4}Q0 ${-145+i*i*1.37} 500 ${145+i*i*1.4}"/>`)}</g>
  </g><circle cy="920" r="920" stroke-width="1.6"/>
  ${home?`<path class="pad" fill="var(--bg)" stroke-width="2" d="M-47 0H47L55 7H-55Z"/>`:''}
</svg>`
export function sky(home){
  return `<span class="starlight" aria-hidden="true">${stars}</span>
    ${home?'':scenery}`
}
export function elevator(){
  return `<div class="cable"></div><div class="carriage">
    <svg class="gantry" viewBox="-38 -30 76 31" preserveAspectRatio="none" ${trace}>
      <g fill="var(--bg)"><path d="M-38 1H38L33-3H-33ZM-24-3L-9-30H9L24-3Z"/>
      <path d="M-15-5L10-25H-10L15-5ZM-13-30H13"/></g>
    </svg>
    <svg class="cab" viewBox="-22 -36 44 72" ${trace} aria-hidden="true">
    <path class="coupling" d="M-6-26V-35H6V-26M-6 26V35H6V26"/>
    <path class="cabin" fill="var(--bg)" stroke-width="1.6" d="M-14 20V-20L-5-30H5L14-20V20L5 30H-5Z"/>
    <path d="M-14-13H14M-14 13H14M-8 22H8M-8-22H8M-19 9V-9M19 9V-9"/>
    <path stroke="var(--accent)" stroke-width="2" d="M-6 5L0-1L6 5M-6-2L0-8L6-2"/></svg></div>`
}

// Keep a constant rise/run ratio as the lengths vary. That gives
// neighbouring arcs the same bank where they meet.
const rise=3
export function course(stops){
  let x=0,y=0
  return stops.map(({id},i)=>{
    const side=i%2?1:-1
    const next=side*(18+Math.round(seed('orbit/'+id)()*4))
    if(i)y-=rise*Math.abs(next-x)
    x=next
    return [x,y]
  })
}

export function duration(distance,height){
  const screens=Math.abs(distance)/Math.max(1,height)
  return Math.min(3000,900+380*screens)
}
export function ease(x){
  if(x>.5)return 1-ease(1-x)
  if(x>=.25)return (x-.125)*4/3
  const t=4*x
  return t*t*t*(1-t/2)/3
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
// Retain each allocation as a reviewed reservation. Keep even retired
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
export const horizon="What's out there?"
export const pad=140
const bank=Math.hypot(1,1/rise)
// Continue along the terminal tangent into a gap of three hops.
const extension=points=>3*((points.at(-2)?.[1]??pad)-points.at(-1)[1])
const railPosition=([x,y])=>[x+Math.sign(x)*60,y+20]
const atPlanet=point=>`translate(${railPosition(point).join(' ')}) scale(.8)`
export function road(stops,points){
  const slots=allocate(stops)
  const [x,y]=points.at(-1)
  const gap=extension(points)
  const control=x+Math.sign(x)*gap*bank/3
  return `<span class="mapFrame"><span class="roadFade"><svg class="starMap" viewBox="-110 -275 220 550" ${trace} aria-hidden="true">
    <defs><clipPath id="travelled"><rect x="-110" width="220" height="550"/></clipPath></defs>
    <g class="voyage"><g class="trailWindow" clip-path="url(#travelled)">
      <path class="trail" d="${trailPath(points)}" stroke="var(--accent)" stroke-dasharray="3 6" stroke-width="2.5"/>
    </g><g class="chartStars">
    <g class="waypoints">${stops.map(({id},i)=>{
      return `<g data-star="${i}" data-planet="${slots[id]}" transform="${atPlanet(points[i])}">${world(id,slots)}
        <g class="starlit" stroke="none" fill="currentColor"><circle r="18"/>
          <path d="M-36 0Q-6-6 0-38Q6-6 36 0Q6 6 0 38Q-6 6-36 0"/>
        </g></g>`
    }).join('')}</g>
    <g class="beyond">
      <path class="bridge" d="M${x},${y} Q${control},${y-gap/3} 0,${y-gap}" stroke="var(--accent)"/>
      <g transform="translate(0 ${y-gap})"><g class="beacon" stroke="none" fill="var(--accent)">
        <circle r="15" opacity=".1"/><circle r="9" opacity=".16"/>
        <path class="sparkle" d="M0-12Q1-1 10 0Q1 1 0 12Q-1 1-10 0Q-1-1 0-12Z"/>
        <text x="-16" y="-10" text-anchor="end" fill="currentColor">${horizon}</text>
      </g></g>
    </g></g>
    </g></svg></span>
    <span class="pilot"><span class="wanderer">
    <svg class="bank" viewBox="-18 -26 36 52" ${trace} aria-hidden="true">
      <g class="ship" fill="var(--bg)" stroke-width="2.8">
        <path class="exhaust" fill="none" d="M-3 13L0 23L3 13"/>
        <path class="fins" fill="currentColor" d="M-6 0Q-14 3-14 14L-6 9H6L14 14Q14 3 6 0Z"/>
        <path d="M0-22Q-12-10-6 10H6Q12-10 0-22Z"/>
        <circle cy="-5" r="3.6" fill="currentColor" stroke="none"/>
      </g>
    </svg></span></span></span>`
}
// Drawing needs the whole course. Projecting a moving ship needs only
// its current leg, using the same cubic and the same terminal tangent.
function flight(points,progress,project){
  // Bow away from the chord on the departure side. Moving both inner
  // controls a third of the chord length sideways puts the midpoint a
  // quarter length out. Lift off vertically and join the first bank.
  const leg=project?0:Math.max(0,Math.ceil(progress)-1)
  let [x,y]=leg?points[leg-1]:[0,pad]
  let angle=0,path=project?`M${project(0,x,y)}`:''
  for(let j=leg;j<progress;j++){
    const [a,b]=points[j]
    let t=Math.min(1,progress-j)
    if(!j){
      // Lift straight up, then bank only towards the first milestone.
      // With both controls on the vertical the bend starts with zero
      // curvature. Its height makes the exit slope match the next hop.
      const turn=3*Math.abs(a)/bank
      const remaining=(pad-b)*(1-t)
      y=b+Math.max(turn,remaining)
      if(project)path+=' L'+project(0,x,y)
      if(remaining>=turn)break
      t=1-remaining/turn
    }
    const dy=b-y,u=1-t
    const offset=Math.sign(a)*dy*bank/3
    const c=j?x+offset:x,d=j?a+offset:x
    // Split the cubic at the scroll fraction (de Casteljau). Altitude
    // is linear. The last interpolation gives both position and tangent.
    const l=u*x+t*c,m=u*c+t*d,n=u*d+t*a
    const p=u*l+t*m,q=u*m+t*n
    if(project)path+=` C${project(Math.max(0,j-1),l,y+dy*t/3)} ${project(j,p,y+2*dy*t/3)}`
    x=u*p+t*q
    y+=dy*t
    angle=Math.atan2(3*(q-p),-dy)
    if(project)path+=` ${project(j,x,y)}`
  }
  return {x,y,angle,path}
}
const cartesian=(i,x,y)=>[x,y]
export function trailPath(points,progress=points.length,project=cartesian){
  return flight(points,progress,project).path
}
export function vessel(points,progress){
  const {x,y,angle}=flight(points,progress)
  // The long hull projects more of its length across the rail as it
  // banks. Release the launch magnification with that horizontal component.
  const size=1+2*Math.max(0,1-progress)*(1-Math.abs(Math.sin(angle)))
  return {x,y,angle,size}
}

export function navigate(svg,points,progress,projection){
  const {x,y,angle,size}=vessel(points,progress)
  const project=projection?.move??cartesian
  const chart=svg.querySelector('.chartStars')
  const shift=progress<1?0:-y
  // Only the ship and the end of the trail move during departure.
  // Rewriting an unchanged transform invalidates the entire star road.
  const translation=`translate(0 ${shift})`
  if(chart.getAttribute('transform')!==translation)chart.setAttribute('transform',translation)
  // Every leg rises monotonically. The lower half-plane at the ship
  // therefore shows exactly the travelled prefix, including the bank.
  // During lift-off only the top edge of the clip moves. Translate
  // the road with the chart once the ship has reached the first stop.
  svg.querySelector('#travelled rect').style.setProperty('--trailCut',y+shift+'px')
  svg.querySelector('.trailWindow').style.setProperty('--trailShift',shift+'px')
  const [tipX,tipY]=project(points.length-1,x,y)
  svg.querySelector('.wanderer').style.setProperty('transform',
    `translate(${tipX}px,${tipY+shift}px) scale(${size})`)
  svg.querySelector('.bank').style.setProperty('transform',`rotate(${angle}rad)`)
  return {x:tipX,y:tipY+shift,angle,size}
}

// Scatter the waypoints into the available sky. Leave space above for
// the caption. The closing pair continues towards the beacon on the
// bearing of the whole journey. Neither the field nor its size is fixed.
export function starField(points,w,h,visit){
  const random=seed(JSON.stringify([visit,points])),n=points.length
  const dist=([x,y],[u,v])=>Math.hypot(x-u,y-v)
  const diagonal=t=>[w*(1-t),h*t]
  const gap=(.85+.3*random())/Math.sqrt(n+1)
  const end=diagonal(gap),penultimate=diagonal(gap*1.55)
  const dots=[[w*.06*random(),h*(1-.06*random())]]
  const reserved=[end,penultimate]
  // Best-candidate sampling keeps neighbouring stars apart.
  while(dots.length<n-2){
    let best,space=-1
    for(let k=0;k<16;k++){
      // Keep the last solid leg and the dotted continuation clear.
      let p
      do{p=[random()*w,random()*h]}
      while(p[0]/w-p[1]/h>penultimate[0]/w-penultimate[1]/h)
      const nearest=Math.min(...dots.concat(reserved).map(q=>dist(p,q)))
      if(nearest>space){best=p;space=nearest}
    }
    dots.push(best)
  }
  if(n>2)dots.push(penultimate)
  if(n>1)dots.push(end)
  // Uncross the route by shortening pairs of edges (2-opt). Only the
  // places are permuted. The milestones always keep their flight order.
  let changed
  do{
    changed=false
    for(let i=1;i<n-3;i++)for(let j=i+1;j<n-2;j++){
      const a=dots[i-1],b=dots[i],c=dots[j],d=dots[j+1]
      if(dist(a,b)+dist(c,d)>dist(a,c)+dist(b,d)+1e-6){
        dots.splice(i,j-i+1,...dots.slice(i,j+1).reverse())
        changed=true
      }
    }
  }while(changed)
  return dots
}

// Draw once per visit. Keep fractional positions through resizing,
// reversal and scrubbing, until we return to the flight rail.
const skies=new WeakMap()
function skyFor(svg,points,w,h){
  if(!skies.has(svg)){
    const dots=starField(points,w,h,Math.random())
    skies.set(svg,Array.from(svg.querySelectorAll('[data-star]'),(star,i)=>({
      star,u:dots[i][0]/w,v:dots[i][1]/h,
      size:8+5*seed('light/'+star.dataset.planet)()
    })))
  }
  return skies.get(svg)
}

// Pull the original map back as a unit. Open the rail to the full sky,
// compensating for its new SVG scale before interpolating the zoom.
export function constellation(vehicle,points,finish,width,height,rail){
  const svg=vehicle.querySelector('.starMap')
  const scene=svg.querySelector('.voyage')
  const pilot=vehicle.querySelector('.pilot')
  const wasWide=svg.classList.contains('wide')
  svg.classList.toggle('wide',finish>0)
  if(!finish){
    skies.delete(svg)
    pilot.removeAttribute('style')
    scene.removeAttribute('transform')
    scene.removeAttribute('style')
    if(wasWide)svg.querySelector('.trail').setAttribute('d',trailPath(points))
    if(wasWide)svg.querySelectorAll('[data-star]').forEach((star,i)=>
      star.setAttribute('transform',atPlanet(points[i])))
    return
  }
  const unit=w=>Math.min(w/220,.9*height/550)
  const from=unit(rail)
  const gap=extension(points),span=pad-points.at(-1)[1]+gap
  // Keep the caption above the bridge and inside the sky.
  const top=.125*height+28,bottom=.76*height
  const dx=Math.min(.72*width,2.5*height),dy=bottom-top
  const to=Math.hypot(dx,dy)/span
  const zoom=from*(to/from)**finish
  const angle=Math.atan2(dx,dy)*180/Math.PI*finish
  // Centre the entire chord just above the picker. The chart origin
  // follows the ship, a gap short of the beacon.
  const shift=(.5-gap/span)*finish
  const x=dx*shift,y=-dy*shift+(top+bottom-height)*finish/2
  scene.setAttribute('transform',
    `translate(${x/unit(width)} ${y/unit(width)}) rotate(${angle}) scale(${zoom/unit(width)})`)
  scene.style.setProperty('--discovery',finish**3)
  pilot.style.transform=`translate(${x}px,${y}px) rotate(${angle}deg) scale(${zoom})`
  pilot.style.opacity=1-finish**3
  svg.querySelector('.beacon').setAttribute('transform',`rotate(${-angle}) scale(${1/zoom})`)
  // Express the final sky in the course's own coordinates by
  // inverting the final camera. Bring every planet and its corresponding
  // cubic endpoint together. The controls flatten into straight chords.
  const [lastX,lastY]=points.at(-1)
  const sky=skyFor(svg,points,dx,dy)
  const field=sky.map(({u,v})=>[
    (u-1+v)*dx*dy/span/to**2,
    ((1-u)*dx*dx+v*dy*dy)/span/to**2+lastY-gap
  ])
  const spread=finish**3
  const move=(i,a,b)=>{
    const [u,v]=field[i]
    return [a+(u-a)*spread,b+(v-b)*spread]
  }
  sky.forEach(({star,size},i)=>{
    const [sx,sy]=move(i,...railPosition(points[i]))
    const scale=.8+spread*(size/(72*to)-.8)
    star.setAttribute('transform',`translate(${sx} ${sy}) scale(${scale}) rotate(${-angle*spread})`)
  })
  const bridge=svg.querySelector('.bridge')
  const start=move(points.length-1,lastX,lastY)
  const control=move(points.length-1,lastX+Math.sign(lastX)*gap*bank/3,lastY-gap/3)
  bridge.setAttribute('d',`M${start} Q${control} 0,${lastY-gap}`)
  bridge.setAttribute('stroke-width',1.7/zoom)
  bridge.setAttribute('stroke-dasharray',`0.1 ${5/zoom}`)
  svg.querySelector('.trail').setAttribute('d',trailPath(points,points.length,move))
  return {move,x,y,angle:angle*Math.PI/180,size:zoom}
}
