import { entries } from './data.js'

// The outline follows the monospace identifier. Slots use the class name
// even when an equivalent presentation is open in the inspector.
export const nodeH = 34
export const nodeW = slot => Math.ceil(slot.length * 9.75) + 20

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
  'Representation': ['Distributive', 'Representable', 'Adjunction'],
  'Contravariant representation': ['Contravariant', 'Contra.Representable', 'Contra.Adjunction'],
  'Comonads': ['Extend', 'Comonad', 'ComonadApply', 'ComonadEnv', 'ComonadStore', 'ComonadTraced'],
}

// Each family fans out from its own parent. Independent families can move
// as a whole on portrait displays without changing the joins between them.
export function functorLayout(compact) {
  const coords = {
    Functor: [1000, 90],
    Alt: [915, 200], Apply: [1085, 200],
    Plus: [915, 310], Applicative: [1085, 310],
    Alternative: [1000, 420],

    Extend: [786, 200], Comonad: [674, 200],
    ComonadEnv: [300, 335], ComonadStore: [451, 335],
    ComonadTraced: [616, 335], ComonadApply: [773, 335],

    Distributive: [138, 166], Representable: [138, 275], Adjunction: [138, 384],
    Foldable: [1350, 90], Traversable: [1260, 200], Foldable1: [1475, 200],
    Crosswalk: [1330, 310], Traversable1: [1510, 310],

    FoldableWithKey: [1700, 200], FoldableWithKey1: [1700, 310],
    Keyed: [2050, 200], 'Key.Zip': [2200, 200],
    ZipWithKey: [2125, 310], Adjustable: [2360, 200],
    TraversableWithKey: [1930, 310], TraversableWithKey1: [1815, 420],
    Lookup: [2260, 420], Indexable: [2260, 530],

    Unzip: [675, 520], Semialign: [675, 630],
    Align: [488, 740], Unalign: [610, 740], Zip: [736, 740], Repeat: [736, 850],
    FunctorWithIndex: [1010, 520], SemialignWithIndex: [910, 630],
    ZipWithIndex: [910, 740], RepeatWithIndex: [910, 850],

    Filterable: [1225, 520], Witherable: [1310, 630],
    FoldableWithIndex: [1610, 520], TraversableWithIndex: [1540, 630],
    FilterableWithIndex: [1155, 740], WitherableWithIndex: [1360, 850],
  }
  // The installed semialign hierarchy determines the vertical order.
  if (entries.Unzip.parents.includes('Zip')) {
    coords.Semialign = [675, 520]
    coords.Zip = [675, 630]
    coords.Unzip = [548, 850]
    coords.Align = [440, 630]
    coords.Unalign = [554, 630]
  }
  const place = (x, y, family) => {
    for (const [slot, [u, v]] of Object.entries(family)) coords[slot] = [x + u, y + v]
  }
  place(compact ? 770 : 230, compact ? 1010 : 520, {
    Invariant: [0, 0], Inalt: [-94, 110], Inply: [94, 110],
    Inplus: [-94, 220], Inplicative: [94, 220], Internative: [0, 330],
  })
  place(compact ? 1440 : 2020, compact ? 1010 : 520, {
    Contravariant: [0, 0], Decide: [-175, 110], Divise: [-20, 110],
    Conclude: [-175, 220], Divisible: [-20, 220], Decidable: [-98, 330],
    'Contra.Representable': [206, 110], 'Contra.Adjunction': [206, 220],
  })
  return { id: 'functor', coords, w: 2460, h: compact ? 1410 : 920, compact }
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

// In a shallow frame, keep a neighbouring class and its arrow in view
// whenever possible. Prefer the closest relative at the same scale.
export function nearbyFrame(graph, slots, selected, span, height) {
  const [x, y] = graph.coords[selected]
  const distance = slot => Math.hypot(graph.coords[slot][0] - x, graph.coords[slot][1] - y)
  const related = graph.edges.flatMap(({ from, to }) =>
    from === selected ? [to] : to === selected ? [from] : [])
  const candidates = related.filter(slot => slots.includes(slot)).sort((a, b) => distance(a) - distance(b))
  for (const slot of candidates) {
    const view = branchFrame(graph, [selected, slot], span, height, 16)
    if (view.scale >= .65) return view
  }
  return branchFrame(graph, [selected], span, height)
}
