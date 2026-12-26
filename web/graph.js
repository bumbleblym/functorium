import { entries } from './data.js'
import { functorLayout, nodeW, nodeH } from './branches.js'
export { nodeW, nodeH }

// Class locations are independent of filters, focus and presentation.
// The vertical ranks show progression. Siblings spread around their parent.
const layouts = {
  algebra: {
    Semigroup: [0, 0], Monoid: [0, 1],
  },
  composition: {
    Functor: [350, 0],
    Applicative: [150, 1], Apply: [350, 1], Extend: [510, 1],
    Alternative: [0, 2], Monad: [200, 2], Bind: [385, 2], Comonad: [565, 2],
    MonadPlus: [70, 3], MonadFail: [228, 3], MonadFix: [374, 3], MonadZip: [520, 3],
  },
  profunctor: {
    Profunctor: [920, 0], Functor: [1570, 0],
    Strong: [680,1], Choice: [820,1], Costrong: [530,1], Cochoice: [1082,1], Closed: [963,1],
    Traversing: [750,2], Mapping: [850,3], ProductProfunctor: [1245,1], SumProfunctor: [1442,1],
    Bifoldable: [1740, 1], Bifunctor: [1598, 1], Bitraversable: [1640, 2],
    Semigroupoid: [241, 0], Category: [241, 1], Arrow: [241, 2],
    ArrowZero: [0, 3], ArrowChoice: [159, 3], ArrowApply: [325, 3], ArrowLoop: [480, 3],
    ArrowPlus: [0, 4],
  },
}

const portrait = {
  composition: {
    Functor: [165, 0],
    Applicative: [35, 1], Apply: [190, 1], Extend: [325, 1],
    Alternative: [0, 2], Bind: [190, 2], Comonad: [325, 2],
    Monad: [145, 3], MonadPlus: [0, 4], MonadFail: [75, 5],
    MonadFix: [290, 4], MonadZip: [215, 5],
  },
  profunctor: {
    Profunctor: [48, 0], Functor: [269, 0],
    Strong: [-290,1], Choice: [-150,1], Closed: [-20,1], Cochoice: [-420,1],
    Costrong: [-545,1], ProductProfunctor: [-719,1], SumProfunctor: [-922,1],
    Traversing: [-220,2], Mapping: [-120,3],
    Bifoldable: [110, 1], Bifunctor: [269, 1], Bitraversable: [178, 2],
    Semigroupoid: [178, 3], Category: [178, 4], Arrow: [178, 5],
    ArrowZero: [0, 6], ArrowChoice: [122, 7], ArrowApply: [314, 6],
    ArrowPlus: [-16, 7], ArrowLoop: [262, 7],
  },
}

export function compactLayout(page, width, height) {
  return width < 700 && height > width * .9
}

export function layoutFor(page, compact) {
  if (page.id === 'functor') return functorLayout(compact)
  const positions = Object.entries((compact && portrait[page.id]) || layouts[page.id]).filter(([id]) => entries[id])
  const step = compact ? 94 : 118
  const left = Math.min(...positions.map(([slot, [x]]) => x - nodeW(slot) / 2)) - 26
  const right = Math.max(...positions.map(([slot, [x]]) => x + nodeW(slot) / 2)) + 26
  const coords = {}
  for (const [slot, [x, row]] of positions) coords[slot] = [x - left, row * step + 42]
  const h = Math.max(...Object.values(coords).map(([, y]) => y)) + 42
  return { id: page.id, coords, w: right - left, h, compact }
}

