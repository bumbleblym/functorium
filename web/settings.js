// A single description drives defaults, controls and JSON validation.
// Camera state and catalogue coordinates are deliberately absent.
const slider = (label, value, max = 100, min = 0, step = 1, unit = '%') => ({
  label,
  value,
  max,
  min,
  step,
  unit,
})
const choice = (label, value, ...options) => ({ label, value, options })
// Express attenuation as fade and dot size as diameter. Keep v1 storage
// and the renderer in opacity and radius units.
const fade = (label, value) => ({ ...slider(label, value), fade: true })
const edgeStyle = label => choice(label, 'Dashed', 'Dashed', 'Solid', 'Hidden')
export const groups = {
  Labels: {
    labels: choice('Show', 'All', 'All', 'Front', 'Selected', 'None'),
    labelSize: choice('Size', 'Medium', 'Small', 'Medium', 'Large'),
    rearOpacity: fade('Depth fade', 50),
  },
  Selection: {
    accent: { label: 'Colour', value: '#6342c6', color: true },
    propagation: { label: 'Trace selection', value: true },
  },
  'Vertices & edges': {
    radius: { ...slider('Vertex size', 3, 8, 1, 0.5, 'px'), diameter: true },
    thickness: slider('Edge width', 1.25, 4, 0.5, 0.25, 'px'),
    hiddenEdges: edgeStyle('Rear edges'),
    hiddenOpacity: fade('Rear fade', 35),
  },
  Faces: {
    faceOpacity: slider('Fill', 18),
    shading: slider('Shading', 0),
    light: choice('Light source', 'Above', 'Above', 'Below', 'Camera'),
  },
  Compass: {
    compass: choice('Show', 'Auto', 'Auto', 'Full', 'Lines only', 'Hidden'),
    compassSize: slider('Size', 100, 135, 60, 5),
  },
  Camera: {
    perspective: slider('Perspective', 12, 30),
    sensitivity: slider('Sensitivity', 1, 3, 0.25, 0.25, '×'),
  },
  Motion: {
    transitions: choice('Animations', 'System', 'System', 'On', 'Off'),
    speed: slider('Speed', 1, 3, 0.25, 0.25, '×'),
  },
  'Nested cubes': {
    inner: slider('Inner size', 46, 90, 10),
    inactive: fade('Inactive fade', 14),
    bridges: edgeStyle('Connectors'),
    bridgeOpacity: fade('Connector fade', 20),
  },
}
export const fields = Object.assign({}, ...Object.values(groups))
export const defaults = Object.freeze(
  Object.fromEntries(Object.entries(fields).map(([key, f]) => [key, f.value])),
)
// Fixed settings equal to their default carry no additional information.
// Older full snapshots may contain a percentage the user never touched.
// Its presence cannot establish intent, so keep it until explicitly reset.
export const adaptive = new Set(['faceOpacity', 'inner'])
export function overrides(values) {
  return Object.fromEntries(Object.entries(values).filter(
    ([key, value]) => adaptive.has(key) || value !== defaults[key],
  ))
}
export const storageKey = 'functorium.view.v1'
export const serialize = (settings) => JSON.stringify({ version: 1, settings }, null, 2)
export function valid(f, v) {
  if (typeof f.value !== typeof v) return false
  if (f.color) return /^#[0-9a-f]{6}$/i.test(v)
  if (f.options) return f.options.includes(v)
  if (typeof v === 'boolean') return true
  const steps = (v - f.min) / f.step
  return v >= f.min && v <= f.max && Math.abs(steps - Math.round(steps)) < 1e-8
}

// A portable snapshot includes fixed defaults, but an omitted adaptive
// value must continue to follow the destination's theme or viewport.
export function exportSettings(saved) {
  const snapshot = { ...defaults, ...saved }
  for (const key of adaptive) if (!Object.hasOwn(saved, key)) delete snapshot[key]
  return serialize(snapshot)
}

// Early v1 exports mixed these values with current settings. Validate
// before dropping them so a typo cannot silently reset the whole view.
function retiredField(key, value) {
  switch (key) {
    case 'backfaces':
    case 'lock':
    case 'inertia':
    case 'invertBackground':
    case 'invertMaterial':
    case 'invertLighting':
      return typeof value === 'boolean'
    case 'vertexStyle': return ['Filled', 'Hollow', 'By codomain'].includes(value)
    case 'background': return ['Unchanged', 'Tint', 'Invert'].includes(value)
    case 'offset':
    case 'eversion':
      return Number.isInteger(value) && value >= 0 && value <= (key === 'offset' ? 24 : 50)
    default: return false
  }
}

export function readSettings(text) {
  const record = JSON.parse(text)
  const settings = record?.settings
  if (record?.version !== 1 || Object.keys(record).length !== 2 ||
      !settings || typeof settings !== 'object' || Array.isArray(settings) || !Object.keys(settings).length)
    throw Error('Expected a version 1 settings object.')
  if (Object.hasOwn(settings, 'invertBackground') && Object.hasOwn(settings, 'background'))
    throw Error('Invalid background settings.')

  const current = {}
  for (const [key, value] of Object.entries(settings)) {
    if (key === 'light' && value === 'Ambient') continue
    if (Object.hasOwn(fields, key) && valid(fields[key], value)) current[key] = value
    else if (!retiredField(key, value)) throw Error('Invalid view setting: ' + key)
  }
  // Validate the incoming shading first, whatever the order of the keys.
  if (settings.light === 'Ambient') current.shading = 0
  return overrides(current)
}
