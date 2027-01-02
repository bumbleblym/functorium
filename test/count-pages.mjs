// Drive the app's real URL reader and controls inside one browser document.
// Replacing the history entry hundreds of times would hit browser rate limits.
export default async()=>{
  const {navigate}=await import('./app.js')
  const {entries,operations,slices,atlas}=await import('./data.js')
  const {findingViews,locate}=await import('./model.js')
  const {candidates}=await import('./hierarchy.js')
  const {vertices,pairs,charts}=await import('./space.js')
  const {prose}=await import('./markup.js')
  const {flush,errors,issued}=countAudit
  const $=s=>document.querySelector(s),all=s=>[...document.querySelectorAll(s)]
  let hash=location.hash,quotes=0,articles=0,comparisons=0
  const check=(x,msg)=>{if(!x)throw Error(hash+': '+msg)}
  function go(route){
    hash='#'+new URLSearchParams(route)
    countAudit.at(hash)
    const pending=navigate(hash)
    if(pending)return pending.then(flush)
    flush()
  }
  function open(panel){
    panel.open=true
    panel.dispatchEvent(new Event('toggle'))
    flush()
  }

  // Count calls made by the initial render must already have been
  // observed before the walk makes any calls or changes routes.
  check(issued.length > 0 && document.querySelector('.moreMethods summary[aria-label]')?.getAttribute('aria-label').includes('\uE000'),
    'Missing initial count instrumentation')

  // These are literal inputs, so absence from the site cannot reject them.
  const {admissible}=globalThis.countAudit
  check(admissible('1–2 for each Boolean'),'A range can be a length')
  for(const phrase of ['1 for rows','2 for row','2 for each Booleans'])
    check(!admissible(phrase),'Accepted '+phrase)

  // Deliberately change the live DOM. Each mutation must fail independently.
  const fixture=document.createElement('div')
  document.body.append(fixture)
  fixture.innerHTML='<p>'+prose.count(2,'carrier head')+' and '+prose.count(1,'optional Boolean')+'</p>'
  flush()
  check(!errors.size,Array.from(errors.values()).join('\n'))
  for(const bad of ['<p>Four pairings of 2 lists.</p>','<table><tr><td>Choose one index</td></tr></table>',
      '<section><p>A right overlay.</p></section>', '<li>All pairs · tested</li>',
      '<p>Here <code>fmap id ≡ id</code>.</p>', '<p>Here fmap id = id.</p>',
      // Keep both endpoints of an authored range. A different lower
      // bound or a missing bound must not borrow the same suffix.
      '0–2 rows of Booleans', '2 rows of Booleans', '1–2 row of Booleans',
      'all 1 shapes','2 new label','1 label agree','0 labels agrees',
      'Try with 1 rows in the sample.', 'After 2 row, stop.', 'With 1 parallel pairs left',
      '<button aria-keyshortcuts="0" aria-label="Press 0 to fit. 1 rows"></button>',
      '<button><data value="0">1 rows</data> Foundry</button>',
      '<div data-support><code>1</code><q>Up to 1 rows</q></div>',
      '<div data-support><code>Just 1</code><q>Just 1 optional Booleans</q></div>',
      '<pre>-- "1 apples"</pre>', 'Try 1 optional Booleans.', '0–1 rows', '1 to 2 rows', 'of <b>1</b> <small>instance</small> declarations tested',
      'of 1&nbsp;<span>instance declarations</span> tested',prose.count(2,'carrier head')+' and 2 carrier heads',
      prose.count(1,'row').replace('row','rows'),'<span>1</span>&#x020;<em>rows</em>',
      ...['q','blockquote','time','code','pre','title'].map(tag=>'<'+tag+'>1&#00032;optional Booleans</'+tag+'>'),
      ...['aria-label','aria-description','title','alt','placeholder'].map(a=>'<input '+a+'="1&thinsp;rows">')]){
    fixture.innerHTML=bad
    flush()
    check(errors.size,'Accepted '+bad)
    errors.clear()
  }
  fixture.remove()
  $('#searchBtn').click()
  flush()
  check($('#matches').children.length===Object.keys(entries).length+operations.size+candidates.size,'Incomplete search')
  $('#modal').close()
  $('#guide').click()
  flush()
  $('#modal').close()
  for(const system of Object.keys(charts)){
    for(const {id} of vertices){
      go({atlas:id,system})
      check($('#neighbourhood')?.textContent,'Missing neighbours')
    }
    for(const {id,a} of pairs.values()){
      go({atlas:a.id,system,edge:id})
      check($('#comparison').textContent,'Missing edge')
    }
  }
  for(const [slice,t] of slices)if(t.rows)go({slice})
  const ids=Object.keys(entries)
  check($('#canvas').getAttribute('aria-label').endsWith('Press 0 to fit.'),'Missing fit shortcut')
  for(const layer of ['current','proposed']){
    go({orion:'functor',layer})
    for(const selected of [...ids,...candidates.keys()]){
      go({orion:locate(selected).id,selected,layer})
      check($('#details h1 .subject').textContent===selected,'Wrong class '+$('#details h1 .subject').textContent)
      if(layer==='proposed'){
        for(const panel of all('#details [data-readings]'))open(panel)
        for(const button of all('#details .seeQuote')){
          button.click()
          check(button.parentElement.querySelector('.lawQuote blockquote'),'Missing quotation')
          quotes++
          flush()
        }
      }
    }
  }
  $('#guide').click()
  flush()
  $('#modal').close()

  const {bags,members,mixed}=atlas.parallel
  function compare(panel,tests){
    open(panel)
    function choose(side,key){
      const select=panel.querySelector('[data-parallel="'+side+'"]')
      if(select.value===key)return
      select.value=key
      check(select.value===key,'Unselectable '+key)
      select.dispatchEvent(new Event('change',{bubbles:true}))
      flush()
    }
    for(const {left,right} of tests){
      choose('First',left)
      choose('Second',right)
      check(panel.querySelector('.slotAnswers'),'Missing comparison')
      comparisons++
    }
  }
  const seen=new Set()
  for(const op of operations.keys()){
    go({orion:'functor',op})
    check($('#details .operationFocus'),'Missing operation')
    for(const panel of all('#details [data-bag]')){
      const bag=bags[panel.dataset.bag]
      if(seen.has(bag))continue
      compare(panel,bag.pairs)
      seen.add(bag)
    }
  }
  const groups=new Map()
  function group(a,b){
    const key=a+'/'+b
    if(!groups.has(key))groups.set(key,{a,b,tests:[]})
    return groups.get(key)
  }
  for(const row of mixed)group(members[row.left].class,members[row.right].class).tests.push(row)
  for(const {from,to} of atlas.contextGaps)group(from,to)
  const covered=new Set()
  function gemini(a,b,tests){
    go({gemini:1,a,b})
    for(const panel of all('#gemini [data-gap-from]'))open(panel)
    const panel=$('#gemini [data-left-class]')
    if(panel||tests.length)compare(panel,tests)
    covered.add(a)
    covered.add(b)
  }
  for(const {a,b,tests} of groups.values()){
    if(a!==b&&entries[a]&&entries[b])gemini(a,b,tests)
    else if(tests.length){
      // A same-class or proposal-only pair has no two-class Gemini URL.
      // Exercise the same disclosure handler with its two supplier keys.
      const panel=document.createElement('details')
      panel.dataset.leftClass=a
      panel.dataset.rightClass=b
      panel.innerHTML='<div class="slotControls"></div>'
      $('#modal').replaceChildren(panel)
      compare(panel,tests)
    }
  }
  for(const id of ids)if(!covered.has(id))gemini(id,ids.find(k=>k!==id),[])
  check(comparisons===mixed.length+bags.reduce((n,b)=>n+b.pairs.length,0),'Missing parallel pairs')
  for(const frontier of Object.keys(findingViews)){
    await go({frontier})
    const sources=all('#frontier article .prior .sources')
    const inline=s=>getComputedStyle(s).display==='inline' &&
      [...s.querySelectorAll('a')].every(a=>getComputedStyle(a).display==='inline')
    check(sources.length && sources.every(inline),'Known sources left the text flow')
    // Recreate the global column layout that detached credits and commas.
    const first=sources[0]
    first.style.display='flex'
    check(!inline(first),'Missed stacked source links')
    first.style.removeProperty('display')
    if(frontier==='bifrost'){
      const stops=all('#destinations button[data-stop]')
      check(stops.length===all('[data-milestone]').length&&$('#destinations [data-end]:first-child'),'Missing journey destination')
      check(stops.length&&stops.every(b=>b.firstElementChild.textContent===String(+b.dataset.stop+1)),
        'Milestones should have plain ordinals')
    }
    for(const finding of all('#frontier article[data-finding]').map(a=>a.dataset.finding)){
      go({frontier,finding})
      check($('#frontier .single article')?.dataset.finding===finding,'Missing deep link')
      articles++
    }
  }
  flush()
  return {issued:issued.length,quotes,articles,comparisons,errors:[...errors.values()]}
}
