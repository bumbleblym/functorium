// Run inside the published page. The browser resolves variables, colour
// spaces, system colours and colour-mix before we composite the layers.
export default async () => {
  const q = selector => document.querySelector(selector)
  const ctx = document.createElement('canvas').getContext('2d', {willReadFrequently: true})
  const colours = new Map()
  function rgba(css) {
    if (!colours.has(css)) {
      ctx.clearRect(0, 0, 1, 1)
      ctx.fillStyle = css
      ctx.fillRect(0, 0, 1, 1)
      colours.set(css, Array.from(ctx.getImageData(0, 0, 1, 1).data, x => x / 255))
    }
    return colours.get(css)
  }
  function over([r,g,b,a], under, opacity) {
    const t = (1 - a) * under[3], alpha = a + t
    if (!alpha) return [0,0,0,0]
    return [...[r,g,b].map((x,i) => (a*x + t*under[i]) / alpha), alpha * opacity]
  }
  function luminance([r,g,b]) {
    const f = x => x <= .04045 ? x/12.92 : ((x+.055)/1.055)**2.4
    return .2126*f(r) + .7152*f(g) + .0722*f(b) + .05
  }
  const style = e => getComputedStyle(e)
  function contrast(e, paint) {
    const colour = e.matches('svg text,svg tspan') ? paint.fill : paint.color
    let ink = rgba(e.matches('svg.ic') ? paint.stroke : colour)
    if (e.matches(':placeholder-shown')) ink = [...ink.slice(0,3), ink[3] * paint.opacity]
    let paper = [0,0,0,0]
    for (let p = e; p; p = p.parentElement) {
      const s = style(p)
      const backing = p.matches('.stops') ? getComputedStyle(p,'::before') : s
      const bg = rgba(backing.backgroundColor)
      // Depth cues change as a label rotates into focus. Check its palette
      // at reading depth, retaining the opacity of the surrounding page.
      const opacity = p.matches('#vertices button, #gizmo span, #nodes button, #destinations [role=option]') ? 1 : +s.opacity
      ink = over(ink, bg, opacity)
      paper = over(paper, bg, opacity)
    }
    if (paper[3] < 1) throw Error('Unresolved background: ' + e.outerHTML.slice(0,140))
    const a = luminance(ink), b = luminance(paper)
    return Math.max(a,b) / Math.min(a,b)
  }

  const controls = 'a[href],button,select,input,textarea,summary,[role=button]'
  function target(e) {
    // Inline links flow with prose. SVG strokes have a separate path probe.
    if (e.matches('svg path') || e.matches('a') && style(e).display === 'inline') return
    // Measure a drawing's rectangular controls at native scale. Its camera
    // can shrink and overlap them. Vertex labels extend the hit box in CSS.
    if (e.matches('#nodes button,#gizmo button,#vertices button')) {
      const extra = getComputedStyle(e,'::before')
      const width = Math.max(e.offsetWidth, parseFloat(extra.width) || 0)
      const height = Math.max(e.offsetHeight, parseFloat(extra.height) || 0)
      if (width < 24 || height < 24) return width+' × '+height+' at native scale'
      return
    }
    // A checkbox's enclosing label is itself a native activation target.
    if (e.matches('input:is([type=checkbox],[type=radio])')) e = e.closest('label') || e
    const {left,top,width,height} = e.getBoundingClientRect()
    if (width < 24 || height < 24) return width.toFixed(1)+' × '+height.toFixed(1)
    const x = left + width/2, y = top + height/2
    if (x < 12 || y < 12 || x > innerWidth-12 || y > innerHeight-12) return
    const hits = (dx,dy) => e.contains(document.elementFromPoint(x+dx,y+dy))
    for (const [dx,dy] of [[0,0],[0,-11.5],[0,11.5],[-11.5,0],[11.5,0]]) {
      if (hits(dx,dy)) continue
      // A row can be halfway through the edge of its scrollport. Its
      // size still counts, but the area outside belongs to another layer.
      for (let p = e.parentElement; p; p = p.parentElement) {
        const s = style(p)
        if (![s.overflowX,s.overflowY].some(v => v==='auto' || v==='scroll')) continue
        const b = p.getBoundingClientRect()
        if (x-12 < b.left+p.clientLeft || x+12 > b.left+p.clientLeft+p.clientWidth ||
            y-12 < b.top+p.clientTop || y+12 > b.top+p.clientTop+p.clientHeight) return
      }
      return 'clipped by '+describe(document.elementFromPoint(x+dx,y+dy))
    }
  }
  function describe(e) {
    return e.localName + (e.id ? '#'+e.id : '') + (e.classList.length ? '.'+[...e.classList].join('.') : '')
  }
  function inspect(root) {
    const issues = []
    let texts = 0, targets = 0
    for (const e of root.querySelectorAll('*')) {
      if (e.matches('script,style,option,title,:disabled') ||
          e.closest('[inert],details:not([open]) > :not(summary)')) continue
      if (e.matches('.stops svg.ic')) {
        const ink = e.getBBox(), paint = style(e)
        if (!ink.width || !ink.height || paint.stroke==='none' ||
            !e.checkVisibility({visibilityProperty:true,opacityProperty:true}))
          issues.push([e,'icon','missing ink'])
        else if (contrast(e,paint) < 3) issues.push([e,'contrast','icon below 3:1'])
        continue
      }
      const control = e.matches(controls)
      const field = e.matches('textarea,input:not([type]),input[type=text],input[type=search]')
      const text = field ? e.value || e.placeholder : e.matches('select') ? e.selectedOptions[0]?.text :
        [...e.childNodes].filter(n => n.nodeType === Node.TEXT_NODE).map(n => n.textContent).join('').trim()
      if (!control && !text || !e.getClientRects().length || style(e).visibility !== 'visible') continue
      let visible = true
      for (let p = e; p; p = p.parentElement) if (!+style(p).opacity) visible = false
      if (control && (visible || style(e).pointerEvents === 'auto' && e.matches('select,input'))) {
        targets++
        const problem = target(e)
        if (problem) issues.push([e, 'target', problem])
      }
      // #equation is a transparent selection layer over the painted formula.
      if (!visible || !text || !parseFloat(style(e).fontSize) || e.matches('#equation')) continue
      texts++
      const paint = field && !e.value ? getComputedStyle(e,'::placeholder') : style(e)
      const ratio = contrast(e, paint)
      if (ratio < 4.5) issues.push([e,'contrast',ratio.toFixed(2)+' for '+text.slice(0,32)])
    }
    return {issues, texts, targets}
  }
  const failures = new Set()
  const frame = () => new Promise(requestAnimationFrame)
  async function sample(name, root = document.body) {
    await document.fonts.ready
    await frame()
    await frame()
    const {issues, texts, targets} = inspect(q('dialog:modal') || root)
    if (!texts || !targets) throw Error('Empty audit: '+name)
    for (const [e,kind,reason] of issues) {
      failures.add([name,describe(e.parentElement),describe(e),kind,reason].join(' '))
    }
  }
  function fault(selector, kind, css) {
    const e = q(selector)
    const before = e.style.cssText
    try {
      e.style.cssText += css
      if (!inspect(e.parentElement).issues.some(([node,k]) => node === e && k === kind))
        throw Error('Missed '+kind+' fault on '+selector)
    } finally {
      e.style.cssText = before
    }
  }
  const pale = 'background:white!important;color:#b8b8b8!important'
  const short = 'height:20px!important;min-height:0!important;padding-block:0!important;overflow:hidden'
  if (q('.licencesPage,.polarisPage')) {
    await sample(q('h1').textContent)
    fault('.brand','target',short)
  } else {
    const {navigate} = await import('./app.js')
    const {findingViews,pages} = await import('./model.js')
    const {slices} = await import('./data.js')
    async function go(hash) {
      await navigate('#'+hash)
      await sample(hash)
    }
    await sample('Atlas')
    fault('#gizmo button','target','width:20px!important')
    for (const d of document.querySelectorAll('#study details')) d.open = true
    await sample('Operation study')
    fault('header.top nav button','contrast',pale)
    fault('header.top nav button','target',short)
    q('#viewToggle').click()
    await sample('Settings')
    for (const d of document.querySelectorAll('#viewGroups details')) d.open = true
    await sample('Settings fields', q('#viewGroups'))
    for (const d of document.querySelectorAll('#viewGroups details')) d.open = false
    q('#viewPaste').click()
    await sample('Import', q('#viewImport'))
    q('#viewCancel').click()
    q('#viewClose').click()
    q('#guide').click()
    await sample('Guide')
    q('#modal').close()
    q('#searchBtn').click()
    await sample('Search')
    q('#modal').close()
    for (const [slice,chart] of slices) if (chart.rows) await go('slice='+slice)
    for (const {id} of pages) await go('orion='+id)
    await go('orion=functor&layer=proposed')
    for (const button of document.querySelectorAll('.orionBar .picker > button')) {
      if (!button.getClientRects().length) continue
      button.click()
      await sample(button.id, document.getElementById(button.getAttribute('aria-controls')))
      button.click()
    }
    q('#key').click()
    await sample('Orion guide')
    q('#modal').close()
    await go('orion=functor&selected=Applicative')
    for (const d of document.querySelectorAll('#details details')) d.open = true
    await sample('Class')
    fault('#details h1 .subject','contrast',pale)
    fault('#details h1 .claim','contrast',pale)
    q('#details .seeQuote').click()
    await sample('Quotation')
    const {initialPoint} = await import('./space.js')
    await go('orion=functor&op='+initialPoint.operation)
    await go('gemini=1')
    fault('#swap','target',short)
    for (const view of Object.keys(findingViews)) {
      await go('frontier='+view)
      fault('.findTabs a','target',short)
      fault('.findTabs a','target','pointer-events:none')
      fault('.findTabs a','contrast',pale)
      if (q('#frontier .begin')) {
        fault('.begin','target',short)
        q('.begin').click()
        await sample(view+' reading')
      }
      // Reach the native select even though only its sibling icon is painted.
      const pill = q('.findDock .stops')
      if (!pill?.querySelector('svg.ic')) throw Error('Missing Frontier control icons')
      for (const control of pill.querySelectorAll(':scope > button, select')) {
        control.focus({preventScroll:true})
        if (control !== document.activeElement || control.tabIndex < 0 || control.closest('[aria-hidden=true]'))
          throw Error('Inaccessible control '+describe(control))
        control.blur()
      }
      fault('.stops svg.ic','icon','visibility:hidden!important')
      fault('.stops svg.ic','contrast','stroke:transparent!important')
      if (q('.findFilter select')) {
        fault('.findFilter select','target',short)
        fault('.findFilter select','target','clip-path:inset(calc(50% - 10px) 0)')
      }
      if (q('.position')) {
        if (q('.openKey')) {
          q('.openKey').click()
          await sample('Key')
          q('.openKey').click()
        }
        q('.position').click()
        await sample(view+' wheel', q('.stopWheel'))
        q('.wheelCancel').click()
      }
      const search = q('.findSearch input')
      search.focus()
      await sample(view+' search', q('.findDock'))
      search.blur()
      const first = q('article[data-finding]').dataset.finding
      await go('frontier='+view+'&finding='+first)
      fault('.findingText h2','contrast',pale)
    }
  }
  return [...failures]
}
