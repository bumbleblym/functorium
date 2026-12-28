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
const planet=`<svg class="planet" preserveAspectRatio="none" viewBox="-500 -120 1000 300" aria-hidden="true" ${trace}>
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
  <g fill="var(--bg)"><path d="M-38 1H38L33-3H-33ZM-24-3L-3-61H3L24-3ZM-10-3L-3-79H3L10-3Z"/>
  <path d="M-6-19H6L-5-31H5L-4-43H4L-3-54H3M-14-3V-10H14V-3M-32-3L-5-39M32-3L5-39"/></g>
</svg>`
export function sky(walk){
  return `<svg class="starlight" aria-hidden="true" fill="currentColor">${stars}</svg>
    ${walk?'':planet+scenery}`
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
    return [(i%2?1:-1)*(25+Math.round(next()*34)),y]
  })
}

export function duration(distance,height){
  // Integrating the two quarter-length velocity ramps gives a total
  // area of 3/4, hence a peak normalised speed of 4/3.
  const screens=Math.abs(distance)/Math.max(1,height)
  return 900+1000*screens*(4/3)/3.5
}
export function ease(x){
  if(x>.5)return 1-ease(1-x)
  if(x>=.25)return (x-.125)*4/3
  const t=4*x
  return t*t*t*(1-t/2)/3
}
// Centre the current star while the reader stays within a milestone,
// however many cards it has. Interpolate only while crossing a boundary.
export function bearing(offsets,height){
  const i=Math.max(0,offsets.findLastIndex(y=>y<=0))
  const ease=x=>x*x*(3-2*x)
  const width=height*.2
  if(i && offsets[i]>-width)return i-.5*ease(1+offsets[i]/width)
  if(offsets[i+1]<width)return i+.5*ease(1-offsets[i+1]/width)
  return i
}
export function world(id){
  const next=seed(id), hue=Math.floor(360*next())
  const radius=12+Math.floor(next()*11), tilt=Math.round(next()*74-37)
  const tone=(light,shift=0)=>`hsl(${hue+shift} 62% ${light}%)`
  const ring=next()<.43, band=next()<.5, moons=Math.floor(next()*3)
  const marks=band?range(5,i=>`<path d="M-22 ${-14+6*i}q22 7 44 0" stroke="${tone(83,i*4)}" stroke-width="${1+next()*4}" opacity=".62"/>`):
    range(8,()=>`<circle cx="${next()*32-16}" cy="${next()*32-16}" r="${1+next()*4}" fill="${tone(33)}" stroke="${tone(82)}" stroke-width=".6" opacity=".6"/>`)
  const hoop=side=>ring?`<path d="M-31 0A31 7 0 0 ${side} 31 0" stroke="${tone(69,35)}" stroke-width="3"/>`:''
  return `<g class="world" transform="scale(${radius/18}) rotate(${tilt})" stroke="none">
    ${hoop(1)}<circle r="18" fill="${tone(59)}"/>
    <g clip-path="url(#globe)">${marks}
      <path fill="#171a40" opacity=".32" d="M-15 10Q16 21 11-17L25-20V23H-21Z"/>
      <path stroke="#fff" stroke-width="1.8" opacity=".63" d="M-13-6Q-11-11-5-13"/></g>
    ${hoop(0)}${range(moons,j=>`<circle cx="${j?-21:22}" cy="${j?18:-15}" r="${2+next()*3}" fill="${tone(71,80)}"/>`)}
  </g>`
}
export function road(stops,points){
  return `<svg class="starMap" viewBox="-110 -275 220 550" ${trace} aria-hidden="true">
    <defs><clipPath id="globe"><circle r="18"/></clipPath></defs>
    <g class="chartStars"><polyline stroke="var(--accent)" stroke-dasharray="3 5" stroke-width="1.8"/>
    ${stops.map((s,i)=>`<g data-star="${i}" transform="translate(${points[i]})">${world(s.id)}</g>`).join('')}</g>
    <g class="wanderer"><circle r="34" stroke-width="1.4" stroke-dasharray="2 5"/>
      <path class="needle" fill="var(--accent)" stroke="none" d="M0-49L-7-29L0-33L7-29Z"/></g>
    </svg>`
}
export function navigate(svg,points,progress){
  const i=Math.min(points.length-1,Math.floor(progress))
  const [x,y]=points[i], [a,b]=points[i+1]??points[i]
  const t=progress-i, current=x+(a-x)*t, altitude=y+(b-y)*t
  const chart=svg.querySelector('.chartStars')
  chart.setAttribute('transform',`translate(0 ${-altitude})`)
  chart.querySelector('polyline').setAttribute('points',[...points.slice(0,i+1),...t?[[current,altitude]]:[]].join(' '))
  svg.querySelector('.wanderer').setAttribute('transform',`translate(${current} 0)`)
  const needle=svg.querySelector('.needle')
  needle.style.display=i+1===points.length?'none':''
  needle.setAttribute('transform',`rotate(${Math.atan2(a-x,y-b)*180/Math.PI})`)
}
