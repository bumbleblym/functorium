// A dock represents one occupied combination of dimensions. Its face
// belongs to a universe even when the other faces are filtered away.
const shells={
  Proved:'<path fill="#dbebfb" d="M-8 5V-5L-4-8H4L8-5V5L4 8H-4Z"/><path stroke="#405775" d="M-4-6V6M4-6V6"/>',
  Checked:'<path d="M-8 6V-7H8V6M-8-7 8 6M-8 6 8-7"/><circle fill="#95efe5" cx="0" cy="1" r="3"/>',
  Conjectured:'<path d="M-7 7V-9M7 7V-9M-10-6H10M-10 2H10M-7-6 7 2"/>',
  Open:'<ellipse cy="4" rx="8" ry="4" stroke-dasharray="4 2"/>',
  Withdrawn:'<path stroke-dasharray="3 2" d="M-7 6V-6H7V6"/><path d="M-9 8 9-9"/>',
}
const devices={
  Novel:'<path d="M0-7v-5M-8-16Q-5-5 6-12ZM-2-11l2-7"/><circle cx="0" cy="-18" r="1.2" fill="#e5fcff"/>',
  Contradicting:'<path stroke="#ffb398" d="M-6-8H6M-7-17l-3-2M0-20v-3M7-17l3-2"/><path fill="#ff875e" d="M-4-8V-13a4 4 0 0 1 8 0v5Z"/>',
  Restating:'<path fill="#a4b7ff" d="M-9-17H7L9-9H-7Z"/><path stroke="#24365c" d="M-6-9l7-8M0-9l6-7"/>'
}
const group=r=>[r.universe,r.status,r.stance].join('/')
export function docks(rows){
  return [...Map.groupBy(rows,group).values()].map(group=>({...group[0],count:group.length}))
}
const altitude=i=>438-94*i
const sky=Array.from({length:93},(_,i)=>'<circle cx="'+(i*93%358)+'" cy="'+((i+17)*i*11%454)+'" r="'+(i%9?.65:1.45)+'" fill="#d2e8ff" opacity="'+(.28+i%6*.11)+'"/>').join('')
const svg=(body,label)=>`<svg viewBox="0 0 360 500" role="img" aria-label="${label}">
  <defs><linearGradient id="sky" x2="0" y2="1"><stop stop-color="#090e22"/><stop offset=".72" stop-color="#262855"/><stop offset="1" stop-color="#5863a1"/></linearGradient>
   <linearGradient id="planet" x2="0" y2="1"><stop stop-color="#75e1ed"/><stop offset=".1" stop-color="#3274b0"/><stop offset="1" stop-color="#10172e"/></linearGradient></defs>
  <rect width="360" height="500" fill="url(#sky)"/>${sky}${body}</svg>`
export function faces(all){
  const sides=[0,0],placement=new Map()
  const counts=new Map()
  for(const level of new Set(all.map(r=>r.floor))) {
    const rows=docks(all.filter(r=>r.floor===level))
    for(const [name,ds] of Map.groupBy(rows,r=>r.universe))
      counts.set(name,Math.max(counts.get(name)??0,Math.ceil(ds.length/2)))
  }
  for(const [name,width] of [...counts].sort((a,b)=>b[1]-a[1])){
    const side=Number(sides[0]>sides[1])
    placement.set(name,[side?1:-1,sides[side]])
    sides[side]+=width
  }
  return {placement,pitch:Math.min(27,143/Math.max(...sides))}
}
export function elevator(groups,{placement,pitch}){
  const station=(rows,i)=>{
    const parts=docks(rows), top=altitude(i)
    const faces=Map.groupBy(parts,r=>r.universe)
    const towers=[...faces].flatMap(([u,ds])=>{
      const [side,first]=placement.get(u)
      return ds.map(({stance,status,count},j)=>{
        const face=side*(first+1),x=side*(34+pitch*(first+Math.floor(j/2)))
        const y=12-Math.round((Math.abs(x)-30)/7)
        const scale=Math.min(1,(y+59)/70,pitch/23)
        const t=y-scale*(10+34*(j%2))
        return `<g data-dock="${i}" data-face="${face}" data-status="${status}" data-stance="${stance}" transform="translate(${x} ${t}) scale(${scale})">
          <title>${u} · ${stance} · ${status} · ${count}</title>
          <path d="M0 7v7"/>${shells[status]}${devices[stance]}</g>`
      })
    })
    return `<g transform="translate(180 ${top})" fill="none" stroke="#b6c6ee" stroke-linejoin="round" stroke-width="1.5">
      <path d="M-165 1 -30 20H30L165 1 33 27H-33Z" fill="#323858"/>
      <path d="M-20 13 -9 6H9L20 13V31L9 38H-9L-20 31Z" fill="#182442"/>
      <text text-anchor="middle" fill="#cfddff" stroke="none" y="27" font-size="14">${i}</text>${towers.join('')}</g>`
  }
  return svg(`<ellipse cx="170" cy="574" rx="335" ry="103" fill="url(#planet)" stroke="#9de5ff" stroke-width="3"/>
    <path d="M173 480V0M187 480V0" stroke="#8096ca" fill="none"/>${groups.map(station).join('')}
    <g class="cab" stroke="#fff" transform="translate(180 433)"><path d="M-10 8V-8L0-15 10-8V8L0 14Z" fill="#95eee9"/>
    <rect x="-6" y="-6" width="12" height="9" rx="3" fill="#133b58"/><path d="M-5 16v7M0 16v10M5 16v7"/></g>`,'Mondrian · Earth to orbit')
}
const point=(i,n)=>[180+100*Math.sin(i/2),30+440*i/Math.max(1,n-1)]
export function road(stops) {
  const xy=stops.map((_,i)=>point(i,stops.length))
  const ribbon=xy.map(p=>p.join(',')).join(' ')
  const nodes=stops.map((s,i)=>`<g transform="translate(${xy[i].join(' ')})">
    <circle r="5" stroke="#d9ecff" fill="${s.reached?'#90eee1':'#242842'}"/>
    ${s.stars.length?'<path d="M22-7l2 5 5 2-5 2-2 5-2-5-5-2 5-2Z" fill="#ffe3a4"/>':''}</g>`).join('')
  return svg(`<g stroke-linejoin="round" fill="none"><polyline points="${ribbon}" stroke="#9992dc" stroke-width="16"/>
    <polyline points="${ribbon}" stroke="#203459" stroke-width="13"/><polyline points="${ribbon}" stroke="#aab3da" stroke-width="1.6" stroke-dasharray="3 4"/></g>${nodes}
    <g class="wanderer" stroke="#ffeac7" stroke-width="2" transform="translate(${xy[0].join(' ')})">
      <path d="M-5-12 -9 0M3-12 7 0M10 1V-21"/><path fill="#eb8758" d="M-9-24Q0-35 6-23L10-7 -13-4Z"/>
      <circle cy="-28" r="8" fill="#ffdaa2"/><path d="M-6-29h12" stroke="#423b5a" stroke-width="5"/></g>`,'Bifrost · the milestone road')
}
export function move(scene,i,n){
  const a=Math.floor(i),b=Math.ceil(i)
  const between=(x,y)=>x+(i-a)*(y-x)
  const cab=scene.querySelector('.cab')
  if(cab)cab.setAttribute('transform','translate(180 '+(altitude(i)-5)+')')
  const walker=scene.querySelector('.wanderer')
  if(walker)walker.setAttribute('transform','translate('+point(a,n).map((x,k)=>between(x,point(b,n)[k])).join(' ')+')')
}
