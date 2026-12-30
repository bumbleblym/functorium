// One review key per rendered finding. Rebuild only for an intentional
// editorial change and review the named rows of the diff before committing.
import {pathToFileURL} from 'node:url'
import {world} from '../dist/stations.js'
import issued from '../dist/planets.json' with {type:'json'}
import {inventory,journey} from '../dist/findings.js'
import {card,milestone} from '../dist/elevator.js'

export const text=html=>html.replace(/<[^>]+>/g,' ').replace(/\s+/g,' ').trim()
  .replaceAll('&lt;','<').replaceAll('&gt;','>').replaceAll('&quot;','"').replaceAll('&#39;',"'").replaceAll('&amp;','&')
// One editorial review per claim. Check every rendering against it,
// independent of the page's navigation, floor number and label wording.
export const reading=(r,byId)=>{
  const bodies=r.pages.map(p=>{
    const html=card(r,p,byId)
    const article=html.match(/<h2>.*?(?=<a class="findingPlace")/s)
    if(!article)throw Error('Missing reading '+r.id+' on '+p)
    return text(article[0])
  })
  if(new Set(bodies).size!==1)throw Error('Inconsistent reading '+r.id)
  return bodies[0]
}
export const stop=(m,i,byId)=>({
  requires:m.requires,unlocks:m.unlocks,...(m.revision?{revision:m.revision}:{}),
  entities:m.entities.map(k=>typeof k==='string'?k:k.path+':'+k.line+' '+k.name),
  text:text(milestone(m,i,byId))
})

// Read the four visible features independently of colour, scale, order
// of drawing or subpixel variation. All surface details count only once.
export function features(svg){
  const texture=svg.match(/class="surface"[^>]*>(.*?)<\/g>/)[1]
  return [
    svg.match(/class="crust"[^>]*><(\w+)/)[1],
    [...svg.matchAll(/rotate\((-?\d+)\)/g)].map(m=>Math.sign(+m[1])).sort().join(),
    (svg.split('class="moons"')[1].match(/<circle/g)??[]).length,
    [(texture.match(/<circle/g)??[]).length,(texture.match(/Q/g)??[]).length,
      texture.includes('fill="currentColor"'),texture.includes('stroke-width="5"')].join()
  ]
}
export function designs(slots){
  return Object.fromEntries(Object.entries(slots).map(([id,slot])=>
    [id,[slot,...features(world(id,slots))].join('|')]))
}

if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
  const rows=inventory(),byId=new Map(rows.map(r=>[r.id,r]))
  console.log('// node test/review.mjs > test/reviewed.mjs')
  for(const [name,subset] of [['novel',true],['upstream',false]]){
    const pairs=rows.filter(r=>r.novel===subset).map(r=>[r.id,reading(r,byId)])
    console.log('export const '+name+' = '+JSON.stringify(Object.fromEntries(pairs),null,2))
  }
  console.log('export const publishedDesigns = '+JSON.stringify(designs(issued),null,2))
  console.log('export const road = '+JSON.stringify(Object.fromEntries(
    journey.milestones.map((m,i)=>[m.id,stop(m,i,byId)])),null,2))
}
