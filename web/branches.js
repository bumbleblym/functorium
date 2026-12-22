// One graph with fixed landmarks. A branch frames a rectangle in the same
// plane. Shared prerequisites always have a single position.
import { pageById, project } from './model.js'

const functorSlots = new Set(pageById('functor').slots)
export const nodeH = 64
export function nodeW(slot) {
  if (slot === 'Comonad' || slot === 'Divisible') return 162
  const width = Math.max(144, slot.length * 10 + 24)
  return functorSlots.has(slot) ? Math.min(154, width) : width
}

export const branches = {
  'Products and choice': ['Functor', 'Alt', 'Apply', 'Plus', 'Applicative', 'Alternative'],
  'Invariant': ['Invariant', 'Inply', 'Inalt', 'Inplicative', 'Inplus', 'Internative'],
  'Contravariant': ['Contravariant', 'Divise', 'Decide', 'Divisible', 'Conclude', 'Decidable'],
  'Folds and traversals': ['Foldable', 'Foldable1', 'Traversable', 'Traversable1', 'Crosswalk'],
  'Keys': ['Keyed', 'Key.Zip', 'ZipWithKey', 'Lookup', 'Indexable', 'Adjustable'],
  'Keyed traversals': ['FoldableWithKey', 'FoldableWithKey1', 'TraversableWithKey', 'TraversableWithKey1'],
  'Alignment': ['Unzip', 'Semialign', 'Align', 'Unalign', 'Zip', 'Repeat'],
  'Indices and alignment': ['SemialignWithIndex', 'ZipWithIndex', 'RepeatWithIndex', 'FunctorWithIndex'],
  'Filtering and traversal': ['Filterable', 'Witherable', 'FilterableWithIndex', 'WitherableWithIndex',
    'FoldableWithIndex', 'TraversableWithIndex'],
  'Representation': ['Distributive', 'Representable', 'Adjunction', 'Contra.Representable', 'Contra.Adjunction'],
  'Comonads': ['Extend', 'Comonad', 'ComonadApply', 'ComonadEnv', 'ComonadStore', 'ComonadTraced'],
}

const wide = [
  '. Invariant . Contravariant . Functor . Foldable . .',
  'Inalt Inply Decide Divise Alt Apply Traversable Foldable1 FoldableWithKey Keyed',
  'Inplus Inplicative Conclude Divisible Plus Applicative Traversable1 FoldableWithKey1 TraversableWithKey Key.Zip',
  '. Internative . Decidable . Alternative Crosswalk . TraversableWithKey1 ZipWithKey',
  'Contra.Representable Distributive Extend Comonad Unzip FunctorWithIndex Filterable FoldableWithIndex Lookup Adjustable',
  'Contra.Adjunction Representable ComonadEnv ComonadApply Semialign SemialignWithIndex Witherable TraversableWithIndex Indexable .',
  '. Adjunction ComonadStore ComonadTraced Zip ZipWithIndex FilterableWithIndex WitherableWithIndex . .',
  '. . Align Unalign Repeat RepeatWithIndex . . . .',
]
const narrow = [
  'Invariant . . Contravariant .',
  'Inalt Inply . Decide Divise',
  'Inplus Inplicative . Conclude Divisible',
  'Internative Functor . . Decidable',
  'Alt Apply . Foldable Foldable1',
  'Plus Applicative Crosswalk Traversable Traversable1',
  '. Alternative Keyed FoldableWithKey FoldableWithKey1',
  'Key.Zip ZipWithKey Adjustable TraversableWithKey TraversableWithKey1',
  'Lookup Indexable Filterable Witherable FoldableWithIndex',
  'Unzip . FunctorWithIndex FilterableWithIndex TraversableWithIndex',
  'Semialign SemialignWithIndex . . WitherableWithIndex',
  'Zip ZipWithIndex Align Unalign .',
  'Repeat RepeatWithIndex . Extend Comonad',
  'Distributive Contra.Representable . ComonadEnv ComonadApply',
  'Representable Contra.Adjunction . ComonadStore ComonadTraced',
  'Adjunction . . . .',
]

