import { defaults } from './preferences.js'

// Homogeneous division maps a spatial fraction to a screen fraction.
// Swap the divisors to invert it for the pointer and light pulses.
function fraction(t, a, b) {
  return (t * b) / ((1 - t) * a + t * b)
}
export function edgeDepth(a, b, s) {
  return a.depth + fraction(s, b.divisor, a.divisor) * (b.depth - a.depth)
}

// A label occupies its vertex's camera-depth plane. Each band paints
// incoming wires, then dots, then names. Merge numerical ties at the
// poles. Marker depth already includes layer scale and chart motion.
export function depthBands(markers, cull = false) {
  const depthKey = (z) => Math.round(z * 1e10) / 1e10
  const planes = [
    ...new Set([...markers.values()].filter((p) => p.opacity).map((p) => depthKey(p.depth))),
  ].sort((a, b) => a - b)
  // A plane cannot change paint order if the entire stroke misses
  // every marker on it. Conservative discs include the widest allowed
  // stroke, selection radius and glyph halo, even for hidden labels that
  // may reappear on hover. Never alter a projected position or hit path.
  const byDepth = new Map()
  if (cull) {
    for (const p of markers.values()) {
      if (!p.opacity) continue
      const z = depthKey(p.depth)
      if (!byDepth.has(z)) byDepth.set(z, [])
      byDepth.get(z).push(p)
    }
  }
  const descending = planes.slice().reverse()
  const rank = (depth) => {
    const z = depthKey(depth)
    const i = planes.findIndex((d) => d >= z)
    return i < 0 ? planes.length : i
  }
  // Camera depth is linear along the spatial segment. After homogeneous
  // division its screen parameter is t*dB / ((1-t)*dA + t*dB).
  function split(a, b, emit) {
    const dx = b.px - a.px,
      dy = b.py - a.py
    const length2 = dx * dx + dy * dy || 1
    function distance2(x, y) {
      const t = Math.max(0, Math.min(1, ((x - a.px) * dx + (y - a.py) * dy) / length2))
      return (a.px + t * dx - x) ** 2 + (a.py + t * dy - y) ** 2
    }
    function overlaps(p) {
      return (
        // At maximum settings a selected dot spans 8 × 19/12 px
        // radially and an inspected stroke adds another 4.75/2 px.
        distance2(p.px, p.py) <= 16 ** 2 ||
        distance2(p.label.x, p.label.y) <= (p.width / 2 + 6) ** 2 + (p.height / 2 + 6) ** 2
      )
    }
    let start = 0,
      depth = a.depth
    function finish(z, end) {
      emit(rank((depth + z) / 2), start, end)
      depth = z
      start = end
    }
    const from = depthKey(a.depth),
      to = depthKey(b.depth)
    const ascending = from < to
    for (const z of ascending ? planes : descending) {
      if (z <= Math.min(from, to) || z >= Math.max(from, to)) continue
      if (cull && !byDepth.get(z).some(overlaps)) continue
      const t = (z - a.depth) / (b.depth - a.depth)
      finish(z, fraction(t, a.divisor, b.divisor))
    }
    finish(b.depth, 1)
  }
  return { rank, split }
}

// Each chart uses the same cyclic, right-handed face winding. A projected
// 4D turn can reverse the solid, so recover the outward sign from the
// centre on every frame, before testing the screen-space winding.
const dot = (a, b) => a.reduce((s, v, i) => s + v * b[i], 0)
const minus = (a, b) => a.map((v, i) => v - b[i])
const cross = ([x, y, z], [a, b, c]) => [y * c - z * b, z * a - x * c, x * b - y * a]
const topology = []
for (const layer of [0, 1])
  for (const side of [0, 1])
    for (let axis = 0; axis < 3; axis++) {
      const base = layer | (side << (3 - axis))
      const u = 8 >> (axis + 1) % 3,
        v = 8 >> (axis + 2) % 3
      topology.push({ layer, side, corners: [base, base | u, base | u | v, base | v] })
    }

export function surfaces(chart, projected) {
  const front = new Set(),
    litEdges = new Set()
  const faces = topology.map(({ layer, side, corners }) => {
    const points = corners.map((i) => projected.get(chart.corners.get(i)))
    const [a, b, , d] = points
    const n = cross(minus(b.view, a.view), minus(d.view, a.view))
    const magnitude = Math.hypot(...n)
    // At zero volume use the positive-volume limit. Ignore collapsed faces.
    const signedVolume = dot(n, a.view)
    const sign = Math.abs(signedVolume) < 1e-12 ? (side ? 1 : -1) : Math.sign(signedVolume)
    const normal = n.map((v) => (sign * v) / (magnitude || 1))
    const area = (b.x - a.x) * (d.y - a.y) - (b.y - a.y) * (d.x - a.x)
    const visible = sign * area < -1e-10
    if (visible)
      corners.forEach((i, j) => {
        front.add(chart.corners.get(i))
        const k = corners[(j + 1) % 4]
        litEdges.add(16 * Math.min(i, k) + Math.max(i, k))
      })
    return { layer, points, visible, normal, depth: points.reduce((z, p) => z + p.depth, 0) / 4 }
  })
  const hidden = (a, b) => {
    const i = chart.slot(a),
      j = chart.slot(b)
    return !litEdges.has(16 * Math.min(i, j) + Math.max(i, j))
  }
  return { faces: faces.sort((a, b) => a.depth - b.depth), front, hidden }
}

