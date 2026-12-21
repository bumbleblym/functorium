import { edgeDepth } from './surfaces.js'

// Reproject every trail from the current endpoints, including during a W turn.
export function makeLights(svg, nodes, inspector) {
  const create = (tag) => document.createElementNS(svg.namespaceURI, tag)
  const group = document.createElement('div')
  group.setAttribute('class', 'lights')
  group.setAttribute('aria-hidden', 'true')
  svg.parentNode.append(group)
  const paths = [],
    pool = []
  function stop() {
    if (!paths.length) return
    group.replaceChildren()
    pool.push(...paths)
    paths.length = 0
    for (const node of nodes.values()) node.style.removeProperty('--power')
    inspector.style.removeProperty('--arrival')
  }
  function pulse() {
    const el = create('g')
    const head = create('circle')
    head.setAttribute('r', 3.5)
    const trail = Array.from({ length: 9 }, (_, i) => {
      const part = create('path')
      part.style.opacity = (9 - i) / 10
      el.append(part)
      return part
    })
    el.append(head)
    const plane = create('svg')
    plane.append(el)
    return { plane, el, head, trail }
  }
  function start({ waves }) {
    waves.forEach((wave, index) => {
      for (const edge of wave) {
        const path = pool.pop() ?? pulse()
        const { el, plane } = path
        el.sourceVisible = undefined
        el.style.opacity = ''
        el.dataset.dim = edge.axis
        group.append(plane)
        paths.push(Object.assign(path, edge, { index }))
      }
    })
  }
  function draw(frame, route, time, chart, order) {
    if (!route) return
    const powers = new Map()
    for (const [op, step] of route.steps) {
      const power = Math.max(0, 1 - Math.abs(time - step) * 2.5)
      const corner = frame.get(op).opacity ? op : chart.flip(op, 3)
      powers.set(corner, Math.max(power, powers.get(corner) ?? 0))
      if (step === route.waves.length) inspector.style.setProperty('--arrival', power)
    }
    for (const [corner, power] of powers) nodes.get(corner).style.setProperty('--power', power)
    for (const { index, from, to, el, head, trail } of paths) {
      const t = time - index
      el.style.display = t < 0 || t > 1.25 ? 'none' : ''
      if (t < 0 || t > 1.25) continue
      const a = frame.get(from),
        b = frame.get(to)
      // Follow the head through the same depth bands as its wire.
      const s = Math.min(1, t)
      const z = a.opacity && b.opacity ? edgeDepth(a, b, s) : a.depth
      el.parentNode.style.zIndex = 3 * order.rank(z) + 1
      // The visible W identity changes physical corners at the crossing.
      // Start a fresh trail there so no streak spans the two faces.
      if (!a.opacity || !b.opacity) {
        if (el.sourceVisible !== !!a.opacity) {
          el.sourceVisible = !!a.opacity
          el.history = []
        }
        const history = el.history
        history.unshift([a.px, a.py])
        history.length = Math.min(10, history.length)
        head.setAttribute('cx', a.px)
        head.setAttribute('cy', a.py)
        trail.forEach((part, i) =>
          part.setAttribute('d', history[i + 1] ? 'M' + history[i] + 'L' + history[i + 1] : ''),
        )
        continue
      }
      const xy = (u) => [a.px + (b.px - a.px) * u, a.py + (b.py - a.py) * u]
      const [x, y] = xy(Math.min(1, t))
      head.setAttribute('cx', x)
      head.setAttribute('cy', y)
      el.style.opacity = Math.min(1, (1.25 - t) * 4)
      trail.forEach((part, i) => {
        const pos = (j) => xy(Math.max(0, Math.min(1, t - 0.035 * j)))
        part.setAttribute('d', 'M' + pos(i) + 'L' + pos(i + 1))
      })
    }
  }
  return { start, draw, stop, fade: (value) => group.style.setProperty('--fade', value) }
}
