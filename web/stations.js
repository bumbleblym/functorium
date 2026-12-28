// All geometry is relative to the horizon or the current segment of
// the journey. The small glyphs share paths even on a long reading.
const icons={
 bird:'M2 15Q9 11 18 19Q20 7 35 5Q25 9 20 23L13 27L16 22Q10 15 2 15Z',
 cloud:'M11 24H8a6 6 0 0 1 0-12 10 10 0 0 1 19 0 6 6 0 1 1 1 12H17M9 19H25M14 28H24',
 plane:'M3 22L7 21L14 16L4 10L7 8L20 11L29 5Q35 2 32 8L22 16L21 29L18 31L15 20L9 24L8 28L3 22Z',
 satellite:'M12 14L20 8L26 16L18 22ZM15 10L10 3L3 8L8 15ZM24 21L29 28L36 23L31 16ZM11 19A7 7 0 0 0 18 27ZM12 25L7 29M7 25L11 30',
 station:'M2 8H11V24H2ZM25 8H34V24H25ZM11 16H25M3 13H10M3 19H10M26 13H34M26 19H34M15 9H21V23H15ZM18 4V9M18 23V29',
 star:'M18 2Q20 15 32 16Q20 17 18 30Q16 17 4 16Q16 15 18 2ZM27 3V9M24 6H30'
}
const trace='stroke="currentColor" fill="none" stroke-linejoin="round" stroke-linecap="round"'
export const symbols='<svg class="stationSymbols" aria-hidden="true">'+Object.entries(icons).map(([k,d])=>
  '<symbol id="sky-'+k+'" viewBox="0 0 36 32"><path '+trace+' stroke-width="1.65" d="'+d+'"/></symbol>').join('')+'</svg>'
export function dock(row){
  const shape=['bird','cloud','plane',row.kind==='Separator'?'station':'satellite','star'][row.floor]
  const flip=row.universe.includes('Contravariant')?'scale(-1,1) translate(-36,0)':''
  return `<svg class="skyNode" aria-hidden="true" data-dock="${shape}" data-status="${row.status}" viewBox="0 0 36 32">
    <use href="#sky-${shape}" transform="${flip}"/></svg>`
}
const range=(n,fn)=>Array.from({length:n},(_,i)=>fn(i)).join('')
const stars=range(154,i=>{
  const x=3+(i*103%97)*.97,y=3+(i*i*71+i*29)%91
  return `<circle cx="${x}%" cy="${y}%" r="${i%11?.75:1.45}" opacity="${.15+(i%7)*.083}"/>`
})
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
    <svg class="flypast" aria-hidden="true" viewBox="0 0 36 32"><use href="#sky-bird"/></svg>
    ${walk?'':planet}`
}
export function elevator(){
  return `<div class="cable"></div><svg class="cab" viewBox="-28 -48 56 96" ${trace} aria-hidden="true">
    <path d="M-6-26V-35H6V-26M-6 26V35H6V26M-2-46H2M-2 46H2"/>
    <path fill="var(--bg)" stroke-width="1.6" d="M-14 20V-20L-5-30H5L14-20V20L5 30H-5Z"/>
    <path d="M-14-13H14M-14 13H14M-8 22H8M-8-22H8M-19 9V-9M19 9V-9"/>
    <path stroke="var(--accent)" stroke-width="2" d="M-6 5L0-1L6 5M-6-2L0-8L6-2"/></svg>`
}

// Left is the historical record, right the open programme. Each extra
// prerequisite brings a star closer to the centre. Vertical separation
// gives the questions attached to each stop room to orbit.
export function course(stops){
  let y=0
  return stops.map(({reached,requires=[],unlocks=[]},i)=>{
    if(i)y-=102+Math.min(54,unlocks.length*8)
    const side=reached===undefined?0:reached?-1:1
    return [i?side*(68/Math.max(1,requires.length)):0,y]
  })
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
export function road(stops,points){
  const glyph='<path d="M0-13L3-3L13 0L3 3L0 13L-3 3L-13 0L-3-3Z"/>'
  return `<svg class="starMap" viewBox="-112 -290 224 580" ${trace} aria-hidden="true">
    <g class="chartStars"><polyline points="${points.join(' ')}" stroke-dasharray="2 5" stroke-width="1.4"/>
    ${stops.map((s,i)=>`<g data-star="${i}" transform="translate(${points[i]})">
      <circle r="19" stroke-dasharray="1 4"/><g fill="${s.reached?'currentColor':'var(--bg)'}">${glyph}</g>
      ${range(s.stars.length,j=>`<circle cx="${Math.cos(j*2.4)*(26+j)}" cy="${Math.sin(j*2.4)*(26+j)}" r="2"/>`)}
      </g>`).join('')}</g>
    <g class="wanderer"><circle r="31" stroke-width="1.4"/>
      <path class="needle" fill="var(--accent)" stroke="none" d="M0-48L-7-26L0-30L7-26Z"/></g>
    </svg>`
}
export function navigate(svg,points,progress){
  const i=Math.min(points.length-1,Math.floor(progress))
  const [x,y]=points[i], [a,b]=points[i+1]??points[i]
  const t=progress-i, current=x+(a-x)*t
  svg.querySelector('.chartStars').setAttribute('transform',`translate(0 ${-y-(b-y)*t})`)
  svg.querySelector('.wanderer').setAttribute('transform',`translate(${current} 0)`)
  const currentStar=Math.round(progress)
  const [cx,cy]=points[currentStar], [nx,ny]=points[currentStar+1]??points[currentStar]
  const needle=svg.querySelector('.needle')
  needle.style.display=currentStar+1===points.length?'none':''
  needle.setAttribute('transform',`rotate(${Math.atan2(nx-cx,cy-ny)*180/Math.PI})`)
}
