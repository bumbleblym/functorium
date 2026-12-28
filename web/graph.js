import { nodeW, nodeH } from './branches.js'
import { unionOf } from './model.js'
import { retired } from './hierarchy.js'
export { nodeW, nodeH }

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
function enclosure(forks,depth,vertices) {
  // The enclosing fork can close through longer chains. One side may
  // reach a terminal directly while the other passes through several
  // incomparable parents. Only route actual covering edges.
  const spans = []
  for (const tip of vertices) {
    if (tip.children.length || tip.parents.length < 2) continue
    const above = new Set(tip.parents)
    for (const v of above) for (const parent of v.parents) above.add(parent)
    for (const top of above) {
      if (top.parents.length) continue
      const sides = top.children.filter(v=>above.has(v))
      for (const a of sides) for (const b of sides) {
        if (a.id >= b.id || ![a,b].some(v=>tip.parents.includes(v))) continue
        const peers = top.children.filter(v=>v!==a && v!==b &&
          [a,b].every(side=>side.children.some(n=>v.children.includes(n))))
        if (peers.length >= 2) spans.push({top,a,b,tip,end:tip,peers})
      }
    }
  }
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
  if (spans.some(s=>s.peers.length>(widest?.peers.length ?? 0))) {
    const frame = spans.sort((a,b)=>b.peers.length-a.peers.length)[0]
    frame.tip.rank=depth+1
    return frame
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
    // An extra, unpaired prerequisite can feed one arm of a diamond.
    // Match on the reflected core when two or more parents identify it.
    const arms = v => v.parents.filter(p=>mirror.has(p))
    const families = Map.groupBy(row,v=>key(arms(v)))
    for (const siblings of families.values()) {
      const [v] = siblings, ps = arms(v)
      if (siblings.length!==1 || mirror.has(v) || !ps.length || (ps.length<2 && ps.length!==v.parents.length)) continue
      const reflected = families.get(key(ps.map(p=>mirror.get(p))))
      if (reflected?.length!==1 || (ps.length<2 && reflected[0].parents.length!==ps.length)) continue
      mirror.set(v,reflected[0])
      v.x=ps.reduce((x,p)=>x+p.x,0)/ps.length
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
  const detached=[]
  let balance=0
  for (const seed of pending) {
    const group=new Set([seed])
    const anchors=[]
    for (const v of group) {
      pending.delete(v)
      for (const n of [...v.parents,...v.children]) {
        if (n.fixed) anchors.push(n.x)
        else group.add(n)
      }
    }
    if (!anchors.length) detached.push([...group])
    const sign=Math.sign(anchors.reduce((a,b)=>a+b,0)) || (balance<0 ? 1 : -1)
    for (const v of group) v.side=sign
    if (anchors.length) balance+=sign*group.size
  }
  return detached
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

// Inserting a sibling past another changes only crossings between
// their incident links. Count inversions above and below the row.
function untangle(row) {
  let changed=false
  for (let i=0; i<row.length; i++) {
    const v=row[i]
    if (v.fixed) continue
    let target=i, best=0
    for (const sign of [-1,1]) {
      let score=0
      for (let j=i+sign; row[j] && row[j].side===v.side; j+=sign) {
        for (const side of ['parents','children']) {
          for (const a of v[side]) for (const b of row[j][side])
            score+=sign*Math.sign(a.x-b.x)
        }
        if (score>best) { best=score; target=j }
      }
    }
    if (target!==i) {
      row.splice(target,0,...row.splice(i,1))
      changed=true
    }
  }
  return changed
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
  const frame = enclosure(forks,depth,vertices)
  const rows = Array.from({length:1+(frame ? frame.end.rank : depth)},()=>[])
  const gap = compact ? 24 : 32
  for (const v of vertices) rows[v.rank].push(v)
  const centre = frame && mirrorRows(frame,rows,compact)
  // A new intermediate rank can break reflection at the entry class.
  // If its rank is clear, reserve a place inside the opening diamond.
  const entry = nodes.get(focus)
  if (frame && entry && !entry.fixed && !rows[entry.rank].some(v=>v.fixed)) {
    const above = new Set(entry.parents)
    for (const v of above) for (const p of v.parents) above.add(p)
    const arms = [frame.a,frame.b].filter(v=>above.has(v))
    if (arms.length===1) {
      entry.x=Math.sign(arms[0].x)*entry.w/2
      entry.fixed=true
      centre.push(entry)
    }
  }
  const radius = frame && Math.ceil(Math.max(...centre.map(v=>Math.abs(v.x)+v.w/2)))
  const detached = frame ? assignSides(rows) : []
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
  // One direction at a time lets whole families move together. Then
  // refine the order until stable, leaving the last sweeps for packing.
  let refining=true
  const upward=rows.toReversed()
  for (let i=0; i<24; i++) {
    const direction=i>=12 ? 'links' : i%2 ? 'children' : 'parents'
    let changed=false
    for (const row of i%2 ? upward : rows) {
      for (const v of row) {
        let centre = 0, weight = 0
        for (const n of v[direction]) {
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
      } else if (refining && i<20) {
        if (i===12) row.sort((a,b)=>a.x-b.x)
        if (untangle(row)) changed=true
      }
      place(row,gap,radius)
    }
    if (i>=12 && !changed) refining=false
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
  const step = frame ? compact ? 82 : 90 : compact ? 94 : 118
  // Independent diagrams have no place on either arm. Give them their
  // own columns after the main component, one rank spacing apart.
  const minimum = group => Math.min(...group.map(v=>v.x-v.w/2))
  const maximum = group => Math.max(...group.map(v=>v.x+v.w/2))
  const separate = new Set(detached.flat())
  let edge=maximum(vertices.filter(v=>!separate.has(v)))
  for (const group of detached) {
    const dx=edge+step-minimum(group)
    for (const v of group) v.x+=dx
    edge=maximum(group)
  }
  const left = Math.floor(minimum(vertices))-36
  const right = Math.ceil(edge)+36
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
    preparePaths(graph,[...new Map(u.edges.map(e=>[e.from+'/'+e.to,e])).values()],u)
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

const distance = (a,b) => Math.hypot(b[0]-a[0],b[1]-a[1])
const toward = ([x,y],[u,v],t) => [x+(u-x)*t,y+(v-y)*t]

// A quadratic stays inside the triangle of its three controls. Split at
// the midpoint to bound a bend more tightly near a label corner.
function clears(boxes,a,b,c,depth=0) {
  const left=Math.min(a[0],b[0],c[0]), right=Math.max(a[0],b[0],c[0])
  const top=Math.min(a[1],b[1],c[1]), bottom=Math.max(a[1],b[1],c[1])
  const near=boxes.filter(o=>left<o.x+o.w && right>o.x-o.w && top<o.y+o.h && bottom>o.y-o.h)
  if (!near.length) return true
  if (depth===4) return false
  const p=toward(a,b,.5), q=toward(b,c,.5), mid=toward(p,q,.5)
  return clears(near,a,p,mid,depth+1) && clears(near,mid,q,c,depth+1)
}

export function pathFor(graph, edge) {
  return rounded(graph,route(graph,edge))
}

function rounded(graph,path,visit) {
  visit?.(path[0])
  let d='M'+path[0]
  for (let i=1; i<path.length-1; i++) {
    const a=path[i-1], b=path[i], c=path[i+1]
    const before=distance(a,b), after=distance(b,c)
    // Leave a straight run for orient="auto" in WebKit. Cut each corner
    // independently so a short approach can lead into a broad turn.
    const lead=Math.min(76,before*.47)
    const exit=Math.min(76,after*.47,i===path.length-2 ? after-9 : Infinity)
    let bend=' L'+b
    for (let t=1; exit>0 && t>=1/32; t/=2) {
      const p=toward(b,a,t*lead/before), q=toward(b,c,t*exit/after)
      if (clears(graph.boxes,p,b,q)) {
        if (visit) {
          visit(p)
          for(let j=1; j<=12;j++) {
            const r=j/12
            visit(toward(toward(p,b,r),toward(b,q,r),r))
          }
        }
        bend=' L'+p+' Q'+b+' '+q
        break
      }
    }
    if (visit && !bend.includes(' Q')) visit(b)
    d+=bend
  }
  visit?.(path.at(-1))
  return d+' L'+path.at(-1)
}

function intersects(boxes,[x,y],[u,v]) {
  const dx=u-x,dy=v-y,mx=(x+u)/2,my=(y+v)/2
  for(const o of boxes) {
    if(Math.abs(mx-o.x)>o.w+Math.abs(dx)/2 || Math.abs(my-o.y)>o.h+Math.abs(dy)/2) continue
    if(Math.abs((x-o.x)*dy-(y-o.y)*dx) <= o.w*Math.abs(dy)+o.h*Math.abs(dx))return true
  }
  return false
}

const topPort = nodeH/2+3

// Order crowded arrivals by approach angle. Pack along the top edge
// of the destination, preserving a straight vertical join where possible.
function arrivals(coords,edges) {
  const ports=new Map()
  for (const [to,group] of Map.groupBy(edges,e=>e.to)) {
    const [x,y]=coords[to], half=nodeW(to)/2
    const above=group.filter(e=>coords[e.from][1]<y)
    if (above.length<2) continue
    const row=above.map(e=>{
      const [u,v]=coords[e.from], slope=(u-x)/(y-v)
      return {e,slope,pinned:slope===0,w:0,affinity:0}
    }).sort((a,b)=>a.slope-b.slope)
    // A long, nearly horizontal approach needs room to turn above
    // the label. Keep the ports away from the top corners.
    const inset=row.some(v=>Math.abs(v.slope)>6) ? Math.min(topPort,half/2) : 2
    // Near-horizontal arrivals from the same side put the previous
    // triangle behind the next tip. Leave room for both the marker
    // length and its clearance even when the graph is scaled down.
    const shallow=row.some((v,i)=>i && Math.abs(v.slope)>2 &&
      Math.sign(v.slope)*row[i-1].slope>2)
    const pitch=shallow ? 21 : 14
    const limit=Math.min(half-2,Math.max(half-inset,pitch*(row.length-1)/2))
    const gap=shallow ? Math.min(pitch,2*limit/(row.length-1)) : pitch
    pack(row,v=>v.slope*topPort,gap)
    if (2*limit<(row.length-1)*gap) continue
    for (const [i,v] of row.entries()) {
      const dx=Math.min(limit-(row.length-1-i)*gap,Math.max(i*gap-limit,v.x))
      ports.set(v.e,[x+dx,y-topPort])
    }
  }
  return ports
}

// Give a wide fan a set of parallel lanes in the empty band between
// ranks. The longest paths leave highest and turn down last.
function fanPaths(graph,edges,ports,paths) {
  const ramp=125, inset=nodeH/2+7
  const fans=[]
  for (const e of edges) {
    const key=e.from+'/'+e.to, path=paths.get(key)
    const [x,y]=graph.coords[e.from], [u,v]=graph.coords[e.to]
    const end=path?.[1] ?? ports.get(e) ?? [u,v-topPort]
    const dx=end[0]-x, dy=end[1]-y
    if (dy>=2*inset && Math.abs(dx)>Math.max(3.5*dy,nodeW(e.from)/2+ramp+inset))
      fans.push({e,key,path,end,dx})
  }
  for (const group of Map.groupBy(fans,f=>f.e.from+'/'+Math.sign(f.dx)).values()) {
    if (group.length<3) continue
    const {from}=group[0].e, [x,y]=graph.coords[from]
    const bottom=Math.min(...group.map(f=>f.end[1]))-14
    group.sort((a,b)=>Math.abs(b.dx)-Math.abs(a.dx))
    for (const [i,{e,key,end,dx,path}] of group.entries()) {
      const sign=Math.sign(dx), t=i/(group.length-1)
      const start=[x+sign*(nodeW(from)/2+1),y-nodeH/2+2+inset*t]
      const lane=y+inset+(bottom-y-inset)*t
      const lead=[start,[start[0]+sign*ramp,lane],[end[0],lane],end]
      const obstacles=graph.boxes.filter(o=>o.id!==from && o.id!==e.to)
      if (lead.slice(1).every((q,j)=>!intersects(obstacles,lead[j],q)))
        paths.set(key,path ? lead.concat(path.slice(2)) : lead)
    }
  }
}

// Route both layers together. A clear line wins. Otherwise search the
// visible corners for a short route with few turns.
function preparePaths(graph,edges,u) {
  const boxes = graph.boxes = Object.entries(graph.coords).map(([id,[x,y]]) => ({
    id,x,y,w:nodeW(id)/2+6,h:nodeH/2+6,
  }))
  const corners = boxes.flatMap(({x,y,w,h}) =>
    [-1,1].flatMap(i=>[-1,1].map(j=>[x+i*(w+2),y+j*(h+2)])))
  // A corner is either usable by every route or blocked by particular
  // labels. Compute those blockers once. Endpoints are exempt per route.
  const blockers=corners.map(([x,y])=>boxes.filter(o=>Math.abs(x-o.x)<o.w && Math.abs(y-o.y)<o.h))
  const ports=arrivals(graph.coords,edges)
  const paths=new Map(), used=new Set()
  // Keep both long sides of the enclosing diamond out of its interior.
  if (graph.outline) {
    const {arms,tip,radius,axis,centre} = graph.outline
    const b=graph.coords[tip]
    for (const id of arms) {
      if (!edges.some(e=>e.from===id && e.to===tip)) continue
      const a=graph.coords[id], sign=Math.sign(a[0]-axis)
      const between=centre.map(k=>graph.coords[k][1]).filter(y=>y>a[1] && y<b[1])
      if (!between.length) continue
      const x=axis+sign*(radius+10)
      const p=[x,Math.min(...between)-nodeH/2-10], q=[x,Math.max(...between)+nodeH/2+10]
      const start=boundary(a,p,nodeW(id),1), last=boundary(b,q,nodeW(tip),3)
      paths.set(id+'/'+tip,[start,p,q,last])
    }
  }
  function addPath(edge,avoid) {
    const {from,to} = edge, a = graph.coords[from], b = graph.coords[to]
    if (!avoid && paths.has(from+'/'+to)) return
    const obstacles = boxes.filter(o=>o.id!==from && o.id!==to)
    const goal=ports.get(edge)
    // Reserve the marker run above the port on shallow approaches.
    // A lower waypoint can send one wire across its neighbour twice.
    const rise=Math.abs(a[0]-b[0])>4*Math.abs(a[1]-b[1]) ? 9 : 1
    function viaCorners() {
      const points = corners.filter((corner,i)=>!avoid?.has(corner) && blockers[i].every(o=>o.id===from || o.id===to))
      const costs = new Map([[a,0]]), prev = new Map(), open = new Map([[a,0]])
      while(open.size) {
        let p, best = Infinity
        for(const [q,estimate] of open) {
          if(estimate<best) { p=q; best=estimate }
        }
        open.delete(p)
        const tip = goal ?? boundary(b,p,nodeW(to),3)
        if ((!goal || p[1]<=goal[1]-rise) && !intersects(obstacles,p,tip)) {
          const path=[tip]
          for(let q=p;q!==a;q=prev.get(q)) { path.unshift(q); if (!avoid) used.add(q) }
          path.unshift(boundary(a,path[0],nodeW(from),1))
          return path
        }
        // Penalise backtracking across a rank and sharing a corner.
        // Overlapping turns are particularly prone to crossing twice.
        const costHere=costs.get(p), direction=Math.sign(b[1]-a[1])
        for(const q of points) {
          const bend = 18
          const retreat = Math.max(0,direction*(p[1]-q[1]))
          const cost = costHere+distance(p,q)+retreat+bend*(used.has(q) ? 6 : 1)
          if(cost >= (costs.get(q) ?? Infinity) || intersects(obstacles,p,q)) continue
          prev.set(q,p); costs.set(q,cost); open.set(q,cost+distance(q,goal??b))
        }
      }
      if (avoid) return null
      throw Error('Cannot route '+from+' to '+to)
    }
    if (avoid) return viaCorners()
    const basic = goal ? [boundary(a,goal,nodeW(from),1),goal] : route(graph,edge)
    paths.set(from+'/'+to,intersects(obstacles,a,basic[1]) ? viaCorners() : basic)
  }
  // Find where longer routes enter the first band. Place the fan before
  // looking for detours for adjacent ranks, which can now skip that search.
  for (const e of edges) if (graph.ranks[e.to]!==graph.ranks[e.from]+1) addPath(e)
  fanPaths(graph,edges,ports,paths)
  for (const e of edges) addPath(e)
  graph.pathsByPair = paths
  separatePaths(graph,edges,ports,u,addPath)
}

// Estimate crossings on the actual rounded path. Disjoint rank bands
// and disjoint horizontal spans never need segment tests.
function trace(graph,path) {
  const points=[]
  rounded(graph,path,p=>points.push(p))
  const lines=[]
  for (let i=1;i<points.length;i++) {
    const [x,y]=points[i-1],[u,v]=points[i]
    lines.push({x,y,u:u-x,v:v-y})
  }
  const xs=points.map(p=>p[0]),ys=points.map(p=>p[1])
  return {lines,x0:Math.min(...xs),x1:Math.max(...xs),y0:Math.min(...ys),y1:Math.max(...ys)}
}

function twice(a,b) {
  if (a.x1<=b.x0 || b.x1<=a.x0 || a.y1<=b.y0 || b.y1<=a.y0) return false
  let crossed=false
  for (const p of a.lines) for (const q of b.lines) {
    const det=p.u*q.v-p.v*q.u
    if (!det) continue
    const dx=q.x-p.x,dy=q.y-p.y
    const t=(dx*q.v-dy*q.u)/det,s=(dx*p.v-dy*p.u)/det
    if (t>0 && t<1 && s>0 && s<1) {
      if (crossed) return true
      crossed=true
    }
  }
  return false
}

// Shortest routes considered independently can weave around each
// other. Try a clear lane in the common gap between adjacent ranks.
// Keep the original arrival port for a crowded destination.
function separatePaths(graph,edges,ports,union,reroute) {
  const lines=new Map(edges.map(e=>[e,trace(graph,route(graph,e))]))
  const layers=[union.old,union.next].map(es=>new Set([...es].map(e=>e.from+'/'+e.to)))
  const mask=new Map(edges.map(e=>{
    const key=e.from+'/'+e.to
    return [e, Number(layers[0].has(key)) | (Number(layers[1].has(key))<<1)]
  }))
  const common=(a,b)=>mask.get(a)&mask.get(b)
  const conflicts=(e,path)=>edges.filter(q=>q!==e && common(q,e) && twice(path,lines.get(q))).length
  const crowded=edges.map(e=>[e,conflicts(e,lines.get(e))]).filter(([,n])=>n).sort((a,b)=>b[1]-a[1])
  for (const [e] of crowded) {
    const {from,to}=e
    let best=conflicts(e,lines.get(e))
    if (!best) continue
    if (graph.ranks[to]!==graph.ranks[from]+1) {
      // A long wire may double back across another near its final
      // turn. Reuse the visibility search excluding earlier bends.
      const avoid=new Set()
      for(let attempt=0;attempt<6 && best;attempt++) {
        const current=route(graph,e)
        for (const p of current.slice(1,-1)) avoid.add(p)
        const path=reroute(e,avoid)
        if(!path) break
        const curve=trace(graph,path), cost=conflicts(e,curve)
        if (cost<best) {
          graph.pathsByPair.set(from+'/'+to,path)
          lines.set(e,curve)
          best=cost
        }
        for(const p of path.slice(1,-1)) avoid.add(p)
      }
      continue
    }
    const a=graph.coords[from],[x,y]=a,[u,v]=graph.coords[to]
    const end=ports.get(e)??[u,v-topPort]
    const obstacles=graph.boxes.filter(o=>o.id!==from && o.id!==to)
    const span=Math.sign(u-x)*(v-y)
    const lane=t=>y+nodeH/2+9+t*(end[1]-y-nodeH/2-21)
    // Fan apart at departure when an arrival-only adjustment still weaves.
    search: for (const depart of [1/3,0,.5,1,2])
    for (const offset of [0,-span/2,-span*1.5]) for (const t of [.5,.25,.75,0,1]) for (const r of [t,0,.5,1]) {
      const enter=[x+Math.sign(end[0]-x)*nodeW(from)*depart,lane(t)]
      const path=[boundary(a,enter,nodeW(from),1),enter,[end[0]+offset,lane(r)],end]
      if (Math.abs(enter[0]-end[0]-offset)<2 || !path.slice(1).every((q,j)=>!intersects(obstacles,path[j],q))) continue
      const curve=trace(graph,path), cost=conflicts(e,curve)
      if (cost<best) {
        graph.pathsByPair.set(from+'/'+to,path)
        lines.set(e,curve)
        best=cost
        if (!best) break search
      }
    }
  }
}
