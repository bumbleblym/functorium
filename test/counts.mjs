// Test-only observer. Reuse the page's inflector and the browser's HTML
// parser. The dedicated walk can mark each call, including two identical
// phrases in the same paragraph. Gesture checks must leave the DOM intact.
import {prose} from './markup.js'
import inflect from './pluralize.js'

function install(strict) {
  const issued=[],plain=prose.count,phrases=new Map()
  prose.count=(...args)=>{
    const phrase=plain(...args)
    if(strict)return '\uE000'+issued.push(phrase)+':'+phrase+'\uE001'
    const n=phrase.split(' ')[0]
    if(!phrases.has(n))phrases.set(n,new Set())
    phrases.get(n).add(phrase)
    return phrase
  }
  // Only literal quantities in the site can be authored. Dynamic counts
  // still have to carry the marker of their individual inflection call.
  const authored=new Map()
  function admissible(phrase){
    const [amount,word,...more]=phrase.split(/[- ]/)
    const n=amount.split('–').at(-1)
    // A number can be a value (4 and 6), or govern a compound
    // (2 optional numbers). Do not admit a literal solely on its origin.
    // In “1–2 for each Boolean”, each governs a singular noun.
    // A bare “for” does not by itself establish a value use.
    if(word==='for'){
      const each=more[0]==='each', noun=more[each?1:0]
      return !!noun && inflect(noun,each?1:+n)===noun
    }
    if(!/^(and|or|at|on|by|into|with|in|from|to|as|are|can|give|the|has|using|that|repeated)$/.test(word)){
      const agrees=head=>inflect(head,+n)===head
      if(!agrees(word) && (+n===1 || !more.some(agrees)))return false
    }
    return true
  }
  for(const phrase of /*authored*/[]){
    if(!admissible(phrase))continue
    const key=phrase.split(/[- ]/).slice(0,2).join(' ')
    if(!authored.has(key))authored.set(key,[])
    authored.get(key).push(phrase)
  }
  const labels=['aria-label','aria-description','aria-valuetext','aria-placeholder','aria-roledescription',
    'aria-braillelabel','aria-brailleroledescription','title','placeholder','alt','label','value']
  const errors=new Map()
  let route
  function report(where,problem,sample){
    if(errors.has(problem))return
    const message=(route||location.hash)+' · '+where+' · '+problem+' · '+sample
    errors.set(problem,message)
    if(!strict)console.error('Count audit: '+message)
  }
  function editorial(node){
    if(!strict || node.closest('pre,blockquote,q,svg,.lawQuote,.result,.neighbours,.index'))return
    const text=node.textContent.replace(/\s+/g,' ')
    const fault=(why,s)=>report(node.localName,why+' '+s[0],text.slice(Math.max(0,s.index-33),s.index+55))
    for(const [why,re] of [
      ['Spelled quantity',/\b(?:two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|sixteen)\b/gi],
      ['Spelled unit count',/(?<![.\w])one (?!(?:another|at a time|comes from|operation and then))(?=\w)|\bOne (?=(?:value|operation|position|index|input|list|choice|pair|setting)s?\b)/g],
      ['Internal term',/\b(?:overlay|first success|the point|a point in)\b/gi],
      ['Inline equation',/ (?:=|≡|::) /g],
      ['Separator',/ · /g]
    ])for(const s of text.matchAll(re))fault(why,s)
  }
  function inspect(where,words,element){
    // The spoken shortcut is a key, even when its name is a digit.
    const keys=element?.getAttribute('aria-keyshortcuts')?.split(/\s+/)
    if(keys)words=words.replace(/\bPress (\d+)(?= to\b)/gi,(s,k)=>keys.includes(k)?'Press |':s)
    if(!/\d/.test(words))return
    const copy=words.replace(/\uE000(\d+):([^\uE001]*)\uE001/g,(_,id,phrase)=>{
      if(phrase!==issued[id-1])report(where,'Edited count',phrase)
      return '|'
    }).replace(/\s+/gu,' ')
      .replace(/\b\d+\s*×\s*\d+\b/g,'|')
      .replace(/\b\d{1,2} [A-Z][a-z]+ \d{4}\b/g,d=>Number.isFinite(Date.parse(d+' UTC'))?'|':d)
      .replace(/Copyright \(c\) \d{4}(?:[–-]\d{4})?\b/gi,"|")
      .replace(/\b\d+ to (?=\d)/g,'|')
    let skip=0
    for(const item of copy.matchAll(/(?<![\w.])((?:\d+–)?\d+)\s+(\p{L}+)\b/gu)) {
      const i=item.index
      if(i<skip)continue
      if(/^\d{4}-\d{2}-\d{2}$/.test(copy.slice(i-8,i+2)))continue
      if(!strict){
        const phrase=Array.from(phrases.get(item[1])??[]).find(p=>copy.startsWith(p,i)&&!/[\p{L}]/u.test(copy[i+p.length]??''))
        if(phrase){skip=i+phrase.length;continue}
      }
      if(authored.get(item[0])?.some(p=>{
        const fragment=copy.slice(i,i+p.length+8).replace(/\|([A-Z]\w*)\|/g,'$1')
        return fragment.startsWith(p) && !/[\p{L}]/u.test(fragment[p.length]??'')
      }))continue
      report(where,'Unmarked '+item[0],copy.slice(Math.max(0,i-26),i+44))
    }
  }
  // Maintain text across inline boundaries. Separate independent flow
  // blocks and lines of source. A keyboard shortcut is a label of its own.
  const blocks=/^(?:article|aside|body|br|button|details|div|dd|dt|footer|h[1-6]|header|li|main|nav|option|p|section|summary|td|th|pre|blockquote|svg|title|kbd|data|code)$/
  function scan(root){
    const words=[]
    function visit(node){
      if(node.nodeType===Node.TEXT_NODE){words.push(node.data);return}
      if(node.nodeType!==Node.ELEMENT_NODE||node.localName==='script'||node.localName==='style')return
      const tag=node.localName,block=blocks.test(tag)
      if(strict && node.matches('p,h1,h2,h3,h4,h5,th,td,dd,dt,li,small,.prior,.claim,.findingText summary,article label') && !node.querySelector('pre,blockquote,q,li,p')) editorial(node)
      if(block)words.push('|')
      const start=words.length
      if(node.hasAttributes())for(const attr of node.attributes)
        if(labels.includes(attr.localName))inspect(tag+'@'+attr.localName,attr.value,node)
      for(let el=node.firstChild;el;el=el.nextSibling)visit(el)
      if(tag==='small' && node.parentElement?.localName==='summary')words.splice(start,0,'|')
      if(tag==='pre'||tag==='code'){
        // Literal Haskell results can't be rewritten. Verify agreement in
        // returned strings, and keep argument syntax distinct from prose.
        const code=words.splice(start).join('').replace(/\n/g,'|')
          .replace(/"(\d+) (\p{L}+)"/gu,(s,n,noun)=>inflect(noun,Number(n))===noun?'|':s)
          .replace(/\b\d+ (?=(?:[a-z]s?|then|in|modulo)\b)/g,'|')
        words.push(code)
      }
      if(tag==='q'){
        // Witness values can be referred to literally in the source's
        // explanation. Recognise only tokens present in that evaluation.
        const row=node.closest('[data-support]')
        if(row){
          const values=[...row.querySelectorAll('code')].map(el=>el.textContent).join(' ')
          const quote=words.splice(start).join('').replace(/\b([A-Z]\w*|to) (\d+)(?= (?:before|after|[a-z]+s)\b)/g,(s,prefix,n,i,source)=>{
            const literal=prefix==='to'?values.split(/[, ]+/).includes(n)&&/^(?:before|after)\b/.test(source.slice(i+s.length+1)):values.includes(s)
            return literal?prefix+' |':s
          })
          words.push(quote)
        }
      }
      if(block)words.push('|')
    }
    visit(root)
    inspect(root.localName+'#'+root.id,words.join(''))
  }
  function changed(records){
    const groups=new Set()
    for(const {target,attributeName} of records){
      if(attributeName){
        inspect(target.localName+'@'+attributeName,target.getAttribute(attributeName)??'',target)
        continue
      }
      let node=target.nodeType===Node.TEXT_NODE?target.parentElement:target
      while(node?.parentElement&&!blocks.test(node.localName))node=node.parentElement
      if(node)groups.add(node)
    }
    outer:for(const root of groups){
      for(let p=root.parentElement;p;p=p.parentElement)if(groups.has(p))continue outer
      scan(root)
    }
  }
  const observer=new MutationObserver(changed)
  observer.observe(document,{childList:true,characterData:true,subtree:true,attributeFilter:labels})
  if(document.documentElement)scan(document.documentElement)
  globalThis.countAudit={errors,scan,admissible,flush:()=>changed(observer.takeRecords()),issued,at:hash=>{route=hash}}
}
try { install(globalThis.strictCounts) } catch (error) {
  console.error("Count audit: "+error.stack)
  throw error
}
