// Navigation is a projection of the catalogue. A slot is a stable place on
// a page, independent of the displayed concept and its operation names.
import { byId, initialPoint, pairs } from './space.js'
import { operationId, slices, classParents, entries, pairings, sourceRoots, structuralLinks } from './data.js'

export const pages = [
  {
    id: 'algebra',
    title: 'Algebra',
    start: 'Semigroup',
    hint: 'Associativity and identity',
    slots: ['Semigroup', 'Monoid'],
  },
  {
    id: 'functor',
    title: 'Functor',
    start: 'Applicative',
    hint: 'Variance, alignment, traversal and context',
    slots: [
      'Functor',
      'Alt',
      'Apply',
      'Plus',
      'Applicative',
      'Alternative',
      'Foldable',
      'Traversable',
      'Foldable1',
      'Traversable1',
      'Contravariant',
      'Divise',
      'Decide',
      'Divisible',
      'Conclude',
      'Decidable',
      'Extend',
      'Comonad',
      'Invariant',
      'Inply',
      'Inplicative',
      'Inalt',
      'Inplus',
      'Internative',
      'Unzip',
      'Zip',
      'Repeat',
      'Semialign',
      'Align',
      'Unalign',
      'Crosswalk',
      'Keyed',
      'Key.Zip',
      'ZipWithKey',
      'Lookup',
      'Indexable',
      'Adjustable',
      'FoldableWithKey',
      'FoldableWithKey1',
      'TraversableWithKey',
      'TraversableWithKey1',
      'FunctorWithIndex',
      'FoldableWithIndex',
      'TraversableWithIndex',
      'SemialignWithIndex',
      'ZipWithIndex',
      'RepeatWithIndex',
      'Filterable',
      'Witherable',
      'FilterableWithIndex',
      'WitherableWithIndex',
      'Distributive',
      'Representable',
      'Adjunction',
      'Contra.Representable',
      'Contra.Adjunction',
      'ComonadApply',
      'ComonadEnv',
      'ComonadStore',
      'ComonadTraced',
    ],
  },
  {
    id: 'composition',
    title: 'Functor composition',
    start: 'Monad',
    hint: 'Sequencing and context',
    slots: [
      'Functor',
      'Applicative',
      'Apply',
      'Extend',
      'Comonad',
      'Alternative',
      'Monad',
      'Bind',
      'MonadPlus',
      'MonadFail',
      'MonadFix',
      'MonadZip',
    ],
  },
  {
    id: 'profunctor',
    title: 'Profunctor',
    start: 'Profunctor',
    hint: 'Two parameters, categories and arrows',
    slots: [
      'Profunctor',
      ...['Strong','Choice','Costrong','Cochoice','Closed','Traversing','Mapping',
          'ProductProfunctor','SumProfunctor'].filter(id => entries[id]),
      'Functor',
      'Bifunctor',
      'Bifoldable',
      'Bitraversable',
      'Semigroupoid',
      'Category',
      'Arrow',
      'ArrowZero',
      'ArrowChoice',
      'ArrowApply',
      'ArrowLoop',
      'ArrowPlus',
    ],
  },
]
export const libraries = Object.keys(sourceRoots)
const owners = new Map(Object.entries(pairings).map(([id, form]) => [form, id]))
export const slotOf = (id) => owners.get(id) ?? id
export const pageById = (id) => pages.find((page) => page.id === id)

export function locate(id, preferred) {
  const slot = slotOf(id)
  if (preferred?.slots.includes(slot)) return preferred
  // Preserve the original canonical destination of shared composition slots.
  if (slot === 'Comonad' || slot === 'Extend') return pageById('composition')
  return pages.find((p) => p.slots.includes(slot))
}

// An applied predicate such as Functor (p a) does not make p a Functor.
export const ecosystem = classParents.map(({ superclass: from, subclass: to, constraint, kind }) => ({
  from,
  to,
  kind,
  reason: constraint,
}))

export function prerequisites(root, hierarchy = ecosystem) {
  const slots = new Set([root])
  const edges = new Set()
  // Set iteration visits newly added slots once. Keep every incoming edge,
  // including the second arm of a diamond whose parent was already visited.
  for (const slot of slots) {
    for (const edge of hierarchy) {
      if (edge.to !== slot) continue
      edges.add(edge)
      slots.add(edge.from)
    }
  }
  return { slots, edges }
}

