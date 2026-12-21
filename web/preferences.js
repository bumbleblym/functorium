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
    faceOpacity: slider('Face opacity', 15),
    shading: slider('Shading strength', 30),
    perspective: slider('Perspective', 6, 30),
    hiddenEdges: choice('Hidden edges', 'Dashed', 'Solid', 'Dashed', 'Hidden'),
    invertBackground: toggle('Background inversion', false),
    invertMaterial: toggle('Material inversion', true),
    invertLighting: toggle('Lighting inversion', true),
  },
  Lighting: {
    light: choice('Light source', 'Above', 'Above', 'Below', 'Camera', 'Ambient'),
    backfaces: toggle('Backface rendering', false),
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
  if (f.options) return f.options.includes(v)
  if (typeof v === 'boolean') return true
  const steps = (v - f.min) / f.step
  return v >= f.min && v <= f.max && Math.abs(steps - Math.round(steps)) < 1e-8
}
export function parseSettings(text) {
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
  for (const [key, value] of Object.entries(data.settings)) {
    if (!Object.hasOwn(fields, key) || !valid(fields[key], value)) throw Error('Invalid view setting: ' + key)
  }
  return { ...defaults, ...data.settings }
}
function input(key, f) {
  const id = 'id="view-' + key + '" name="' + key + '"'
  if (f.options)
    return '<select ' + id + '>' + f.options.map((v) => '<option>' + v + '</option>').join('') + '</select>'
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
    const heading = key === 'invertBackground' ? '<h4>Codomain inversion</h4>' : ''
    return heading + '<div><label for="view-' + key + '">' + f.label + '</label>' + input(key, f) + '</div>'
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
  const panel = $('viewPanel'),
    trigger = $('viewToggle'),
    editor = $('viewJSON'),
    status = $('viewStatus')
  const prefs = { ...defaults }
  try {
    Object.assign(prefs, parseSettings(localStorage.getItem(storageKey)))
  } catch {
    /* Empty, invalid or unavailable browser storage. */
  }
  $('viewGroups').innerHTML = Object.entries(groups).map(group).join('')
  function sync() {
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
  function apply(values, message = '') {
    Object.assign(prefs, values)
    sync()
    status.textContent = message
    try {
      localStorage.setItem(storageKey, serialize(prefs))
    } catch {
      status.textContent = 'Storage unavailable. Changes apply to this tab only.'
    }
    refresh()
  }
  $('viewGroups').oninput = ({ target: t }) => {
    const v = t.type === 'range' ? t.valueAsNumber : t.type === 'checkbox' ? t.checked : t.value
    if (Object.hasOwn(fields, t.name) && valid(fields[t.name], v)) apply({ [t.name]: v })
  }
  function open(show) {
    panel.hidden = !show
    trigger.setAttribute('aria-expanded', show)
    $('viewImport').hidden = true
    status.textContent = ''
    if (show) panel.querySelector('summary').focus({ preventScroll: true })
  }
  trigger.onclick = () => open(panel.hidden)
  $('viewClose').onclick = () => {
    open(false)
    trigger.focus({ preventScroll: true })
  }
  panel.onkeydown = (e) => {
    e.stopPropagation()
    if (e.key === 'Escape') $('viewClose').click()
  }
  document.addEventListener('pointerdown', (e) => {
    if (!panel.hidden && !panel.contains(e.target) && !trigger.contains(e.target)) open(false)
  })
  document.addEventListener('keydown', (e) => {
    if (!panel.hidden && e.key === 'Escape') $('viewClose').click()
  })
  window.addEventListener('hashchange', () => open(false))
  $('viewRestore').onclick = () => {
    $('viewImport').hidden = true
    apply(defaults, 'Defaults restored.')
  }
  function edit(text) {
    $('viewImport').hidden = false
    editor.value = text
    editor.focus()
    editor.select()
  }
  $('viewCopy').onclick = async () => {
    const text = serialize(prefs)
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
      const values = parseSettings(editor.value)
      $('viewCancel').click()
      apply(values, 'Settings imported.')
    } catch (e) {
      status.textContent = e instanceof SyntaxError ? 'Invalid JSON. Check the pasted text.' : e.message
    }
  }
  return prefs
}
