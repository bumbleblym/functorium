import { icon } from './icons.js'
import { esc } from './markup.js'
import {
  adaptive, defaults, exportSettings, fields, groups, overrides, readSettings, serialize, storageKey, valid,
} from './settings.js'

const display = (f, v) => f.fade ? 100 - v : f.diameter ? 2 * v : v
const stored = (f, v) => f.fade ? 100 - v : f.diameter ? v / 2 : v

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
function input(group, key, f) {
  const id = `id="view-${key}" name="${key}" aria-label="${esc(group)}, ${esc(f.label)}"`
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
function group([name, settings]) {
  const rows = Object.entries(settings).map(([key, f]) => {
    const restore = adaptive.has(key) ? icon('reset') + 'Auto' : icon('reset')
    const reset = `<button hidden class="resetField" data-reset="${key}">${restore}</button>`
    const row = adaptive.has(key) ? ' class="adaptive"' : ''
    return `<div${row}><label for="view-${key}">${f.label}</label>${input(name, key, f)}${reset}</div>`
  })
  if (settings.faceOpacity) rows.push(`<p class="samples">
    <button id="previewSum" aria-pressed="false" aria-controls="drawing">Preview Sum</button>
  </p>`)
  if (settings.transitions) rows.push(`<p class="samples">
    <button id="replayEversion" aria-controls="drawing">Replay turn</button>
  </p>`)
  if (settings.propagation) rows.push(`<p class="samples">
    <button id="replayTrace" aria-controls="drawing">Replay trace</button>
  </p>`)
  return `<details><summary>${esc(name)}</summary>${rows.join('')}</details>`
}
export function setupPreferences(refresh, motionQuery) {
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
  const container = $('viewGroups')
  container.innerHTML = Object.entries(groups).map(group).join('')
  const resets = new Map([...container.querySelectorAll('[data-reset]')].map(b => [b.dataset.reset, b]))
  // Share the effective motion policy with every clock, including CSS.
  const reduced = {
    get matches() {
      return prefs.transitions === 'Off' || (prefs.transitions === 'System' && motionQuery.matches)
    },
  }
  // A system motion change can hide controls in several groups.
  // Keep focus in the current group before disabling the active row.
  function setVisible(element, visible) {
    if (!visible && element.contains(document.activeElement))
      element.closest('details').querySelector('input,select').focus({ preventScroll: true })
    element.hidden = !visible
  }
  let nested = false
  function configure(projection) {
    if (projection) nested = projection === 'nested'
    $('view-inner').closest('details').hidden = !nested
    const system = $('view-transitions').querySelector('[value=System]')
    const caption = 'System · ' + (motionQuery.matches ? 'Off' : 'On')
    if (system.textContent !== caption) system.textContent = caption
    const motion = !reduced.matches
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
    setVisible($('replayEversion'), motion && !nested)
    setVisible($('replayTrace'), motion && prefs.propagation)
    for (const [key, visible] of Object.entries(shown)) {
      const control = $('view-' + key)
      setVisible(control.parentElement, visible)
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
    const text = exportSettings(saved)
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