export const layerOpacity = (emphasis, prefs) => emphasis + ((1 - emphasis) * prefs.inactive) / 100
const lights = {
  Above: [-0.36, 0.8, 0.48],
  Below: [-0.36, -0.8, 0.48],
  Camera: [0, 0, 1],
  Ambient: [0, 0, 0],
}
// Base albedo and signed diffuse contribution are independent. Neither
// references the viewport background, which can invert separately.
export function tone(normal, prefs, sum, light) {
  const material = prefs.invertMaterial ? 1 - 2 * sum : 1
  const lighting = prefs.invertLighting ? 1 - 2 * sum : 1
  const diffuse = dot(normal, lights[prefs.light])
  const value = 0.5 + (light ? -1 : 1) * (0.2 * material - (prefs.shading / 100) * diffuse * lighting)
  return Math.min(1, Math.max(0, value))
}
// With dense surfaces, reserve the far end of the tonal scale for
// text and wires. Keep full range at the default opacity and below.
// For one face, alpha * range increases monotonically up to 32%.
// Opaque polygons still completely cover the surfaces behind them.
export function extraDensity(alpha) {
  const base = defaults.faceOpacity / 100
  return Math.max(0, (alpha - base) / (1 - base))
}
export function tonalRange(alpha) {
  const extra = extraDensity(alpha)
  return 0.32 / (0.32 + 0.68 * extra)
}
export function paintFaces(polygons, faces, prefs, sum, nested, light, changed = true, canvas) {
  const range = tonalRange(prefs.faceOpacity / 100)
  const coatings = []
  faces.forEach((face, i) => {
    const { points, visible, normal, layer } = face
    const el = polygons[i],
      [p] = points
    const show = (visible || prefs.backfaces) && p.opacity
    const newlyVisible = show && el.style.display === 'none'
    el.style.display = show ? '' : 'none'
    if (!show) return
    const shade = 255 * tone(normal, prefs, sum + (layer - sum) * nested, light)
    const material = 'rgb(' + shade + ' ' + shade + ' ' + shade + ')'
    const fill =
      range === 1 ? material : 'color-mix(in srgb,' + material + ' ' + 100 * range + '%,' + canvas + ')'
    const alpha = (prefs.faceOpacity / 100) * p.opacity * layerOpacity(p.emphasis, prefs)
    el.style.fill = fill
    el.style.fillOpacity = alpha
    if (alpha) coatings.push({ points, fill, alpha })
    if (changed || newlyVisible) {
      const coordinates = points.map((v) => v.px + ',' + v.py).join(' ')
      if (el.getAttribute('points') !== coordinates) el.setAttribute('points', coordinates)
    }
  })
  return coatings
}

// Replay the same translucent faces over the canvas-coloured glyph stroke.
// Reject separated boxes using the face's four half-planes. Only an actual
// boundary needs a clip, in the label's own coordinates. All dimensions
// come from the projection and the existing font measurements.
export function paintHalo(label, box, coatings, width, height) {
  const x = box.x + width / 2, y = box.y + height / 2
  const rx = box.width / 2 + 2, ry = box.height / 2 + 2
  const layers = label.halos ??= []
  let used = 0
  function stroke(fill, alpha, clip) {
    let el = layers[used++]
    if (!el) {
      el = document.createElement('b')
      el.className = 'halo'
      el.setAttribute('aria-hidden', 'true')
      layers.push(el)
    }
    if (!el.parentNode) {
      el.dataset.glyphs = label.firstChild.data
      label.append(el)
    }
    if (el.hidden) el.hidden = false
    if (el.ink !== fill) el.style.color = el.ink = fill
    if (el.alpha !== alpha) el.style.opacity = el.alpha = alpha
    if (el.clip !== clip) el.style.clipPath = el.clip = clip
  }
  stroke('var(--canvas)', 1, '')
  faces: for (const { points, fill, alpha } of coatings) {
    let crossing = false
    for (let j = 0; j < 4; j++) {
      const a = points[j], b = points[(j + 1) % 4], c = points[(j + 2) % 4]
      const dx = b.px - a.px, dy = b.py - a.py
      const sign = Math.sign(dx * (c.py - a.py) - dy * (c.px - a.px))
      const distance = sign * (dx * (y - a.py) - dy * (x - a.px))
      const reach = Math.abs(dx) * ry + Math.abs(dy) * rx
      if (!sign || distance <= -reach) continue faces
      if (distance < reach) crossing = true
    }
    const clip = crossing ? 'polygon(' + points.map(p =>
      (p.px - x + box.width / 2) + 'px ' + (p.py - y + box.height / 2) + 'px'
    ).join(',') + ')' : ''
    stroke(fill, alpha, clip)
  }
  for (; used < layers.length; used++) if (!layers[used].hidden) layers[used].hidden = true
}
