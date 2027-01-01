// Pure renderers shared by the graph, the operation study and both comparisons.
import { icon } from './icons.js'
import inflect from './pluralize.js'

// The final word is the head of the phrase. Keep its supplied singular
// spelling. Reversing a plural can be ambiguous (axes, for example).
function countedNoun(noun,one) {
  const head=noun.match(/\p{L}+$/u)?.[0]
  if(!head)throw new TypeError('Expected a singular noun: '+noun)
  const plural=inflect.plural(head)
  if(plural===head && !inflect.isSingular(head))throw new TypeError('Expected a singular noun: '+noun)
  return one?noun:noun.slice(0,-head.length)+plural
}

export const prose = {
  count(n,noun,verb='',part) {
    const one=Number(n)===1
    return (part==null?'':part+' of ')+n+' '+countedNoun(noun,one)+(verb?' '+verb+(one?'s':''):'')
  }
}

// Published observations are immutable. Apply the house style to our
// explanations, never to a source quotation, a method name or a law term.
const digits = {two:2, three:3, four:4, five:5, six:6, seven:7, eight:8, nine:9, ten:10}
export const numerals = text => text
  .replaceAll('point-free equality', 'equality without explicit arguments')
  .replace('supplies one after', 'supplies this identity after')
  .replace('distinguish the two without','distinguish these definitions without')
  .replace('the one assigned after', 'the index assigned after')
  .replace('The product unit is the point of a functor, generalising singleton insertion and repetition.',
    'The product unit inserts a value into the functor, as singleton insertion and repetition do.')
  .replace(/\bone(?= (?:branch|direction|index|key|position|step|total value)\b)|(?<=\b(?:at most|exactly|at least|Identity have) )one\b/g,'1')
  .replace(/\b(?:two|three|four|five|six|seven|eight|nine|ten)\b/gi,word=>digits[word.toLowerCase()])

const conjunction=new Intl.ListFormat('en',{style:'long',type:'conjunction'})
export const list=names=>conjunction.format(names)
export const sentence=s=>/[.!?]$/u.test(s.trim())?s.trim():s.trim()+'.'

export function evidenceText(passes,failures) {
  const clauses=[]
  if(passes) clauses.push('passed for '+prose.count(passes,'carrier'))
  if(failures.length) clauses.push('failed for '+list(failures))
  return clauses.length?sentence('The checks '+list(clauses)):'No carrier was tested.'
}

export function trialDomain({carrier,bound,qualifiers=[],innerLimit}) {
  const extent=typeof bound==='number'?(bound===1?'':'all ')+prose.count(bound,'shape'):bound
  const parts=[extent,...qualifiers]
  if(innerLimit!=null) parts.push('at most '+prose.count(innerLimit,'inner position')+' in total')
  return sentence('For '+carrier+' the test covers '+parts.join(', '))
}

export function shapeRow({domain,cases,samples,failure,difference,prefixes}) {
  const count=prose.count(cases,'case')
  const fields=[trialDomain(domain),'Each input has at most '+prose.count(domain.positionLimit,'input position')+'.',
    failure?'The test found a difference in '+difference+' across '+count+'.':'The results agree in '+count+'.']
  if(samples)fields.push('The test includes '+prose.count(samples,'sampled input')+'.')
  if(prefixes)fields.push('The check stopped early for '+prose.count(prefixes,'output')+'.')
  return '<li>'+esc(fields.join(' '))+'</li>'
}

export const esc = value => String(value)
  .replaceAll('&', '&amp;')
  .replaceAll('<', '&lt;')
  .replaceAll('>', '&gt;')
  .replaceAll('"', '&quot;')

// Editorial citations are plain text. Escape everything except a complete
// HTTPS address explicitly placed between parentheses.
export const referenceText = text => esc(text).replace(/\((https:\/\/[^\s()&]+)\)/g,
  (_,url)=>'(<a href="'+url+'" target="_blank" rel="noopener noreferrer">'+url+'</a>)')

export function testDomain(domain,code) {
  return '<small>'+esc(domain)+'</small>'+(code?'<pre>'+esc(code)+'</pre>':'')
}

export function domainDetails(axes) {
  if (!axes) return ''
  const sizes = axes.map(d=>d.length)
  return '<details class="domain"><summary>Inputs ('+sizes.join(' × ')+')</summary>'+
    axes.map(d=>'<pre>'+esc(d.length?d.join('\n'):'∅')+'</pre>').join('')+'</details>'
}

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

// The printer already knows which declaration each token denotes, including
// operator sections and names that have both a builtin and a method reading.
export function lawMarkup({ spans, identifiers, equation }) {
  return spans.map(run => {
    if (typeof run === 'string') return esc(run)
    const [index, text] = run
    const ref = identifiers[index]
    const owner = ref.class ?? ref.module
    const label = owner ? owner + '.' + ref.name + (ref.instance ? ' at ' + ref.instance : '') : ref.name
    const style = ref.kind === 'builtin' ? ref.constructor === true ? 'typ' : 'builtin' : ref.kind
    return `<span class="${style}" data-ref="${esc(ref.kind)}" title="${esc(label)}">${esc(text)}</span>`
  }).join('')
}

// Store only the links in a folded result. The quotations themselves
// stay in the common reading until the reader opens the disclosure.
export function judgementLinks(refs) {
  if (!refs?.length) return ''
  return '<details class="judgements" data-judgements="'+esc(JSON.stringify(refs))+'"><summary>Source passages</summary></details>'
}

export function judgementList(refs,resolve) {
  function render(ref) {
    const {link,passage,rationale,date}=resolve(ref)
    const origin=link?'<a class="findingSource" href="'+esc(link[1])+'">'+esc(link[0])+' ↗︎</a>':'Functorium · '+esc(date)
    const [address,revision]=ref
    return '<li>'+origin+'<small>Passage <code>'+esc(address)+'</code> · Judgement '+revision+
      '</small><blockquote>'+esc(passage??rationale)+'</blockquote></li>'
  }
  return '<ul>'+refs.map(render).join('')+'</ul>'
}
