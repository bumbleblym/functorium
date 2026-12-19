"use strict";
const $=s=>document.querySelector(s), $$=s=>[...document.querySelectorAll(s)];
const icons={
 graph:'<rect x="9" y="3" width="6" height="5" rx="1"/><rect x="2" y="16" width="6" height="5" rx="1"/><rect x="16" y="16" width="6" height="5" rx="1"/><path d="M12 8v4M5 16v-4h14v4"/>',
 compare:'<rect x="3" y="4" width="7" height="16" rx="1.5"/><rect x="14" y="4" width="7" height="16" rx="1.5"/>',
 search:'<circle cx="10.5" cy="10.5" r="7"/><path d="m16 16 5 5"/>',
 sun:'<circle cx="12" cy="12" r="4"/><path d="M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.5 1.5m11 11L19 19M5 19l1.5-1.5m11-11L19 5"/>',
 moon:'<path d="M20 14a9 9 0 1 1-10-11 8 8 0 0 0 10 11Z"/>',
 book:'<path d="M12 6Q8 3 2 5v15q6-2 10 1 4-3 10-1V5Q16 3 12 6V21"/>',
 layers:'<path d="m12 3 10 5-10 5L2 8zM2 12l10 5 10-5M2 16l10 5 10-5"/>',
 down:'<path d="m6 9 6 6 6-6"/>',minus:'<path d="M5 12h14"/>',plus:'<path d="M5 12h14M12 5v14"/>',
 fit:'<path d="M8 4H4v4m12-4h4v4M4 16v4h4m12-4v4h-4"/>',
 external:'<path d="M13 4h7v7m0-7L10 14M10 5H5a1 1 0 0 0-1 1v13a1 1 0 0 0 1 1h13a1 1 0 0 0 1-1v-5"/>',
 check:'<path d="m4 12 5 5L20 6"/>',close:'<path d="m6 6 12 12M6 18 18 6"/>',
 code:'<path d="m6 7-5 5 5 5M18 7l5 5-5 5M14 4l-4 16"/>',
 laws:'<path d="M12 3v17M7 21h10M3 7l9-2 9 2M5 7l-4 8h8L5 7m14 0-4 8h8l-4-8M1 15q4 5 8 0m6 0q4 5 8 0"/>',
 cube:'<path d="m12 2 9 5v10l-9 5-9-5V7zM3 7l9 5 9-5m-9 5v10M7.5 4.5l9 5"/>',
 terminal:'<rect x="2" y="4" width="20" height="16" rx="3"/><path d="m6 9 3 3-3 3m6 0h5"/>',
 copy:'<rect x="8" y="8" width="12" height="13" rx="2"/><path d="M15 8V5a2 2 0 0 0-2-2H5a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h3"/>',
 swap:'<path d="M4 8h16l-4-4M20 16H4l4 4"/>'
};
const icon=k=>'<svg class="ic" aria-hidden="true" viewBox="0 0 24 24">'+icons[k]+'</svg>';
for(const el of $$('[data-icon]')) el.insertAdjacentHTML('afterbegin',icon(el.dataset.icon));
const esc=s=>String(s).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;');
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
let state,drawer=false,graphKey='',openSections=new Set(['def','rel','example']),toastTimer;
const initial={view:0,fine:true,selected:'Applicative',mode:'graph',a:'Applicative',b:'Monad'};
let ready=false;
function readState(){
  const p=new URLSearchParams(location.hash.slice(1)),obj={...initial};
  obj.fine=p.get('mode')!=='standard';
  if(views[Number(p.get('view'))])obj.view=Number(p.get('view'));
  if(p.has('compare'))obj.mode='compare';
  for(let k of ['selected','a','b']) if(entries[p.get(k)])obj[k]=p.get(k);
  if(obj.a===obj.b)obj.b=nearest(obj.a);
  let view=views[obj.view];
  if(!view[obj.fine?'fine':'std'][obj.selected])obj.selected=view.start;
  return obj;
}
function update(p,replace=false){
 const old=state; state={...state,...p};
 let u=new URLSearchParams();
 if(state.mode==='compare'){u.set('compare','1');u.set('a',state.a);u.set('b',state.b);}
 u.set('selected',state.selected);u.set('view',state.view);u.set('mode',state.fine?'fine':'standard');
 history[replace?'replaceState':'pushState'](null,'','#'+u);render(old);
}
function choose(id,open=true){
 let {view,fine}=state;
 if(!entries[id])return;
 if(!views[view][fine?'fine':'std'][id]){
   let target=views.findIndex(v=>v[fine?'fine':'std'][id]);
   if(target===-1){fine=true;target=views.findIndex(v=>v.fine[id]);}
   if(target<0)return;
   if(fine!==state.fine)toast('Showing '+id+' in Semigroupoids');
   view=target;
 }
 drawer=open&&small.matches;
 update({selected:id,view,fine,mode:'graph'});
 if(open)revealNode(id);
}
function setMode(fine){
 if(state.fine===fine)return;
 const v=views[state.view],map=fine?v.fine:v.std;
 let selected=state.selected;
 if(!map[selected]) selected=map[defaults[selected]]?defaults[selected]:v.start;
 update({fine,selected});
}
function toast(msg){
 clearTimeout(toastTimer);$('#toast').textContent=msg;$('#toast').classList.add('show');
 toastTimer=setTimeout(()=>$('#toast').classList.remove('show'),2400);
}
const childrenOf=id=>ids.filter(x=>entries[x].parents.includes(id));
function relations(d){
 let rels=[];
 const related=correspond.filter(([a,b])=>a===d.id||b===d.id).map(([a,b])=>a===d.id?b:a);
 if(d.pkg==='form') {
   rels.push(['Class',[Object.keys(pairings).find(k=>pairings[k]===d.id)]],['Related forms',related.filter(k=>entries[k].pkg==='form')]);
 }else{
   rels.push(['Superclasses',d.parents],['Subclasses',childrenOf(d.id)]);
   if(pairings[d.id])rels.push(['Other form',[pairings[d.id]]]);
   const extras=related.filter(k=>!Object.values(pairings).includes(k));
   if(extras.length)rels.push(['Related',extras]);
 }
 if(d.id==='Semigroup')rels.push(['Related',['Semigroupal','Alt','Join']]);
 if(d.id==='Monoid')rels.push(['Related',['Monoidal','Plus','Unit & join']]);
 if(d.id==='Profunctor')rels.push(['Related',['Bifunctor','Contravariant']]);
 return rels.map(([label,list])=>'<div class="rel"><span>'+label+'</span><div class="tags">'+(list.length?list.map(tag).join(''):'None in this guide')+'</div></div>').join('');
}
function tag(id){return '<button class="tag '+entries[id].tone+'" data-go="'+esc(id)+'">'+esc(id)+'</button>'}
function snippet(text,imp='',label='code'){
 return '<div class="snippet"><button class="iconBtn copy" title="Copy '+label+(imp?' with imports':'')+'" aria-label="Copy '+label+'" data-copy="'+esc(imp?imp+'\n'+text:text)+'">'+icon('copy')+'</button><pre>'+highlight(text)+'</pre></div>'+(imp?'<pre class="imports">'+esc(imp)+'</pre>':'');
}
function sourceLink(d,short=false){
 let txt=d.pkg==='form'?(d.mod==='McBride & Paterson'?'McBride & Paterson':'Based on '+d.mod):d.mod;
 return '<a target="_blank" rel="noopener noreferrer" href="'+d.url+'">'+esc(short?txt:(d.mod==='McBride & Paterson'?'Read the paper':'Open '+(d.pkg==='form'?d.mod:txt)+' documentation'))+icon('external')+'</a>';
}
function crumb(d){
 return '<div class="crumb"><span class="pkg">'+(d.pkg==='form'?'presentation':d.pkg)+'</span>'+sourceLink(d,true)+'</div>';
}
function defText(d){
 return snippet(d.def,'','definition')+(d.alt?'<p class="note">'+fmt(d.alt)+'</p>':'');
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
 panel.innerHTML='<div class="hero '+d.tone+'"><button class="iconBtn closePane" aria-label="Close details">'+icon('close')+'</button>'+crumb(d)+
 '<div class="nameRow"><h1>'+esc(d.id)+'</h1><button class="outline" id="pairNow">'+icon('compare')+'Compare</button></div><p class="lead">'+esc(d.description)+'</p></div>'+
 sections.map(([k,name,ic,get])=>{
   const open=openSections.has(k);
   return '<div class="sec '+d.tone+'"><h2 class="secTitle"><button class="toggle" aria-expanded="'+open+'" aria-controls="sec-'+k+'" data-section="'+k+'">'+icon(ic)+secLabel(k,name,d)+(Array.isArray(d[k])?'<b>'+d[k].length+'</b>':'')+'<span class="chev">'+icon('down')+'</span></button></h2>'+
     '<div id="sec-'+k+'" class="secBody" '+(open?'':'hidden')+'>'+get(d)+'</div></div>';
 }).join('')+'<div class="reading">'+(d.detail?'<p>'+fmt(d.detail)+'</p>':'')+sourceLink(d)+'</div>';
 panel.scrollTop=0;
 $('#pairNow').onclick=()=>compare(d.id,nearest(d.id));
 $('.closePane').onclick=hideDrawer;
 $('#mobilePeek').innerHTML='<span class="'+d.tone+'">'+icon('cube')+esc(d.id)+'</span> View details '+icon('down');
}
function hideDrawer(){drawer=false;setDrawer();$('#mobilePeek').focus()}
function setDrawer(){
 panel.classList.toggle('open',drawer&&small.matches);
 panel.inert=small.matches&&!drawer;
 $('#mobilePeek').hidden=!small.matches||drawer;
 $('#explore').classList.toggle('drawer',small.matches&&drawer);
}
$('#mobilePeek').onclick=()=>{drawer=true;setDrawer();panel.focus()};
small.addEventListener('change',()=>{drawer=false;setDrawer()});
panel.addEventListener('click',e=>{
 const b=e.target.closest('[data-section]'); if(!b)return;
 const k=b.dataset.section,open=!openSections.has(k);
 open?openSections.add(k):openSections.delete(k);
 b.setAttribute('aria-expanded',open);$('#sec-'+k).hidden=!open;
 if(open){const rect=b.parentElement.parentElement.getBoundingClientRect();if(rect.bottom>panel.getBoundingClientRect().bottom)panel.scrollBy({top:Math.min(rect.top-panel.getBoundingClientRect().top-12,rect.bottom-panel.getBoundingClientRect().bottom+18),behavior:'smooth'})}
});
document.addEventListener('click',async e=>{
 const go=e.target.closest('[data-go]'),cp=e.target.closest('[data-copy]');
 if(go){choose(go.dataset.go);return}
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
function transform(){
 plane.style.transform='translate('+tx+'px,'+ty+'px) scale('+scale+')';
 canvas.style.backgroundPosition=tx+'px '+ty+'px';$('#percent').textContent=Math.round(zoom*100)+'%';
 $('#out').disabled=zoom<=.4;$('#in').disabled=zoom>=2.5;
}
function fitGraph(){
 if(!graph||!canvas.clientWidth)return;
 const w=canvas.clientWidth,h=canvas.clientHeight,bar=small.matches?18:38,usable=Math.max(140,h-(small.matches?177:158));
 fitScale=Math.min((w-bar)/graph.w,usable/graph.h,1.33);
 
 scale=fitScale;zoom=1;tx=(w-graph.w*scale)/2;ty=(h-graph.h*scale)/2+(small.matches?-25:0);transform();
}
function zoomAt(target,x=canvas.clientWidth/2,y=canvas.clientHeight/2){
 zoom=Math.max(.4,Math.min(2.5,target));let sc=fitScale*zoom;
 tx=x-(x-tx)*sc/scale;ty=y-(y-ty)*sc/scale;scale=sc;clampPan();transform();
}
function clampPan(){
 const w=canvas.clientWidth,h=canvas.clientHeight;
 tx=Math.max(65-scale*graph.w,Math.min(w-65,tx));ty=Math.max(100-scale*graph.h,Math.min(h-100,ty));
}
function revealNode(id){
 if(!coords[id])return;
 let [x,y]=coords[id],px=x*scale+tx,py=y*scale+ty;
 let mx=Math.min(canvas.clientWidth/2,(nodeW(id)/2+10)*scale),my=Math.min(canvas.clientHeight/2,70+40*scale);
 tx+=Math.max(mx,Math.min(canvas.clientWidth-mx,px))-px;
 ty+=Math.max(my,Math.min(canvas.clientHeight-my,py))-py;
 transform();
}
function drawGraph(reset){
 graph=layoutFor(state.view,canvas.clientWidth<645);coords=state.fine?graph.fine:graph.std;
 let sel=state.selected,d=entries[sel],v=state.view;
 plane.style.cssText='width:'+graph.w+'px;height:'+graph.h+'px;--accent:var(--'+d.tone+')';
 let edges=edgesFor(v,state.fine);

 $('#wires').innerHTML='<defs>'+['normal','dep','hot'].map((k,i)=>'<marker id="'+k+'" viewBox="0 0 10 10" refX="9.2" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0 0 L10 5 0 10 2.3 5Z" fill="var(--'+['line','accent','text'][i]+')"/></marker>').join('')+'</defs>'+
 edges.map(([a,b,txt,dash])=>{
   let dep=a===sel||b===sel;
   return '<path data-a="'+esc(a)+'" data-b="'+esc(b)+'" class="wire '+(dep?'dep ':'')+(dash?'dash':'')+'" d="'+wirePath(a,b,coords,v,state.fine,graph.narrow)+'" marker-end="url(#'+(dep?'dep':'normal')+')"><title>'+esc(a+' → '+b+' · '+txt)+'</title></path>';
 }).join('');
 if(v===1&&state.fine){
   let xs=[coords.Apply[0],coords.Alt[0],coords.Bind[0]];
   $('#wires').insertAdjacentHTML('beforeend',xs.map((x,i)=>'<text x="'+x+'" y="15" class="graphText">'+['Product','Sum','Composition'][i]+'</text><rect x="'+(x-46)+'" y="286" width="92" height="28" fill="var(--bg)" rx="7"/><text class="graphText opLabel" x="'+x+'" y="305">'+['+ unit','+ zero','+ pure'][i]+'</text>').join(''));
 }
 if(reset){
   $('#nodes').innerHTML=Object.entries(coords).map(([id,[x,y]])=>'<button class="node '+entries[id].tone+'" style="left:'+x+'px;top:'+y+'px;width:'+nodeW(id)+'px;height:'+nodeH+'px" data-node="'+esc(id)+'" aria-label="'+esc(id)+'">'+esc(id)+'<small>'+esc(entries[id].op)+'</small></button>').join('');
   fitGraph();
 }
 for(let n of $$('.node'))n.setAttribute('aria-pressed',n.dataset.node===sel);
 $('#family').innerHTML=icon('layers')+graph.title+icon('down');
 $('#families').innerHTML=views.map((g,i)=>'<button data-view="'+i+'" class="'+(i===v?'active':'')+'"><span>'+g.title+'<small>'+g.hint+'</small></span>'+(i===v?icon('check'):'')+'</button>').join('');
 $('#standard').setAttribute('aria-pressed',!state.fine);$('#fine').setAttribute('aria-pressed',state.fine);
 let line=(dash,txt)=>'<span><svg width="30" height="10" viewBox="0 0 30 10" aria-hidden="true"><path d="M1 5h25" stroke="currentColor" stroke-width="1.5" '+(dash?'stroke-dasharray="4 3"':'')+'/><path d="M24 1l6 4-6 4" fill="currentColor"/></svg>'+txt+'</span>';
 $('#key').innerHTML=(edges.some(e=>!e[3])?line(false,'Superclass'):'')+(edges.some(e=>e[3])?line(true,'Structural link'):'');
}
function highlightNode(id){
 for(let edge of $$('.wire')){
   const hot=edge.dataset.a===id||edge.dataset.b===id;
   edge.classList.toggle('hot',hot);edge.setAttribute('marker-end','url(#'+(hot?'hot':edge.classList.contains('dep')?'dep':'normal')+')');
 }
}
$('#nodes').addEventListener('mouseover',e=>{let b=e.target.closest('.node');if(b)highlightNode(b.dataset.node)});
$('#nodes').addEventListener('mouseout',()=>highlightNode(''));
$('#nodes').addEventListener('focusin',e=>{let b=e.target.closest('.node');if(b&&b.matches(':focus-visible'))revealNode(b.dataset.node)});
$('#nodes').onclick=e=>{const b=e.target.closest('.node');if(b&&(!dragged||!e.detail))choose(b.dataset.node)};
$('#fine').onclick=()=>setMode(true);$('#standard').onclick=()=>setMode(false);
function toggleMenu(val){$('#family').setAttribute('aria-expanded',val);$('#families').hidden=!val}
$('#family').onclick=()=>toggleMenu($('#families').hidden);
document.addEventListener('click',e=>{if(!e.target.closest('.picker'))toggleMenu(false)});
$('#families').onclick=e=>{
 let el=e.target.closest('[data-view]');if(!el)return;
 let view=Number(el.dataset.view),g=views[view],map=state.fine?g.fine:g.std;
 toggleMenu(false);update({view,selected:map[state.selected]?state.selected:g.start});fitGraph();$('#family').focus();
};
$('#in').onclick=()=>zoomAt(zoom+.2);$('#out').onclick=()=>zoomAt(zoom-.2);
$('#fit').onclick=$('#percent').onclick=fitGraph;
canvas.addEventListener('wheel',e=>{
 e.preventDefault();const r=canvas.getBoundingClientRect();
 zoomAt(zoom*Math.exp(-e.deltaY*.0016),e.clientX-r.left,e.clientY-r.top);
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
new ResizeObserver(()=>{if(state?.mode==='graph'){if(!!graph?.narrow!==(canvas.clientWidth<645))drawGraph(true);else fitGraph()}}).observe(canvas);
const contrasts=[
 ['Applicative','Monad','Applicative fixes the computations in advance. With Monad, a result can determine which computation comes next.'],
 ['Apply','Applicative','Both combine existing effects. Applicative adds pure. IntMap has Apply and combines matching keys, but has no Applicative instance.'],
 ['Alt','Plus','Plus adds zero to associative choice. NonEmpty supports append, but it has no empty list to use as zero.'],
 ['Bind','Monad','Bind supports dependent sequencing. Monad also has pure, so a computation can return a new value without borrowing an existing context.'],
 ['Apply','Alt','Apply combines two different results. Alt combines alternatives of the same result type. For lists this is the difference between a Cartesian product and concatenation.'],
 ['Plus','Alternative','Plus only needs choice and an identity. Alternative also needs the product and unit supplied by Applicative. IntMap has Plus without Alternative.'],
 ['Functor','Apply','Functor changes the result of one computation. Apply can combine two computations even if neither contains a pure value to start with.'],
 ['Semigroup','Monoid','Monoid adds an identity to an associative operation. NonEmpty has associative append, but no identity.'],
 ['Apply','Semigroupal','Recover pairing with `pair = liftF2 (,)`. Recover application with `fs <.> xs = fmap (uncurry ($)) (pair fs xs)`.'],
 ['Applicative','Monoidal','Use `pair = liftA2 (,)` and `unit = pure ()`. In the other direction, `pure x = fmap (const x) unit` and `fs <*> xs = fmap (uncurry ($)) (pair fs xs)`.'],
 ['Alt','Sum pairing','Tag each side before choosing. Erase the tags with `either id id` to recover ordinary choice.'],
 ['Plus','Sum unit','The unit of Either is Void. Specialize `zero` to `f Void` and map absurd over that empty branch to recover zero at any type.'],
 ['Bind','Join','Recover `join m = m >>- id`. Conversely `m >>- k = join (fmap k m)`. The multiplication here is associative under functor composition.'],
 ['Monad','Unit & join','The monoidal unit is pure. The multiplication is join. Binding first maps a function returning another context and then joins the two layers.'],
 ['Alt','Alternative','Alt gives choice alone over a Functor. Alternative also has an empty choice and an Applicative superclass.'],
 ['Semigroupal','Monoidal','Both pair results. Monoidal adds an effect containing the unit value (), from which any pure value can be constructed.'],
 ['Apply','Bind','Apply combines independent inputs. Bind lets the second computation depend on the first result. Neither requires pure.'],
 ['Foldable','Foldable1','A possibly empty structure needs a Monoid for foldMap. With at least one element, foldMap1 can use a Semigroup.'],
 ['Traversable','Traversable1','Traversable1 guarantees at least one position. No pure is needed to rebuild an empty shape, so Apply suffices.'],
 ['Extend','Comonad','Extend permits inspection at every position. Comonad also singles out a value with extract. Lists allow extension, but only nonempty lists always have a head.'],
 ['Semigroupoid','Category','A category has identity arrows. Semigroupoid only requires associative composition.'],
 ['Monad','Comonad','Monad can flatten a nested context. Comonad can duplicate a context, giving every position its own view.'],
 ['Functor','Contravariant','Functor maps outputs forward. Contravariant adapts inputs by precomposition.'],
 ['Bifunctor','Profunctor','Bifunctor maps both positions forward. Profunctor reverses the first argument, as functions do with inputs.'],
 ['Divise','Divisible','Divisible supplies conquer as the neutral consumer. Divise needs only a way to split an input.'],
 ['Decide','Conclude','Conclude adds a neutral impossible branch to the routing operation of Decide.']
];
function nearest(id){
 let f=Object.entries(pairings).find(([k,v])=>v===id);if(f)return f[0];
 const pref={Applicative:'Monad',Monad:'Bind',Functor:'Apply',Plus:'Alt',Bind:'Monad',Alternative:'Plus',Semigroupal:'Apply',Monoidal:'Applicative',Traversable:'Traversable1',Foldable:'Foldable1',Profunctor:'Bifunctor'};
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
 let d=entries[id];
 return '<div class="pickWrap '+d.tone+'"><button class="pick" data-pick="'+slot+'" aria-label="Change '+(slot==='a'?'left':'right')+' class, '+esc(id)+'">'+esc(id)+icon('down')+'</button><button class="iconBtn" title="Locate '+esc(id)+' on graph" aria-label="Locate '+esc(id)+' on graph" data-go="'+esc(id)+'">'+icon('graph')+'</button></div>';
}
function renderCompare(){
 const {a,b}=state, data=[entries[a],entries[b]];
 $('#compare').innerHTML='<div class="compareInner"><div class="compareTitle"><h1>Compare typeclasses</h1><button class="outline" id="goBack">'+icon('graph')+'Graph</button></div>'+
 '<div class="suggestions">'+contrasts.slice(1,6).map(([l,r])=>'<button data-pair="'+l+','+r+'" class="'+(a===l&&b===r?'on':'')+'">'+l+' <span>/</span> '+r+'</button>').join('')+'</div>'+
 '<div class="pickRow">'+pick(a,'a')+'<button class="iconBtn" id="swap" title="Swap sides" aria-label="Swap sides">'+icon('swap')+'</button>'+pick(b,'b')+'</div>'+
 '<div class="contrast">'+overview(a,b)+'</div><div class="cRow intro">'+data.map(d=>'<div class="col '+d.tone+'">'+crumb(d)+'<p class="lead">'+esc(d.description)+'</p></div>').join('')+'</div>'+
 sections.map(([k,name,ic,get])=>'<section class="cSection"><h2>'+icon(ic)+(k==='def'&&data.some(d=>d.pkg==='form')?'Definitions & forms':name)+'</h2><div class="cRow">'+data.map(d=>'<div class="col '+d.tone+'">'+get(d)+'</div>').join('')+'</div></section>').join('')+
 '<div class="cRow">'+data.map(d=>'<div class="reading">'+fmt(d.detail)+'<br>'+sourceLink(d)+'</div>').join('')+'</div></div>';
 $('#compare').scrollTop=0;
 $('#swap').onclick=()=>compare(b,a);$('#goBack').onclick=()=>update({mode:'graph'});
 for(let el of $$('[data-pair]'))el.onclick=()=>compare(...el.dataset.pair.split(','));
 for(let el of $$('[data-pick]'))el.onclick=()=>search(el.dataset.pick);
}
function openModal(css,body){
 modal.className=css;modal.innerHTML=body;modal.showModal();
}
function search(slot){
 let cursor=0,results=[];
 openModal('searchModal','<div class="modalTop">'+icon('search')+'<input id="q" placeholder="'+(slot?'Choose a class…':'Find a class, operator or instance…')+'" aria-label="Search classes" autocomplete="off" spellcheck="false"><button class="iconBtn" data-close aria-label="Close search">'+icon('close')+'</button></div><div class="results" role="listbox" aria-label="Results"></div><div class="modalFoot"><span>↑ ↓ Navigate</span><span>Enter to select</span><span>Esc to close</span></div>');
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
     if(key===q||op===q||op.split(' · ').includes(q))return 0;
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
   list.innerHTML=results.length?results.map((id,i)=>{
     let d=entries[id];return '<button role="option" aria-selected="'+(i===cursor)+'" id="opt'+i+'" class="result '+d.tone+'" data-i="'+i+'"><span>'+esc(id)+'<small>'+esc(d.pkg==='form'?'Monoidal forms':d.mod)+'</small></span><code>'+esc(d.op)+'</code></button>';
   }).join(''):'<p class="empty">No matches. Try a name like Apply or an operator like &lt;*&gt;.</p>';
 }
 function move(i){
   if(!results.length)return;
   $('#opt'+cursor).setAttribute('aria-selected','false');cursor=(i+results.length)%results.length;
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
 '<div class="modalBody"><p><b>Solid arrows</b> point from a declared superclass to the class that requires it. For example, Functor points to Applicative. Highlighted lines meet the selected entry.</p>'+
 '<p><b>Dashed arrows</b> show a structural link, such as adding a unit or changing presentation. They imply no GHC constraint. The Monoidal forms map groups equivalent operations by product, sum and composition.</p>'+
 '<h3>Two hierarchies</h3><p>Standard uses modern base with companion classes from comonad, profunctors and contravariant. Semigroupoids adds intermediate classes while retaining the original superclass declarations.</p>'+
 '<p>Use the layers menu for other families. Each map shows a subset. The Relationships section links across maps, and search and Compare cover every entry.</p>'+
 '<h3>Controls</h3><p>Drag to pan, scroll or pinch to zoom. Press <kbd>0</kbd> to fit, <kbd>/</kbd> to search or <kbd>Esc</kbd> to close a panel. The URL records your selection.</p>'+
 '<h3>Sources and notation</h3><p>Each module name opens its own Haddock documentation. Definitions show one minimal implementation path with alternatives below it. Presentations are derived interfaces. Laws include defining equations and coherence checks, with equality understood extensionally. Examples show expected results in GHCi.</p>'+
 '<div class="sources">'+Object.values(sourceRoots).map(v=>'<a target="_blank" rel="noopener noreferrer" href="https://hackage-content.haskell.org/package/'+v+'">'+v+icon('external')+'</a>').join('')+'<a target="_blank" rel="noopener noreferrer" href="'+paper+'">McBride &amp; Paterson · Section 7'+icon('external')+'</a></div></div>');
}
modal.onclick=e=>{if(e.target.closest('[data-close]'))modal.close();else if(e.target===modal){let r=modal.getBoundingClientRect();if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)modal.close()}};
function render(old){
 const g=state.mode==='graph';$('#explore').hidden=!g;$('#compare').hidden=g;
 $('#toGraph').setAttribute('aria-current',g);$('#toCompare').setAttribute('aria-current',!g);
 document.title=(g?state.selected:state.a+' vs '+state.b)+' · Typeclassopedia';
 if(g){
   const key=state.view+':'+state.fine;
   drawGraph(key!==graphKey||old?.mode==='compare');graphKey=key;
   if(old?.selected!==state.selected||old?.mode==='compare'||!ready)showDetails();
   setDrawer();
 }else renderCompare();
 ready=true;
}
$('#toGraph').onclick=()=>{if(state.mode!=='graph')update({mode:'graph'})};
$('#toCompare').onclick=()=>{if(state.mode!=='compare'){if(state.a===state.selected||state.b===state.selected)compare(state.a,state.b);else compare(state.selected,nearest(state.selected))}};
$('#key').onclick=$('#guide').onclick=guide;
$('#searchBtn').onclick=()=>search();
function theme(light){
 document.documentElement.classList.toggle('light',light);
 $('#theme').innerHTML=icon(light?'moon':'sun');
 $('#theme').title='Switch to '+(light?'dark':'light')+' mode';
 try{localStorage.setItem('light',String(light))}catch{}
}
$('#theme').onclick=()=>theme(!document.documentElement.classList.contains('light'));
try{theme(localStorage.getItem('light')==='true')}catch{}
document.addEventListener('keydown',e=>{
 if(modal.open)return;
 if(e.key==='/'||((e.metaKey||e.ctrlKey)&&e.key.toLowerCase()==='k')){e.preventDefault();search();return}
 if(e.key==='Escape'){
  if(!$('#families').hidden){toggleMenu(false);$('#family').focus()}else if(drawer)hideDrawer();return;
 }
 if(e.metaKey||e.ctrlKey||e.altKey||state.mode!=='graph')return;
 if(e.key==='0')fitGraph();
 if(e.key==='+'||e.key==='=')zoomAt(zoom+.2);
 if(e.key==='-')zoomAt(zoom-.2);
 if(e.key==='?')guide();
});
window.addEventListener('hashchange',()=>{const old=state;state=readState();if(modal.open)modal.close();drawer=small.matches&&state.mode==='graph'&&location.hash.includes('selected');render(old);if(state.mode==='graph')revealNode(state.selected)});
state=readState();drawer=small.matches&&location.hash.includes('selected');render();
