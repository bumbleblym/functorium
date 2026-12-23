// Pure renderers shared by the graph, the operation study and both comparisons.
import { icon } from './icons.js'

export const esc = value => String(value)
  .replaceAll('&', '&amp;')
  .replaceAll('<', '&lt;')
  .replaceAll('>', '&gt;')
  .replaceAll('"', '&quot;')

export const classLabel = id => esc(id).replace(/(?=With[A-Z])|(?<=\.)/g, '<wbr>')
export const fmt = text => esc(text).replace(/`([^`]+)`/g, '<code>$1</code>')

// Classify the source before escaping it so that Haskell operators survive
// as selectable text. Only the spans are markup.
export function highlight(source) {
  const token = /--[^\n]*|"(?:[^"\\]|\\.)*"|'[^']'|\b(?:class|where|forall|if|then|else|let|in|do|import|qualified|as)\b|\b[A-Z]\w*|\b\d+\b|::|=>|->|>>[-=]|<[^\s]*?>|\b[a-zA-Z]\w*(?=\s+::)|\b(?:pure|mempty|empty|zero|return|fmap|join|traverse|traverse1|liftA2|liftF2)\b/g
  let last = 0, html = ''
  for (const match of source.matchAll(token)) {
    const word = match[0]
    const kind = word.startsWith('--') ? 'comment'
      : /^[A-Z]/.test(word) ? 'typ'
      : /^[0-9"']/.test(word) ? 'lit'
      : /^(class|where|forall|if|then|else|let|in|do|import|qualified|as|::|=>|->)$/.test(word) ? 'syn'
      : 'method'
    html += esc(source.slice(last, match.index)) + `<span class="${kind}">${esc(word)}</span>`
    last = match.index + word.length
  }
  return html + esc(source.slice(last))
}

export function copyButton(text, description, id) {
  const label = esc('Copy ' + description)
  const attr = id ? ` id="${id}"` : ''
  return `<button${attr} class="iconBtn copy" data-copy="${esc(text)}" aria-label="${label}" title="${label}">${icon('copy')}</button>`
}

export function codeBlock(source, description, imports = '') {
  const button = imports
    ? copyButton(imports + '\n' + source, description + ' with imports')
    : copyButton(source, description)
  const extra = imports ? `<pre class="imports">${esc(imports)}</pre>` : ''
  return `<div class="snippet">${button}<pre>${highlight(source)}</pre></div>${extra}`
}
