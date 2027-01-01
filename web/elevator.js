import { glide, prepareWheel, stopWheel } from './transit.js'
import { questions } from './questions.js'
import { catalogue, judgedPassage } from './data.js'
import { inventory, citation, journey, levelKinds } from './findings.js'
import { findingViews, writeRoute } from './model.js'
import { prose, esc, numerals, judgementList } from './markup.js'
import { icon } from './icons.js'
import { statuses, dock, moduleKey, station, symbols, elevator, road, sky, planet, course, pad, bearing, vessel, navigate, constellation, horizon, duration, ease } from './stations.js'

export const floors=Object.keys(levelKinds)
const subtitles=[
  'A carrier is the type used in a test. Lists and Maybe can give different answers.',
  'A single counterexample can rule out an equation.',
  'Extra laws distinguish classes that offer the same operations.',
  'A requirement can follow from another or fail on a particular type.',
  'Operations with the same type can behave differently.'
]
export const levelHeader=(i,climb=false)=>'<header>'+(climb?station(floors[i]):'')+'<small>Level '+i+'</small><h2>'+floors[i]+'</h2><p>'+subtitles[i]+'</p></header>'
const link=(mode,finding)=>writeRoute({mode,finding})
const meanings={
  Proved:'A checked derivation establishes this claim under the stated assumptions.',
  Checked:'The result covers the cases tested here. Passing a test does not establish a general law.',
  Argued:'The claim has a reasoned argument but has neither been checked nor proved.',
  Conjectured:'The claim is a proposal that still needs an argument or a test.'
}
const methods=new Set(Object.values(catalogue.concepts).flatMap(c=>c.operations??[]))
const inline=text=>esc(text).replace(/`([^`]+)`|\b([A-Za-z][\w']*)\b/g,(word,code,token)=>{
  const name=code??token
  return Object.hasOwn(catalogue.concepts,name)?'<strong class="className">'+name+'</strong>':
    code||methods.has(name)&&/[a-z][A-Z]/.test(name)?'<code class="method">'+name+'</code>':word
})
const block=(code,kind='example')=>code?'<pre class="'+kind+'">'+esc(code)+'</pre>':''
const para=text=>text?'<p>'+inline(text)+'</p>':''
export { statuses }
const labels={LawErratum:'Law correction',ClassErratum:'Class correction',LawClaim:'Law claim'}
export const kindLabel=kind=>labels[kind]??kind
export const moduleGuide=()=>moduleKey(levelKinds,kindLabel)

function reference(ref,byId){
  const target=byId.get(ref)
  const entity=target??citation(ref)
  const href=target?link(target.pages[0],ref):entity.href
  const [kind,owner,...tail]=ref.split('/')
  const label=kind==='law'?'<em>'+esc(tail.join('/').replaceAll(' · ',' — '))+'</em> for '+inline(owner):
    kind==='method'?'<code>'+esc(owner)+'</code>':inline(entity.heading)
  return '<a href="'+esc(href)+'">'+label+'</a>'
}

function anchor([label,url]){
  const title=label.replace(/ · (?:[a-zA-Z-]+ )?\d+(?:\.\d+)+(?: · L\d+)?$/,'').replaceAll(' · ', ', ')
  return '<a class="findingSource" href="'+esc(url)+'" title="'+esc(label)+'">'+esc(title)+'\u00a0↗︎</a>'
}

function credits(row,byId) {
  const sources=[...row.prior??[],...row.related??[],...row.source?[row.source]:[]]
  if(!sources.length)sources.push([row.subject+' laws in Orion',row.href])
  const refs=(row.cites??[]).map(ref=>reference(ref,byId))
  const links=[...new Map(sources.map(src=>[src[1],src])).values()].map(anchor)
  return '<div class="prior"><b>Known</b> '+inline(row.known)+' <span class="sources">'+links.join(', ')+'</span></div>'+
    (refs.length?'<details class="notes"><summary>Classes, laws and related claims</summary>'+
      '<ul class="findingCites">'+refs.map(ref=>'<li>'+ref+'</li>').join('')+'</ul></details>':'')
}

function relation({headers,rows}) {
  const th=(s,scope)=>'<th scope="'+scope+'">'+inline(s)+'</th>'
  return '<div class="comparison"><table><thead><tr>'+headers.map(s=>th(s,'col')).join('')+
    '</tr></thead><tbody>'+rows.map(([label,...values])=>'<tr>'+th(label,'row')+
      values.map(s=>'<td>'+inline(s)+'</td>').join('')+'</tr>').join('')+'</tbody></table></div>'
}

function evidence(r){
  const {checks=[],proofs=[],examples=[],sketch}=r
  const derivation=proofs.length?'<ul>'+proofs.map(p=>'<li>'+block(p,'step')+'</li>').join('')+'</ul>':''
  const proof=derivation||sketch?'<details class="proof"><summary>'+(derivation?'Proof':'Proof sketch')+
    '</summary>'+para(sketch)+derivation+'</details>':''
  const trials=checks.map(t=>'<li>'+inline(numerals(t.text))+(t.domain?'<small>'+inline(t.domain)+'</small>':'')+block(t.code?.replaceAll(' · ','\n'))+'</li>')
  const cases=examples.map(t=>'<li>For '+esc(t.instance)+' the results differ.'+
    (t.domain?'<p>'+esc(t.domain)+'</p>':'')+block([t.code,'Left:  '+t.left,'Right: '+t.right].filter(Boolean).join('\n').replaceAll(' · ','\n'))+'</li>')
  return proof+(cases.length||trials.length?'<details class="checks"><summary>Evidence</summary><ul>'+
    [...cases,...trials].join('')+'</ul></details>':'')
}

// A single reading order serves findings, their consequences and corrections.
function reading(r,byId){
  const definitions=(r.definitions??[]).map(d=>'<dt>'+inline(d.term)+'</dt><dd>'+inline(d.meaning)+block(d.example)+'</dd>')
  const context=(r.context??[]).map(para).join('')
  const equations=[...(r.equations??[]),...(r.statements??[])]
  const own=r.contribution&&r.text!==r.contribution?
    '<p class="contribution"><b>New</b> '+inline(r.contribution)+'</p>':''
  // Keep the contribution alongside the opening claim, even on a long card.
  const split=r.text.length>215?r.text.search(/[.!?] [A-Z]/):-1
  const [lead,detail]=split<0?[r.text,'']:[r.text.slice(0,split+1),r.text.slice(split+2)]
  return para(lead)+own+
    (r.table?relation(r.table):'')+
    (definitions.length?'<dl>'+definitions.join('')+'</dl>':'')+
    para(detail)+
    (r.before?'<div class="original">As published<blockquote>'+block(r.before,'quotation')+'</blockquote></div>':'')+
    (r.formula?'<div class="written">'+(r.before?'Proposed correction to ':'')+'<em>'+esc(r.lawName.replaceAll(' · ',' — '))+'</em>'+block(r.formula,'statement')+'</div>':'')+
    equations.map(s=>block(s,'statement')).join('')+block(r.example)+
    '<small class="meaning">'+esc(meanings[r.status])+'</small>'+
    evidence(r)+(context?'<details class="notes"><summary>Further context</summary>'+context+'</details>':'')+
    credits(r,byId)
}

function fold(r,byId){
  return `<details class="consequence" data-child="${esc(r.id)}">
    <summary>${inline(r.heading)} <small>${r.status}</small></summary>
    ${reading(r,byId)}</details>`
}

// Populate source text only when requested. It may include the same
// law under several pins and a separate judgement at each publication.
export function sourcePassages(row) {
  return [row,...row.children].map(r=>{
    const list=judgementList(r.sourceRefs,judgedPassage)
    return row.children.length?'<details><summary>'+esc(r.heading)+'</summary>'+list+'</details>':list
  }).join('')
}

export function card(row,mode,byId){
  const {id,heading,floor,href,kind,status}=row
  const atlas=href.startsWith('#atlas')
  const full=byId.get(id)??row
  return `<article data-finding="${esc(id)}" data-novel="${row.novel}">
    ${mode==='mondrian'?dock(row,byId):''}<div class="findingText">
    <div class="findingMeta"><a aria-label="Link to ${esc(heading)}" href="${esc(link(mode,id))}">L${floor}</a>
      ${kindLabel(kind)}<span>${esc(status)}</span></div>
    <h2>${inline(heading)}</h2>
    ${reading(row,byId)}
    ${full.children.map(n=>fold(n,byId)).join('')}
    <a class="findingPlace" href="${esc(href)}">${icon(atlas?'cube':'orion')}${atlas?'Atlas':esc(row.subject)+' in Orion'} →</a>
    <details class="notes" data-passages><summary>Source passages</summary></details>
    </div>
  </article>`
}

// A finding travels with the milestone that names it, or the earliest
// named prerequisite it uses. Open questions remain context for a stop.
function milestoneFor(r){
  const stops=journey.milestones
  const explicit=stops.find(m=>m.unlocks.includes(r.id))
  const introduction=k=>stops.find(m=>m.introduced?.some(t=>t.split(/[^\w]+/).includes(k)))
  return explicit??introduction(r.subject)??r.cites?.map(k=>introduction(k.split('/')[1])).find(Boolean)??
    // A gain without any findings of its own leaves earlier research in place.
    stops.findLast(m=>m.reached&&m.unlocks.length)
}

export function itinerary(list){
  const stars=Map.groupBy(list,milestoneFor)
  return journey.milestones.map(m=>({...m,stars:stars.get(m)??[]}))
}

// The journey already records the UTC+8 calendar day. Format its ISO
// midnight in UTC so a viewer west of Greenwich still sees that day.
const day=new Intl.DateTimeFormat('en-GB',{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'})
const milestoneStar=reached=>`<svg class="milestoneStar" viewBox="-12 -12 24 24"
  role="img" aria-label="${reached?'Reached':'Ahead'}"><path d="M0-10Q1-2 10 0Q1 2 0 10Q-1 2-10 0Q-1-2 0-10Z"/></svg>`
const dateLabel=date=>'<time datetime="'+esc(date)+'">'+day.format(new Date(date))+'</time>'
const stopName=({title,date})=>esc(title)+(date?' '+dateLabel(date):'')

// Readings have their own documents. Their milestones supply both
// entrances, so they never enter the registry of filterable views.
export function readingLinks(stops) {
  return stops.filter(m=>m.reading).map(m=>
    `<a class="frontierReading" href="${esc(m.reading)}" title="${esc(m.introduced.join(', '))}"><svg class="ic" viewBox="0 0 24 24" aria-hidden="true"><path d="m12 2 2.5 7.5L22 12l-7.5 2.5L12 22l-2.5-7.5L2 12l7.5-2.5Z"/><path d="m5 5 1 1m12 12 1 1M5 19l1-1M18 6l1-1"/></svg>${esc(m.title)}</a>`).join('')
}

const repository='https://github.com/bumbleblym/functorium'
const revisionLink=rev=>`<a class="findingSource" href="${repository}/commit/${rev}">View revision ${rev.slice(0,7)}\u00a0↗︎</a>`

// A name can move between edits. Resolve each definition in the postimage
// of its own change. Build this list only when the reader requests it.
export function revisionFiles({changed,entities,revision}){
  return '<ul class="findingCites">'+changed.map(path=>{
    const url=repository+'/blob/'+revision+'/'+path.split('/').map(encodeURIComponent).join('/')
    const names=Object.entries(entities[path]??{}).map(([name,line])=>
      '<a href="'+url+'#L'+line+'">'+esc(name)+'</a>')
    return '<li><a href="'+url+'">'+esc(path)+'</a>'+
      (names.length?'<div><code>'+names.join(', ')+'</code></div>':'')+'</li>'
  }).join('')+'</ul>'
}

function laterWork(changes){
  if(!changes?.length)return ''
  return `<details class="laterWork"><summary>Later work</summary><small>Dates in UTC+8</small>
    ${changes.map(({date,revision,summary})=>`<div>
      ${dateLabel(date)} <p>${esc(summary)}</p>${revisionLink(revision)}
      <details data-changes="${revision}"><summary>Files and definitions</summary></details>
    </div>`).join('')}</details>`
}

export function milestone(m,i,byId) {
  const topics=[...(m.introduced??[]).map(topic=>
    m.reading?'<a href="'+esc(m.reading)+'">'+esc(topic)+'</a>':esc(topic)),...(m.views??[]).map(view=>
    '<a href="'+esc(link(view))+'">'+esc(findingViews[view])+'</a>')]
  const notes=m.unlocks.filter(id=>!byId.has(id)).map(k=>{
    const {heading,href,text}=citation(k)
    const corner=journey.corners[k.split('/')[1]]
    return '<p><a href="'+esc(href)+'">'+inline(heading)+'</a>'+(heading.endsWith('?')?' ':'. ')+inline(text)+
      (corner?' '+inline(corner.known)+' '+inline(corner.why):'')+'</p>'
  })
  return `<header data-milestone="${m.id}"><small>${String(i+1).padStart(2,'0')} / ${m.reached?'Reached':'Ahead'}</small>
    <h2>${stopName(m)}</h2><p>${esc(m.summary)}</p>
    ${m.reached?`<p class="introduced">${topics.join(', ')}</p>
      ${revisionLink(m.revision)}${laterWork(m.extensions)}`:''}
    ${notes.length?'<details><summary>Open questions</summary>'+notes.join('')+'</details>':''}</header>`
}
export function landing(stop,i,walk,byId,empty=false) {
  const {stars}=stop
  const title=walk?milestone(stop,i,byId):levelHeader(i,true)
  const next=walk&&journey.milestones[i+1]
  const list=stars.slice(0,3).map(r=>`<button data-anchor="${esc(r.id)}">${inline(r.heading)} <span>↑</span></button>`).join('')
  return `<div class="landing">${title}
    ${list?`<div class="nearby"><small>${prose.count(stars.length,'finding')} above</small>${list}</div>`:''}
    ${next?`<button class="nextStop" data-stop="${i+1}">Next · ${stopName(next)} ↑</button>`:''}
    ${empty?'<p class="noMatches">No matching findings. <button data-clear>Clear search</button></p>':''}</div>`
}

function statusFilter(){
  return `<span class="findFilter">${icon('filter')}
    <select data-filter="status" aria-label="Status" title="Filter by status">
      <option value="">Status</option>${statuses.map(x=>'<option>'+esc(x)+'</option>').join('')}
    </select></span>`
}

export const matches=(r,f)=> (!f.status||f.status===r.status) &&
  (!f.search||[r.heading,r.subject,r.text,r.formula,r.before,r.known,r.contribution,r.example,r.sketch,r.lawName,
    ...(r.statements??[]),...(r.equations??[]),...(r.definitions??[]).flatMap(Object.values),
    ...(r.table?.headers??[]),...(r.table?.rows.flat()??[]),...(r.context??[]),...(r.lines??[]),
    ...(r.prior??[]).flat(),...(r.related??[]).flat()].join(' ').toLowerCase().includes(f.search.toLowerCase()))
const includes=(r,f)=>(!f.status||r.status===f.status)&&(matches(r,f)||r.children.some(n=>matches(n,{search:f.search})))

export function launchSummary(walk,chosen){
  return (walk?prose.count(journey.milestones.length,'milestone'):prose.count(floors.length,'level'))+
    ', '+prose.count(chosen.length,'finding')+', '+prose.count(chosen.filter(r=>r.novel).length,'novel finding')
}
export const findingTotal=(mode,n)=>prose.count(n,mode==='errata'?'correction':'finding')

// A single projection drives the vehicle, surface, reading and wheel.
// Keep all lengths in panel pixels until the final SVG projection.
// The scene artwork has its own raster allowance at full zoom.
const magnification=1.5
const smoothStep=x=>x*x*(3-2*x)
const reveal=(t,from)=>smoothStep(Math.max(0,(t-from)/(1-from)))
const controlsAt=.74
function launchPath(x){
  if(x>.5)return 1-launchPath(1-x)
  const ramp=.165
  const distance=x<ramp?x*x/ramp*(1-x/(3*ramp)):x-ramp/3
  return distance/(1-2*ramp/3)
}
const fadeEnd=launchPath(.49)

function journeyCamera(width,height,rail,home,walk){
  const unit=Math.min(rail/220,.9*height/550)
  const ground=Math.min(.82*height,.94*height-46)
  // The fins extend 42 units below the ship. The gantry is 4% of
  // the sky tall and begins 63 units below the centre of the cab.
  const foot=walk?42*unit:63*unit+.04*height
  const launchY=ground-.5*height-foot
  function at(t){
    // Pan and zoom share one distance. Ease the lens into a hold
    // as the pan continues through the middle of the journey.
    const ascent=.55*t+.45*ease(t)
    const limit=.5, brake=.075
    const remaining=Math.max(0,limit-ascent)
    const reach=limit-brake/2
    const lens=remaining<brake?reach-remaining*remaining/(2*brake):ascent
    const zoom=1+(magnification-1)*lens/reach
    const takeoff=.6
    const flight=ease(Math.max(0,(t-takeoff)/(1-takeoff)))
    const pan=(width-rail)*.5*(1-ascent)
    const target=launchY*(1-ascent)+(home-.5*height)*ascent
    // Undo the projected lift to keep the vehicle on its arc. The
    // road counter-zooms about the ship's starting position.
    const lift=walk?pad*unit*(1-zoom)*flight*(1-flight):.2*height*zoom*flight
    const offset=target-zoom*launchY*(1-flight)-lift
    // Start the surface fade when the lens settles. Round its tail
    // to transparent below half a step of 8-bit alpha. This gives
    // visibility the same end hold on the scroll and launch clocks,
    // even if WebKit lands a fractional pixel short after a resize.
    const surface=1-reveal(t,limit)
    return {ascent,flight,zoom,pan,offset,
      title:1-smoothStep(Math.min(1,t/fadeEnd)),
      surface:surface<.5/255?0:surface,
      reading:reveal(t,.66),controls:reveal(t,controlsAt),
      mapY:(launchY-pad*unit)*(1-flight),mapScale:1+flight*(1/zoom-1)}
  }
  // The same composed transform gives the starting pose of the
  // unbanked close-up without asking either SVG for its screen CTM.
  function project({pan,offset,zoom},x,y,size,angle=0){
    return {x:pan+.5*rail+x*zoom,y:.5*height+offset+y*zoom,size:size*zoom,angle}
  }
  return {unit,ground,foot,launchY,at,project}
}

// WebKit pays for the length of an effect even on its straight
// stretches. Retain bends and the exact ends of holds. Bound the
// interpolation error in screen space on each independent channel.
// Fades use one part in 512. Distances use a fifth of a CSS pixel.
function keyframes(samples,prop,value,coordinates){
  const values=samples.map(value)
  const paths=coordinates?coordinates.map(f=>samples.map(f)):
    [values.map(v=>prop==='visibility'?Number(v==='visible'):v*100)]
  const end=samples.length-1
  const frames=[]
  function keep(i){
    frames.push({offset:i/end,[prop]:values[i]})
  }
  function segment(a,b){
    let worst=.2,split
    for(const path of paths){
      const slope=(path[b]-path[a])/(b-a)
      for(let i=a+1;i<b;i++){
        const error=Math.abs(path[i]-path[a]-slope*(i-a))
        if(error>worst){worst=error;split=i}
      }
    }
    if(split){segment(a,split);segment(split,b)}
    else keep(a)
  }
  let from=0
  for(let i=1;i<end;i++){
    if(paths.some(v=>(v[i-1]===v[i])!==(v[i]===v[i+1]))){
      segment(from,i)
      from=i
    }
  }
  segment(from,end)
  keep(end)
  return frames
}

// Give the finger immediate feedback. Leave scrolling and activation
// native. Touch implicitly captures the pointer, so a drag can finish
// outside the button without ever delivering pointerleave.
function pressFeedback(button){
  let press,cancelled
  function finish(cancel){
    press=null
    cancelled=cancel
    button.classList.remove('pressed')
    window.removeEventListener('blur',blur)
  }
  function blur(){finish(true)}
  button.onpointerdown=e=>{
    if(!e.isPrimary||e.button!==0)return
    cancelled=false
    press={id:e.pointerId,x:e.clientX,y:e.clientY}
    button.classList.add('pressed')
    window.addEventListener('blur',blur)
  }
  button.onpointerleave=button.onpointercancel=button.onlostpointercapture=e=>{
    if(e.pointerId===press?.id)finish(true)
  }
  button.onpointermove=button.onpointerup=e=>{
    if(e.pointerId!==press?.id)return
    const distance=Math.hypot(e.clientX-press.x,e.clientY-press.y)
    if(distance>10 || (distance && !button.contains(document.elementFromPoint(e.clientX,e.clientY))))finish(true)
    else if(e.type==='pointerup')finish(false)
  }
  button.onclick=e=>{
    // A drag back onto the control can produce a compatibility click.
    // Keyboard and assistive activation have no pointer click count.
    if(cancelled&&e.detail){
      e.preventDefault()
      e.stopPropagation()
    }
    cancelled=false
  }
}

// Retire the old observer before hiding the reader. A hidden reader
// still receives resize notifications but has no viewport to project.
export function leaveFrontier(root){
  root._dismissWheel?.()
  root._endFlight?.()
  root._viewSize?.disconnect()
  root.querySelector('.moduleKey:popover-open')?.hidePopover()
}

export function showFrontier(root,{mode,finding}){
  // The inactive reader stays mounted. Only a different route replaces
  // its articles, filters, disclosures and scene.
  const previous=root._reading
  if(previous?.mode===mode && previous.finding===finding){
    previous.resume?.()
    return
  }
  root.onclick=root.onkeydown=root.onscroll=null
  const mounted=root._reading={mode,finding}
  const all=inventory()
  const list=all.filter(r=>r.pages.includes(mode))
  const byId=new Map(all.map(r=>[r.id,r]))
  const row=byId.get(finding)
  const single=row?.pages.includes(mode)
  const climb=mode==='mondrian', walk=mode==='bifrost'
  const travel=climb||walk
  // Mobile WebKit can clip fixed descendants of the journey's scroller.
  // Give just the globe a viewport layer behind the journey controls.
  const frame=document.querySelector('.planetFrame')
  frame.innerHTML=travel&&!single?'<div class="planetCamera"></div>':''
  const globe=frame.firstElementChild
  root.innerHTML=`${symbols}<div class="findInner"><div class="findHead">
    <nav class="findTabs" aria-label="Frontier">
    ${Object.entries(findingViews).map(([key,label])=>'<a href="'+esc(link(key))+'" '+(key===mode?'aria-current="page"':'')+'>'+label+'</a>').join('')}
    </nav>
    ${single?'<a href="'+esc(link(mode))+'">← All findings</a>':''}
    ${readingLinks(journey.milestones)}
    </div><div class="findBody"></div></div>
    ${single?'':`<div class="findDock">
      <div class="stops">
        ${climb?`<button class="openKey" popovertarget="moduleKey" aria-label="Module key" title="Module key">${icon('legend')}</button>`:''}
        ${walk?'':statusFilter()}
        ${travel?`<button class="position" aria-haspopup="dialog" aria-label="Jump to ${walk?'milestone':'level'}"
          aria-expanded="false" aria-controls="destinationPicker" aria-describedby="currentStop">${icon('layers')}<b hidden id="currentStop"></b></button>
          <div id="destinations" role="listbox" tabindex="0" aria-label="${walk?'Milestones':'Levels'}" hidden></div>`:''}
      </div>
      <div class="searchSlot"><label class="findSearch">${icon('search')}
        <input type="search" placeholder="Search" aria-label="Search findings" aria-keyshortcuts="/">
      </label></div>
    </div>`}
    ${climb&&!single?moduleGuide():''}`
  root.scrollTop=0
  const body=root.querySelector('.findBody')
  body.addEventListener('toggle',({target})=>{
    if(!target.open||target.childElementCount>1)return
    if(target.matches('[data-changes]')){
      const stop=journey.milestones.find(m=>m.id===target.closest('[data-milestone]').dataset.milestone)
      const change=stop.extensions.find(c=>c.revision===target.dataset.changes)
      target.insertAdjacentHTML('beforeend',revisionFiles(change))
      return
    }
    if(!target.matches('[data-passages]'))return
    const row=byId.get(target.closest('[data-finding]').dataset.finding)
    target.insertAdjacentHTML('beforeend',sourcePassages(row))
  },true)
  if(single){ body.innerHTML='<div class="findingCards single">'+card(row,mode,byId)+'</div>';return }
  const menu=root.querySelector('#destinations')
  const picker=root.querySelector('.position')
  if(picker)pressFeedback(picker)
  const search=root.querySelector('.findSearch input')
  const status=root.querySelector('[data-filter="status"]')
  const dock=root.querySelector('.findDock')
  const key=root.querySelector('.moduleKey')
  // Only the reading becomes inert. Keep the controls available and
  // restore the exact reading position when the key closes.
  if(key)key.ontoggle=()=>{body.inert=key.matches(':popover-open')}
  function clearSearch(){
    search.value=''
    search.focus({preventScroll:true})
    filter()
  }
  search.onkeydown=e=>{
    if(e.key!=='Escape')return
    e.preventDefault()
    if(search.value)clearSearch()
    else search.blur()
  }
  const values={}
  // Reuse the actual articles across filter edits. Re-parsing all the
  // evidence and SVG icons for each keystroke is especially costly on phones.
  const articles=new Map()
  const template=document.createElement('template')
  function fill(container,rs){
    const fresh=rs.filter(r=>!articles.has(r.id))
    if(fresh.length){
      template.innerHTML=fresh.map(r=>card(r,mode,byId)).join('')
      for(const article of template.content.children)articles.set(article.dataset.finding,article)
    }
    container.append(...rs.map(r=>articles.get(r.id)))
  }
  const head=root.querySelector('.findHead')
  function fit(){
    // Keep the cab and the legend clear of the actual stack even
    // before it fades in. Its contents determine its footprint.
    const controls=dock.offsetHeight
    const {height}=head.getBoundingClientRect()
    root.style.setProperty('--dock',controls+'px')
    root.style.setProperty('--skyHeight',Math.max(120,root.clientHeight-height)+'px')
    return controls
  }
  fit()
  let terminal,stopIndex=0,origin,wheel
  function draw(edit=false){
    root._endFlight?.()
    wheel?.remove()
    // Articles survive filtering. Restore the old terminal to its card.
    if(terminal)terminal.style.translate=''
    const chosen=list.filter(r=>includes(r,values))
    // A miss retains the current landing. The search must remain
    // reachable when every card has been filtered out.
    const empty=!chosen.length
    const stops=walk?itinerary(chosen):floors.map((title,i)=>({title,stars:chosen.filter(r=>r.floor===i)}))
    const visits=(stop,i)=>walk||stop.stars.length||(climb&&empty&&i===stopIndex)
    const points=walk&&course(stops)
    const ending='The stars'
    const buttons=stops.map((stop,i)=>`<button data-stop="${i}" ${visits(stop,i)?'':'disabled'}
        ${walk?`data-reached="${stop.reached}"`:''}>
      <data value="${i}">${walk?milestoneStar(stop.reached)+(i+1):i}</data>
      <strong>${stopName(stop)}</strong> <small>${stop.stars.length}</small></button>`)
    if(menu){
      menu.hidden=true
      picker.setAttribute('aria-expanded','false')
      menu.innerHTML=`<button data-end><span aria-hidden="true">✧</span> ${ending}</button>`+buttons.reverse().join('')
    }
    if(globe)globe.innerHTML=planet(walk&&stops[0].id)
    const intro=travel?`<aside class="stations">${sky(walk&&stops[0].id)}
        <div class="launchTitle"><h1>${findingViews[mode]}</h1>
         <p>${launchSummary(walk,chosen)}</p>
        </div>
        <div class="launchFrame"><div class="vehicle" aria-hidden="true">
          <span class="launchScene" aria-hidden="true">
            ${walk?road(stops,points):elevator()}</span></div></div>
        <button class="begin" data-stop="${stops.findIndex(visits)}">${walk?'Chart a course':'Start the ascent'} ↑</button>
        ${walk?'<div class="horizon" role="status"></div>':''}
      </aside>`:''
    body.className='findBody '+mode
    body.innerHTML=intro+`<div class="findingStream"><div class="findTotal" aria-live="polite">${findingTotal(mode,chosen.length)}</div>
      ${stops.map((m,i)=>!visits(m,i)?'':`<section data-stage="${i}">
        ${travel?landing(m,i,walk,byId,empty):levelHeader(i)}
        ${m.stars.length?'<div class="findingCards"></div>':''}</section>`).join('')}
      ${!empty||travel?'':'<p>No matches. Try changing a filter.</p>'}</div>`
    const panel=body.querySelector('.stations')
    const sections=[...body.querySelectorAll('[data-stage]')]
    for(const section of sections){
      const rs=stops[section.dataset.stage].stars
      if(rs.length)fill(section.querySelector('.findingCards'),rs)
      for(const el of section.querySelectorAll('[data-child]')){
        const row=byId.get(el.closest('article').dataset.finding)
        const child=row.children.find(n=>n.id===el.dataset.child)
        el.open=!!values.search&&matches(child,{search:values.search})
        const proof=el.querySelector('.proof')
        if(proof)proof.open=el.open&&proof.textContent.toLowerCase().includes(values.search.toLowerCase())
      }
    }
    if(!travel){
      root.scrollTop=0
      root._viewSize?.disconnect()
      root._viewSize=new ResizeObserver(fit)
      mounted.resume=()=>root._viewSize.observe(head)
      mounted.resume()
      return
    }
    const wheelFrame=prepareWheel(panel,menu,picker,walk)
    const vehicle=panel.querySelector('.vehicle')
    const nav=[...menu.children]
    for(const [i,b] of nav.entries()){
      b.id='destination-'+i
      b.tabIndex=-1
      b.setAttribute('role','option')
    }
    const inscription=climb&&questions(panel)
    const message=panel.querySelector('.horizon')
    const position=picker.querySelector('b')
    const stars=panel.querySelector('.starlight')
    const stream=body.querySelector('.findingStream')
    const scenes=[...panel.querySelectorAll('.scenery')]
    const bands=scenes.map(scene=>[...scene.children].map(plane=>[...plane.children]))
    const camera=panel.querySelector('.launchScene')
    const title=panel.querySelector('.launchTitle')
    const map=panel.querySelector('.mapFrame')
    const mapDensity=map&&parseFloat(getComputedStyle(map).getPropertyValue('--density'))
    const exhaust=panel.querySelector('.exhaust')
    const planets=panel.querySelector('.waypoints')
    const surface=globe.querySelector('.planet')
    const firstLanding=sections[0]?.querySelector('.landing')
    // The layout slot fills a screen. Only the ink inside it needs
    // a texture when the first stop fades into view.
    const reading=document.createElement('div')
    reading.className='arrival'
    if(firstLanding){
      reading.append(...firstLanding.children)
      firstLanding.replaceChildren(reading)
    }
    const cab=panel.querySelector('.cab')
    const carriage=panel.querySelector('.carriage')
    const gantry=panel.querySelector('.gantry')
    let lens,pose,tip,projection
    const cable=panel.querySelector('.cable')
    terminal=climb&&sections.at(-1)?.querySelector('article:last-child .skyNode')
    const start=panel.querySelector('.begin')
    start.disabled=!sections.length
    let active=-1,previous,launch,bearingAt
    // The landing altitudes are fixed between resizes. Measure the stream
    // after reflow (including when a disclosure opens), never per frame.
    let h,width,rail,home,ascentLimit,maximum,stages,endingAt,docking,shift=0,viewport
    const lookAhead=.41
    let departure,linked=[],script,range,animation,inset
    function measure(){
      if(!panel.isConnected)return
      const controls=fit()
      // A phone keyboard can shorten the stream by many screens.
      // Save the leg and fraction travelled before replacing its geometry.
      const box=panel.getBoundingClientRect()
      const bottom=Math.max(0,innerHeight-box.bottom)
      const resized=h!==undefined&&(h!==box.height||width!==box.width||inset!==bottom)
      inset=bottom
      const altitude=maximum-previous
      const leg=resized?stages.findLastIndex(s=>s.at<=altitude+1):-1
      const old=stages?.[leg]
      const sky=h
      viewport=root.clientHeight
      h=box.height
      width=box.width
      rail=vehicle.getBoundingClientRect().width
      // The cab, coupling and gantry need at most 17% of the sky
      // below the cab centre at the first landing, clear of the controls.
      const halfCab=climb&&cab.clientHeight*parseFloat(getComputedStyle(cab).scale)*.73*magnification/2
      if(climb){
        home=Math.min(.63*h,.83*h-controls)
        // A landing fills at least one screen, so at rest the last
        // level can be at most lookAhead of the way through its stage.
        // Leave the cab below its station even in short landscape skies.
        const station=firstLanding.querySelector('.levelStation').getBoundingClientRect()
        const clearance=station.bottom-firstLanding.getBoundingClientRect().top+halfCab+6
        const ceiling=Math.max(0,home-clearance)*floors.length/(floors.length-1+lookAhead)
        ascentLimit=Math.min(.44*h,ceiling)
      }
      frame.style.left=box.left+'px'
      frame.style.top=box.top+'px'
      frame.style.setProperty('--rail',rail+'px')
      lens=journeyCamera(width,h,rail,walk ? .5*h : home,walk)
      panel.style.setProperty('--unit',lens.unit+'px')
      globe.style.setProperty('--ground',lens.ground+'px')
      wheelFrame.measure(box)
      frame.style.setProperty('--skyHeight',h+'px')
      endingAt=undefined
      if(terminal){
        const module=terminal.getBoundingClientRect()
        // Keep the last module clear of the floating selector even
        // when we measure the sky before the controls have appeared.
        const available=h-controls
        docking={at:module.top-box.top+root.scrollTop-shift,
          limit:.96*available-module.height, halfCab}
        // Move the inscription alongside the dock when it cannot fit above it.
        panel.classList.toggle('alongside',docking.limit-2*docking.halfCab<.58*available+4)
      }
      maximum=root.scrollHeight-viewport
      const base=box.bottom+maximum-root.scrollTop
      stages=sections.map(section=>{
        const {bottom,height}=section.getBoundingClientRect()
        return {index:Number(section.dataset.stage),at:base-bottom,height}
      })
      if(launch===0)root.scrollTop=maximum
      else if((climb||resized)&&launch===1&&Math.abs(altitude-sky)<=1)root.scrollTop=maximum-h
      else if(resized){
        if(previous<sky)root.scrollTop=previous*h/sky
        else if(!old)root.scrollTop=maximum-h*launch
        else {
          // WebKit truncates scrollTop. Don't magnify that rounding
          // error each time the keyboard resizes a short landing.
          const offset=altitude-old.at
          const fraction=offset<=1?0:offset/old.height
          root.scrollTop=maximum-stages[leg].at-fraction*stages[leg].height
        }
      }
      if(departure&&!resized&&range===maximum)return
      const elapsed=departure?.[0].currentTime
      if(departure){
        cancelAnimationFrame(animation)
        for(const player of departure)player.cancel()
        departure=undefined
        root.scrollTop=maximum
      }
      if(stages.length&&(!script||resized||range!==maximum)){
        range=maximum
        prepareFlight(box.left)
      }
      previous=launch=pose=undefined
      follow()
      if(resized){
        if(wheel)wheel.resize()
        else wheelFrame.park()
      }
      if(elapsed!==undefined)depart(elapsed)
    }
    function location(altitude){
      const focus=altitude+h*lookAhead
      const stage=stages.findLast(s=>s.at<=focus)??stages[0]
      const i=stage?.index??0
      const fraction=stage?Math.max(0,Math.min(1,(focus-stage.at)/stage.height)):0
      const progress=walk?bearing([-altitude,...stages.map(s=>s.at-altitude)]):0
      return {focus,i,fraction,progress}
    }
    function field({ascent,title},{i,fraction,progress},finish){
      const high=Math.min(1,(i+fraction)/(floors.length-1))
      const depth=walk?1:Math.max(0,high*2.5-1.5)
      // Clear the reading column with the title. It has no stars of
      // its own until the final pullback. Keep the road lit throughout.
      const launchLight=.54*title
      const light=(walk ? .54*(1-ascent):launchLight)+depth*ascent*.56
      return {light,far:launchLight+light*finish,
        drift:ascent*85+(walk?progress/stops.length:high)*200}
    }
    function lift({flight,ascent,zoom},{i,fraction}){
      const rise=ascentLimit*(i+fraction)/floors.length
      return {rise,size:1-.27*flight,centre:lens.launchY*(1-flight)+.2*h*flight-rise*ascent/zoom}
    }
    // Stretch one painted rail from the upper anchor to the horizon.
    // Both endpoints are offsets from the centre in units of sky height.
    // Percentage translation also cancels the backing store's overscan.
    function rails({flight,centre,size},release=0){
      const upper=.26+.24*flight
      const lower=Math.min(upper,(centre+lens.foot*size+release)/h)
      return {upper,lower,transform:`translateY(${50*(lower-upper)}%) scaleY(${lower+upper})`}
    }
    const pan=p=>p.pan+'px 0px'
    const zoomAt=p=>`translateY(${p.offset}px) scale(${p.zoom})`
    const carriageAt=p=>`translateY(${p.centre}px) scale(${p.size})`
    const shiftY=y=>'translateY('+y+'px)'
    function sample(t){
      const altitude=t*h, here=location(altitude), p=lens.at(t)
      const craft=walk?vessel(points,p.flight):lift(p,here)
      return {...p,...field(p,here,0),...craft,altitude}
    }
    // These channels hold their final values throughout later stages.
    // They also paint directly on browsers without scroll timelines.
    const across=[p=>p.pan]
    const lensPath=[p=>p.offset,p=>p.zoom*h]
    const fixed=[
      [vehicle,'translate',pan,across],[frame,'translate',pan,across],
      [camera,'transform',zoomAt,lensPath],[globe,'transform',zoomAt,lensPath],
      [title,'opacity',p=>p.title],[start,'opacity',p=>p.title],
      [title,'visibility',p=>p.title?'visible':'hidden'],
      [start,'visibility',p=>p.title?'visible':'hidden']
    ]
    fixed.push([reading,'opacity',p=>p.reading])
    if(walk)fixed.push(
      // Move the road in its texture coordinates. One transform keeps
      // the mask and the road on the same native interpolation at lift-off.
      [map,'transform',p=>`translateY(${p.mapY*mapDensity}px) scale(${p.mapScale})`,
        [p=>p.mapY,p=>p.mapScale*h]],
      [surface,'translate',p=>'0px '+h*.44*p.flight+'px',[p=>h*.44*p.flight]],
      // The cropped planet already has a texture. Filtering its parent
      // blends another camera-sized surface while the road is moving.
      [surface,'opacity',p=>p.surface],
      [frame,'visibility',p=>p.surface?'visible':'hidden'],
      [planets,'--arrival',p=>Math.max(0,6*p.ascent-5)],
      [exhaust,'--thrust',p=>Math.min(1,p.flight*12)])
    else fixed.push([cable,'opacity',p=>1-p.ascent*.58])

    // A fractional landing can be one scroll pixel short. Finish the
    // scroll timeline where the direct camera reaches the first stop.
    // Otherwise a nearly finished native effect masks its settled style.
    const scrollSpan=()=>h-1
    // Use the same projected geometry with the document clock on
    // departure and the last screen of the scroll timeline on return.
    function prepareFlight(left){
      for(const effect of linked)effect.cancel()
      linked=[]
      const scene=[...fixed,
        [stars,'transform',p=>shiftY(p.drift),[p=>p.drift]],
        [stars.firstElementChild,'opacity',p=>p.light],
        [stars.lastElementChild,'opacity',p=>p.far]
      ]
      if(walk)scene.push(
        [map.querySelector('.wanderer'),'transform',p=>`translate(${p.x}px,${p.y}px) scale(${p.size})`,
          [p=>p.x,p=>p.y,p=>p.size*36]],
        [map.querySelector('.bank'),'transform',p=>'rotate('+p.angle+'rad)',[p=>p.angle*72]],
        [map.querySelector('#travelled rect'),'--trailCut',p=>p.y+'px',[p=>p.y]])
      else scene.push(
        [carriage,'transform',carriageAt,[p=>p.centre,p=>p.size*lens.foot]],
        [surface,'translate',p=>'0px '+(p.centre+lens.foot*p.size)+'px',[p=>p.centre+lens.foot*p.size]],
        [cable,'transform',p=>rails(p).transform,[p=>rails(p).upper*h,p=>rails(p).lower*h]])
      const knots=path=>Array.from({length:129},(_,i)=>sample(path(i/128)))
      if(typeof ScrollTimeline!=='undefined'&&'rangeStart' in Animation.prototype&&h>0&&maximum>=h){
        const timeline=new ScrollTimeline({source:root})
        const reverse=knots(x=>1-x)
        const rangeStart=100*(1-scrollSpan()/maximum)+'%'
        linked=scene.map(([el,...track])=>el.animate(keyframes(reverse,...track),
          {timeline,rangeStart,id:'return'}))
      }
      // The landing normally moves with the scroller. Only on the button
      // trip does it need a transform. Commit the scroll at handoff.
      const forward=knots(launchPath)
      // Invert the lens at the physical screen edge, below the safe
      // area. Keep two spare pixels for rounding and interpolation.
      if(walk){
        // Project the hull in the chart's units, with enough ink for
        // its largest size anywhere along the camera move.
        map.style.setProperty('--projection',lens.unit)
        map.style.setProperty('--hullScale',lens.unit*Math.max(...forward.map(p=>p.zoom*p.mapScale*p.size)))
      }else{
        // On the first landing the shaft ends at the surface. Position
        // both flypasts within that sky, even above a tall control stack.
        const p=forward.at(-1)
        const horizon=lens.project(p,0,p.centre+lens.foot*p.size,1).y
        scenes[stages[0].index].style.setProperty('--skyFraction',horizon/h)
      }
      // On a phone much of the wide arc is outside the viewport.
      // Keep the same projection and landing pad, but only blend
      // the part either edge can reach at any point in the pan.
      const diameter=Math.max(770,(walk?1.18:1.58)*innerWidth)
      const radius=Math.max(...forward.map(p=>{
        const centre=left+p.pan+rail/2
        return Math.max(centre,innerWidth-centre)/p.zoom
      }))
      const span=2*Math.ceil(radius+2)
      const view=surface.viewBox.baseVal
      view.width=1000*span/diameter
      view.x=-view.width/2
      surface.style.setProperty('--span',span+'px')
      const depth=Math.max(...forward.map(p=>{
        const horizon=walk?lens.ground-h/2+h*.44*p.flight:p.centre+lens.foot*p.size
        return (h/2+inset-p.offset)/p.zoom-horizon
      }))
      const crop=Math.min(450,60+Math.ceil((depth+2)*750/h))
      if(surface.viewBox.baseVal.height!==crop){
        surface.viewBox.baseVal.height=crop
        surface.style.setProperty('--crop',100*crop/750+'%')
      }
      scene.push([firstLanding,'transform',p=>shiftY(p.altitude),[p=>p.altitude]])
      const timing={duration:duration(h,h),fill:'both'}
      // One clock drives the CSS for both corners. Giving each part its
      // own compositor effect drops a frame when the dock becomes visible.
      scene.push([dock,'--dock-reveal',p=>p.controls])
      script=scene.map(([el,...track])=>new KeyframeEffect(el,keyframes(forward,...track),timing))
    }
    function moveBands(altitude,focus,i){
      // Anchor each pair to its landing. Distant layers pass more slowly
      // than the shaft. Recycle a band only when clear of both edges,
      // at the same altitude on the way back as on the climb.
      const gap=h*1.25
      for(const {index,at} of stages){
        // Even paused animations cost WebKit layers. Prepare a level
        // one sky ahead, then keep its paused pose for the return.
        // A direct jump can skip several whole levels. Mount only
        // the landing and its neighbours, also on the return trip.
        if(scenes[index].hidden){
          if(index!==i && Math.abs(at-focus)>h)continue
          scenes[index].hidden=false
        }
        bands[index].forEach((plane,depth)=>{
          const distance=(altitude-at)/(1.75+index*.6-depth*.25)
          plane.forEach((band,j)=>{
            const travel=distance+j*gap
            band.style.transform=`translateY(${travel-2*gap*Math.round(travel/(2*gap))}px)`
          })
        })
      }
    }
    let showingLanding
    function follow(y=root.scrollTop,departing){
      if(!panel.isConnected||previous===y)return
      previous=y
      const altitude=maximum-y
      // The final empty screen sits above the last article.
      const finish=stages.length?smoothStep(Math.min(1,Math.max(0,1-y/h))):0
      const t=departing??Math.min(1,Math.max(0,altitude/scrollSpan()))
      const previousPose=pose
      if(launch!==t)pose=lens.at(t)
      const {ascent,zoom,flight}=pose
      const direct=departing===undefined&&(!linked.length||!previousPose||t===0||t===1)
      if(launch!==t){
        launch=t
        if(direct)for(const [el,prop,f] of fixed)el.style.setProperty(prop,f(pose))
        const readable=pose.reading>0
        if(firstLanding&&showingLanding!==readable){
          showingLanding=readable
          firstLanding.style.pointerEvents=readable?'':'none'
          if(!walk)panel.classList.toggle('flying',readable)
        }
        if(previousPose?.controls!==pose.controls){
          if(departing===undefined)dock.style.setProperty('--dock-reveal',pose.controls)
          if(dock.inert!==!pose.controls){
            dock.inert=!pose.controls
            if(dock.inert)wheel?.remove()
          }
        }
      }
      // Bifrost's departure already has a sampled route. Only manual
      // travel and the handoff need a bearing through all milestones.
      if(walk&&departing!==undefined)return
      const here=location(altitude)
      const {focus,i,progress}=here
      if(direct){
        const {light,far,drift}=field(pose,here,finish)
        stars.firstElementChild.style.opacity=light
        stars.lastElementChild.style.opacity=far
        stars.style.transform=shiftY(drift)
      }
      let craft
      if(walk){
        // Leave the pad only after the camera move. At the first stop
        // rejoin the unmodified scroll bearing for all the planet hops.
        const next=progress<1?flight:progress
        const pullback=endingAt!==finish && (finish>0 || vehicle.querySelector('.wide'))
        if(next!==bearingAt || pullback){
          if(pullback)projection=constellation(vehicle,points,finish,width,h,rail)
          tip=navigate(vehicle,points,next,projection)
          bearingAt=next
        }
        const {x=0,y=0,size=lens.unit,angle=0}=projection??{}
        const dx=size*(tip.x*Math.cos(angle)-tip.y*Math.sin(angle))
        const dy=size*(tip.x*Math.sin(angle)+tip.y*Math.cos(angle))
        craft=lens.project(pose,(x+dx)*pose.mapScale,
          pose.mapY+(y+dy)*pose.mapScale,size*tip.size*pose.mapScale,tip.angle+angle)
        // Pullback centres the rail outside the camera's magnification.
        craft.x+=(width-rail)*finish/2
      }else {
        // Scenery starts with the first reading. While scrolling back,
        // keep the bands moving through their fade out.
        if(departing===undefined||pose.reading)moveBands(altitude,focus,i)
        // Meet the last module as it scrolls down. Stop both together
        // before the module can disappear below the viewport.
        let {centre,size,rise}=lift(pose,here)
        if(docking && (finish || shift)){
          const top=docking.at-y
          shift=Math.min(0,docking.limit-top)
          terminal.style.translate=shift?`0 ${shift}px`:''
          const contact=top+shift-docking.halfCab
          centre+=Math.max(0,contact-(home-rise))/zoom
        }
        // Keep the horizon at the foot of the gantry. They share the
        // carriage transform through Carriers, then recede together in
        // screen pixels. Move the cached texture without changing its SVG.
        if(departing!==undefined)return
        craft=lens.project(pose,0,centre,1.8*lens.unit*size)
        if(direct)carriage.style.transform=carriageAt({centre,size})
        const release=Math.max(0,altitude-h-1)
        frame.style.visibility=gantry.style.visibility=release>h?'hidden':''
        if(release<=h){
          gantry.style.translate=`-50% ${release/(zoom*size)}px`
          const horizon=(centre+lens.foot*size+release/zoom)+'px'
          if(direct)surface.style.translate=`0 ${horizon}`
        }
        if(direct)cable.style.transform=rails({centre,size,flight},release/zoom).transform
      }
      if(endingAt!==finish){
        endingAt=finish
        if(walk)vehicle.style.transform=finish?`translateX(${(width-rail)*finish/2}px)`:''
        else {
          cable.style.setProperty('--upper',1-finish)
          inscription(Math.max(0,2*finish-1))
        }
      }
      const index=finish>.5?stops.length:i
      wheelFrame.project(craft)
      if(index===active)return
      active=index
      stopIndex=i
      const atEnd=index===stops.length
      for(const scene of scenes)scene.classList.toggle('present',!atEnd&&Number(scene.dataset.sky)===i)
      for(const b of nav){
        const here=String(atEnd?b.hasAttribute('data-end'):+b.dataset.stop===i)
        if(b.getAttribute('aria-current')!==here)b.setAttribute('aria-current',here)
      }
      position.textContent=atEnd?ending:stops[i].title
      picker.title=picker.getAttribute('aria-label')+' · '+position.textContent
      if(!wheel)wheelFrame.park()
      if(walk)message.textContent=atEnd?horizon:''
      if(walk){
        vehicle.querySelector('[data-star][aria-current]')?.removeAttribute('aria-current')
        if(!atEnd)vehicle.querySelector('[data-star="'+i+'"]').setAttribute('aria-current','step')
      }
    }
    const stop=()=>{
      cancelAnimationFrame(animation)
      animation=undefined
      if(departure){
        const progress=departure[0].effect.getComputedTiming().progress
        // Commit and read the browser's rounded offset before changing
        // effects. A scroll read after cancellation forces another layout.
        root.scrollTop=maximum-h*launchPath(progress)
        const y=root.scrollTop
        for(const track of departure)track.cancel()
        departure=undefined
        for(const effect of linked)effect.play()
        previous=launch=pose=undefined
        follow(y)
      }
      if(!wheel)panel.classList.remove('moving')
    }
    // Changing the wheel listener rebuilds WebKit's hit regions for
    // every card. Delegate once and restrict interrupts to this reader.
    const interrupt=e=>{
      if((departure||animation!==undefined)&&e.target instanceof Node&&root.contains(e.target))stop()
    }
    function suspend(){
      window.removeEventListener('wheel',interrupt)
      root.removeEventListener('touchstart',interrupt)
      stop()
      for(const effect of linked)effect.cancel()
      root._endFlight=null
    }
    function depart(elapsed=0){
      // The scroll timeline still points to the pad on the frame that
      // commits the new scroll offset. Reattach it at the new position.
      for(const effect of linked)effect.cancel()
      const origin=document.timeline.currentTime-elapsed
      departure=script.map(effect=>{
        const player=new Animation(effect,document.timeline)
        player.id='departure'
        player.startTime=origin
        return player
      })
      const lead=departure[0]
      lead.finished.then(()=>{if(departure?.[0]===lead)stop()},()=>{})
      // Passive details (bird bands and input availability)
      // follow the same position. They never pace the camera or reading.
      function details(){
        if(!panel.isConnected){stop();return}
        const t=launchPath(lead.effect.getComputedTiming().progress)
        follow(maximum-h*t,t)
        animation=requestAnimationFrame(details)
      }
      animation=requestAnimationFrame(details)
    }
    function targetY(dest){
      if(dest.hasAttribute('data-end'))return 0
      if(!dest.dataset.anchor){
        const stage=stages.find(s=>s.index===Number(dest.dataset.stop))
        if(stage)return maximum-stage.at
        return
      }
      const target=articles.get(dest.dataset.anchor)
      if(!target)return
      return root.scrollTop+target.getBoundingClientRect().top-panel.getBoundingClientRect().top
    }
    function land(dest){
      const top=targetY(dest)
      if(top===undefined)return
      // An instant jump can leave the scroll effects showing the pad
      // until the next refresh. Commit the projected pose synchronously,
      // as we do when handing a running departure to a finger.
      const leaving=launch<1
      if(leaving)for(const effect of linked)effect.cancel()
      root.scrollTop=top
      follow()
      if(leaving)for(const effect of linked)effect.play()
    }
    function ascend(top,begin){
      const from=root.scrollTop
      const distance=top-from
      panel.classList.add('moving')
      if(begin&&from===maximum)return depart()
      const ms=duration(distance,h)
      const path=from===maximum?launchPath:glide
      const began=performance.now()
      function frame(now){
        if(!panel.isConnected)return
        const t=Math.min(1,Math.max(0,(now-began)/ms))
        // Keep the camera on the fractional trajectory. Reading back a
        // rounded scrollTop quantises a wide pan into visible steps.
        const progress=path(t), y=from+distance*progress
        root.scrollTop=y
        // At rest, anchor the wheel at the browser's actual landing.
        // A trailing scroll notification then leaves that pose intact.
        follow(t===1?root.scrollTop:y)
        if(t===1)stop()
        else animation=requestAnimationFrame(frame)
      }
      animation=requestAnimationFrame(frame)
    }
    root.onclick=e=>{
      if(e.target.closest('.stopWheel'))return
      stop()
      if(e.target.closest('.position')){
        // Lock only this scroll box. Toggling the wheel must not make
        // the cascade search the entire reading for a picker descendant.
        root.style.overflowY='hidden'
        wheel=stopWheel(panel,menu,picker,walk,wheelFrame,land,()=>{
          root.style.overflowY=''
          wheel=undefined
          root._dismissWheel=null
        })
        root._dismissWheel=wheel.remove
        return
      }
      if(e.target.closest('[data-clear]')){clearSearch();return}
      if(e.target.closest('.begin'))root.focus({preventScroll:true})
      const dest=e.target.closest('[data-stop],[data-anchor]')
      if(!dest)return
      if(matchMedia('(prefers-reduced-motion: reduce)').matches)land(dest)
      else {
        const top=targetY(dest)
        if(top!==undefined)ascend(top,dest.matches('.begin'))
      }
    }
    root.onkeydown=e=>{
      if(['ArrowUp','ArrowDown','PageUp','PageDown','Home','End'].includes(e.key))stop()
    }
    search.onfocus=()=>{
      stop()
      key?.hidePopover()
      if(launch<=controlsAt){
        // A keyboard shortcut from home goes straight to the first
        // landing so the filter has somewhere to show its results.
        root.scrollTop=maximum-h
        follow()
      }
    }
    // Scroll events already arrive before paint. A second animation-frame
    // callback would leave the ship a frame behind direct manipulation.
    // Ignore the browser clamping scrollTop before ResizeObserver
    // can project the previous position into the resized viewport.
    root.onscroll=()=>{if(!root.hidden&&!animation&&!departure&&viewport===root.clientHeight)follow()}
    root._viewSize?.disconnect()
    root._viewSize=new ResizeObserver(measure)
    function observe(){
      window.addEventListener('wheel',interrupt,{passive:true})
      root.addEventListener('touchstart',interrupt,{passive:true})
      root._endFlight=suspend
      for(const element of [root,head,panel,stream,...sections])root._viewSize.observe(element)
    }
    mounted.resume=()=>{
      observe()
      // Reopen at the launch pad as on first entry. Reuse the existing
      // scroll effects unless a resize or disclosure changed the route.
      launch=0
      for(const effect of linked)effect.play()
      measure()
    }
    observe()
    if(edit){
      const stage=empty?stopIndex:!values.search?origin:undefined
      const landing=sections.find(s=>+s.dataset.stage===stage)
      const target=landing??stream.querySelector('article')
      const side=landing?'bottom':'top'
      root.scrollTop+=target.getBoundingClientRect()[side]-panel.getBoundingClientRect()[side]
    }else root.scrollTop=root.scrollHeight-root.clientHeight
    measure()
  }
  function filter(){
    if(search.value&&!values.search)origin=stopIndex
    values.search=search.value
    values.status=status?.value
    draw(true)
    if(!values.search)origin=undefined
  }
  search.oninput=filter
  if(status)status.oninput=()=>{
    status.title=status.value?'Status · '+status.value:'Filter by status'
    filter()
  }
  draw()
}