// Analogies stay in the inspector. Only explicit extensions
// receive secondary wires. Never collapse a form's links onto its class.
const extensions = structuralLinks.filter((r) => r.basis === 'extension')
function pageEdges(page, hierarchy) {
  const slots = new Set(page.slots)
  return [...hierarchy, ...extensions].filter(e => slots.has(e.from) && slots.has(e.to))
}

// Filtering and focus affect emphasis, never the wires on a page.
const wires = new Map(pages.map(page => [page, pageEdges(page, ecosystem)]))
export function project(page, { hidden, focus, presentation }, hierarchy = ecosystem) {
  const path = focus ? prerequisites(focus, hierarchy) : null
  const nodes = page.slots.map((slot) => ({
    slot,
    id: presentation?.get(slot) ?? slot,
    filtered: hidden.has(entries[slot].pkg),
    dim: !!path && !path.slots.has(slot),
  }))
  const links = hierarchy === ecosystem && wires.has(page) ? wires.get(page) : pageEdges(page, hierarchy)
  const edges = links.map((e) => ({
    ...e,
    lit: !!path && path.edges.has(e),
    filtered: hidden.has(entries[e.from].pkg) || hidden.has(entries[e.to].pkg),
  }))
  return { nodes, edges }
}

const legacy = [
  ['functor', 'Applicative'],
  ['functor', 'Monoidal'],
  ['functor', 'Traversable'],
  ['composition', 'Monad'],
  ['profunctor', 'Arrow'],
  ['functor', 'Contravariant'],
]

export function readRoute(hash, nearest) {
  const p = new URLSearchParams(hash.slice(1))
  const old = /^[0-5]$/.test(p.get('view')) && legacy[Number(p.get('view'))]
  const edge = pairs.get((p.get('edge') ?? '').split('~').sort().join('~')) ?? null
  const preferred = pageById(p.get('page')) ?? pageById(old?.[0])
  const valid = (key) => entries[p.get(key)]?.id
  const selected = valid('selected') ?? (p.has('page') ? preferred?.start : old?.[1]) ?? 'Applicative'
  const page = locate(selected, preferred)
  const point = byId.get(p.get('atlas') ?? p.get('operations')) ?? edge?.a ?? initialPoint
  const slice = slices.get(p.get('slice'))?.id ?? 'cube'
  const mode = p.has('compare') ? 'compare' : slice !== 'cube' ? 'table'
    : !hash || edge || p.has('atlas') || p.has('operations') ? 'operations' : 'graph'
  const operation = operationId(p.get('op')) ?? null
  const a = valid('a') ?? 'Applicative'
  const b = valid('b') ?? 'Monad'
  return {
    page,
    selected,
    focused: !operation && !!valid('selected') && p.get('focus') !== '0',
    hidden: new Set(libraries.filter((pkg) => p.getAll('hide').includes(pkg))),
    edge,
    point, slice, operation,
    system: p.get('system') === 'categorical' ? 'categorical' : 'operational',
    projection: p.get('projection') === 'nested' ? 'nested' : 'cube',
    mode,
    a,
    b: a === b ? nearest(a) : b,
  }
}

export function writeRoute({ page, selected, focused, hidden, mode, a, b, point, projection, system, edge, slice, operation }) {
  if (mode === 'operations' || mode === 'table') {
    const p = new URLSearchParams({ atlas: point.id })
    if (mode === 'table') p.set('slice', slice)
    if (operation) p.set('op', operation)
    if (focused && !operation) p.set('selected', selected)
    if (edge) p.set('edge', edge.id)
    if (system === 'categorical') p.set('system', system)
    if (projection) p.set('projection', projection)
    return '#' + p
  }
  const p = new URLSearchParams({ page: page.id })
  if (focused || mode === 'compare') p.set('selected', selected)
  if (operation) p.set('op', operation)
  if (!focused && mode === 'compare') p.set('focus', '0')
  for (const pkg of libraries) if (hidden.has(pkg)) p.append('hide', pkg)
  if (mode === 'compare') {
    p.set('compare', '1')
    p.set('a', a)
    p.set('b', b)
  }
  return '#' + p
}
