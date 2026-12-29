import { glide, prepareWheel, stopWheel } from './transit.js'
import { questions } from './questions.js'
import { inventory, citation, journey, levelKinds } from './findings.js'
import { findingViews, writeRoute } from './model.js'
import { prose, esc } from './markup.js'
import { icon } from './icons.js'
import { dock, moduleKey, station, symbols, elevator, road, sky, planet, course, bearing, navigate, constellation, horizon, duration, ease } from './stations.js'

const floors=Object.keys(levelKinds)
const subtitles=['What changes with the carrier','Where an equation fails','Where the laws split a class','Separators and implications','Axes, duals and families of operations']
export const levelHeader=(i,climb=false)=>'<header>'+(climb?station(floors[i]):'')+'<small>Level '+i+'</small><h2>'+floors[i]+'</h2><p>'+subtitles[i]+'</p></header>'
const link=(mode,finding)=>writeRoute({mode,finding})
const inline=s=>esc(s).replace(/`([^`]+)`/g,'<code>$1</code>')
const statuses=['Proved','Checked','Argued','Conjectured']
const labels={LawErratum:'Law correction',ClassErratum:'Class correction',LawClaim:'Law claim'}
const kindLabel=kind=>labels[kind]??kind
export const moduleGuide=()=>moduleKey(levelKinds,kindLabel)
function reference(ref,byId){
  const target=byId.get(ref)
  const entity=target??citation(ref)
  const href=target?link(target.pages[0],ref):entity.href
  return '<a href="'+esc(href)+'">'+esc(entity.heading)+'</a>'
}

const anchor=([label,url])=>'<a class="findingSource" href="'+esc(url)+'">'+esc(label)+' ↗︎</a>'
function credits(row){
  return (row.prior??[]).map(src=>'<div class="prior">Reproduces '+anchor(src)+'</div>').join('')+
    (row.related??[]).map(src=>'<div class="related">Related work · '+anchor(src)+'</div>').join('')
}
function evidence(row,byId) {
  const refs=(row.cites??[]).map(ref=>reference(ref,byId))
  const lines=row.lines??[]
  return (row.statements??[]).map(s=>'<pre class="statement">'+esc(s)+'</pre>').join('')+
    (lines.length?'<ul>'+lines.map(s=>'<li>'+inline(s)+'</li>').join('')+'</ul>':'')+
    (row.source?anchor(row.source):'')+
    (refs.length?'<div class="findingCites">'+refs.join(' · ')+'</div>':'')
}
function fold(r,byId){
  return `<details class="consequence" data-child="${esc(r.id)}">
    <summary>${esc(r.heading)} <small>${r.status}</small></summary>
    ${credits(r)}<p>${inline(r.text)}</p>${evidence(r,byId)}${context(r)}</details>`
}
const context=r=>r.context?.length?'<details class="notes"><summary>Further context</summary>'+
  r.context.map(s=>'<p>'+inline(s)+'</p>').join('')+'</details>':''

export function card(row,mode,byId){
  const {id,heading,floor,href,kind,status}=row
  const atlas=href.startsWith('#atlas')
  const full=byId.get(id)??row
  return `<article data-finding="${esc(id)}" data-novel="${row.novel}">
    ${mode==='mondrian'?dock(row,byId):''}<div class="findingMeta"><a aria-label="Link to ${esc(heading)}" href="${esc(link(mode,id))}">L${floor}</a>
      ${kindLabel(kind)}<span>${esc(status)}</span></div>
    <h2>${esc(heading)}</h2>
    ${credits(row)}
    ${row.before?'<blockquote>'+esc(row.before)+'</blockquote>':''}
    ${row.formula?'<pre>'+esc(row.formula)+'</pre>':''}
    <p>${inline(row.text)}</p>
    ${row.example?'<pre>'+esc(row.example)+'</pre>':''}
    ${evidence(row,byId)}${context(row)}
    ${full.children.map(n=>fold(n,byId)).join('')}
    <a class="findingPlace" href="${esc(href)}">${icon(atlas?'cube':'orion')}${atlas?'Atlas':esc(row.subject)+' in Orion'} →</a>
  </article>`
}

// A finding travels with the milestone that names it, or the earliest
// named prerequisite it uses. Open questions remain context for a stop.
function milestoneFor(r){
  const stops=journey.milestones
  const explicit=stops.find(m=>m.unlocks.includes(r.id))
  const introduction=k=>stops.find(m=>m.introduced?.some(t=>t.split(/[^\w]+/).includes(k)))
  return explicit??introduction(r.subject)??r.cites?.map(k=>introduction(k.split('/')[1])).find(Boolean)??
    stops.findLast(m=>m.reached)
}

export function itinerary(list){
  const stars=Map.groupBy(list,milestoneFor)
  return journey.milestones.map(m=>({...m,stars:stars.get(m)??[]}))
}

// Git records a calendar day. Keep it the same day in every viewer's zone.
const day=new Intl.DateTimeFormat('en-GB',{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'})
const milestoneStar=reached=>`<svg class="milestoneStar" viewBox="-12 -12 24 24"
  role="img" aria-label="${reached?'Reached':'Ahead'}"><path d="M0-10Q1-2 10 0Q1 2 0 10Q-1 2-10 0Q-1-2 0-10Z"/></svg>`
const stopName=({title,date})=>esc(title)+(date?' <time datetime="'+esc(date)+'">'+day.format(new Date(date))+'</time>':'')

export function milestone(m,i,byId) {
  const topics=[...(m.introduced??[]).map(esc),...(m.views??[]).map(view=>
    '<a href="'+esc(link(view))+'">'+esc(findingViews[view])+'</a>')]
  const notes=m.unlocks.filter(id=>!byId.has(id)).map(k=>{
    const {heading,href,text}=citation(k)
    const corner=journey.corners[k.split('/')[1]]
    return '<p><a href="'+esc(href)+'">'+esc(heading)+'</a> · '+inline(text)+
      (corner?' '+inline(corner.known)+' '+inline(corner.why):'')+'</p>'
  })
  return `<header data-milestone="${m.id}"><small>${String(i+1).padStart(2,'0')} / ${m.reached?'Reached':'Ahead'}</small>
    <h2>${stopName(m)}</h2><p>${esc(m.summary)}</p>
    ${m.reached?`<p class="introduced">${topics.join(' · ')}</p>
      <a class="findingSource" href="https://github.com/bumbleblym/functorium/commit/${m.revision}">View revision ${m.revision.slice(0,7)}\u00a0↗︎</a>`:''}
    ${notes.length?'<details><summary>Open questions</summary>'+notes.join('')+'</details>':''}</header>`
}
export function landing(stop,i,walk,byId,empty=false) {
  const {stars}=stop
  const title=walk?milestone(stop,i,byId):levelHeader(i,true)
  const next=walk&&journey.milestones[i+1]
  const list=stars.slice(0,3).map(r=>`<button data-anchor="${esc(r.id)}">${esc(r.heading)} <span>↑</span></button>`).join('')
  return `<div class="landing">${title}
    ${list?`<div class="nearby"><small>${prose.count(stars.length,'finding')} above</small>${list}</div>`:''}
    ${next?`<button class="nextStop" data-stop="${i+1}">Next · ${stopName(next)} ↑</button>`:''}
    ${empty?'<p class="noMatches">No matching findings. <button data-clear>Clear search</button></p>':''}</div>`
}

function selector(key,label,options) {
  return '<span class="findFilter"><select data-filter="'+key+'" aria-label="'+label+'"><option value="">'+label+'</option>'+
    options.map(x=>'<option>'+esc(x)+'</option>').join('')+'</select>'+icon('down')+'</span>'
}
export const matches=(r,f)=> (!f.status||f.status===r.status) &&
  (!f.search||[r.heading,r.subject,r.text,r.formula,r.before,...(r.context??[]),...(r.lines??[]),
    ...(r.prior??[]).flat(),...(r.related??[]).flat()].join(' ').toLowerCase().includes(f.search.toLowerCase()))
const includes=(r,f)=>(!f.status||r.status===f.status)&&(matches(r,f)||r.children.some(n=>matches(n,{search:f.search})))

export function launchSummary(walk,chosen){
  return (walk?prose.count(journey.milestones.length,'milestone'):prose.count(floors.length,'level'))+
    ' · '+prose.count(chosen.length,'finding')+' · '+prose.count(chosen.filter(r=>r.novel).length,'novel finding')
}
export const findingTotal=(mode,n)=>prose.count(n,mode==='errata'?'correction':'finding')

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

export function showFrontier(root,{mode,finding}){
  const all=inventory()
  const list=all.filter(r=>r.pages.includes(mode))
  const byId=new Map(all.map(r=>[r.id,r]))
  const row=byId.get(finding)
  const single=row?.pages.includes(mode)
  const climb=mode==='mondrian', walk=mode==='bifrost'
  const travel=climb||walk
  root.onclick=root.onkeydown=root.onscroll=root.ontouchstart=root.onwheel=null
  root._viewSize?.disconnect()
  // Mobile WebKit can clip fixed descendants of the journey's scroller.
  // Give just the globe a viewport layer behind the journey controls.
  const frame=document.querySelector('.planetFrame')
  frame.innerHTML=travel&&!single?'<div class="planetCamera"></div>':''
  const globe=frame.firstElementChild
  root.innerHTML=`${symbols}<div class="findInner"><div class="findHead">
    <nav class="findTabs" aria-label="Frontier">
    ${Object.entries(findingViews).map(([key,label])=>'<a href="'+esc(link(key))+'" '+(key===mode?'aria-current="page"':'')+'>'+label+'</a>').join('')}
    </nav>
    ${single?'<a href="'+esc(link(mode))+'">← All findings</a>':walk?'':selector('status','Status',statuses)}
    </div><div class="findBody"></div></div>
    ${single?'':`<div class="findDock">
      ${travel?`<div class="stops">
        <div id="destinations" role="listbox" tabindex="0" aria-label="${walk?'Milestones':'Levels'}" hidden></div>
        <button class="position" aria-haspopup="dialog" aria-label="Jump to ${walk?'milestone':'level'}"
          aria-expanded="false" aria-controls="destinationPicker" aria-describedby="currentStop"><b id="currentStop"></b>${icon('down')}</button>
        ${climb?moduleGuide():''}
      </div>`:''}
      <div class="searchSlot"><label class="findSearch">${icon('search')}
        <input type="search" placeholder="Search" aria-label="Search findings" aria-keyshortcuts="/">
      </label></div>
    </div>`}`
  root.scrollTop=0
  const body=root.querySelector('.findBody')
  if(single){ body.innerHTML='<div class="findingCards single">'+card(row,mode,byId)+'</div>';return }
  const menu=root.querySelector('#destinations')
  const picker=root.querySelector('.position')
  if(picker)pressFeedback(picker)
  const search=root.querySelector('.findSearch input')
  const status=root.querySelector('[data-filter="status"]')
  const dock=root.querySelector('.findDock')
  const key=root.querySelector('.moduleKey')
  // The key takes the place of the sky and readings, leaving both
  // controls available. Closing it restores the exact scroll position.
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
    const {height}=head.getBoundingClientRect()
    root.style.setProperty('--skyHeight',Math.max(120,root.clientHeight-height)+'px')
  }
  fit()
  let terminal,stopIndex=0,origin,wheel
  function draw(edit=false){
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
      }
    }
    if(!travel){
      root.scrollTop=0
      root._viewSize?.disconnect()
      root._viewSize=new ResizeObserver(fit)
      root._viewSize.observe(head)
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
    const exhaust=panel.querySelector('.exhaust')
    const planets=panel.querySelector('.waypoints')
    const surface=globe.querySelector('.planet')
    const firstLanding=sections[0]?.querySelector('.landing')
    const cab=panel.querySelector('.cab')
    const carriage=panel.querySelector('.carriage')
    const gantry=panel.querySelector('.gantry')
    const magnification=1.51
    // Offsets from the centre. The ship's fins extend 42 units below it.
    // The gantry stands 4% of the sky above the horizon.
    const foot=walk?'42*var(--unit)':'63*var(--unit) + .04*var(--skyHeight)'
    const launchY=`var(--ground) - .5*var(--skyHeight) - (${foot})`
    const cable=panel.querySelector('.cable')
    terminal=climb&&sections.at(-1)?.querySelector('article:last-child .skyNode')
    const start=panel.querySelector('.begin')
    start.disabled=!sections.length
    let active=-1,previous,launch,bearingAt
    // The landing altitudes are fixed between resizes. Measure the stream
    // after reflow (including when a disclosure opens), never per frame.
    let h,width,rail,home,ascentLimit,maximum,stages,endingAt,docking,shift=0,viewport
    const lookAhead=.41
    function measure(){
      if(!panel.isConnected)return
      fit()
      // A phone keyboard can shorten the stream by many screens.
      // Save the leg and fraction travelled before replacing its geometry.
      const box=panel.getBoundingClientRect()
      const resized=h!==undefined&&(h!==box.height||width!==box.width)
      if(resized||h===undefined)wheelFrame.measure(box)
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
      const controls=parseFloat(getComputedStyle(root).getPropertyValue('--dock'))
      const halfCab=climb&&cab.clientHeight*.73*magnification/2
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
      dock.style.setProperty('--rail',rail+'px')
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
      previous=launch=undefined
      follow()
      if(resized){
        if(wheel)wheel.resize()
        else wheelFrame.park()
      }
    }
    const smoothStep=x=>x*x*(3-2*x)
    const reveal=(t,from)=>smoothStep(Math.max(0,(t-from)/(1-from)))
    const controlsAt=.74
    // Ramp to a steady speed, then mirror the ramp into the landing.
    const launchPath=x=>{
      if(x>.5)return 1-launchPath(1-x)
      const ramp=.165
      const distance=x<ramp?x*x/ramp*(1-x/(3*ramp)):x-ramp/3
      return distance/(1-2*ramp/3)
    }
    // Keep the title fading through the cruise and into the lens brake.
    const fadeTime=.49, fadeEnd=launchPath(fadeTime)
    const opacityAt=t=>1-smoothStep(Math.min(1,t/fadeEnd))
    function follow(y=root.scrollTop,{scrolling=false,departure}={}){
      if(!panel.isConnected)return
      if(previous===y)return
      previous=y
      const altitude=maximum-y
      // The final empty screen sits above the last article. It is a
      // camera transition, never a fabricated level or milestone.
      const finish=stages.length?smoothStep(Math.min(1,Math.max(0,1-y/h))):0
      // Native scrolling rounds at the waypoint. During launch the
      // fractional pan still moves after scrollTop reaches its last pixel.
      const t=departure??(altitude>=h-1 ? 1 : Math.max(0,altitude/h))
      // Pan and zoom share one distance. Ease just the last stretch
      // of lens travel into a hold as the pan continues through it.
      const ascent=.55*t+.45*ease(t)
      const limit=.5, brake=.075
      const remaining=Math.max(0,limit-ascent)
      const reach=limit-brake/2
      const lens=remaining<brake?reach-remaining*remaining/(2*brake):ascent
      const zoom=1+(magnification-1)*lens/reach
      const takeoff=.6
      const flight=ease(Math.max(0,(t-takeoff)/(1-takeoff)))
      const progress=walk?bearing([-altitude,...stages.map(s=>s.at-altitude)]):0
      const focus=altitude+h*lookAhead
      const stage=stages.findLast(s=>s.at<=focus)??stages[0]
      const i=stage?.index??0
      const fraction=stage?Math.max(0,Math.min(1,(focus-stage.at)/stage.height)):0
      if(launch!==t){
        launch=t
        // Move only the surfaces that consume the camera pose. An
        // inherited ascent on the sky restyles every star on every tick.
        if(!fades.length)title.style.opacity=start.style.opacity=opacityAt(t)
        vehicle.style.translate=frame.style.translate=`${(width-rail)*.5*(1-ascent)}px 0`
        // Retire only the launch controls once their fade is complete.
        panel.classList.toggle('departing',t<.52)
        // Only Bifrost leaves its planet during launch.
        if(walk){
          map.style.setProperty('--flight',flight)
          map.style.setProperty('--zoom',zoom)
          exhaust.style.opacity=Math.min(1,flight*12)
          // Wait until the planets clear the text column.
          const light=Math.max(0,6*ascent-5)
          planets.style.opacity=light
          const ground=1-smoothStep(Math.max(0,Math.min(1,(t-takeoff)/.3)))
          if(ground)surface.style.translate=`0 ${h*.44*flight}px`
          // Keep a filter on the camera even at full opacity. Switching
          // the large SVG into translucent mode at lift-off stalls WebKit.
          globe.style.filter='opacity('+ground+')'
          frame.style.visibility=ground===0?'hidden':''
        }else {
          cable.style.opacity=1-ascent*.58
          cable.style.setProperty('--stretch',.52+.48*flight)
        }
        // Spread first paints across the approach instead of waking
        // the first page, controls and passing scenery in the same frame.
        // Let the corners participate in compositing while still
        // transparent and inert, before the reading and their own fade.
        dock.classList.toggle('approaching',t>.57 && t<=controlsAt)
        if(firstLanding){
          const reading=reveal(t,.66)
          firstLanding.style.opacity=reading
          firstLanding.style.pointerEvents=reading?'':'none'
        }
        panel.classList.toggle('flying',t>.7)
        dock.style.setProperty('--reveal',reveal(t,controlsAt))
        if(dock.inert!==(t<=controlsAt)){
          dock.inert=t<=controlsAt
          if(dock.inert)wheel?.remove()
        }
        // Track the craft, not the zoom pivot. Move its centre from
        // dock to rail on a single arc. Subtract its projected offset
        // inside the camera, including the map's counter-zoom around
        // the ship's 140-unit starting position.
        const target=`(${launchY})*${1-ascent} + ${walk?0:(home-.5*h)*ascent}px`
        const offset=walk?`140*var(--unit)*${(1-zoom)*flight*(1-flight)}`:`${.2*h*zoom*flight}px`
        const projected=`(${launchY})*${zoom*(1-flight)} + ${offset}`
        for(const layer of [camera,globe]){
          layer.style.transform=`translateY(calc(${target} - (${projected}))) scale(var(--zoom))`
          layer.style.setProperty('--zoom',zoom)
        }
      }
      const high=Math.min(1,(i+fraction)/(floors.length-1))
      const depth=walk?1:Math.max(0,high*2.5-1.5)
      // Use disjoint surfaces. Group opacity here would require a
      // viewport-sized intermediate texture on every frame.
      const light=.54*(1-ascent)+depth*ascent*.56
      stars.firstElementChild.style.opacity=light
      stars.lastElementChild.style.opacity=light*(1-ascent*(1-finish))
      stars.style.transform=`translateY(${ascent*85+(walk?progress/stops.length:high)*200}px)`
      if(walk){
        // Leave the pad only after the camera move. At the first stop
        // rejoin the unmodified scroll bearing for all the planet hops.
        const next=progress<1?flight:progress
        const pullback=endingAt!==finish && (finish>0 || vehicle.querySelector('.wide'))
        if(next!==bearingAt || pullback){
          const project=pullback?constellation(vehicle,points,finish,width,h,rail):undefined
          navigate(vehicle,points,next,project)
          bearingAt=next
        }
      }else {
        // Anchor each pair to its landing. Distant layers pass more slowly
        // than the shaft. Recycle a band only when clear of both edges,
        // at the same altitude on the way back as on the climb.
        const gap=h*1.25
        for(const {index,at} of stages){
          // Even paused animations cost WebKit layers. Prepare a level
          // one sky ahead, then keep its paused pose for the return.
          if(scenes[index].hidden){
            if(at>focus+h && index!==i)continue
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
        // Meet the last module as it scrolls down. Stop both together
        // before the module can disappear below the viewport.
        const rise=ascentLimit*(i+fraction)/floors.length
        let dy=.2*h*flight-rise*ascent/zoom
        if(docking && (finish || shift)){
          const top=docking.at-y
          shift=Math.min(0,docking.limit-top)
          terminal.style.translate=shift?`0 ${shift}px`:''
          const contact=top+shift-docking.halfCab
          dy+=Math.max(0,contact-(home-rise))/zoom
        }
        // Keep the horizon at the foot of the gantry. They share the
        // carriage transform through Carriers, then recede together in
        // screen pixels. Move the cached texture without changing its SVG.
        const size=1-.27*flight
        const centre=`calc((${launchY})*${1-flight} + ${dy}px)`
        carriage.style.transform=`translateY(${centre}) scale(${size})`
        const release=Math.max(0,altitude-h-1)
        frame.style.visibility=gantry.style.visibility=release>h?'hidden':''
        if(release<=h){
          gantry.style.transform=`translateY(${release/(zoom*size)}px)`
          const horizon=`calc(${centre} + (${foot})*${size} + ${release/zoom}px)`
          surface.style.translate=`0 ${horizon}`
          cable.style.setProperty('--horizon',horizon)
        }else cable.style.removeProperty('--horizon')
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
      if(!wheel)wheelFrame.moved(!animation&&!dock.inert,scrolling)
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
      if(!wheel)wheelFrame.park()
      if(walk)message.textContent=atEnd?horizon:''
      if(walk){
        vehicle.querySelector('[data-star][aria-current]')?.removeAttribute('aria-current')
        if(!atEnd)vehicle.querySelector('[data-star="'+i+'"]').setAttribute('aria-current','step')
      }
    }
    let animation
    const fades=[]
    const stop=()=>{
      cancelAnimationFrame(animation)
      if(fades.length){
        title.style.opacity=start.style.opacity=opacityAt(launch)
        for(const effect of fades)effect.cancel()
        fades.length=0
      }
      if(animation&&!wheel)wheelFrame.moved(!dock.inert)
      animation=undefined
      if(!wheel)panel.classList.remove('moving')
    }
    function targetY(dest){
      if(dest.hasAttribute('data-end'))return 0
      const target=dest.dataset.anchor?articles.get(dest.dataset.anchor):stream.querySelector('[data-stage="'+dest.dataset.stop+'"]')
      if(!target)return
      const side=dest.dataset.anchor?'top':'bottom'
      return root.scrollTop+target.getBoundingClientRect()[side]-panel.getBoundingClientRect()[side]
    }
    function land(dest){
      const top=targetY(dest)
      if(top===undefined)return
      root.scrollTop=top
      follow()
    }
    function ascend(top,begin){
      const from=root.scrollTop
      const height=panel.offsetHeight, distance=top-from
      // Give the two phases of a departure room to gather speed and
      // settle. Longer journeys retain the same bounded cruise.
      const ms=duration(distance,height)+(from===maximum?800:0)
      const path=from===maximum?launchPath:glide
      // Run the two opacity animations on their own layers. A wheel
      // or touch interruption hands the current pose back to scrolling.
      if(from===maximum){
        // Sample the same scroll curve for the compositor so stopping
        // partway through the fade never switches easing functions.
        const frames=Array.from({length:17},(_,i)=>({opacity:opacityAt(launchPath(fadeTime*i/16))}))
        for(const element of [title,start])
          fades.push(element.animate(frames,{duration:ms*fadeTime,fill:'forwards'}))
      }
      const began=performance.now()
      panel.classList.add('moving')
      function frame(now){
        if(!panel.isConnected)return
        const t=Math.min(1,Math.max(0,(now-began)/ms))
        // Keep the camera on the fractional trajectory. Reading back a
        // rounded scrollTop quantises a wide pan into visible steps.
        const progress=path(t), y=from+distance*progress
        root.scrollTop=y
        // At rest, anchor the wheel at the browser's actual landing.
        // A trailing scroll notification then leaves that pose intact.
        follow(t===1?root.scrollTop:y,{departure:begin&&from===maximum?progress:undefined})
        if(t===1)stop()
        else animation=requestAnimationFrame(frame)
      }
      animation=requestAnimationFrame(frame)
    }
    root.onwheel=root.ontouchstart=stop
    root.onclick=e=>{
      if(e.target.closest('.stopWheel'))return
      stop()
      if(e.target.closest('.position')){
        wheel=stopWheel(panel,menu,picker,walk,wheelFrame,land,()=>{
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
      if(e.key==='/')wheel?.remove()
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
    root.onscroll=()=>{if(!animation&&viewport===root.clientHeight)follow(root.scrollTop,{scrolling:true})}
    root._viewSize?.disconnect()
    root._viewSize=new ResizeObserver(measure)
    root._viewSize.observe(root)
    root._viewSize.observe(head)
    root._viewSize.observe(panel)
    root._viewSize.observe(stream)
    for(const section of sections)root._viewSize.observe(section)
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
  if(status)status.oninput=filter
  draw()
}
