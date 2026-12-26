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
    const b = {count:1, pinned:v.pinned, mass:1+16*v.affinity, mean:desired(v)-v.offset}
    while (blocks.length && blocks.at(-1).mean > b.mean) {
      const a = blocks.pop()
      if (a.pinned) b.mean=a.mean
      else if (!b.pinned) b.mean = (a.mean*a.mass+b.mean*b.mass)/(a.mass+b.mass)
      b.pinned ||= a.pinned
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

// A diamond is a fork and a join with the same two intermediate
// vertices. A single edge can participate in several diamonds.
function diamonds(vertices) {
  const result = []
  for (const tip of vertices) for (const a of tip.parents) for (const b of tip.parents) {
    if (a.id >= b.id || a.rank !== b.rank) continue
    for (const top of a.parents) if (b.parents.includes(top))
      result.push({top,a,b,tip})
  }
  return result
}

// Find an outer diamond. Its arms meet again at a terminal vertex
// through other branches as well as through the short two-edge path.
// Stretch that short path around the intervening ranks.
function enclosure(forks,depth) {
  let widest
  for (const d of forks) {
    const {top,a,b,tip} = d
    if (top.parents.length || tip.parents.length!==2 || tip.children.length!==1) continue
    const [end] = tip.children
    if (end.children.length) continue
    const inside = new Set(end.parents.filter(p=>p!==tip))
    for (const p of inside) for (const v of p.parents) inside.add(v)
    if (!inside.has(a) || !inside.has(b)) continue
    const joined = (p,q) => p.children.some(n=>q.children.includes(n))
    const peers = top.children.filter(v=>v!==a && v!==b && v.rank===a.rank && joined(v,a) && joined(v,b))
    if (!widest || peers.length>widest.peers.length) widest={...d,end,peers}
  }
  if (widest) {
    widest.tip.rank=depth
    widest.end.rank=depth+1
  }
  return widest
}

// Reflect the arms of the outer diamond. Shared siblings stay between
// them. Follow reflection through uniquely matching parent sets, so
// the two halves can have different numbers of unrelated descendants.
function mirrorRows({top,a,b,tip,end,peers}, rows, compact) {
  const gap=compact ? 13 : 26
  const mirror = new Map([[top,top],[tip,tip],[end,end]])
  // Reverse the inner forks too. Their two diagonals then cross at the
  // midpoint, and the next rank has reflected edges as well as labels.
  const inner = [a,...peers,b]
  inner.forEach((p,i)=>{
    mirror.set(p,inner.at(-1-i))
    p.x=i-(inner.length-1)/2
  })
  for (const row of rows) {
    const key = ps => JSON.stringify(ps.map(p=>p.id).sort())
    const families = Map.groupBy(row,v=>key(v.parents))
    for (const siblings of families.values()) {
      const [v] = siblings
      if (siblings.length!==1 || mirror.has(v) || !v.parents.length || !v.parents.every(p=>mirror.has(p))) continue
      const reflected = families.get(key(v.parents.map(p=>mirror.get(p))))
      if (reflected?.length!==1) continue
      mirror.set(v,reflected[0])
      v.x=v.parents.reduce((x,p)=>x+p.x,0)/v.parents.length
    }
    const middle = row.filter(v=>mirror.get(v)===v)
    const pairs = row.filter(v=>mirror.has(v) && v.id<mirror.get(v).id)
      .map(v=>[v,mirror.get(v)].sort((p,q)=>p.x-q.x))
    pairs.sort(([p],[q])=>q.x-p.x)
    const pitch=vs=>Math.max(0,...vs.map(v=>v.w))+gap
    middle.forEach((v,i)=>v.x=(i-(middle.length-1)/2)*pitch(middle))
    let edge=middle.length*pitch(middle)/2
    // Wrap a pair into the gaps between the next pair and the centre.
    // Both labels stay in the same rank and on the same baseline.
    const stagger=compact && pairs.length*2+middle.length>4
    for (const [i,pair] of pairs.entries()) {
      const [l,r]=pair
      if (stagger && i===pairs.length-2) {
        r.x=Math.max(pitch(pair)/2,edge+pitch(pair)/4,(r.x-l.x)/2)
        for (const v of pair) v.lower=true
      } else {
        r.x=Math.max(edge+pitch(pair)/2,(r.x-l.x)/2)
        edge=r.x+pitch(pair)/2
      }
      l.x=-r.x
    }
  }
  for (const v of mirror.keys()) v.fixed=true
  return [...mirror.keys()]
}

// Keep connected side branches together. Place a group beside its
// neighbours in the centre, breaking ties by the number already placed.
function assignSides(rows) {
  const pending = new Set(rows.flat().filter(v=>!v.fixed))
  let balance=0
  for (const seed of pending) {
    const group=new Set([seed])
    let sum=0
    for (const v of group) {
      pending.delete(v)
      for (const n of [...v.parents,...v.children]) {
        if (n.fixed) sum+=n.x
        else group.add(n)
      }
    }
    const sign=Math.sign(sum) || (balance<0 ? 1 : -1)
    for (const v of group) v.side=sign
    balance+=sign*group.size
  }
}

// Pack satellites against the two outer boundaries of the mirrored family.
function place(row,gap,edge) {
  if (!edge) return pack(row,v=>v.target,gap)
  for (const sign of [-1,1]) {
    const side = row.filter(v=>v.side===sign)
    if (sign<0) side.reverse()
    pack(side,v=>v.target*sign,gap)
    let bound=edge
    for (const v of side) {
      v.x=Math.max(v.x,bound+gap+v.w/2)
      bound=v.x+v.w/2
      v.x*=sign
    }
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
  const vertices = [...nodes.values()]
  const keys = [...arcs.keys()].sort()
  for (const key of keys) {
    const [a,b] = arcs.get(key)
    b.parents.push(a)
    a.children.push(b)
  }
  function rank(v) {
    if (v.busy) throw Error('Hierarchy cycle through '+v.id)
    if (v.rank !== undefined) return v.rank
    v.busy = true
    v.rank = 1 + Math.max(-1,...v.parents.map(rank))
    v.busy = false
    return v.rank
  }
  const depth = Math.max(...vertices.map(rank))
  const forks = diamonds(vertices)
  const frame = enclosure(forks,depth)
  const rows = Array.from({length:1+(frame ? frame.end.rank : depth)},()=>[])
  const gap = compact ? 20 : 32
  for (const v of vertices) rows[v.rank].push(v)
  const centre = frame && mirrorRows(frame,rows,compact)
  const radius = frame && Math.ceil(Math.max(...centre.map(v=>Math.abs(v.x)+v.w/2)))
  if (frame) assignSides(rows)
  for (const {top,a,b,tip} of forks) {
    for (const v of [top,tip]) (v.axes ??= []).push([a,b])
  }
  for (const v of vertices) {
    v.parents = []
    v.children = []
  }
  function join(a,b) { a.children.push(b); b.parents.push(a) }
  for (const key of keys) {
    const [a,b] = arcs.get(key)
    let prev = a
    for (let i=a.rank+1; i<b.rank; i++) {
      const stub = make(key,2)
      if (frame) stub.side=a.side || b.side || Math.sign(a.x) || 1
      rows[i].push(stub)
      join(prev,stub)
      prev = stub
    }
    join(prev,b)
  }

  // A high-degree parent has little information about sibling order.
  // Weight each neighbour by the share of its edges reaching this row.
  const neighbours = v => [...v.parents,...v.children]
  for (const row of rows) for (const v of row) {
    v.links = neighbours(v)
    v.weight = 1 / Math.max(1,v.links.length)
  }
  // Keep the page entry and its close relatives in the middle. A hop
  // through a large fan contributes less than a hop through a diamond.
  const start = !frame && nodes.get(focus)
  const all = rows.flat()
  for (const v of all) v.affinity = Number(v === start)
  for (let i=0; i<3; i++) {
    for (const v of all) v.next = Math.max(v.affinity,...v.links.map(n=>n.affinity*n.weight))
    for (const v of all) v.affinity = v.next
  }
  const near = v => start && v.affinity >= start.weight/Math.sqrt(nodes.size)
  for (const row of rows) {
    for (const v of row) v.target=0
    place(row,gap,radius)
  }
  for (let i=0; i<24; i++) {
    for (const row of i%2 ? rows.toReversed() : rows) {
      for (const v of row) {
        let centre = 0, weight = 0
        for (const n of v.links) {
          centre += n.weight*n.x
          weight += n.weight
        }
        v.target = weight ? centre/(weight + 16*v.affinity) : v.x
        // Prefer the axis of the local diamond once siblings are ordered.
        // Shared forks vote for the mean of the competing midpoints.
        if (i>=12 && v.axes) {
          v.target = v.axes.reduce((sum,[a,b])=>sum+a.x+b.x,0)/(2*v.axes.length)
        }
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
      place(row,gap,radius)
    }
  }
  // A fork and join that belong to no other diamond can share an
  // axis. Give that midpoint priority over the surrounding whitespace.
  for (const {top,a,b,tip} of forks) {
    if (top.axes.length!==1 || tip.axes.length!==1 || top.fixed || tip.fixed) continue
    for (const v of [top,tip]) {
      const row=rows[v.rank]
      for (const n of row) n.target=n.x
      v.target=Math.round((Math.round(a.x)+Math.round(b.x))/2)
      v.pinned=true
      place(row,gap,radius)
      v.pinned=false
    }
  }
  const left = Math.floor(Math.min(...vertices.map(v=>v.x-v.w/2)))-36
  const right = Math.ceil(Math.max(...vertices.map(v=>v.x+v.w/2)))+36
  const step = frame ? compact ? 82 : 90 : compact ? 94 : 118
  let y=48
  for (const row of rows) {
    for (const v of row) v.y=y+(v.lower ? 56 : 0)
    y=Math.max(...row.map(v=>v.y))+step
  }
  const coords = Object.fromEntries(vertices.map(v=>[v.id,[Math.round(v.x)-left,v.y]]))
  const ranks = Object.fromEntries(vertices.map(v=>[v.id,v.rank]))
  const outline = frame && {arms:[frame.a.id,frame.b.id], tip:frame.tip.id,
    radius, centre:centre.map(v=>v.id), axis:-left}
  return {coords,ranks,outline,w:right-left,h:y-step+48,compact}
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
  return [start,end]
}

export function pathFor(graph, edge) {
  const [start, ...points] = route(graph, edge)
  // Give orient="auto" a real final direction. WebKit points a marker
  // right if a cubic's last control point coincides with its endpoint.
  return 'M' + start + ' L' + points.join(' ')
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
  // Keep both long sides of the enclosing diamond out of its interior.
  // Reserve matching arrowheads before other paths claim their space.
  if (graph.outline) {
    const {arms,tip,radius,axis,centre} = graph.outline
    const b=graph.coords[tip]
    for (const id of arms) {
      const a=graph.coords[id], sign=Math.sign(a[0]-axis)
      const between=centre.map(k=>graph.coords[k][1]).filter(y=>y>a[1] && y<b[1])
      if (!between.length) continue
      const x=axis+sign*(radius+10)
      const p=[x,Math.min(...between)-nodeH/2-10], q=[x,Math.max(...between)+nodeH/2+10]
      const start=boundary(a,p,nodeW(id),1), last=boundary(b,q,nodeW(tip),3)
      if (free(last)) {
        paths.set(id+'/'+tip, [start,p,q,last])
        tips.push(last)
      }
    }
  }
  for (const edge of edges) {
    if (paths.has(edge.from+'/'+edge.to)) continue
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
          return path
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
