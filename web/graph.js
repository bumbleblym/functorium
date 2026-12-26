import { nodeW, nodeH } from './branches.js'
import { unionOf } from './model.js'
import { retired } from './hierarchy.js'
export { nodeW, nodeH }

export function compactLayout(page, width, height) {
  return width < 700 && height > width * .9
}

// Arrange an ordered row near its neighbours. Subtracting the cumulative
// label widths turns non-overlap into monotonicity. Pool adjacent blocks
// whose centres would cross, then restore the widths.
function pack(row, desired, gap) {
  const blocks = []
  let offset = 0
  for (const v of row) {
    v.offset = offset + v.w/2
    offset += v.w + gap
    const b = {count:1, mass:1+16*v.affinity, mean:desired(v)-v.offset}
    while (blocks.length && blocks.at(-1).mean > b.mean) {
      const a = blocks.pop()
      b.mean = (a.mean*a.mass+b.mean*b.mass)/(a.mass+b.mass)
      b.mass += a.mass
      b.count += a.count
    }
    blocks.push(b)
  }
  let i = 0
  for (const b of blocks) for (let j=0; j<b.count; j++) {
    const v = row[i++]
    v.x = v.offset + b.mean
  }
}

// Longest prerequisite chain gives the least possible rank of every
// node. Intermediate vertices let non-adjacent ranks vote in the same
// ordering sweeps as immediate neighbours. They never become labels.
export function rankedLayout(slots, edges, compact, focus) {
  const compare = (a,b) => a.id < b.id ? -1 : a.id > b.id ? 1 : 0
  const make = (id,w) => ({id,w,parents:[],children:[],x:0})
  const nodes = new Map([...slots].sort().map(id => [id,make(id,nodeW(id))]))
  const arcs = new Map()
  for (const {from,to} of edges) arcs.set(from+'/'+to,[nodes.get(from),nodes.get(to)])
  for (const [a,b] of arcs.values()) b.parents.push(a)
  function rank(v) {
    if (v.busy) throw Error('Hierarchy cycle through '+v.id)
    if (v.rank !== undefined) return v.rank
    v.busy = true
    v.rank = 1 + Math.max(-1,...v.parents.map(rank))
    v.busy = false
    return v.rank
  }
  const rows = Array.from({length:1+Math.max(...[...nodes.values()].map(rank))},()=>[])
  for (const v of nodes.values()) {
    rows[v.rank].push(v)
    v.parents = []
  }
  function join(a,b) { a.children.push(b); b.parents.push(a) }
  for (const key of [...arcs.keys()].sort()) {
    const [a,b] = arcs.get(key)
    let prev = a
    for (let i=a.rank+1; i<b.rank; i++) {
      const stub = make(key,2)
      rows[i].push(stub)
      join(prev,stub)
      prev = stub
    }
    join(prev,b)
  }

  const gap = compact ? 20 : 32

  // A high-degree parent has little information about sibling order.
  // Weight each neighbour by the share of its edges reaching this row.
  const neighbours = v => [...v.parents,...v.children]
  for (const row of rows) for (const v of row) {
    v.links = neighbours(v)
    v.weight = 1 / Math.max(1,v.links.length)
  }
  // Keep the page entry and its close relatives in the middle. A hop
  // through a large fan contributes less than a hop through a diamond.
  const start = nodes.get(focus)
  const all = rows.flat()
  for (const v of all) v.affinity = Number(v === start)
  for (let i=0; i<3; i++) {
    for (const v of all) v.next = Math.max(v.affinity,...v.links.map(n=>n.affinity*n.weight))
    for (const v of all) v.affinity = v.next
  }
  const near = v => start && v.affinity >= start.weight/Math.sqrt(nodes.size)
  for (const row of rows) pack(row,()=>0,gap)
  for (let i=0; i<24; i++) {
    for (const row of i%2 ? rows.toReversed() : rows) {
      for (const v of row) {
        let centre = 0, weight = 0
        for (const n of v.links) {
          centre += n.weight*n.x
          weight += n.weight
        }
        v.target = weight ? centre/(weight + 16*v.affinity) : v.x
      }
      if (i<12) {
        row.sort((a,b) => a.target-b.target || a.x-b.x || compare(a,b))
        const middle = row.filter(near)
        if (middle.length) {
          const sides = row.filter(v=>!near(v))
          sides.splice(sides.filter(v=>v.target<0).length,0,...middle)
          row.splice(0,row.length,...sides)
        }
      }
      pack(row,v=>v.target,gap)
    }
  }
  const vertices = [...nodes.values()]
  const left = Math.floor(Math.min(...vertices.map(v=>v.x-v.w/2)))-36
  const right = Math.ceil(Math.max(...vertices.map(v=>v.x+v.w/2)))+36
  const step = compact ? 94 : 118
  const coords = Object.fromEntries(vertices.map(v=>[v.id,[Math.round(v.x)-left,v.rank*step+48]]))
  return {coords,w:right-left,h:(rows.length-1)*step+96,compact}
}

