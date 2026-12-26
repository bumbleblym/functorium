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
  const { coords, compact } = graph
  const source = coords[from], target = coords[to]
  const controls = curves[graph.id]?.[from + '/' + to]
  const via = typeof controls === 'function' ? controls(source, compact) : controls
  const start = boundary(source, via?.[0] ?? target, nodeW(from), 1)
  const end = boundary(target, via?.at(-1) ?? source, nodeW(to), 3)
  if (!via) return [start, start, end, end]
  return [start, ...via, end]
}

export function pathFor(graph, edge) {
  const [start, ...points] = route(graph, edge)
  return 'M' + start + ' C' + points.join(' ')
}
