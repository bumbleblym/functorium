import {atlas} from './data.js'
import {bases} from './hierarchy.js'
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
const compose = new Set(Object.values(members).filter(m=>m.composition).map(m=>m.operation))
const groups = new Map([['Composition',Object.keys(members).filter(k=>compose.has(members[k].operation))]])
for(const [id,f] of Object.entries(families)) {
  const bag=bags.find(b=>b.members.includes(f.prototype)&&!b.adapters[f.prototype])
  groups.set(bases[id],bag.members)
}
for(const bag of bags) {
  if([...groups.values()].includes(bag.members)) continue
  const first=bag.members.find(k=>members[k].basis==='declared') ?? bag.members[0]
  groups.set(first+' · '+bag.signature,bag.members)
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
    const family=new Set(ids.map(k=>members[k].class).filter(k=>pageSlots.has(k)))
    if(!family.size)continue
    for(const k of family)for(const e of hierarchy)if(e.from===k)family.add(e.to)
    const support=new Set()
    for(const id of family)for(const p of prerequisites(id,hierarchy).slots)
      if(!family.has(p)) support.add(p)
    result.set(name,{family,support,slots:[...family,...support]})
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