const dx = 184, dy = 106
export function functorLayout(compact) {
  const rows = compact ? narrow : wide
  const coords = {}
  for (const [row, line] of rows.entries()) {
    for (const [col, name] of line.split(' ').entries()) {
      if (name === '.') continue
      if (coords[name]) throw Error('Duplicate position for ' + name)
      coords[name] = [dx * (col + .5), dy * (row + .5)]
    }
  }
  const { edges } = project(pageById('functor'), { hidden: new Set() })
  const routes = new Map()
  const lanes = new Map()
  // A shared run should have a single origin. Separate unrelated parents
  // within each gutter so a crossing cannot look like a common trunk.
  function lane(axis, centre, parent) {
    const key = axis + centre
    if (!lanes.has(key)) lanes.set(key, [])
    const occupants = lanes.get(key)
    if (!occupants.includes(parent)) occupants.push(parent)
    const index = occupants.indexOf(parent)
    const offset = Math.ceil(index / 2) * (index % 2 ? 1 : -1)
    return centre + offset * (axis === 'x' ? 3 : 5)
  }
  for (const e of edges) routes.set(e.from + '/' + e.to, connect(coords, edges, e, lane))
  return { coords, routes, w: rows[0].split(' ').length * dx, h: rows.length * dy, compact }
}

// A branch is a camera destination, never a filter. Fill spare space with
// whole neighbouring rows and columns, preferring the centre of the branch.
export function branchFrame(graph, slots, span, height) {
  const xs = slots.map(key => graph.coords[key][0])
  const ys = slots.map(key => graph.coords[key][1])
  const bounds = (points, pitch) => [Math.min(...points) - pitch / 2, Math.max(...points) + pitch / 2]
  const [l, r] = bounds(xs, dx), [t, b] = bounds(ys, dy)
  const target = Math.min(1, span / (r - l), height / (b - t))
  const cols = Math.min(graph.w / dx, Math.round(span / target / dx))
  const rows = Math.min(graph.h / dy, Math.round(height / target / dy))
  const scale = Math.min(1.1, span / (cols * dx), height / (rows * dy))
  const centre = (lo, hi, pitch, count, size) => {
    const full = pitch * count
    // At a tie favour the preceding rank, where prerequisites usually sit.
    const start = pitch * Math.floor((lo + hi - full) / (2 * pitch))
    return Math.max(0, Math.min(size - full, start)) + full / 2
  }
  return { x: centre(l, r, dx, cols, graph.w), y: centre(t, b, dy, rows, graph.h), scale }
}

// Place arrowheads using the complete set of parents so toggling a library
// never shifts a wire. Long runs stay in the gutters between rows and columns.
function connect(coords, edges, { from, to }, lane) {
  const [x, y] = coords[from], [u, v] = coords[to]
  const across = Math.sign(u - x)
  if (y === v && Math.abs(u - x) === dx) {
    const start = [x + across * nodeW(from) / 2, y]
    const end = [u - across * (nodeW(to) / 2 + 1), v]
    return [start, start, end, end]
  }
  const parents = edges.filter(e => e.to === to).map(e => e.from)
    .sort((a, b) => coords[a][0] - coords[b][0])
  const a = x + Math.max(-42, Math.min(42, (u - x) * .2))
  const b = u + 20 * (parents.indexOf(from) - (parents.length - 1) / 2)
  const dir = Math.sign(v - y) || 1
  const start = [a, y + dir * nodeH / 2]
  const end = [b, v - (y === v ? -1 : dir) * (nodeH / 2 + 1)]
  const middle = y + dir * dy / 2
  if (Math.abs(y - v) === dy && Math.abs(x - u) <= dx)
    return [start, [a, middle], [b, middle], end]
  const first = lane('y', middle, from)
  if (y === v || Math.abs(y - v) === dy)
    return rounded([start, [a, first], [b, first], end])
  const column = lane('x', u - (across || 1) * dx / 2, from)
  const last = lane('y', v - dir * dy / 2, from)
  return rounded([start, [a, first], [column, first], [column, last], [b, last], end])
}

// Emit alternating straight and curved cubic segments. Round only the
// corners, leaving the central part of each long run exactly on its lane.
function rounded(points) {
  const path = [points[0]]
  const lineTo = p => path.push(path.at(-1), p, p)
  for (let i = 1; i < points.length - 1; ++i) {
    const turn = points[i]
    const towards = p => turn.map((n, j) => n + Math.max(-7, Math.min(7, (p[j] - n) / 2)))
    lineTo(towards(points[i - 1]))
    path.push(turn, turn, towards(points[i + 1]))
  }
  lineTo(points.at(-1))
  return path
}