// Compute geometry once per page and density. A retired label reserves
// its old parentage without changing the rank of any surviving child.
const cache = new WeakMap()
export function unionLayout(page, compact) {
  if (!cache.has(page)) cache.set(page,new Map())
  const layouts = cache.get(page)
  if (!layouts.has(compact)) {
    const u = unionOf(page)
    const order = [...u.next,...[...u.old].filter(e=>retired.has(e.to))]
    const graph = {id:page.id,...rankedLayout(u.slots,order,compact,page.start)}
    preparePaths(graph,[...new Map(u.edges.map(e=>[e.from+'/'+e.to,e])).values()])
    layouts.set(compact,graph)
  }
  return layouts.get(compact)
}

export function layoutFor(page,compact) {
  const graph = unionLayout(page,compact)
  return {...graph,coords:Object.fromEntries(page.slots.map(id=>[id,graph.coords[id]]))}
}

// Trim a ray to the actual label outline, including room for the tip.
function boundary([x, y], [u, v], width, gap) {
  const dx = u - x, dy = v - y
  const k = Math.min(width / Math.abs(dx), nodeH / Math.abs(dy)) / 2 + gap / Math.hypot(dx, dy)
  return [x + dx * k, y + dy * k]
}

export function route(graph, { from, to }) {
  if (graph.pathsByPair) return graph.pathsByPair.get(from+'/'+to)
  const a = graph.coords[from], b = graph.coords[to]
  const start = boundary(a,b,nodeW(from),1), end = boundary(b,a,nodeW(to),3)
  return [start,start,end,end]
}

export function pathFor(graph, edge) {
  const [start, ...points] = route(graph, edge)
  return 'M' + start + ' C' + points.join(' ')
}

// Route a changed arrow around the union of label rectangles. A direct
// segment wins when clear. Otherwise use visible corners and Euclidean
// distance to the target. Each page reserves distinct arrowhead positions.
function preparePaths(graph, edges) {
  const boxes = Object.entries(graph.coords).map(([id,[x,y]]) => ({
    id,x,y,w:nodeW(id)/2+6,h:nodeH/2+6,
  }))
  const corners = boxes.flatMap(({x,y,w,h}) =>
    [-1,1].flatMap(i=>[-1,1].map(j=>[x+i*(w+2),y+j*(h+2)])))
  const tips = []
  const distance = (a,b) => Math.hypot(b[0]-a[0],b[1]-a[1])
  const free = end => tips.every(t=>distance(t,end)>=14)
  const paths = new Map()
  for (const edge of edges) {
    const {from,to} = edge, a = graph.coords[from], b = graph.coords[to]
    const obstacles = boxes.filter(o=>o.id!==from && o.id!==to)
    const inside = ([x,y]) => obstacles.some(o=>Math.abs(x-o.x)<o.w && Math.abs(y-o.y)<o.h)
    const intersects = ([x,y],[u,v]) => {
      const dx=u-x,dy=v-y,mx=(x+u)/2,my=(y+v)/2
      for(const o of obstacles) {
        if(Math.abs(mx-o.x)>o.w+Math.abs(dx)/2 || Math.abs(my-o.y)>o.h+Math.abs(dy)/2) continue
        if(Math.abs((x-o.x)*dy-(y-o.y)*dx) <= o.w*Math.abs(dy)+o.h*Math.abs(dx))return true
      }
      return false
    }
    function viaCorners() {
      const points = [a,...corners.filter(p=>!inside(p))]
      const costs = new Map([[a,0]]), prev = new Map(), open = new Set([a])
      const ports = []
      for(const sign of [-1,1]) {
        for(let i=0;i<nodeW(to)/2-5;i+=16)
          for(const j of i?[i,-i]:[0]) ports.push([b[0]+j,b[1]+sign*20])
        ports.push([b[0]+sign*(nodeW(to)/2+3),b[1]])
      }
      while(open.size) {
        let p, best = Infinity
        for(const q of open) {
          const cost = costs.get(q)+distance(q,b)
          if(cost<best) { p=q; best=cost }
        }
        open.delete(p)
        const end = boundary(b,p,nodeW(to),3)
        const tip = [end,...ports.filter(q => (q[0]===b[0] || Math.abs(q[1]-b[1])===20)
          ? (q[1]-b[1])*(p[1]-q[1])>0 : (q[0]-b[0])*(p[0]-q[0])>0)
          .sort((u,v)=>distance(u,end)-distance(v,end))].find(q=>free(q)&&!intersects(p,q))
        if (tip) {
          const path=[tip]
          for(let q=p;q!==a;q=prev.get(q)) path.unshift(q)
          path.unshift(boundary(a,path[0],nodeW(from),1))
          return path.flatMap((q,i)=>i ? [path[i-1],q,q] : [q])
        }
        for(const q of points) {
          const cost = costs.get(p)+distance(p,q)+12
          if(cost >= (costs.get(q) ?? Infinity) || intersects(p,q)) continue
          prev.set(q,p); costs.set(q,cost); open.add(q)
        }
      }
      throw Error('Cannot route '+from+' to '+to)
    }
    const basic = route(graph,edge)
    const path = !free(basic.at(-1)) || intersects(a,b) ? viaCorners() : basic
    tips.push(path.at(-1))
    paths.set(from+'/'+to,path)
  }
  graph.pathsByPair = paths
}
