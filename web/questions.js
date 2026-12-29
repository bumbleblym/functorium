import { prose } from './markup.js'
import findings from './frontier.json' with { type: 'json' }

// The note's basis selects it. Show its question verbatim, including the question mark.
export const openQuestions=notes=>notes.filter(n=>n.basis==='Question').map(n=>n.headline)

// Shuffle indices so a new visit can reuse every pre-rendered mask.
export function orderOf(count,random=Math.random){
  const order=Array.from({length:count},(_,i)=>i)
  for(let i=count-1;i>0;i--){
    const j=Math.floor(random()*(i+1))
    const pick=order[j]
    order[j]=order[i]
    order[i]=pick
  }
  return order
}

function constellation(count){
  const points=Array.from({length:count},(_,i)=>[10+18*i,i%2?9:15])
  return `<svg class="questionPath" aria-hidden="true" viewBox="0 0 ${18*count+20} 24">
    <polyline points="${points.join(' ')}"/>
    ${points.map(([x,y])=>`<g transform="translate(${x} ${y})"><circle r="2.5"/><path d="M0 -8 Q1 -1 7 0 Q1 1 0 8 Q-1 1 -7 0 Q-1 -1 0 -8"/></g>`).join('')}
    ${count<2?'':`<defs><radialGradient id="questionGlow">
      <stop offset=".14" stop-color="white"/>
      <stop offset=".28" stop-color="var(--accent)"/>
      <stop offset=".42" stop-color="var(--accent)" stop-opacity=".65"/>
      <stop offset="1" stop-color="var(--accent)" stop-opacity="0"/>
    </radialGradient></defs>
    <circle class="questionLight" r="8.5" fill="url(#questionGlow)"
      style="offset-path:path('M${points.join(' L')}');--sweep:${(count-1)*680}ms"/>`}
    <path transform="translate(${18*count+7} 12)" d="M-2 -4 L2 0 -2 4" stroke-width="1.5"/>
  </svg>`
}

export function lines(words,width,measure){
  const rows=[]
  for(const word of words){
    const last=rows.at(-1)
    if(last && measure(last+' '+word)<=width)rows[rows.length-1]+=' '+word
    else rows.push(word)
  }
  return rows
}

// Rasterise a balanced, centred inscription once per layout. Each lit
// sample gives a star its destination. The mask itself is never displayed.
function inscription(text,w,h){
  const mask=document.createElement('canvas')
  const pen=mask.getContext('2d',{willReadFrequently:true})
  const words=text.split(' '),width=w*.89,height=h*.68
  const measure=s=>pen.measureText(s).width
  let size=Math.max(2,Math.min(78,Math.round(w*.104),Math.round(h*.23))),rows
  for(;size>1;size--){
    pen.font='700 '+size+'px system-ui, sans-serif'
    rows=lines(words,width,measure)
    if(rows.length*size*1.2<=height && rows.every(r=>measure(r)<=width))break
  }
  for(let limit=width*.97;limit>width*.5;limit*=.97){
    const narrow=lines(words,limit,measure)
    if(narrow.length>rows.length)break
    rows=narrow
  }
  const pitch=Math.max(1.4,size/18)
  mask.width=Math.ceil(w/pitch)
  mask.height=Math.ceil(h/pitch)
  pen.font='700 '+size/pitch+'px system-ui, sans-serif'
  pen.textAlign='center'
  pen.textBaseline='middle'
  rows.forEach((text,i)=>pen.fillText(text,mask.width/2,mask.height*.46+(i-(rows.length-1)/2)*size*1.2/pitch))
  const pixels=pen.getImageData(0,0,mask.width,mask.height).data,points=[]
  for(let i=0;i<pixels.length/4;i++)if(pixels[i*4+3]>90)
    points.push([(i%mask.width+.5)*pitch,(Math.floor(i/mask.width)+.5)*pitch])
  return {points,pitch}
}

