// One review key per rendered finding. Rebuild only for an intentional
// editorial change and review the named rows of the diff before committing.
import {pathToFileURL} from 'node:url'
import {inventory,journey} from '../dist/findings.js'
import {card,milestone} from '../dist/elevator.js'

export const text=html=>html.replace(/<[^>]+>/g,' ').replace(/\s+/g,' ').trim()
  .replaceAll('&lt;','<').replaceAll('&gt;','>').replaceAll('&quot;','"').replaceAll('&#39;',"'").replaceAll('&amp;','&')
export const reading=(r,byId)=>r.pages.map(p=>text(card(r,p,byId))).join('\n')
export const stop=(m,i,byId)=>({
  requires:m.requires,unlocks:m.unlocks,...(m.revision?{revision:m.revision}:{}),
  entities:m.entities.map(k=>typeof k==='string'?k:k.path+':'+k.line+' '+k.name),
  text:text(milestone(m,i,byId))
})

if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
  const rows=inventory(),byId=new Map(rows.map(r=>[r.id,r]))
  console.log('// node test/review.mjs > test/reviewed.mjs')
  for(const [name,subset] of [['novel',true],['upstream',false]]){
    const pairs=rows.filter(r=>r.novel===subset).map(r=>[r.id,reading(r,byId)])
    console.log('export const '+name+' = '+JSON.stringify(Object.fromEntries(pairs),null,2))
  }
  console.log('export const road = '+JSON.stringify(Object.fromEntries(
    journey.milestones.map((m,i)=>[m.id,stop(m,i,byId)])),null,2))
}
