import { bindSheetGestures } from './sheet.js'
import { setupOperations } from './operations.js'
import { entries, pairings, structuralLinks, contrasts, sourceRoots, papers } from './data.js'
import { branches, branchFrame, nearbyFrame } from './branches.js'
import { compactLayout, layoutFor, pathFor, nodeW, nodeH } from './graph.js'
import { pages, pageById, libraries, slotOf, locate, project, readRoute, writeRoute } from './model.js'
const $=s=>document.querySelector(s), $$=s=>[...document.querySelectorAll(s)];
// lucide-static 1.94.0, icons/*.svg. See THIRD_PARTY_NOTICES.txt.
// Only the SVG children are inlined. The wrapper sets size and stroke.
const icons={
 cube:'<path d="M21 8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.73l7 4a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16Z" /><path d="m3.3 7 8.7 5 8.7-5" /><path d="M12 22V12" />', // box
 filter:'<path d="M10 5H3" /><path d="M12 19H3" /><path d="M14 3v4" /><path d="M16 17v4" /><path d="M21 12h-9" /><path d="M21 19h-5" /><path d="M21 5h-7" /><path d="M8 10v4" /><path d="M8 12H3" />', // sliders-horizontal
 graph:'<rect x="16" y="16" width="6" height="6" rx="1" /><rect x="2" y="16" width="6" height="6" rx="1" /><rect x="9" y="2" width="6" height="6" rx="1" /><path d="M5 16v-3a1 1 0 0 1 1-1h12a1 1 0 0 1 1 1v3" /><path d="M12 12V8" />', // network
 compare:'<rect width="18" height="18" x="3" y="3" rx="2" /><path d="M12 3v18" />', // columns-2
 search:'<path d="m21 21-4.34-4.34" /><circle cx="11" cy="11" r="8" />', // search
 sun:'<circle cx="12" cy="12" r="4" /><path d="M12 2v2" /><path d="M12 20v2" /><path d="m4.93 4.93 1.41 1.41" /><path d="m17.66 17.66 1.41 1.41" /><path d="M2 12h2" /><path d="M20 12h2" /><path d="m6.34 17.66-1.41 1.41" /><path d="m19.07 4.93-1.41 1.41" />', // sun
 moon:'<path d="M20.985 12.486a9 9 0 1 1-9.473-9.472c.405-.022.617.46.402.803a6 6 0 0 0 8.268 8.268c.344-.215.825-.004.803.401" />', // moon
 book:'<path d="M12 5v16" /><path d="M20.001 19A2 2 0 0 0 22 17V5a2 2 0 0 0-1.999-2L16 3.002A5 5 0 0 0 12 5a5 5 0 0 0-4-2H4a2 2 0 0 0-2 2v12a2 2 0 0 0 1.999 2H8a5 5 0 0 1 4 2 5 5 0 0 1 4-2z" />', // book-open
 layers:'<path d="M12.83 2.18a2 2 0 0 0-1.66 0L2.6 6.08a1 1 0 0 0 0 1.83l8.58 3.91a2 2 0 0 0 1.66 0l8.58-3.9a1 1 0 0 0 0-1.83z" /><path d="M2 12a1 1 0 0 0 .58.91l8.6 3.91a2 2 0 0 0 1.65 0l8.58-3.9A1 1 0 0 0 22 12" /><path d="M2 17a1 1 0 0 0 .58.91l8.6 3.91a2 2 0 0 0 1.65 0l8.58-3.9A1 1 0 0 0 22 17" />', // layers
 down:'<path d="m6 9 6 6 6-6" />', // chevron-down
 minus:'<path d="M5 12h14" />', // minus
 plus:'<path d="M5 12h14" /><path d="M12 5v14" />', // plus
 fit:'<path d="M8 3H5a2 2 0 0 0-2 2v3" /><path d="M21 8V5a2 2 0 0 0-2-2h-3" /><path d="M3 16v3a2 2 0 0 0 2 2h3" /><path d="M16 21h3a2 2 0 0 0 2-2v-3" />', // maximize
 external:'<path d="M15 3h6v6" /><path d="M10 14 21 3" /><path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6" />', // external-link
 check:'<path d="M20 6 9 17l-5-5" />', // check
 close:'<path d="M18 6 6 18" /><path d="m6 6 12 12" />', // x
 code:'<path d="m18 16 4-4-4-4" /><path d="m6 8-4 4 4 4" /><path d="m14.5 4-5 16" />', // code-xml
 laws:'<path d="M12 3v18" /><path d="m19 8 3 8a5 5 0 0 1-6 0zV7" /><path d="M3 7h1a17 17 0 0 0 8-2 17 17 0 0 0 8 2h1" /><path d="m5 8 3 8a5 5 0 0 1-6 0zV7" /><path d="M7 21h10" />', // scale
 terminal:'<path d="m7 11 2-2-2-2" /><path d="M11 13h4" /><rect width="18" height="18" x="3" y="3" rx="2" ry="2" />', // square-terminal
 copy:'<rect width="14" height="14" x="8" y="8" rx="2" ry="2" /><path d="M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2" />', // copy
 swap:'<path d="m16 3 4 4-4 4" /><path d="M20 7H4" /><path d="m8 21-4-4 4-4" /><path d="M4 17h16" />', // arrow-right-left
};
icons.nested=icons.cube+'<g transform="translate(6 6) scale(.5)" stroke-width="3">'+icons.cube+'</g>';
// Original paths for the Operations controls, in the same 24-unit grid.
Object.assign(icons,{
 reset:'<path d="M4 4v6h6M4.4 9.5a8 8 0 1 1 0 5"/>',
 Tensor:'<circle cx="12" cy="12" r="9"/><path d="M5.64 5.64 18.36 18.36M5.64 18.36 18.36 5.64"/>',
 Operational:'<path d="M20 5C19 2 14 2 13 6L9 18C8 21 5 22 3 19M6 10h12"/>',
 Categorical:'<path d="M4 4h15m-3-3 3 3-3 3M20 9v11m-3-3 3 3 3-3M4 8l11 11m-5 0h5v-5"/>',
 Covariant:'<path d="M3 7h18l-3-3m3 3-3 3M3 17h18l-3-3m3 3-3 3"/>',
 Contravariant:'<path d="M3 7h18l-3-3m3 3-3 3M21 17H3l3-3m-3 3 3 3"/>',
 Lax:'<path d="M2 12h8L6 8m4 4-4 4m16-4h-8l4-4m-4 4 4 4"/>',
 Oplax:'<path d="M10 12H2l4-4m-4 4 4 4m8-4h8l-4-4m4 4-4 4"/>',
 Id:'<path d="M3 12h18l-5-5m5 5-5 5"/>',
 Dual:'<path d="M21 12H3l5-5m-5 5 5 5"/>',
 Sum:icons.plus,Product:icons.close
})
const icon=k=>'<svg class="ic" aria-hidden="true" viewBox="0 0 24 24">'+icons[k]+'</svg>';
for(const el of $$('[data-icon]')) el.insertAdjacentHTML('afterbegin',icon(el.dataset.icon));
const esc=s=>String(s).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;');
const classLabel=id=>esc(id).replace(/(?=With[A-Z])|(?<=\.)/g,'<wbr>')
const fmt=s=>esc(s).replace(/`([^`]+)`/g,'<code>$1</code>');
function highlight(s){
 const pat=/--[^\n]*|"(?:[^"\\]|\\.)*"|'[^']'|\b(?:class|where|forall|if|then|else|let|in|do|import|qualified|as)\b|\b[A-Z]\w*|\b\d+\b|::|=>|->|>>[-=]|<[^\s]*?>|\b[a-zA-Z]\w*(?=\s+::)|\b(?:pure|mempty|empty|zero|return|fmap|join|traverse|traverse1|liftA2|liftF2)\b/g;
 let last=0,h='';
 for (const m of s.matchAll(pat)) {
   let w=m[0],kind=w.startsWith('--')?'comment':/^[A-Z]/.test(w)?'typ':/^[0-9"']/.test(w)?'lit':/^(class|where|forall|if|then|else|let|in|do|import|qualified|as|::|=>|->)$/.test(w)?'syn':'method';
   h+=esc(s.slice(last,m.index))+'<span class="'+kind+'">'+esc(w)+'</span>';last=m.index+w.length;
 }
 return h+esc(s.slice(last));
}
const ids=Object.keys(entries), small=matchMedia('(max-width: 780px)');
const panel=$('#details'),modal=$('#modal'),canvas=$('#canvas'),plane=$('#plane');
let state, drawer=false, openSections=new Set(['def','rel','example']), toastTimer
function update(change,replace=false) {
  const old=state
  state={...state,...change}
  history[replace?'replaceState':'pushState'](null,'',writeRoute(state))
  render(old)
}
function choose(id) {
  if (!entries[id]) return
  drawer=small.matches
  update({selected:id, page:locate(id,state.page), focused:true, mode:'graph'})
  if(drawer)peek.focus({preventScroll:true})
}
function clearFocus() {
  if (!state.focused) return
  drawer=false
  update({focused:false})
}
function toast(msg){
 clearTimeout(toastTimer);$('#toast').textContent=msg;$('#toast').classList.add('show');
 toastTimer=setTimeout(()=>$('#toast').classList.remove('show'),2400);
}
const childrenOf=id=>ids.filter(x=>entries[x].parents.includes(id));
function relations(d) {
  const links=structuralLinks.filter(r=>r.from===d.id||r.to===d.id)
  const rows=[]
  const add=(name,ids)=>rows.push([name,ids])
  if(d.pkg!=='form') {
    add('Superclasses',d.parents)
    add('Subclasses',childrenOf(d.id))
  }
  for(const [kind,label] of [
    ['equivalence', d.pkg==='form'?'Equivalent class':'Equivalent form'],
    ['from','Extended by'], ['to','Extends'], ['compatibility','Compatibility'], ['analogy','Analogies'],
  ]) {
    const matches=links.filter(r=>{
      if(kind==='from'||kind==='to') return r.basis==='extension'&&r[kind]===d.id
      return (r.basis??r.kind)===kind
    })
    if(matches.length) add(label,matches.map(r=>r.from===d.id?r.to:r.from))
  }
  return rows.map(([label,list])=>'<div class="rel"><span>'+label+'</span><div class="tags">'+
    (list.length?list.map(id=>tag(id,links.find(r=>r.from===id||r.to===id)?.reason)).join(''):'None in this guide')+'</div></div>').join('')
}
function presentationSwitch(id) {
  const slot=slotOf(id), form=pairings[slot]
  if(!form)return ''
  const link=structuralLinks.find(r=>r.kind==='equivalence' && r.from===slot)
  return '<div class="forms segment" role="group" aria-label="Presentation">'+[slot,form].map(name=>
    '<button data-go="'+esc(name)+'" aria-pressed="'+(id===name)+'">'+esc(name)+'</button>'
  ).join('')+'</div>'+(id===form?'<p class="note">'+esc(link.reason)+'</p>':'')
}
function tag(id,reason=''){return '<button title="'+esc(reason)+'" class="tag" data-go="'+esc(id)+'"><span>'+classLabel(id)+'</span></button>'}
function snippet(text,imp='',label='code'){
 return '<div class="snippet"><button class="iconBtn copy" title="Copy '+label+(imp?' with imports':'')+'" aria-label="Copy '+label+'" data-copy="'+esc(imp?imp+'\n'+text:text)+'">'+icon('copy')+'</button><pre>'+highlight(text)+'</pre></div>'+(imp?'<pre class="imports">'+esc(imp)+'</pre>':'');
}
function crumb(d){
 const label=d.paper?'Read the paper':d.pkg==='form'?'Based on '+d.mod:d.mod
 const credit=d.paper?' title="'+esc(d.mod)+'" aria-label="Read the paper, '+esc(d.mod)+'"':''
 return '<div class="crumb"><span class="pkg">'+(d.pkg==='form'?'presentation':d.pkg)+'</span>'+
   '<a target="_blank" rel="noopener noreferrer" href="'+esc(d.url)+'"'+credit+'><span>'+classLabel(label)+'</span>'+icon('external')+'</a></div>'
}
function defText(d){
 const notes=[d.alt,d.detail,d.paper&&d.mod].filter(Boolean)
 return snippet(d.def,'','definition')+notes.map(note=>'<p class="note">'+fmt(note)+'</p>').join('')
}
const sections=[
 ['def','Minimal definition','code',defText],
 ['rel','Relationships','graph',relations],
 ['laws','Laws','laws',d=>d.laws.map(([k,v])=>'<div class="law"><h4>'+esc(k)+'</h4><pre>'+highlight(v)+'</pre></div>').join('')],
 ['instances','Instances','cube',d=>d.instances.map(([k,v])=>'<div class="instance"><b>'+esc(k)+'</b><span>'+esc(v)+'</span></div>').join('')],
 ['example','Example','terminal',d=>snippet(d.example,d.imp,'example')]
];
function secLabel(k,name,d){
 return (d.pkg==='form'&&k==='def')?'Presentation':(d.pkg==='form'&&k==='instances')?'Concrete types':name;
}
function showDetails(){
 const d=entries[state.selected];
 panel.innerHTML='<header class="classHead"><div class="nameRow"><h1>'+classLabel(d.id)+'</h1>'+
   '<button class="outline" id="pairNow" aria-label="Compare '+esc(d.id)+'">'+icon('compare')+'<span>Compare</span></button></div>'+
   crumb(d)+'</header><div class="detailBody" tabindex="0" role="region" aria-label="Details for '+esc(d.id)+'">'+
   '<div class="hero"><p class="lead">'+esc(d.description)+'</p>'+presentationSwitch(d.id)+'</div>'+
 sections.map(([k,name,ic,get])=>{
   const open=openSections.has(k);
   return '<div class="sec"><h2 class="secTitle"><button class="toggle" aria-expanded="'+open+'" aria-controls="sec-'+k+'" data-section="'+k+'">'+icon(ic)+secLabel(k,name,d)+(Array.isArray(d[k])?'<b>'+d[k].length+'</b>':'')+'<span class="chev">'+icon('down')+'</span></button></h2>'+
     '<div id="sec-'+k+'" class="secBody" '+(open?'':'hidden')+'>'+get(d)+'</div></div>';
 }).join('')+'</div>'
 $('#pairNow').onclick=()=>compare(d.id,nearest(d.id))
}
const classSheet=$('#classSheet'),peek=$('#mobilePeek')
function setDrawer(){
 const open=small.matches&&drawer
 graphGesture.reset()
 classSheet.style.removeProperty('--reveal-class')
 panel.inert=small.matches&&!open
 $('#workspace').inert=open
 peek.setAttribute('aria-expanded',open)
 peek.setAttribute('aria-label',state.selected+(open?', collapse details':', expand details'))
 $('.closePane').hidden=!open
 $('#explore').classList.toggle('drawer',open)
}
function toggleDrawer(open){
 drawer=open
 setDrawer()
 peek.focus({preventScroll:true})
}
function hideDrawer(){toggleDrawer(false)}
const graphGesture=bindSheetGestures({
 root:$('#explore'),sheet:classSheet,handle:peek,
 scroller:()=>drawer&&$('.detailBody'),
 level:()=>Number(drawer),
 stops:height=>[height-peek.offsetHeight,0],
 step:(delta=drawer?-1:1)=>toggleDrawer(delta>0),
 move:(opening,travel)=>classSheet.style.setProperty('--reveal-class',opening/travel),
 release(next,cancelled){
   if(cancelled) setDrawer()
   else toggleDrawer(next===1)
 },
})
$('.closePane').onclick=hideDrawer
small.addEventListener('change',()=>{
 const active=classSheet.contains(document.activeElement)
 drawer=false
 setDrawer()
 if(active)(small.matches?peek:panel).focus({preventScroll:true})
})
panel.addEventListener('click',e=>{
 const b=e.target.closest('[data-section]'); if(!b)return;
 const k=b.dataset.section,open=!openSections.has(k);
 open?openSections.add(k):openSections.delete(k);
 b.setAttribute('aria-expanded',open);$('#sec-'+k).hidden=!open;
 if(open){
   const body=b.closest('.detailBody'), bounds=body.getBoundingClientRect()
   const rect=b.parentElement.parentElement.getBoundingClientRect()
   if(rect.bottom>bounds.bottom)body.scrollBy({top:Math.min(rect.top-bounds.top-12,rect.bottom-bounds.bottom+18),
     behavior:matchMedia('(prefers-reduced-motion: reduce)').matches?'instant':'smooth'})
 }
});
document.addEventListener('click',async e=>{
 const go=e.target.closest('[data-go]'),cp=e.target.closest('[data-copy]');
 if(go){
   const formSwitch = go.closest('.forms')
   choose(go.dataset.go)
   if(formSwitch) panel.querySelector('.forms [aria-pressed=true]')?.focus({preventScroll:true})
   return
 }
 if(!cp)return;
 const val=cp.dataset.copy;
 try{await navigator.clipboard.writeText(val)}
 catch{
   const buf=document.createElement('textarea');buf.value=val;document.body.appendChild(buf);buf.select();let ok=false;try{ok=document.execCommand('copy')}catch{}buf.remove();
   if(!ok){toast('Select the code to copy it');return;}
 }
 cp.innerHTML=icon('check');toast('Copied to clipboard');setTimeout(()=>cp.innerHTML=icon('copy'),1500);
});
let scale=1,fitScale=1,tx=0,ty=0,graph=null,coords={},zoom=1;
const maxZoom = () => Math.max(2.5, 1.5 / fitScale)
function transform(){
 plane.style.transform='translate('+tx+'px,'+ty+'px) scale('+scale+')'
 // A label belongs to one slot. Suppress fragments as they cross the frame.
 const {top,bottom}=insets
 const outside=new Set()
 for(const el of $('#nodes').children) {
   const id=el.dataset.slot,[x,y]=coords[id]
   const px=x*scale+tx,py=y*scale+ty
   const margin=Math.min(Math.min(px,width-px)-nodeW(id)*scale/2,
     Math.min(py-top,height-bottom-py)-nodeH*scale/2)
   if(margin < -2)outside.add(id)
   el.classList.toggle('offstage',outside.has(id))
 }
 for(const wire of $$('#wires .wire')){
   const {a,b}=wire.dataset
   wire.classList.toggle('offstage',outside.has(a)||outside.has(b))
 }
 canvas.style.backgroundPosition=tx+'px '+ty+'px';$('#percent').textContent=Math.round(scale*100)+'%'
 $('#out').disabled=zoom<=.4;$('#in').disabled=zoom>=maxZoom()
}
let width, height, insets
function changedSize(){return width!==canvas.clientWidth || height!==canvas.clientHeight}
// Framing a branch is a camera action. It never replaces the graph or changes the URL.
function frameGraph(slots, initial=false) {
 if(!graph||!canvas.clientWidth)return
 width=canvas.clientWidth
 height=canvas.clientHeight
 insets=graphInsets()
 const {top,bottom}=insets
 canvas.style.setProperty('--frame-top', top+'px')
 canvas.style.setProperty('--frame-bottom',bottom+'px')
 const usable=Math.max(90,height-top-bottom), span=width-(small.matches?20:42)
 fitScale=Math.min(span/graph.w,usable/graph.h,1.33)
 const fit={x:graph.w/2,y:graph.h/2,scale:fitScale}
 let view=slots && fitScale<.78 ? branchFrame(graph,slots,span,usable) : fit
 // Short landscape screens can fit less than one complete branch.
 if(initial && slots && view.scale<.67)
   view=nearbyFrame(graph,slots,slotOf(state.selected),span,usable)
 scale=view.scale
 zoom=scale/fitScale
 tx=width/2-view.x*scale
 ty=top+usable/2-view.y*scale
 transform()
}
function graphInsets() {
 const short=height<600
 if (small.matches) return {top:short?52:64,bottom:Math.ceil(canvas.getBoundingClientRect().bottom-$('.bottomBar').getBoundingClientRect().top)+6}
 return short ? {top:56,bottom:60} : {top:72,bottom:72}
}
function fitGraph(){frameGraph(null)}
function frameSelection() {
 const slots=graph.page.id==='functor' && Object.values(branches).find(group=>group.includes(slotOf(state.selected)))
 frameGraph(slots,true)
}
function zoomAt(target,x=canvas.clientWidth/2,y=canvas.clientHeight/2){
 zoom=Math.max(.4,Math.min(maxZoom(),target));let sc=fitScale*zoom;
 tx=x-(x-tx)*sc/scale;ty=y-(y-ty)*sc/scale;scale=sc;clampPan();transform();
}
function clampPan(){
 const w=canvas.clientWidth,h=canvas.clientHeight;
 tx=Math.max(65-scale*graph.w,Math.min(w-65,tx));ty=Math.max(100-scale*graph.h,Math.min(h-100,ty));
}
function revealNode(id){
 if(!coords[id])return;
 let [x,y]=coords[id],px=x*scale+tx,py=y*scale+ty;
 const {top,bottom}=insets
 const mx=Math.min(width/2,(nodeW(id)/2+10)*scale),my=Math.min((height-top-bottom)/2,40*scale)
 tx+=Math.max(mx,Math.min(canvas.clientWidth-mx,px))-px;
 ty+=Math.max(top+my,Math.min(height-bottom-my,py))-py;
 transform();
}
function drawGraph() {
  const { page, selected, focused, hidden } = state
  const slot = slotOf(selected)
  const compact = compactLayout(page, canvas.clientWidth, canvas.clientHeight)
  const reset = graph?.page !== page || graph.compact !== compact
  if (reset) {
    graph = { page, ...layoutFor(page, compact) }
    coords = graph.coords
    plane.style.width = graph.w + 'px'
    plane.style.height = graph.h + 'px'
    $('#nodes').innerHTML = page.slots.map(key => {
      const [x,y] = coords[key]
      return '<button data-slot="'+esc(key)+'" style="left:'+x+'px;top:'+y+'px;width:'+nodeW(key)+'px;height:'+nodeH+'px"></button>'
    }).join('')
  }
  // Presentation changes the badge on one slot, never its incident constraints.
  const {nodes,edges} = project(page, {
    hidden, focus: focused ? slot : null, presentation: new Map([[slot,selected]]),
  })
  graph.edges=edges
  const markers = ['line','accent'].map(k =>
    '<marker id="'+k+'" viewBox="0 0 10 9" refX="9" refY="4.5" markerWidth="9" markerHeight="8" markerUnits="userSpaceOnUse" orient="auto"><path d="M0 0 L10 4.5 0 9Z" fill="var(--'+k+')"/></marker>'
  )
  $('#wires').innerHTML = '<defs>'+markers.join('')+'</defs>'+edges.map(edge => {
    const {from,to,kind,reason,lit,filtered}=edge
    const type=kind==='superclass'?'Superclass':'Extension'
    const style=[lit?'dep':'',focused&&!lit?'dim':'',filtered&&!lit?'filtered':''].join(' ')
    return '<path data-kind="'+kind+'" data-a="'+esc(from)+'" data-b="'+esc(to)+'" class="wire '+style+'" d="'+
      pathFor(graph,edge)+'" marker-end="url(#'+(lit?'accent':'line')+')"><title>'+
      esc(from+' → '+to+' · '+type+' · '+reason)+'</title></path>'
  }).join('')
  const nodeLayer=$('#nodes')
  nodes.forEach(({slot:key,id,filtered,dim},i)=>{
    const el=nodeLayer.children[i]
    const entry=entries[key]
    const context=focused&&!dim
    el.className=['node',dim?'dim':'',filtered?'filtered':'',context?'path':''].join(' ')
    el.disabled=filtered&&!context
    el.dataset.node=id
    el.setAttribute('aria-pressed',key===slot)
    const name=id===key ? key : key+' ≃ '+id
    el.setAttribute('aria-label',name)
    el.title=[name,entry.op,entry.pkg].join(' · ')+(filtered?' (filtered)':'')
    el.innerHTML='<span>'+esc(key)+'</span>'+(id===key?'':'<small class="equivalent" aria-hidden="true">≃</small>')
  })
  $('#clear').hidden=!focused
  $('#branchPicker').hidden=page.id!=='functor'
  $('#page').innerHTML=icon('layers')+page.title+icon('down')
  for (const el of $$('[data-page]')) {
    if (el.dataset.page===page.id) el.setAttribute('aria-current','page')
    else el.removeAttribute('aria-current')
  }
  $('#libraries').innerHTML=icon('filter')+'Libraries'+(hidden.size?' <b>'+(libraries.length-hidden.size)+'/'+libraries.length+'</b>':'')+icon('down')
  for (const el of $$('[data-package]')) el.checked=!hidden.has(el.dataset.package)
  $('#allLibraries').disabled=!hidden.size
  const line=(dash,txt)=>'<span><svg width="28" height="10" viewBox="0 0 30 10" aria-hidden="true"><path d="M1 5h25" stroke="currentColor" stroke-width="1.5" '+(dash?'stroke-dasharray="4 4"':'')+'/><path d="M24 1l6 4-6 4" fill="currentColor"/></svg>'+txt+'</span>'
  $('#key').innerHTML=line(false,'Superclass')+(edges.some(e=>e.basis==='extension')?line(true,'Extension'):'')
  if(reset || changedSize())frameSelection()
  else transform()
}

$('#nodes').addEventListener('focusin',e=>{
  const b=e.target.closest('.node')
  if(b?.matches(':focus-visible'))revealNode(b.dataset.slot)
})
$('#nodes').onclick=e=>{
  const b=e.target.closest('.node')
  if(b&&(!dragged||!e.detail))choose(b.dataset.node)
}
$('#clear').onclick=()=>{clearFocus(); canvas.focus()}
canvas.addEventListener('click',e=>{if(!dragged&&!e.composedPath().includes($('#nodes')))clearFocus()})

$('#pages').innerHTML=pages.map(p=>'<button data-page="'+p.id+'">'+p.title+'</button>').join('')
$('#pageMenu').innerHTML=pages.map(p=>'<button data-page="'+p.id+'"><span>'+p.title+'<small>'+p.hint+'</small></span>'+icon('check')+'</button>').join('')
$('#branch').innerHTML='Branches'+icon('down')
$('#branchMenu').innerHTML='<button data-branch="">Fit all</button>'+Object.keys(branches).map(name=>
  '<button data-branch="'+esc(name)+'">'+esc(name)+'</button>').join('')
$('#branchMenu').onclick=e=>{
  const option=e.target.closest('[data-branch]')
  if(!option)return
  closeMenus()
  frameGraph(branches[option.dataset.branch])
  $('#branch').focus()
}
$('#libraryMenu').innerHTML='<div class="menuTitle">Libraries<button id="allLibraries">Show all</button></div>'+
  libraries.map(pkg=>'<label><input type="checkbox" data-package="'+pkg+'">'+pkg+'</label>').join('')
const pickers=$$('.picker')
function closeMenus() {
  for(const picker of pickers) {
    picker.firstElementChild.setAttribute('aria-expanded','false')
    picker.lastElementChild.hidden=true
  }
}
for (const picker of pickers) {
  const button=picker.firstElementChild, menu=picker.lastElementChild
  button.onclick=()=>{
    const show=menu.hidden
    closeMenus()
    button.setAttribute('aria-expanded',show)
    menu.hidden=!show
  }
  picker.onfocusout=e=>{if(e.relatedTarget&&!picker.contains(e.relatedTarget))closeMenus()}
}
document.addEventListener('click',e=>{
  if(!e.target.closest('.picker'))closeMenus()
  const button=e.target.closest('[data-page]')
  if(!button)return
  const page=pageById(button.dataset.page)
  closeMenus()
  drawer=false
  if (page!==state.page) update({page,selected:page.start,focused:false})
  else setDrawer()
  if(button.closest('#pageMenu'))$('#page').focus()
})
$('#libraryMenu').onchange=e=>{
  const hidden=new Set(state.hidden)
  const pkg=e.target.dataset.package
  if(e.target.checked)hidden.delete(pkg)
  else hidden.add(pkg)
  update({hidden})
}
$('#allLibraries').onclick=()=>update({hidden:new Set()})
$('#in').onclick=()=>zoomAt(zoom*1.25);$('#out').onclick=()=>zoomAt(zoom/1.25);
$('#fit').onclick=fitGraph
$('#percent').onclick=frameSelection
canvas.addEventListener('wheel',e=>{
 e.preventDefault();const r=canvas.getBoundingClientRect();
 zoomAt(zoom*Math.exp(-e.deltaY*.001),e.clientX-r.left,e.clientY-r.top);
},{passive:false});
let dragged=false,pointers=new Map(),pinch=0;
function spread(){const [p,q]=pointers.values();return Math.hypot(p.x-q.x,p.y-q.y)}
canvas.onpointerdown=e=>{
 if(e.button!==0)return;
 pointers.set(e.pointerId,{x:e.clientX,y:e.clientY});
 if(pointers.size===1)dragged=false;
 if(pointers.size===2)pinch=spread();
};
canvas.onpointermove=e=>{
 const p=pointers.get(e.pointerId);if(!p)return;
 let dx=e.clientX-p.x,dy=e.clientY-p.y;
 if(!dragged&&Math.hypot(dx,dy)<4)return;
 dragged=true;canvas.classList.add('dragging');canvas.setPointerCapture(e.pointerId);
 pointers.set(e.pointerId,{x:e.clientX,y:e.clientY});
 if(pointers.size===2){
   let next=spread(),[a,b]=pointers.values(),r=canvas.getBoundingClientRect();
   if(pinch>0)zoomAt(zoom*next/pinch,(a.x+b.x)/2-r.left,(a.y+b.y)/2-r.top);pinch=next;
 }else{tx+=dx;ty+=dy;clampPan();transform()}
};
function release(e){pointers.delete(e.pointerId);if(!pointers.size)canvas.classList.remove('dragging')}
window.addEventListener('pointerup',release);window.addEventListener('pointercancel',release);
new ResizeObserver(()=>{
 if(state?.mode==='graph'&&changedSize())drawGraph()
}).observe(canvas)
function nearest(id){
 if(slotOf(id)!==id)return slotOf(id);
 const pref={Applicative:'Monad',Monad:'Bind',Functor:'Apply',Plus:'Alt',Bind:'Monad',Alternative:'Plus',Traversable:'Traversable1',Foldable:'Foldable1',Profunctor:'Bifunctor'};
 if(pref[id])return pref[id];
 let row=contrasts.find(([x,y])=>x===id||y===id);
 return row?row[0]===id?row[1]:row[0]:entries[id].parents[0]||childrenOf(id)[0]||'Functor';
}
function compare(a,b){drawer=false;update({a,b,mode:'compare'})}
function overview(a,b){
 const match=contrasts.find(([x,y])=>x===a&&y===b||x===b&&y===a);
 if(match)return fmt(match[2]);
 for(let [x,y] of [[a,b],[b,a]]){
  if(entries[y].parents.includes(x))return '<strong>'+esc(x)+'</strong> is a direct superclass of <strong>'+esc(y)+'</strong>. '+esc(entries[y].description);
 }
 const common=entries[a].parents.filter(id=>entries[b].parents.includes(id));
 if(common.length)return 'Both require '+common.join(' and ')+'. Compare the operations each adds below.';
 return esc(a)+' and '+esc(b)+' have no direct superclass relationship. Compare their operations and constraints below.';
}
function pick(id,slot){
 return '<div class="pickWrap"><button class="pick" data-pick="'+slot+'" aria-label="Change '+(slot==='a'?'left':'right')+' class, '+esc(id)+'"><span>'+classLabel(id)+'</span>'+icon('down')+'</button><button class="iconBtn" title="Locate '+esc(id)+' on graph" aria-label="Locate '+esc(id)+' on graph" data-go="'+esc(id)+'">'+icon('graph')+'</button></div>';
}
function renderCompare(){
 const {a,b}=state, data=[entries[a],entries[b]];
 $('#compare').innerHTML='<div class="compareInner"><div class="compareTitle"><h1>Compare typeclasses</h1><button class="outline" id="goBack">'+icon('graph')+'Graph</button></div>'+
 '<div class="suggestions">'+contrasts.slice(1,6).map(([l,r])=>'<button data-pair="'+l+','+r+'" class="'+(a===l&&b===r?'on':'')+'">'+l+' <span>/</span> '+r+'</button>').join('')+'</div>'+
 '<div class="pickRow">'+pick(a,'a')+'<button class="iconBtn" id="swap" title="Swap sides" aria-label="Swap sides">'+icon('swap')+'</button>'+pick(b,'b')+'</div>'+
 '<div class="contrast">'+overview(a,b)+'</div><div class="cRow intro">'+data.map(d=>'<div class="col">'+crumb(d)+'<p class="lead">'+esc(d.description)+'</p></div>').join('')+'</div>'+
 sections.map(([k,name,ic,get])=>'<section class="cSection"><h2>'+icon(ic)+(k==='def'&&data.some(d=>d.pkg==='form')?'Definitions & forms':name)+'</h2><div class="cRow">'+data.map(d=>'<div class="col">'+get(d)+'</div>').join('')+'</div></section>').join('')+
 '</div>';
 $('#compare').scrollTop=0;
 $('#swap').onclick=()=>compare(b,a);$('#goBack').onclick=()=>update({mode:'graph'});
 for(let el of $$('[data-pair]'))el.onclick=()=>compare(...el.dataset.pair.split(','));
 for(let el of $$('[data-pick]'))el.onclick=()=>search(el.dataset.pick);
}
function openModal(css,body){
 closeMenus()
 modal.className=css;modal.innerHTML=body;
 if(css==='info'||css==='notation'){
   const link=document.createElement('a')
   link.className='licences'
   link.href='licences.html'
   link.target='_blank'
   link.rel='noopener'
   link.innerHTML='Licences'+icon('external')
   modal.querySelector('.modalBody').append(link)
 }
 modal.showModal();
}
function search(slot){
 let cursor=0,results=[];
 openModal('searchModal','<div class="modalTop">'+icon('search')+'<input id="q" role="combobox" aria-expanded="true" aria-autocomplete="list" aria-controls="matches" placeholder="'+(slot?'Choose a class…':'Find a class, operator or instance…')+'" aria-label="Search classes" autocomplete="off" spellcheck="false"><button class="iconBtn" data-close aria-label="Close search">'+icon('close')+'</button></div><div id="matches" class="results" role="listbox" aria-label="Results"></div><div class="modalFoot"><span>↑ ↓ Navigate</span><span>Enter to select</span><span>Esc to close</span></div>');
 const input=$('#q'),list=$('.results');input.focus();
 function select(i){
   let id=results[i];if(!id)return;
   modal.close();
   if(slot)compare(slot==='a'?id:state.a,slot==='b'?id:state.b);
   else choose(id);
 }
 function draw(){
   let q=input.value.trim().toLowerCase();
   function score(id){
     const d=entries[id],key=id.toLowerCase(),op=d.op.toLowerCase();
     if(!q)return 0;
     if(key===q)return -1;
     if(op===q||op.split(' · ').includes(q))return 0;
     if(q==='<$>'&&key==='functor')return 0;
     if(key.startsWith(q))return 1;
     if(op.includes(q)||key.includes(q))return 2;
     if((d.def+' '+(d.alt.match(/`[^`]+`/g)||[]).join(' ')+' '+d.mod+' '+d.pkg).toLowerCase().includes(q))return 3;
     if(d.instances.some(([s])=>s.toLowerCase().includes(q)))return 4;
     if(d.example.toLowerCase().includes(q))return 5;
     return 6;
   }
   results=ids.filter(id=>(!slot||id!==state[slot==='a'?'b':'a'])&&score(id)<6).sort((a,b)=>score(a)-score(b)||a.localeCompare(b));
   cursor=0; list.scrollTop=0;
   if(results.length)input.setAttribute('aria-activedescendant','opt0')
   else input.removeAttribute('aria-activedescendant')
   list.innerHTML=results.length?results.map((id,i)=>{
     let d=entries[id];return '<button role="option" aria-selected="'+(i===cursor)+'" id="opt'+i+'" class="result" data-i="'+i+'"><span>'+esc(id)+'<small>'+esc(d.pkg==='form'?'Presentation of '+slotOf(id):d.mod)+'</small></span><code>'+esc(d.op)+'</code></button>';
   }).join(''):'<p class="empty">No matches. Try a name like Apply or an operator like &lt;*&gt;.</p>';
 }
 function move(i){
   if(!results.length)return;
   $('#opt'+cursor).setAttribute('aria-selected','false');cursor=(i+results.length)%results.length;
   input.setAttribute('aria-activedescendant','opt'+cursor)
   let target=$('#opt'+cursor);target.setAttribute('aria-selected','true');target.scrollIntoView({block:'nearest'});
 }
 input.oninput=draw;input.onkeydown=e=>{
   if(e.key==='ArrowDown'||e.key==='ArrowUp'){e.preventDefault();move(cursor+(e.key==='ArrowDown'?1:-1))}
   if(e.key==='Enter'){e.preventDefault();select(cursor)}
 };
 list.onclick=e=>{let row=e.target.closest('[data-i]');if(row)select(+row.dataset.i)};draw();
}
function guide(){
 openModal('info','<div class="modalTop">'+icon('book')+'<h2>Reading the graph</h2><button data-close class="iconBtn" aria-label="Close guide">'+icon('close')+'</button></div>'+
 '<div class="modalBody"><p><b>Solid arrows</b> point from a declared Haskell superclass to the class that requires it. Select a node to trace every prerequisite. Choose Clear focus, click the background or press Esc to see the whole page.</p>'+
 '<p><b>Dashed arrows</b> show conceptual extensions. For example, compatible bind can be extended with pure, but Bind is not a superclass of Monad. Compatibility and analogies appear in Relationships.</p>'+
 '<h3>Pages and libraries</h3><p>Switch pages to explore different topics. On Functor, use Branches to zoom into a topic. Use Libraries to filter the Haskell hierarchy by package. Faint dashed outlines mark filtered classes. A selected path keeps its prerequisites visible across packages.</p>'+
 '<h3>Equivalent forms</h3><p>Switch presentations in the details panel. A ≃ label marks a form sharing its class’s position. The arrows always refer to the named class. Search and Compare include both forms and classes.</p>'+
 '<h3>Controls</h3><p>Drag to pan, scroll or pinch to zoom. Select the zoom percentage to return to the selected class. Press <kbd>0</kbd> to fit, <kbd>/</kbd> to search or <kbd>Esc</kbd> to close a panel. Share the URL to include your selection and filters.</p>'+
 '<h3>Sources and notation</h3><p>Each module name opens its own Haddock documentation. Definitions show one minimal implementation path with alternatives below it. Presentations are derived interfaces. Laws include defining equations and coherence checks, with equality understood extensionally. Examples show expected results in GHCi.</p>'+
 '<div class="sources">'+Object.values(sourceRoots).map(v=>'<a target="_blank" rel="noopener noreferrer" href="https://hackage-content.haskell.org/package/'+v+'">'+v+icon('external')+'</a>').join('')+papers.map(p=>'<a target="_blank" rel="noopener noreferrer" href="'+esc(p.url)+'">'+esc(p.title)+icon('external')+'</a>').join('')+'</div></div>');
}
modal.onclick=e=>{if(e.target.closest('[data-close]'))modal.close();else if(e.target===modal){let r=modal.getBoundingClientRect();if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)modal.close()}};
const operationsView = setupOperations(update,icon,highlight,openModal)
function render(old){
 const g=state.mode==='graph', ops=state.mode==='operations'
 if(!ops&&old?.mode==='operations')operationsView.leave()
 if(!g&&drawer){drawer=false;setDrawer()}
 $('#operations').hidden=!ops
 $('#explore').hidden=!g
 $('#compare').hidden=state.mode!=='compare'
 $('#toOperations').setAttribute('aria-current',ops)
 const helpLabel = ops ? 'Reading the cubes' : 'Guide and sources'
 $('#guide').title=helpLabel
 $('#guide').setAttribute('aria-label',helpLabel)
 $('#toGraph').setAttribute('aria-current',g)
 $('#toCompare').setAttribute('aria-current',state.mode==='compare')
 document.title=(ops?'Operations':g?state.selected:state.a+' vs '+state.b)+' · Functorium'
 if(ops)operationsView.show(state,old?.mode==='operations')
 else if(g){
   drawGraph()
   if(old?.selected!==state.selected && state.focused && $('.node.offstage[aria-pressed=true]'))
     revealNode(slotOf(state.selected))
   if(old?.selected!==state.selected||old?.mode!=='graph')showDetails()
   setDrawer()
 }else renderCompare()
}
$('#toOperations').onclick=()=>{if(state.mode!=='operations')update({mode:'operations'})}
$('#toGraph').onclick=()=>{if(state.mode!=='graph')update({mode:'graph'})};
$('#toCompare').onclick=()=>{if(state.mode!=='compare'){if(state.a===state.selected||state.b===state.selected)compare(state.a,state.b);else compare(state.selected,nearest(state.selected))}};
function help(){
 if(state.mode==='operations')operationsView.notation()
 else guide()
}
$('#key').onclick=$('#guide').onclick=help;
$('#searchBtn').onclick=()=>search();
bindAppearance($('#theme'), icon)
document.addEventListener('keydown',e=>{
 if(modal.open)return;
 if(e.key==='/'||((e.metaKey||e.ctrlKey)&&e.key.toLowerCase()==='k')){e.preventDefault();search();return}
 if(e.key==='Escape'){
  const open=pickers.find(p=>!p.lastElementChild.hidden)
  if(open){closeMenus();open.firstElementChild.focus()}
  else if(drawer)hideDrawer()
  else if(state.mode==='graph')clearFocus()
  return
 }
 if(e.key==='?'){help();return}
 if(e.metaKey||e.ctrlKey||e.altKey||state.mode!=='graph')return;
 if(drawer)return
 if(e.key==='0')fitGraph();
 if(e.key==='+'||e.key==='=')zoomAt(zoom*1.25);
 if(e.key==='-')zoomAt(zoom/1.25);
});
function navigate(){
  const old=state
  state=readRoute(location.hash,nearest)
  closeMenus()
  if(modal.open)modal.close()
  drawer=small.matches && state.mode==='graph' && state.focused
  render(old)
}
window.addEventListener('hashchange',navigate)
navigate()
