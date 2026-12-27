import { entries } from './data.js'
import { candidates, proposed } from './hierarchy.js'
import { pageById } from './model.js'

export function compactLayout(page, width, height) {
  return width < 700 && height > width * .9
}

export const nodeH = 34
export const nodeW = slot => Math.ceil(slot.length * 9.75) + 20

// The menu follows the page inventory. Package names also identify the
// filter a reader can use to turn a branch back on.
const title = name => name.split('-').map(w => w[0].toUpperCase()+w.slice(1)).join(' ')
export const branches = Object.groupBy(pageById('functor').slots, id => title(entries[id].pkg))

// Proposed nodes have no package. Use connected families in their induced
// graph, including the optic conversions, named by their starting points.
export const extraBranches = Object.create(null)
const remaining = new Set([...candidates.keys()].sort())
for (const root of remaining) {
  const group = new Set([root])
  for (const id of group) {
    remaining.delete(id)
    for (const e of proposed) {
      const other = e.from === id ? e.to : e.to === id ? e.from : null
      if (remaining.has(other)) group.add(other)
    }
  }
  const roots = [...group].filter(id => !proposed.some(e => e.to===id && group.has(e.from)))
  extraBranches[roots.join(' + ')] = [...group]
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
