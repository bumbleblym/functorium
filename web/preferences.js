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
// Express attenuation as fade and dot size as diameter. Keep v1 storage
// and the renderer in opacity and radius units.
const fade = (label, value) => ({ ...slider(label, value), fade: true })
const edgeStyle = label => choice(label, 'Dashed', 'Dashed', 'Solid', 'Hidden')
const groups = {
  Labels: {
    labels: choice('Show', 'All', 'All', 'Front', 'Selected', 'None'),
    labelSize: choice('Size', 'Medium', 'Small', 'Medium', 'Large'),
    rearOpacity: fade('Rear fade', 50),
  },
  Vertices: {
    radius: { ...slider('Size', 3, 8, 1, 0.5, 'px'), diameter: true },
    accent: { label: 'Selection colour', value: '#6342c6', color: true },
  },
  Edges: {
    thickness: slider('Width', 1.25, 4, 0.5, 0.25, 'px'),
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
    propagation: toggle('Trace selection', true),
  },
  'Nested cubes': {
    inner: slider('Inner size', 46, 90, 10),
    inactive: fade('Inactive fade', 14),
    bridges: edgeStyle('Connectors'),
    bridgeOpacity: fade('Connector fade', 20),
  },
}
// Recognise retired controls only when validating older snapshots. Never
// apply a preference that the user can no longer see or reset.
const retired = {
  backfaces: toggle('', false),
  lock: toggle('', true),
  inertia: toggle('', false),
  vertexStyle: choice('', 'Filled', 'Filled', 'Hollow', 'By codomain'),
  offset: slider('', 9, 24),
  background: choice('', 'Tint', 'Unchanged', 'Tint', 'Invert'),
  invertBackground: toggle('', false),
  invertMaterial: toggle('', true),
  invertLighting: toggle('', true),
  eversion: slider('', 25, 50),
}
const display = (f, v) => f.fade ? 100 - v : f.diameter ? 2 * v : v
const stored = (f, v) => f.fade ? 100 - v : f.diameter ? v / 2 : v
const fields = Object.assign({}, ...Object.values(groups))
export const defaults = Object.freeze(
  Object.fromEntries(Object.entries(fields).map(([key, f]) => [key, f.value])),
)
// Fixed settings equal to their default carry no additional information.
// Older full snapshots may contain a percentage the user never touched.
// Its presence cannot establish intent, so keep it until explicitly reset.
const adaptive = new Set(['faceOpacity', 'inner'])
function overrides(values) {
  return Object.fromEntries(Object.entries(values).filter(
    ([key, value]) => adaptive.has(key) || value !== defaults[key],
  ))
}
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
  const { settings } = data
  if (Object.hasOwn(settings, 'invertBackground') && Object.hasOwn(settings, 'background'))
    throw Error('Invalid background settings.')
  for (const [key, value] of Object.entries(settings)) {
    const legacy = Object.hasOwn(retired, key)
    const field = legacy ? retired[key] : Object.hasOwn(fields, key) && fields[key]
    if (key === 'light' && value === 'Ambient') continue
    if (!field || !valid(field, value)) throw Error('Invalid view setting: ' + key)
    if (legacy) delete settings[key]
  }
  // Ambient had no directional component, even with nonzero shading.
  if (settings.light === 'Ambient') {
    settings.shading = 0
    delete settings.light
  }
  return overrides(settings)
}
export function parseSettings(text) {
  return { ...defaults, ...readSettings(text) }
}
// Sum tints the stage without switching its colour scheme.
export function canvasBrightness(light, sum) {
  const tint = 0.05 * sum
  return light ? 1 - tint : tint
}
// Keep the selection readable on both canvas colours.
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
    display(f, f.fade ? f.max : f.min) +
    '" max="' +
    display(f, f.fade ? f.min : f.max) +
    '" step="' +
    (f.diameter ? 2 * f.step : f.step) +
    '"><output for="view-' +
    key +
    '"></output>'
  )
}
function group([name, settings], icon) {
  const rows = Object.entries(settings).map(([key, f]) => {
    const restore = adaptive.has(key) ? icon('reset') + 'Auto' : icon('reset')
    const reset = `<button hidden class="resetField" data-reset="${key}">${restore}</button>`
    const row = adaptive.has(key) ? ' class="adaptive"' : ''
    return `<div${row}><label for="view-${key}">${f.label}</label>${input(key, f)}${reset}</div>`
  })
  if (settings.faceOpacity) rows.push(`<p class="samples">
    <button id="previewSum" aria-pressed="false" aria-controls="drawing">Preview Sum</button>
  </p>`)
  if (settings.transitions) rows.push(`<p class="samples">
    <button id="replayEversion" aria-controls="drawing">Replay turn</button>
    <button id="replayTrace" aria-controls="drawing">Replay trace</button>
  </p>`)
  return `<details><summary>${name}</summary>${rows.join('')}</details>`
}
export function setupPreferences(refresh, icon, motionQuery) {
  const $ = (id) => document.getElementById(id)
  const editor = $('viewJSON'),
    status = $('viewStatus')
  let saved = {}
  try {
    saved = readSettings(localStorage.getItem(storageKey))
  } catch {
    /* Empty, invalid or unavailable browser storage. */
  }
  const faceDefault = () => document.documentElement.classList.contains('light') ? 12 : defaults.faceOpacity
  const automatic = { faceOpacity: faceDefault(), inner: defaults.inner }
  const prefs = { ...defaults, ...automatic, ...saved }
  // Keep a full portable v1 snapshot for older readers, which require a
  // nonempty object. Local storage needs only the actual overrides.
  function exportView() {
    const snapshot = { ...defaults, ...saved }
    for (const key of adaptive) if (!Object.hasOwn(saved, key)) delete snapshot[key]
    return serialize(snapshot)
  }
  const container = $('viewGroups')
  container.innerHTML = Object.entries(groups).map(entry => group(entry, icon)).join('')
  // Repeated captions such as Size are unambiguous outside the group too.
  for (const [name, group] of Object.entries(groups))
    for (const [key, field] of Object.entries(group))
      $('view-' + key).setAttribute('aria-label', name + ', ' + field.label)
  const resets = new Map([...container.querySelectorAll('[data-reset]')].map(b => [b.dataset.reset, b]))
  // Share the effective motion policy with every clock, including CSS.
  const reduced = {
    get matches() {
      return prefs.transitions === 'Off' || (prefs.transitions === 'System' && motionQuery.matches)
    },
  }
  let nested = false
  function configure(projection) {
    if (projection) nested = projection === 'nested'
    $('view-inner').closest('details').hidden = !nested
    const system = $('view-transitions').querySelector('[value=System]')
    const caption = 'System · ' + (motionQuery.matches ? 'Off' : 'On')
    if (system.textContent !== caption) system.textContent = caption
    const motion = !reduced.matches
    // Move focus before disabling a focused input. Browsers may otherwise
    // return it to the document when the system reduces motion.
    const animations = $('view-transitions')
    const active = document.activeElement
    if (!motion && animations.closest('details').contains(active) &&
        (active.closest('.samples') || active.closest('details > div')?.querySelector('#view-speed,#view-propagation')))
      animations.focus({ preventScroll: true })
    const shown = {
      labelSize: prefs.labels !== 'None',
      rearOpacity: prefs.labels === 'All' || prefs.labels === 'Front',
      hiddenOpacity: prefs.hiddenEdges !== 'Hidden',
      shading: prefs.faceOpacity > 0,
      light: prefs.faceOpacity > 0 && prefs.shading > 0,
      compassSize: prefs.compass !== 'Hidden',
      speed: motion,
      propagation: motion,
      bridgeOpacity: prefs.bridges !== 'Hidden',
    }
    $('replayEversion').hidden = !motion || nested
    $('replayTrace').hidden = !motion || !prefs.propagation
    for (const [key, visible] of Object.entries(shown)) {
      const control = $('view-' + key)
      control.parentElement.hidden = !visible
      control.disabled = !visible
    }
  }
  function sync() {
    configure()
    for (const [key, value] of Object.entries(prefs)) {
      const control = $('view-' + key)
      const reset = resets.get(key)
      const modified = Object.hasOwn(saved, key)
      const field = fields[key]
      reset.hidden = !modified
      if (modified) {
        const target = adaptive.has(key) ? 'Auto (' + automatic[key] + field.unit + ')' : 'default'
        reset.title = 'Reset ' + control.getAttribute('aria-label') + ' to ' + target
        reset.setAttribute('aria-label', reset.title)
      }
      if (control.type === 'checkbox') control.checked = value
      else control.value = display(field, value)
      if (control.type === 'range') {
        const text = (adaptive.has(key) && !modified ? 'Auto · ' : '') + control.value + field.unit
        control.nextElementSibling.value = text
        control.setAttribute('aria-valuetext', text)
      }
    }
    for (const section of container.children) {
      const modified = !!section.querySelector('[data-reset]:not([hidden])')
      section.classList.toggle('modified', modified)
      const summary = section.querySelector('summary')
      if (modified) summary.setAttribute('aria-description', 'Modified')
      else summary.removeAttribute('aria-description')
    }
  }
  sync()
  function updateDefault(key, value) {
    if (automatic[key] === value) return
    automatic[key] = value
    if (!Object.hasOwn(saved, key)) prefs[key] = value
    sync()
  }
  function apply(values, message = '') {
    saved = overrides(values)
    Object.assign(prefs, defaults, automatic, saved)
    sync()
    status.textContent = message
    try {
      if (Object.keys(saved).length) localStorage.setItem(storageKey, serialize(saved))
      else localStorage.removeItem(storageKey)
    } catch {
      status.textContent = 'Storage unavailable. Changes apply to this tab only.'
    }
    refresh()
  }
  container.oninput = ({ target: t }) => {
    if (!Object.hasOwn(fields, t.name)) return
    const field = fields[t.name]
    const v = t.type === 'range' ? stored(field, t.valueAsNumber) : t.type === 'checkbox' ? t.checked : t.value
    if (valid(field, v)) apply({ ...saved, [t.name]: v })
  }
  container.addEventListener('click', event => {
    const reset = event.target.closest('[data-reset]')
    if (!reset) return
    const key = reset.dataset.reset
    const remaining = { ...saved }
    delete remaining[key]
    apply(remaining)
    const control = $('view-' + key)
    const heading = $('viewBack').hidden ? control.closest('details').querySelector('summary') : $('sheetHandle')
    ;(control.disabled ? heading : control).focus({ preventScroll: true })
  })
  $('viewRestore').onclick = () => {
    $('viewImport').hidden = true
    apply({}, 'Defaults restored.')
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
      apply(values, 'Settings imported.')
    } catch (e) {
      status.textContent = e instanceof SyntaxError ? 'Invalid JSON. Check the pasted text.' : e.message
    }
  }
  return {
    prefs,
    reduced,
    configure,
    compassChanged(short) {
      const option = $('view-compass').querySelector('[value=Auto]')
      const text = 'Auto · ' + (short ? 'Short' : 'Full')
      if (option.textContent !== text) option.textContent = text
    },
    appearanceChanged: () => updateDefault('faceOpacity', faceDefault()),
    setInnerDefault: value => updateDefault('inner', value),
  }
}
