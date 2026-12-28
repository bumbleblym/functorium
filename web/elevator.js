import { inventory, citation, journey } from './findings.js'
import { findingViews } from './model.js'
import { esc } from './markup.js'
import { icon } from './icons.js'
import { dock, symbols, elevator, road, sky, course, bearing, navigate } from './stations.js'

const floors=['Carriers','Laws','Classes','Edges','Parallels']
const subtitles=['Variance, signatures and slot fillers','Equations and their outcomes on carriers','Declared and proposed classes','Separators and implications','Axes, cube corners and count algebras']
export const levelHeader=i=>'<header><small>Level '+i+'</small><h2>'+floors[i]+'</h2><p>'+subtitles[i]+'</p></header>'
const link=(mode,id)=>'#'+mode+'&'+new URLSearchParams({finding:id})
const inline=s=>esc(s).replace(/`([^`]+)`/g,'<code>$1</code>')
const statuses=['Proved','Checked','Conjectured','Open','Withdrawn']
const levels={LawErratum:'Law correction',ClassErratum:'Class correction',LawClaim:'Law claim'}
function reference(ref,byId){
  const target=byId.get(ref)
  const entity=target??citation(ref)
  if(!entity)throw Error('Unresolved finding reference '+ref)
  return '<a href="'+esc(target?link('mondrian',ref):entity.href)+'">'+esc(entity.heading)+'</a>'
}

export function card(row,mode,byId){
  const {id,heading,floor,href,source,kind,status,basis,corner}=row
  const atlas=href.startsWith('#atlas')
  const refs=(row.cites??[]).map(ref=>reference(ref,byId))
  const lines=[...new Set(row.lines?.filter(Boolean)??[])]
  return `<article data-finding="${esc(id)}" data-universe="${esc(row.universe)}" data-stance="${row.stance}" data-novel="${row.novel}">
    ${mode==='mondrian'?dock(row):''}<div class="findingMeta"><a aria-label="Link to ${esc(heading)}" href="${esc(link(mode,id))}">L${floor}</a>
      ${levels[kind]??kind}<span>${esc(status)}</span></div>
    <h2>${esc(heading)}</h2>
    <small>${[basis!==status?basis:null].filter(Boolean).map(esc).join(' · ')}</small>
    ${row.before?'<blockquote>'+esc(row.before)+'</blockquote>':''}
    ${row.formula?'<pre>'+esc(row.formula)+'</pre>':''}
    ${row.text?'<p>'+inline(row.text)+'</p>':''}
    ${(row.context??[]).map(t=>'<p>'+inline(t)+'</p>').join('')}
    ${corner?['What would fill it','What we know','Why it matters'].map((k,i)=>'<p><b>'+k+'</b> '+esc(corner[['fill','known','why'][i]])+'</p>').join(''):''}
    ${lines.length?'<ul>'+lines.map(s=>'<li>'+inline(s)+'</li>').join('')+'</ul>':''}
    ${source?'<a class="findingSource" href="'+esc(source[1])+'">'+esc(source[0])+' ↗︎</a>':''}
    ${refs.length?'<div class="findingCites">'+refs.join(' · ')+'</div>':''}
    <a class="findingPlace" href="${esc(href)}">${icon(atlas?'cube':'orion')}${atlas?'Atlas':esc(row.subject)+' in Orion'} →</a>
  </article>`
}

export function itinerary(list){
  const unplaced=new Map(list.map(r=>[r.id,r]))
  const stops=journey.milestones.map(m=>{
    const stars=m.unlocks.map(k=>unplaced.get(k)).filter(Boolean)
    for(const r of stars)unplaced.delete(r.id)
    return {...m,stars}
  })
  if(unplaced.size)stops.push({title:'Beyond the road',stars:[...unplaced.values()]})
  return stops
}

export function milestone(m,i,byId) {
  if(!m.id)return '<h2>✦ '+esc(m.title)+'</h2><p>No milestone yet unlocks these questions.</p>'
  const waits=m.requires.map(k=>'<button data-stop="'+journey.milestones.findIndex(x=>x.id===k)+'">'+esc(journey.milestones.find(x=>x.id===k).title)+'</button>')
  const changes=m.reached ? Array.from(Map.groupBy(m.entities,e=>e.path),([path,rows])=>
    '<p>'+esc(path)+'</p>'+rows.map(({name,line})=>'<a href="https://github.com/bumbleblym/functorium/blob/'+
      m.revision+'/'+esc(path)+'#L'+line+'">'+esc(name)+'</a>').join(' · ')).join('') :
      m.entities.map(k=>reference(k,byId)).join(' · ') || waits.join(' · ')

  return `<header data-milestone="${m.id}"><small>${String(i+1).padStart(2,'0')} / ${m.reached?'Reached':'Ahead'}</small>
    <h2>${esc(m.title)}</h2><p>${esc(m.summary)}</p>
    ${waits.length?'<div>Depends on '+waits.join(' · ')+'</div>':''}
    ${m.revision?`<a class="findingSource" href="https://github.com/bumbleblym/functorium/commit/${m.revision}">${m.revision.slice(0,7)} · ${m.changed.length} changed files ↗︎</a>`:''}
    ${changes?`<details><summary>${m.reached?'Changed definitions':m.entities.length?'Related findings':'Prerequisites'} · ${m.entities.length||waits.length}</summary>
    <div class="findingCites">${changes}</div></details>`:''}</header>`
}
function selector(key,label,options) {
  return '<select data-filter="'+key+'" aria-label="'+label+'"><option value="">'+label+'</option>'+
    options.map(x=>'<option>'+esc(x)+'</option>').join('')+'</select>'
}
export const matches=(r,f)=> (!f.novel||(r.novel&&(!r.detail||f.search))) &&
  (!f.status||f.status===r.status) &&
  (!f.search||[r.heading,r.subject,r.text,r.formula,r.before,...(r.context??[]),...(r.lines??[])].join(' ').toLowerCase().includes(f.search.toLowerCase()))

export function showFindings(root,{mode,finding}){
  const all=inventory()
  const list=all.filter(r=>r.pages.includes(mode))
  const byId=new Map(all.map(r=>[r.id,r]))
  const row=byId.get(finding)
  const single=row?.pages.includes(mode)
  const climb=mode==='mondrian', walk=mode==='bifrost'
  root.onscroll=root.ontouchstart=root.onwheel=null
  root._viewSize?.disconnect()
  root.innerHTML=`${symbols}<div class="findInner"><div class="findHead">
    <nav class="findTabs" aria-label="Findings">
    ${Object.entries(findingViews).map(([key,label])=>'<a href="#'+key+'" '+(key===mode?'aria-current="page"':'')+'>'+label+'</a>').join('')}
    </nav>
    ${single?'<a href="#'+mode+'">← All findings</a>':`<div class="findFilters">
      <input type="search" placeholder="Search findings" aria-label="Search findings">
      ${selector('status','Status',statuses)}
      <label class="binary" title="Show only novel findings">
        <input type="checkbox" aria-label="Novel only" role="switch" checked>
        <span>${icon('layers')}<span>All</span></span><span>${icon('check')}<span>Novel</span></span>
      </label></div>`}
    </div><div class="findBody"></div></div>`
  root.scrollTop=0
  const body=root.querySelector('.findBody')
  if(single){ body.innerHTML='<div class="findingCards single">'+card(row,mode,byId)+'</div>';return }
  const filters=root.querySelector('.findFilters')
  const values={novel:true}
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
  const fit=()=>root.style.setProperty('--skyHeight',Math.max(180,root.clientHeight-head.offsetHeight)+'px')
  fit()
  function draw(edit=false){
    const chosen=list.filter(r=>matches(r,values))
    const stops=walk?itinerary(chosen):floors.map((title,i)=>({title,stars:chosen.filter(r=>r.floor===i)}))
    const points=walk&&course(stops)
    const travel=walk||climb
    const jump=walk?'Jump to milestone':'Jump to level'
    const buttons=stops.map(({title,stars},i)=>`<button data-stop="${i}" ${!walk&&!stars.length?'disabled':''}>
      <span>${walk?i+1:i}</span> ${esc(title)} <small>${stars.length}</small></button>`)
    const intro=travel?`<aside class="stations">${sky(walk)}
        <div class="launchTitle"><h1>${findingViews[mode]}</h1>
         <p>${walk?journey.milestones.length+' milestones':floors.length+' levels'} · ${chosen.length} ${walk?'questions':'findings'}</p>
         ${walk?'<p class="mapKey">← Reached · More prerequisites nearer centre · Ahead →</p>':''}</div>
        <button class="vehicle" aria-label="${jump}" aria-expanded="false" aria-controls="destinations">
          ${walk?road(stops,points):elevator()}<span>${jump}</span></button>
        <button class="begin" data-stop="${stops.findIndex(s=>walk||s.stars.length)}">${walk?'Follow the stars':'Start the ascent'} ↑</button>
        <div id="destinations" hidden>${buttons.reverse().join('')}</div>
        ${walk?`<div class="trip"><button aria-label="Previous milestone">↓</button><b></b><button aria-label="Next milestone">↑</button></div>`:''}
      </aside>`:''
    body.className='findBody '+mode
    body.innerHTML=intro+`<div class="findingStream"><div class="findTotal" aria-live="polite">${chosen.length} ${walk?'questions':'findings'}</div>
      ${stops.map((m,i)=>!walk&&!m.stars.length?'':`<section data-stage="${i}">
        ${walk?milestone(m,i,byId):levelHeader(i)}
        ${m.stars.length?'<div class="findingCards"></div>':''}</section>`).join('')}
      ${chosen.length||walk?'':'<p>No matches. Try changing a filter.</p>'}</div>`
    const panel=body.querySelector('.stations')
    const sections=[...body.querySelectorAll('[data-stage]')]
    for(const section of sections){
      const rs=stops[section.dataset.stage].stars
      if(rs.length)fill(section.querySelector('.findingCards'),rs)
    }
    if(!travel){root.scrollTop=0;return}
    const vehicle=panel.querySelector('.vehicle')
    const menu=panel.querySelector('#destinations')
    const nav=[...menu.children]
    const trip=panel.querySelector('.trip')
    const stars=panel.querySelector('.starlight')
    const stream=body.querySelector('.findingStream')
    let active=-1,pending=false
    function reveal(open){
      menu.hidden=!open
      vehicle.setAttribute('aria-expanded',String(open))
      if(open){
        const target=menu.querySelector('[aria-current=true]')??menu.querySelector('button:enabled')
        if(target){
          menu.scrollTop=target.offsetTop-menu.clientHeight/2
          target.focus({preventScroll:true})
        }
      }
    }
    function follow(){
      pending=false
      if(!panel.isConnected)return
      const h=panel.offsetHeight
      const t=Math.min(1,Math.max(0,root.scrollTop/h))
      const ascent=t*t*(3-2*t)
      const marker=panel.getBoundingClientRect().top+(walk?h*.5:h*.24)
      const offsets=sections.map(s=>s.getBoundingClientRect().top-marker)
      const stage=Math.max(0,offsets.findLastIndex(v=>v<=0))
      const i=+(sections[stage]?.dataset.stage??0)
      const extent=stage+1<sections.length?offsets[stage+1]-offsets[stage]:sections[stage]?.offsetHeight
      const fraction=extent&&(!walk||stage+1<sections.length)?Math.max(0,Math.min(1,-offsets[stage]/extent)):0
      const shift=stream.getBoundingClientRect().left-panel.getBoundingClientRect().left
      const rail=shift*.5
      const delta=ascent*(rail-panel.clientWidth/2)
      const zoom=1+ascent*(walk?Math.min(1,shift/144)-1:.53)
      panel.style.setProperty('--ascent',ascent)
      panel.classList.toggle('flying',ascent>.8)
      vehicle.style.transform=`translateX(${delta}px) scale(${zoom})`
      stars.style.transform=`translateY(${ascent*220}px)`
      if(walk)navigate(vehicle,points,bearing(offsets,h))
      else {
        // The cabin moves in viewport units as the shaft itself zooms.
        const altitude=(i+fraction)/floors.length
        const dy=h*(.16-.04*ascent-.47*altitude)/zoom
        panel.querySelector('.cab').style.transform=`translateY(${dy}px)`
      }
      if(i===active)return
      active=i
      for(const b of nav)b.setAttribute('aria-current',String(+b.dataset.stop===i))
      if(walk){
        vehicle.querySelector('[data-star][aria-current]')?.removeAttribute('aria-current')
        vehicle.querySelector('[data-star="'+i+'"]').setAttribute('aria-current','step')
        trip.querySelector('b').textContent=stops[i].title
        const [previous,next]=trip.querySelectorAll('button')
        previous.disabled=!i
        next.disabled=i===stops.length-1
        previous.dataset.stop=i-1
        next.dataset.stop=i+1
      }
    }
    let animation
    const stop=()=>{
      cancelAnimationFrame(animation)
      animation=undefined
    }
    function ascend(top){
      const start=root.scrollTop, began=performance.now()
      function frame(now){
        if(!panel.isConnected)return
        const t=Math.min(1,Math.max(0,(now-began)/780))
        root.scrollTop=start+(top-start)*t*t*(3-2*t)
        follow()
        animation=t===1?undefined:requestAnimationFrame(frame)
      }
      animation=requestAnimationFrame(frame)
    }
    root.onwheel=root.ontouchstart=stop
    body.onclick=e=>{
      stop()
      if(e.target.closest('.vehicle')){reveal(menu.hidden);return}
      reveal(false)
      const dest=e.target.closest('[data-stop]')
      if(!dest)return
      const target=stream.querySelector('[data-stage="'+dest.dataset.stop+'"]')
      if(!target)return
      const top=root.scrollTop+target.getBoundingClientRect().top-panel.getBoundingClientRect().top-16
      const smooth=dest.classList.contains('begin')&&!matchMedia('(prefers-reduced-motion: reduce)').matches
      if(smooth)ascend(top)
      else {root.scrollTop=top;follow()}
    }
    body.onkeydown=e=>{
      if(e.key==='Escape'&&!menu.hidden){reveal(false);vehicle.focus({preventScroll:true})}
    }
    root.onscroll=()=>{if(!pending&&!animation){pending=true;requestAnimationFrame(follow)}}
    root._viewSize?.disconnect()
    root._viewSize=new ResizeObserver(()=>{fit();follow()})
    root._viewSize.observe(root)
    root._viewSize.observe(head)
    root._viewSize.observe(panel)
    if(walk)root._viewSize.observe(stream)
    root.scrollTop=edit?panel.offsetHeight:0
    follow()
  }
  filters.oninput=()=>{
    values.novel=filters.querySelector('[type=checkbox]').checked
    values.search=filters.querySelector('[type=search]').value
    values.status=filters.querySelector('select').value
    draw(true)
  }
  draw()
}
