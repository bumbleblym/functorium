import {atlas} from './data.js'
import {unionOf,prerequisites} from './model.js'

export function compactLayout(page, width, height) {
  return width < 700 && height > width * .9
}

export const nodeH = 34
export const nodeW = slot => Math.ceil(slot.length * 9.75) + 20

// Class membership follows the operation, including restatements in
// the same component. Close downward for inheritors, then upward for
// prerequisites. Closing over both directions at once floods a component.
const {members,bags,slots:families}=atlas.parallel
const groups=new Map()
const put=(name,k)=>{
  if(!groups.has(name))groups.set(name,new Set())
  groups.get(name).add(k)
}
const composed=new Set(Object.values(members).filter(m=>m.composition).map(m=>m.operation))
for(const [id,f] of Object.entries(families)) {
  for(const k of f.fillers)put(f.role,k)
  for(const [k,m] of Object.entries(members))if(m.class===id)put(f.role,k)
}
for(const [k,m] of Object.entries(members)) {
  if(composed.has(m.operation))put('Composition',k)
  for(const s of atlas.slices)if(s.id!=='composition'&&s.rows?.some(r=>r.operation===m.operation))put(s.name,k)
  if(![...groups.values()].some(g=>g.has(k)))put(m.operation.startsWith('cube/')?'Other cube operations':'Other signatures',k)
}
const cache=new Map()
export function branchesFor(page,layer) {
  const graph=unionOf(page), proposed=layer==='proposed'
  const active=proposed?graph.next:graph.old
  if(cache.has(active))return cache.get(active)
  const hierarchy=[...active].filter(e=>e.kind!=='conceptual' && e.kind!=='optics')
  const pageSlots=new Set(proposed?graph.slots:page.slots)
  const result=new Map()
  for (const [name,ids] of groups) {
    const local=new Set([...ids].filter(k=>pageSlots.has(members[k].class)))
    const family=new Set([...local].map(k=>members[k].class))
    if(!family.size)continue
    for(const k of family)for(const e of hierarchy)if(e.from===k)family.add(e.to)
    const support=new Set()
    for(const id of family)for(const p of prerequisites(id,hierarchy).slots)
      if(!family.has(p)) support.add(p)
    const signatures=bags.flatMap(b=>{
      const methods=b.members.filter(k=>local.has(k))
      return [...Map.groupBy(methods,k=>b.display[k])].map(([signature,group])=>({signature,methods:group}))
    })
    result.set(name,{family,support,signatures,slots:[...family,...support]})
  }
  cache.set(active,result)
  return result
}

// Framing changes only the camera. Leave enough room around the outer
// names for the arrowheads and centre the actual bounds, including labels.
export function branchFrame(graph, slots, span, height, padding = 60) {
  const names = slots.map(slot => {
    const [x, y] = graph.coords[slot]
    return { x, y, r: nodeW(slot) / 2 }
  })
  const l = Math.min(...names.map(p => p.x - p.r))
  const r = Math.max(...names.map(p => p.x + p.r))
  const t = Math.min(...names.map(p => p.y)) - nodeH / 2
  const b = Math.max(...names.map(p => p.y)) + nodeH / 2
  const scale = Math.min(1.18, span / (r - l + 40), height / (b - t + padding))
  return { x: (l + r) / 2, y: (t + b) / 2, scale }
}

export function nearbyFrame(graph, selected, span, height) {
  const [x, y] = graph.coords[selected]
  // Crop the same neighbourhood in both layers. Avoid zooming into a
  // single incident edge when the parent spans a very broad rank.
  const scale = Math.min(1.1, span / 390, height / (nodeH + 86))
  return {x, y, scale}
}