// Only a connection bypassing a rank needs a bend. Waypoints sit in
// the white space between families, independent of camera and filtering.
const curves = {
  profunctor: Object.fromEntries(['Cochoice','Costrong','ProductProfunctor','SumProfunctor']
    .map((id,i) => ['Profunctor/'+id, ([x,y],compact) => compact
      ? [[x-180,y+40-i*13],[x-[468,593,767,970][i],y+42-i*9]] : null])),

  functor: {
    'Functor/Applicative': [[1150, 120], [1180, 267]],
    'Functor/Semialign': [[825, 191], [836, 210], [851, 310], [866, 410], [772, 488]],
    'Functor/Unzip': [[825, 191], [836, 210], [851, 310], [866, 410], [772, 488]],
    'Functor/Crosswalk': [[1110, 124], [1515, 137]],
    'Functor/Keyed': [[1350, 180], [1820, 70]],
    'Functor/Key.Zip': [[1350, -30], [1900, 45]],
    'Functor/Adjustable': [[1310, -45], [2170, -9]],
    'Functor/FunctorWithIndex': [[838, 196], [865, 182], [874, 309], [883, 436], [889, 485]],
    'Foldable/FoldableWithIndex': [[1570, 119], [1595, 221], [1595, 310], [1595, 399], [1600, 425]],
    'Traversable/TraversableWithIndex': [[1470, 169], [1325, 528]],
    'Functor/Filterable': [[1230, 120], [1115, 390]],
    'Traversable/Witherable': [[1190, 356], [1410, 514]],
    'Functor/Adjunction': [[390, 90], [235, 172], [230, 275], [225, 350], [224, 369]],
    'Contravariant/Divisible': ([x, y]) => [[x + 100, y + 45], [x + 78, y + 160]],
    'Contravariant/Contra.Adjunction': ([x, y]) => [[x + 80, y + 55], [x + 34, y + 195]],
  },
  composition: {
    'Functor/Comonad': (_, compact) => compact ? [[437, 16], [527, 108]] : [[645, 42], [752, 190]],
  },
}

// Trim a ray to the actual label outline, including room for the tip.
function boundary([x, y], [u, v], width, gap) {
  const dx = u - x, dy = v - y
  const k = Math.min(width / Math.abs(dx), nodeH / Math.abs(dy)) / 2 + gap / Math.hypot(dx, dy)
  return [x + dx * k, y + dy * k]
}

export function route(graph, { from, to }) {
  if(graph.pathsByPair) return graph.pathsByPair.get(from+"/"+to)
  const { coords, compact } = graph
  const source = coords[from], target = coords[to]
  const controls = curves[graph.id]?.[from + '/' + to]
  const raw = typeof controls === 'function' ? controls(source, compact) : controls
  const via = graph.offset ? raw?.map(([x,y])=>[x,y+graph.offset]) : raw
  const start = boundary(source, via?.[0] ?? target, nodeW(from), 1)
  const end = boundary(target, via?.at(-1) ?? source, nodeW(to), 3)
  if (!via) return [start, start, end, end]
  return [start, ...via, end]
}

export function pathFor(graph, edge) {
  const [start, ...points] = route(graph, edge)
  return 'M' + start + ' C' + points.join(' ')
}

export function unionLayout(page, compact, slots) {
  const graph = layoutFor(page, compact)
  const {coords} = graph
  if (slots.length === page.slots.length) return graph
  if (page.id==='functor') {
    Object.assign(coords,{
      TotalLookup:[660,398], Branch:[995,255], Fallback:[1158,408], Union:[813,464],
      ZipRetract:[522,94], ZipAssociative:[455,212], ZipIsomorphism:[508,452],
      AffineShape:[1567,422], SingletonShape:[1808,530], Phantom:[2030,425],
      EmptyShape:[1714,710], Traversal1:[1294,408], Traversal:[1294,465],
      Fold1:[1420,408], Fold:[1420,465],
    })
  } else {
    const step = compact ? 94 : 118
    const dy = page.id==='composition' ? 3*step : step
    for (const xy of Object.values(coords)) xy[1] += dy
    graph.h += dy
    graph.offset = dy
    const x = coords.Functor[0]
    coords.Invariant = [x,42]
    if (page.id==='composition') {
      const left = compact ? 86 : 100
      Object.assign(coords,{
        Inalt:[left,42+step],Inply:[left+194,42+step],
        Inplus:[left,42+2*step],Inplicative:[left+194,42+2*step],
        Internative:[left+374,42+2*step],Alt:[left,42+3*step],Plus:[compact ? 540 : left+32,42+3.5*step],
      })
      graph.w=Math.max(graph.w,left+525)
    }
  }
  return graph
}

// Route a changed arrow around the union of label rectangles. A direct
// segment wins when clear. Otherwise use visible corners and Euclidean
// distance to the target. Each page reserves distinct arrowhead positions.
export function preparePaths(graph, edges) {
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
