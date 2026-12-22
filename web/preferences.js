import { smoothstep } from './labels.js'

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
const toggle = (label, value) => ({ label, value })
const groups = {
  Appearance: {
    faceOpacity: slider('Face opacity', 18),
    perspective: slider('Perspective', 12, 30),
  },
  'Codomain appearance': {
    background: choice('Background', 'Tint', 'Unchanged', 'Tint', 'Invert'),
    invertMaterial: toggle('Material inversion', true),
    invertLighting: toggle('Lighting inversion', true),
  },
  'Edges and vertices': {
    thickness: slider('Edge thickness', 1.25, 4, 0.5, 0.25, 'px'),
    hiddenEdges: choice('Rear edge style', 'Dashed', 'Solid', 'Dashed', 'Hidden'),
    hiddenOpacity: slider('Rear edge opacity', 35),
    radius: slider('Vertex radius', 3, 8, 1, 0.5, 'px'),
    vertexStyle: choice('Vertex style', 'Filled', 'Filled', 'Hollow', 'By codomain'),
    accent: { label: 'Selection accent colour', value: '#6342c6', color: true },
  },
  Labels: {
    labels: choice('Visibility', 'All', 'All', 'Front', 'Selected', 'None'),
    rearOpacity: slider('Rear label opacity', 32),
    offset: slider('Label offset', 9, 24, 0, 1, 'px'),
    labelSize: choice('Label size', 'Medium', 'Small', 'Medium', 'Large'),
  },
  Compass: {
    compass: choice('Mode', 'Auto', 'Auto', 'Full', 'Lines only', 'Hidden'),
    compassSize: slider('Compass size', 100, 135, 60, 5),
  },
  'Nested cubes': {
    inner: slider('Inner cube scale', 46, 90, 10),
    inactive: slider('Inactive geometry opacity', 14),
    bridges: choice('Connecting edge style', 'Dashed', 'Solid', 'Dashed', 'Hidden'),
    bridgeOpacity: slider('Connecting edge opacity', 20),
  },
  Lighting: {
    light: choice('Light source', 'Above', 'Above', 'Below', 'Camera', 'Ambient'),
    shading: slider('Shading strength', 0),
    backfaces: toggle('Backface rendering', false),
  },
  'Motion and interaction': {
    lock: toggle('Vertical lock', true),
    sensitivity: slider('Rotation sensitivity', 1, 3, 0.25, 0.25, '×'),
    inertia: toggle('Rotation inertia', false),
    speed: slider('Animation speed', 1, 3, 0.25, 0.25, '×'),
    eversion: slider('Eversion perspective strength', 25, 50, 0),
    propagation: toggle('Edge light propagation', true),
    transitions: choice('Transition animations', 'System', 'System', 'On', 'Off'),
  },
}
const fields = Object.assign({}, ...Object.values(groups))
export const defaults = Object.freeze(
  Object.fromEntries(Object.entries(fields).map(([key, f]) => [key, f.value])),
)
export const storageKey = 'functorium.view.v1'
export const serialize = (settings) => JSON.stringify({ version: 1, settings }, null, 2)
function valid(f, v) {
  if (typeof f.value !== typeof v) return false
  if (f.color) return /^#[0-9a-f]{6}$/i.test(v)
  if (f.options) return f.options.includes(v)
  if (typeof v === 'boolean') return true
  const steps = (v - f.min) / f.step
  return v >= f.min && v <= f.max && Math.abs(steps - Math.round(steps)) < 1e-8
}
function readSettings(text) {
  const data = JSON.parse(text)
  if (
    data?.version !== 1 ||
    Object.keys(data).length !== 2 ||
    !data.settings ||
    typeof data.settings !== 'object' ||
    Array.isArray(data.settings) ||
    !Object.keys(data.settings).length
  )
    throw Error('Expected a version 1 settings object.')
  // Earlier v1 exports stored a boolean. Preserve explicit choices,
  // including false, and reject ambiguous imports.
  const { settings } = data
  if (Object.hasOwn(settings, 'invertBackground')) {
    if (typeof settings.invertBackground !== 'boolean' || Object.hasOwn(settings, 'background'))
      throw Error('Invalid background settings.')
    settings.background = settings.invertBackground ? 'Invert' : 'Unchanged'
    delete settings.invertBackground
  }
  for (const [key, value] of Object.entries(settings)) {
    if (!Object.hasOwn(fields, key) || !valid(fields[key], value)) throw Error('Invalid view setting: ' + key)
  }
  return settings
}
export function parseSettings(text) {
  return { ...defaults, ...readSettings(text) }
}
// Mix the two viewport colours in sRGB. Sum is a continuous layer
// fraction in both projections, independent of the label exchange.
export function canvasBrightness(background, light, sum) {
  const mix = background === 'Tint' ? 0.05 * sum : background === 'Invert' ? smoothstep(0.28, 0.72, sum) : 0
  return light ? 1 - mix : mix
}
// Retain the chosen hue. Mix towards the high-contrast pole when
// necessary, including during a background reversal.
export function accentOn(hex, brightness) {
  const linear = (v) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4)
  const bg = linear((17 + 238 * brightness) / 255)
  const pole = bg > 0.179 ? 0 : 255
  if (hex === defaults.accent && brightness <= 0.05) return '#b19aff'
  const rgb = hex
    .slice(1)
    .match(/../g)
    .map((v) => parseInt(v, 16))
  for (let i = 0; i <= 32; i++) {
    const mix = rgb.map((v) => Math.round((v * (32 - i) + pole * i) / 32))
    const lum = mix.reduce((sum, v, c) => sum + linear(v / 255) * [0.2126, 0.7152, 0.0722][c], 0)
    if ((Math.max(lum, bg) + 0.05) / (Math.min(lum, bg) + 0.05) >= 4.5) return 'rgb(' + mix.join(' ') + ')'
  }
  return pole ? 'white' : 'black'
}
function input(key, f) {
  const id = 'id="view-' + key + '" name="' + key + '"'
  if (f.color) return '<input ' + id + ' type="color">'
  if (f.options)
    return (
      '<select ' +
      id +
      '>' +
      f.options
        .map((v) => '<option value="' + v + '">' + (v === 'Front' ? 'Visible faces' : v) + '</option>')
        .join('') +
      '</select>'
    )
  if (typeof f.value === 'boolean') return '<input ' + id + ' type="checkbox">'
  return (
    '<input ' +
    id +
    ' type="range" min="' +
    f.min +
    '" max="' +
    f.max +
    '" step="' +
    f.step +
    '"><output for="view-' +
    key +
    '"></output>'
  )
}
function group([name, settings]) {
  const rows = Object.entries(settings).map(([key, f]) => {
    return '<div><label for="view-' + key + '">' + f.label + '</label>' + input(key, f) + '</div>'
  })
  return (
    '<details ' +
    (name === 'Appearance' ? 'open' : '') +
    '><summary>' +
    name +
    '</summary>' +
    rows.join('') +
    '</details>'
  )
}
export function setupPreferences(refresh) {
  const $ = (id) => document.getElementById(id)
  const editor = $('viewJSON'),
    status = $('viewStatus')
  // Omitted percentages follow the theme and measured diagram. A saved
  // value, even if it matches a previous default, always stays literal.
  let saved = {}
  try {
    saved = readSettings(localStorage.getItem(storageKey))
  } catch {
    /* Empty, invalid or unavailable browser storage. */
  }
  const faceDefault = () => document.documentElement.classList.contains('light') ? 12 : defaults.faceOpacity
  const automatic = { faceOpacity: faceDefault(), inner: defaults.inner }
  const prefs = { ...defaults, ...automatic, ...saved }
  const exportView = () => serialize({ ...prefs, faceOpacity: saved.faceOpacity, inner: saved.inner })
  $('viewGroups').innerHTML = Object.entries(groups).map(group).join('')
  let nested = false
  function configure(projection) {
    if (projection) nested = projection === 'nested'
    $('view-inner').closest('details').hidden = !nested
    const noFaces = prefs.faceOpacity === 0
    const ambient = prefs.light === 'Ambient'
    const noLabels = prefs.labels === 'None'
    const noMotion = prefs.transitions === 'Off'
    const disabled = {
      invertMaterial: noFaces,
      invertLighting: noFaces || ambient || !prefs.shading,
      hiddenOpacity: prefs.hiddenEdges === 'Hidden',
      rearOpacity: noLabels || prefs.labels === 'Selected',
      offset: noLabels,
      labelSize: noLabels,
      compassSize: prefs.compass === 'Hidden',
      bridgeOpacity: prefs.bridges === 'Hidden',
      light: noFaces || !prefs.shading,
      shading: noFaces,
      backfaces: noFaces,
      speed: noMotion,
      inertia: noMotion,
      propagation: noMotion,
      eversion: noMotion || nested,
    }
    for (const [key, value] of Object.entries(disabled)) $('view-' + key).disabled = value
  }
  function sync() {
    configure()
    for (const [key, value] of Object.entries(prefs)) {
      const control = $('view-' + key)
      if (control.type === 'checkbox') control.checked = value
      else control.value = value
      if (control.type === 'range') {
        const text = value + fields[key].unit
        control.nextElementSibling.value = text
        control.setAttribute('aria-valuetext', text)
      }
    }
  }
  sync()
  function updateDefault(key, value) {
    automatic[key] = value
    if (Object.hasOwn(saved, key) || prefs[key] === value) return
    prefs[key] = value
    sync()
  }
  function apply(values, message = '', replace = false) {
    saved = replace ? values : { ...saved, ...values }
    Object.assign(prefs, defaults, automatic, saved)
    sync()
    status.textContent = message
    try {
      localStorage.setItem(storageKey, exportView())
    } catch {
      status.textContent = 'Storage unavailable. Changes apply to this tab only.'
    }
    refresh()
  }
  $('viewGroups').oninput = ({ target: t }) => {
    const v = t.type === 'range' ? t.valueAsNumber : t.type === 'checkbox' ? t.checked : t.value
    if (Object.hasOwn(fields, t.name) && valid(fields[t.name], v)) apply({ [t.name]: v })
  }
  $('viewRestore').onclick = () => {
    $('viewImport').hidden = true
    apply({}, 'Defaults restored.', true)
  }
  function edit(text) {
    $('viewImport').hidden = false
    editor.value = text
    editor.focus()
    editor.select()
  }
  $('viewCopy').onclick = async () => {
    const text = exportView()
    try {
      await navigator.clipboard.writeText(text)
      status.textContent = 'Settings copied.'
    } catch {
      edit(text)
      status.textContent = 'Copy the selected JSON.'
    }
  }
  $('viewPaste').onclick = () => {
    status.textContent = ''
    edit('')
  }
  $('viewCancel').onclick = () => {
    $('viewImport').hidden = true
    status.textContent = ''
    $('viewPaste').focus()
  }
  $('viewApply').onclick = () => {
    try {
      const values = readSettings(editor.value)
      $('viewCancel').click()
      apply(values, 'Settings imported.', true)
    } catch (e) {
      status.textContent = e instanceof SyntaxError ? 'Invalid JSON. Check the pasted text.' : e.message
    }
  }
  return {
    prefs,
    configure,
    appearanceChanged: () => updateDefault('faceOpacity', faceDefault()),
    setInnerDefault: value => updateDefault('inner', value),
  }
}
