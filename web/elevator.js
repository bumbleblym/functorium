import { inventory, orion } from './findings.js'
import { findingViews } from './model.js'
import { esc } from './markup.js'
import { icon } from './icons.js'

const floors=['Carriers','Laws','Classes','Edges','Parallels']
const subtitles=['Variance and operation signatures','Equations and carrier observations','Proposed classes and missing corners','Separators and implications','Axes, count algebras and explanations']
const link=(mode,id)=>'#'+mode+'&'+new URLSearchParams({finding:id})
const inline=s=>esc(s).replace(/`([^`]+)`/g,'<code>$1</code>')
const evidence=row=>{
  const {lines=[]}=row
  if(!lines.length)return ''
  const body='<ul>'+lines.filter(Boolean).map(s=>'<li>'+inline(s)+'</li>').join('')+'</ul>'
  if(lines.length<=3||row.status==='Proved') return body
  return '<details><summary>'+lines.length+' records</summary>'+body+'</details>'
}

export function card(row,mode,byId){
  const {id,heading,floor,href,source,kind,status}=row
  const atlas=href.startsWith('#atlas')
  const refs=(row.cites??[]).map(ref=>{
    const target=byId.get(ref)
    if(target) return '<a href="'+esc(link('elevator',ref))+'">'+esc(target.heading)+'</a>'
    const subject=ref.slice('class/'.length)
    return '<a href="'+esc(orion(subject))+'">'+esc(subject)+'</a>'
  })
  return `<article data-finding="${esc(id)}">
    <div class="findingMeta"><a aria-label="Link to ${esc(heading)}" href="${esc(link(mode,id))}">L${floor}</a>
      ${kind}<span>${esc(status)}</span></div>
    <h2>${esc(heading)}</h2>
    ${row.before?'<blockquote>'+esc(row.before)+'</blockquote>':''}
    ${row.formula?'<pre>'+esc(row.formula)+'</pre>':''}
    ${row.text?'<p>'+inline(row.text)+'</p>':''}
    ${evidence(row)}
    ${source?'<a class="findingSource" href="'+esc(source[1])+'">'+esc(source[0])+' ↗</a>':''}
    ${refs.length?'<div class="findingCites">See also '+refs.join(' · ')+'</div>':''}
    <a class="findingPlace" href="${esc(href)}">${icon(atlas?'cube':'orion')}${atlas?'Atlas':esc(row.subject)+' in Orion'} →</a>
  </article>`
}

const chunk=24
export function showFindings(root,{mode,finding}){
  const elevator=mode==='elevator'
  const list=inventory().filter(r=>r.pages.includes(mode))
  const byId=new Map(inventory().map(r=>[r.id,r]))
  const row=byId.get(finding)
  const single=row?.pages.includes(mode)
  let floor=null
  const preferred=['Proved','Checked','Conjectured']
  const rank=s=>preferred.includes(s)?preferred.indexOf(s):preferred.length
  const statuses=[...new Set(list.map(r=>r.status))].sort((a,b)=>rank(a)-rank(b)||a.localeCompare(b))
  root.innerHTML=`<div class="findInner"><div class="findTabs" role="navigation" aria-label="Findings">
    ${Object.entries(findingViews).map(([key,label])=>'<a href="#'+key+'" '+(key===mode?'aria-current="page"':'')+'>'+label+'</a>').join('')}
    </div>
    <div class="findHead"><h1>${findingViews[mode]}</h1>
    ${single?'<a href="#'+mode+'">← All findings</a>':`<div class="findFilters">
      <input type="search" placeholder="Search findings" aria-label="Search findings">
      <select aria-label="Evidence level"><option value="">All evidence</option>
      ${statuses.map(s=>'<option>'+s+'</option>').join('')}</select></div>`}
    </div>
    <div class="findBody${elevator&&!single?' climb':''}">
      ${elevator&&!single?'<aside class="stations" aria-label="Levels"></aside>':''}
      <section><div class="findTotal" role="status"></div><div class="findingCards"></div>
      <button class="outline moreFindings" hidden>Show more</button></section>
    </div></div>`
  root.scrollTop=0
  const select=root.querySelector('select'),input=root.querySelector('input')
  const cards=root.querySelector('.findingCards'),more=root.querySelector('.moreFindings')
  function draw(){
    const query=input?.value.trim().toLowerCase()
    const matches=single?[row]:list.filter(r=>
      (!select.value||r.status===select.value)&&(!query||
       [r.subject,r.kind,r.heading,r.formula,r.text,r.before,...r.lines??[]].join(' ').toLowerCase().includes(query)))
    if(elevator&&!single){
      const rail=root.querySelector('.stations')
      const active=rail.contains(document.activeElement)
      rail.innerHTML='<button data-stop="" aria-pressed="'+(floor===null)+'">All levels</button>'+
        floors.map((s,i)=>`<button data-stop="${i}" aria-pressed="${i===floor}">
          <b>${i}</b><span>${s}</span><small>${matches.filter(r=>r.floor===i).length}</small></button>`).reverse().join('')
      if(active)rail.querySelector('[aria-pressed=true]').focus({preventScroll:true})
      rail.onclick=e=>{
        const button=e.target.closest('[data-stop]')
        if(button){floor=button.dataset.stop===''?null:+button.dataset.stop;draw();root.scrollTop=0}
      }
    }
    const visible=matches.filter(r=>floor===null||r.floor===floor)
    const summary=floor!==null?subtitles[floor]:{
      elevator:'From carriers on the ground to parallels in space',
      roadmap:'Conjectures and open questions',
      errata:'Source readings and their corrections'
    }[mode]
    root.querySelector('.findTotal').textContent=single?subtitles[row.floor]:summary+' · '+visible.length
    cards.innerHTML=''
    let shown=0
    function next(){
      const batch=visible.slice(shown,shown+chunk)
      if(!visible.length)cards.innerHTML='<p>No findings match these filters.</p>'
      cards.insertAdjacentHTML('beforeend',batch.map(r=>card(r,mode,byId)).join(''))
      shown+=batch.length
      more.hidden=shown>=visible.length
    }
    next()
    more.onclick=next
  }
  if(!single){select.onchange=draw;input.oninput=draw}
  draw()
}
