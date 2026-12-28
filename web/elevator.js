import { inventory, citation, journey } from './findings.js'
import { findingViews } from './model.js'
import { esc } from './markup.js'
import { icon } from './icons.js'
import { elevator, road, move, faces } from './stations.js'

const floors=['Carriers','Laws','Classes','Edges','Parallels']
const subtitles=['Variance, signatures and slot fillers','Equations and their outcomes on carriers','Declared and proposed classes','Separators and implications','Axes, cube corners and count algebras']
const link=(mode,id)=>'#'+mode+'&'+new URLSearchParams({finding:id})
const inline=s=>esc(s).replace(/`([^`]+)`/g,'<code>$1</code>')
const statuses=['Proved','Checked','Conjectured','Open','Withdrawn']
const stances=['Novel','Contradicting','Restating']
const levels={LawErratum:'Law correction',ClassErratum:'Class correction',LawClaim:'Law claim',Incidence:'Fills slot'}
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
    <div class="findingMeta"><a aria-label="Link to ${esc(heading)}" href="${esc(link(mode,id))}">L${floor}</a>
      ${levels[kind]??kind}<span>${esc(status)}</span></div>
    <h2>${esc(heading)}</h2>
    <small>${[row.universe,row.stance,basis!==status?basis:null].filter(Boolean).map(esc).join(' · ')}</small>
    ${row.before?'<blockquote>'+esc(row.before)+'</blockquote>':''}
    ${row.formula?'<pre>'+esc(row.formula)+'</pre>':''}
    ${row.text?'<p>'+inline(row.text)+'</p>':''}
    ${corner?['What would fill it','What we know','Why it matters'].map((k,i)=>'<p><b>'+k+'</b> '+esc(corner[['fill','known','why'][i]])+'</p>').join(''):''}
    ${lines.length?'<ul>'+lines.map(s=>'<li>'+inline(s)+'</li>').join('')+'</ul>':''}
    ${source?'<a class="findingSource" href="'+esc(source[1])+'">'+esc(source[0])+' ↗</a>':''}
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

function milestone(m,i,byId) {
  if(!m.id)return '<h2>✦ '+esc(m.title)+'</h2><p>No milestone yet unlocks these questions.</p>'
  const waits=m.requires.map(k=>'<button data-stop="'+journey.milestones.findIndex(x=>x.id===k)+'">'+esc(journey.milestones.find(x=>x.id===k).title)+'</button>')
  return `<header data-milestone="${m.id}"><small>${String(i+1).padStart(2,'0')} / ${m.reached?'Reached':'Ahead'}</small>
    <h2>${esc(m.title)}</h2><p>${esc(m.summary)}</p>
    <div>Waits on ${waits.join(' · ')||'nothing'}</div>
    <div class="findingCites">${m.entities.map(k=>reference(k,byId)).join(' · ')}</div></header>`
}
function selector(key,label,options) {
  return '<select data-filter="'+key+'" aria-label="'+label+'"><option value="">'+label+'</option>'+
    options.map(x=>'<option>'+esc(x)+'</option>').join('')+'</select>'
}
export const matches=(r,f)=> (!f.novel||r.novel) &&
  (!f.status||f.status===r.status) && (!f.stance||f.stance===r.stance) &&
  (!f.universe||r.universe.split(' · ').includes(f.universe)) &&
  (!f.search||[r.heading,r.subject,r.text,r.formula,r.before,...(r.lines??[])].join(' ').toLowerCase().includes(f.search.toLowerCase()))

export function showFindings(root,{mode,finding}){
  const all=inventory()
  const list=all.filter(r=>r.pages.includes(mode))
  const byId=new Map(all.map(r=>[r.id,r]))
  const row=byId.get(finding)
  const single=row?.pages.includes(mode)
  const climb=mode==='mondrian', walk=mode==='bifrost'
  const positions=climb && faces(all)
  const universes=[...new Set(all.map(r=>r.universe))].sort()
  const options=[...new Set(universes.flatMap(s=>s.split(' · ')))].sort()
  root.onscroll=null
  root.innerHTML=`<div class="findInner"><nav class="findTabs" aria-label="Findings">
    ${Object.entries(findingViews).map(([key,label])=>'<a href="#'+key+'" '+(key===mode?'aria-current="page"':'')+'>'+label+'</a>').join('')}
    </nav>
    <div class="findHead"><h1>${findingViews[mode]}</h1>
    ${single?'<a href="#'+mode+'">← All findings</a>':`<div class="findFilters">
      <input type="search" placeholder="Search findings" aria-label="Search findings">
      ${selector('status','Status',statuses)}${selector('stance','Stance',stances)}${selector('universe','Universe',options)}
      <label><input type="checkbox" checked> Novel only</label></div>`}
    </div><div class="findBody"></div></div>`
  root.scrollTop=0
  const body=root.querySelector('.findBody')
  if(single){ body.innerHTML='<div class="findingCards">'+card(row,mode,byId)+'</div>';return }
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
  function draw(){
    const chosen=list.filter(r=>matches(r,values))
    const groups=floors.map((_,i)=>chosen.filter(r=>r.floor===i))
    const stops=walk?itinerary(chosen):floors.map((title,i)=>({title,stars:groups[i]}))
    const scene=walk?road(stops):climb?elevator(groups,positions):''
    const buttons=walk?'<div class="trip"><button aria-label="Previous milestone">↑</button><b></b><button aria-label="Next milestone">↓</button></div>':
      '<div class="stops">'+stops.map(({title,stars},i)=>'<button data-stop="'+i+'" '+(!stars.length?'disabled':'')+'><b>'+i+'</b>'+title+' <small>'+stars.length+'</small></button>').reverse().join('')+'</div>'
    body.className='findBody '+mode
    body.innerHTML=`<aside class="stations">${scene}${buttons}
      ${climb?'<p>Dish · Novel &nbsp; Beacon · Contradicting &nbsp; Mirror · Restating</p>':''}
      ${walk?'<p>Filled stops are reached. Stars mark open questions and conjectures.</p>':''}
    </aside><div class="findingStream"><div class="findTotal" aria-live="polite">${chosen.length} ${walk?'stars':'findings'}</div>
      ${stops.map((m,i)=>!walk&&!m.stars.length?'':`<section data-stage="${i}">
        ${walk?milestone(m,i,byId):'<header><small>Level '+i+'</small><h2>'+m.title+'</h2><p>'+subtitles[i]+'</p></header>'}
        ${m.stars.length?'<div class="findingCards"></div>':''}</section>`).join('')}
      ${chosen.length||walk?'':'<p>No matches. Try changing a filter.</p>'}</div>`
    const panel=body.querySelector('.stations')
    const sections=[...body.querySelectorAll('[data-stage]')]
    for(const section of sections){
      const rs=stops[section.dataset.stage].stars
      if(rs.length)fill(section.querySelector('.findingCards'),rs)
    }
    const nav=[...panel.querySelectorAll('button')]
    const panelTop=()=>matchMedia('(max-width:910px) and (min-height:546px)').matches ? panel.offsetHeight+12 : 16
    let active=-1, pending=false
    function follow(){
      pending=false
      if(!sections.length||!panel.isConnected)return
      const top=root.getBoundingClientRect().top+panelTop()+14
      const offsets=sections.map(s=>s.getBoundingClientRect().top-top)
      let j=Math.max(0,offsets.findLastIndex(y=>y<=0))
      if(root.scrollTop+root.clientHeight>=root.scrollHeight-2)j=sections.length-1
      const i=+sections[j].dataset.stage
      // Travel along the cable as the next dock approaches the reading line.
      const next=sections[j+1]
      const progress=next?Math.max(0,-offsets[j]/(offsets[j+1]-offsets[j])):0
      move(panel,i+(next?(+next.dataset.stage-i)*progress:0),stops.length)
      if(i===active)return
      active=i
      if(walk) {
        panel.querySelector('b').textContent=stops[i].title
        nav[0].disabled=!i
        nav[1].disabled=i===stops.length-1
        nav[0].dataset.stop=i-1
        nav[1].dataset.stop=i+1
      }else for(const b of nav)b.setAttribute('aria-current',String(+b.dataset.stop===i))
    }
    body.onclick=e=>{
      const button=e.target.closest('[data-stop]')
      if(!button)return
      const target=body.querySelector('[data-stage="'+button.dataset.stop+'"]')
      if(target)root.scrollTop+=target.getBoundingClientRect().top-root.getBoundingClientRect().top-panelTop()
    }
    root.onscroll=()=>{if(!pending){pending=true;requestAnimationFrame(follow)}}
    follow()
  }
  filters.oninput=()=>{
    values.novel=filters.querySelector('[type=checkbox]').checked
    values.search=filters.querySelector('[type=search]').value
    for(const f of filters.querySelectorAll('select'))values[f.dataset.filter]=f.value
    draw()
  }
  draw()
}