const smooth=t=>t*t*(3-2*t)
export function questions(panel){
  const titles=openQuestions(findings.notes)
  if(!titles.length)return ()=>{}
  const button=document.createElement('button')
  button.className='starQuestion'
  button.inert=true
  button.style.visibility='hidden'
  button.innerHTML='<canvas aria-hidden="true"></canvas><span class="questionTitle" aria-live="polite"></span>'+constellation(titles.length)
  const markers=button.querySelectorAll('.questionPath g')
  const title=button.querySelector('.questionTitle')
  const canvas=button.querySelector('canvas')
  const ctx=canvas.getContext('2d')
  const reduced=matchMedia('(prefers-reduced-motion: reduce)')
  let w,h,index,order,letters,stars,amount=0,frame
  panel.append(button)

  function show(i){
    index=i
    title.textContent=titles[order[i]]
    markers.forEach((marker,j)=>marker.classList.toggle('current',i===j))
    button.setAttribute('aria-label',`${title.textContent} ${prose.count(titles.length,'question','',i+1)}. Show next question`)
  }

  function layout(){
    w=canvas.clientWidth
    h=canvas.clientHeight
    if(!w || !h)return
    const scale=Math.min(devicePixelRatio,2)
    canvas.width=Math.round(w*scale)
    canvas.height=Math.round(h*scale)
    ctx.scale(scale,scale)
    ctx.fillStyle='white'
    letters=titles.map(text=>inscription(text,w,h))
    // The same stars return to the same sky between inscriptions.
    let seed=17
    const random=()=>((seed=Math.imul(1664525,seed)+1013904223>>>0)/4294967296)
    const count=Math.max(...letters.map(row=>row.points.length))
    stars=Array.from({length:count},()=>({
      x:w*random(),y:h*random(),r:.32+.17*random(),delay:.22*random()
    }))
  }

  function draw(t){
    if(!w || !h)return
    const {points,pitch}=letters[order[index]]
    ctx.clearRect(0,0,w,h)
    for(let i=0;i<stars.length;i++){
      const star=stars[i],target=points[i]
      const a=target?smooth(Math.max(0,Math.min(1,(t-star.delay)/.78))):0
      const x=target?star.x+(target[0]-star.x)*a:star.x
      const y=target?star.y+(target[1]-star.y)*a:star.y
      const r=star.r*(1.6+(pitch-1.6)*a)
      ctx.globalAlpha=.29+.71*a
      ctx.beginPath()
      ctx.arc(x,y,r,0,Math.PI*2)
      ctx.fill()
      if(i%43===0){
        ctx.fillRect(x-r*2,y-r*.3,4*r,.6*r)
        ctx.fillRect(x-r*.3,y-r*2,.6*r,4*r)
      }
    }
  }

  button.onclick=()=>{
    if(frame)return
    const start=performance.now(),next=(index+1)%titles.length
    function scatter(now){
      frame=null
      if(!button.isConnected)return
      const t=reduced.matches?1:Math.max(0,Math.min(1,(now-start)/1050))
      if(t>=.5 && index!==next)show(next)
      draw(amount*Math.abs(2*t-1))
      if(t<1)frame=requestAnimationFrame(scatter)
    }
    scatter(start)
  }

  // Prepare the letter masks at layout time, outside the camera motion.
  new ResizeObserver(()=>{
    if(!button.isConnected)return
    layout()
    if(amount)draw(reduced.matches?1:amount)
  }).observe(canvas)

  return finish=>{
    if(!finish && !amount)return
    if(!finish){
      amount=0
      button.inert=true
      button.style.visibility='hidden'
      cancelAnimationFrame(frame)
      frame=null
      return
    }
    if(finish===amount)return
    if(!amount){
      order=orderOf(titles.length)
      show(0)
      button.style.visibility='visible'
    }
    amount=finish
    button.inert=finish<.99
    button.style.opacity=Math.min(1,finish*3)
    if(!frame)draw(reduced.matches?1:finish)
  }
}
