// Grid positions belong to slots, never to relationships, source packages
// or the label currently occupying a slot. Wrap whole groups on narrow screens.
const grids = {
  algebra: [{ slots: { Semigroup: [0, 0], Monoid: [0, 1] } }],
  functor: [
    {
      slots: {
        Functor: [0.5, 0],
        Alt: [0, 1],
        Apply: [1, 1],
        Plus: [0, 2],
        Applicative: [1, 2],
        Alternative: [0.5, 3],
      },
      compact: { Alternative: [0, 3] },
    },
    {
      origin: [2.08, 0],
      wrap: [1, 2],
      slots: { Foldable: [1, 0], Traversable: [0, 1], Foldable1: [1, 1], Traversable1: [0.5, 2] },
    },
    {
      origin: [4.16, 0],
      wrap: [0, 5],
      slots: {
        Contravariant: [0.5, 0],
        Divise: [0, 1],
        Decide: [1, 1],
        Divisible: [0, 2],
        Conclude: [1, 2],
        Decidable: [0.5, 3],
      },
      compact: {
        Contravariant: [1, 0],
        Decide: [2, 1],
        Divisible: [1, 1],
        Conclude: [2, 2],
        Decidable: [1, 2],
      },
    },
  ],
  composition: [
    {
      slots: {
        Functor: [1.5, 0],
        Applicative: [0.55, 1],
        Apply: [2, 1],
        Extend: [3, 1],
        Alternative: [0, 2],
        Monad: [1, 2],
        Bind: [2, 2],
        Comonad: [3, 2],
      },
      compact: {
        Functor: [1, 0],
        Applicative: [0, 1],
        Apply: [1, 1],
        Extend: [2, 1],
        Monad: [0.7, 3],
        Bind: [1, 2],
        Comonad: [2, 2],
      },
    },
    {
      origin: [0, 3],
      wrap: [0, 4],
      slots: { MonadPlus: [0, 0], MonadFail: [1, 0], MonadFix: [2, 0], MonadZip: [3, 0] },
      compact: { MonadZip: [1.5, 1] },
    },
  ],
  profunctor: [
    {
      origin: [2.4, 0],
      wrap: [0, 0],
      slots: {
        Profunctor: [0, 0],
        Functor: [1.7, 0],
        Bifoldable: [0.7, 1],
        Bifunctor: [1.7, 1],
        Bitraversable: [1.2, 2],
      },
    },
    {
      origin: [0, 0],
      wrap: [0, 3],
      slots: {
        Semigroupoid: [1.15, 0],
        Category: [1.15, 1],
        Arrow: [1.15, 2],
        ArrowZero: [0, 3],
        ArrowChoice: [1, 3],
        ArrowApply: [2, 3],
        ArrowLoop: [3, 3],
        ArrowPlus: [0, 4],
      },
      compact: { ArrowLoop: [1.5, 4] },
    },
  ],
}
export const nodeH = 64
export function nodeW(slot) {
  return Math.max(144, slot.length * 10 + 24, slot === 'Divisible' || slot === 'Comonad' ? 162 : 0)
}

export function compactLayout(page, width, height) {
  return width < (page.id === 'functor' ? 765 : 675) && height > width * 0.78
}

export function layoutFor(page, compact) {
  const dx = compact ? 174 : 187
  const dy = compact ? 99 : 148
  const coords = {}
  for (const group of grids[page.id]) {
    const [ox, oy] = (compact && group.wrap) || group.origin || [0, 0]
    for (const [slot, pos] of Object.entries(group.slots)) {
      const [x, y] = (compact && group.compact?.[slot]) || pos
      coords[slot] = [Math.round((x + ox) * dx) + 90, (y + oy) * dy + 44]
    }
  }
  const w = Math.max(...Object.values(coords).map(([x]) => x)) + (coords.Comonad ? 118 : 90)
  const h = Math.max(...Object.values(coords).map(([, y]) => y)) + 44
  return { coords, w, h, compact }
}

// Cubic segments in plane coordinates. The renderer and the intersection
// tests use the same control points. Long edges use a free lane between ranks.
export function route({ coords, compact }, { from, to }) {
  const [x, y] = coords[from],
    [u, v] = coords[to]
  const sign = Math.sign(u - x)
  if (y === v) {
    const start = [x + (sign * nodeW(from)) / 2, y]
    const end = [u - sign * (nodeW(to) / 2 + 1), v]
    return [start, start, end, end]
  }
  const top = y + nodeH / 2,
    bottom = v - nodeH / 2 - 1
  const mid = (top + bottom) / 2
  const a = x + Math.max(-52, Math.min(52, (u - x) * 0.2))
  const b = u - Math.max(-32, Math.min(32, (u - x) * 0.15))

  if (
    (from === 'Functor' && to === 'Applicative' && coords.Alt) ||
    (from === 'Contravariant' && to === 'Divisible' && !compact)
  ) {
    const lane = (coords[to === 'Applicative' ? 'Alt' : 'Decide'][0] + u) / 2
    const end = u - sign * 40
    return [
      [x, top],
      [x, top + 16],
      [lane, top + 9],
      [lane, top + 29],
      [lane, mid],
      [lane, mid],
      [lane, bottom - 29],
      [lane, bottom - 9],
      [end, bottom - 16],
      [end, bottom],
    ]
  }
  if (from === 'Functor' && to === 'Comonad') {
    const lane = u + nodeW(to) / 2 + 24
    return [
      [x + nodeW(from) / 2, y],
      [lane, y],
      [lane, y],
      [lane, mid],
      [lane, v],
      [lane, v],
      [u + nodeW(to) / 2 + 1, v],
    ]
  }
  if (compact && from === 'Functor' && to === 'Traversable') {
    const lane = u + 87
    return [
      [x + nodeW(from) / 2, y],
      [lane, y],
      [lane, y],
      [lane, top + 60],
      [lane, mid],
      [lane, mid],
      [lane, bottom - 35],
      [lane, bottom - 8],
      [u - 10, bottom - 24],
      [u - 10, bottom],
    ]
  }
  if (compact && from === 'Applicative' && to === 'Monad') {
    const lane = x + 87
    return [
      [x + 30, top],
      [x + 30, top + 17],
      [lane, top + 9],
      [lane, top + 37],
      [lane, bottom - 20],
      [lane, bottom - 12],
      [u - 27, bottom],
    ]
  }
  if (compact && (to === 'ArrowLoop' || to === 'MonadZip')) {
    const lane = u
    const start = x + (to === 'ArrowLoop' ? 2 : 24)
    return [
      [start, top],
      [start, top + 18],
      [lane, top + 10],
      [lane, top + 38],
      [lane, mid],
      [lane, bottom - 20],
      [u, bottom],
    ]
  }
  return [
    [a, top],
    [a, mid],
    [b, mid],
    [b, bottom],
  ]
}

export function pathFor(graph, edge) {
  const [start, ...points] = route(graph, edge)
  return 'M' + start + ' C' + points.join(' ')
}
