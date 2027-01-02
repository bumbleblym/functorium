import assert from 'node:assert/strict'
import { parseArgs } from 'node:util'
import { charts, vertices } from '../dist/space.js'
import { expressions } from '../dist/formula.js'
import { suite, cases, loadCube } from './playwright.mjs'

// Include both sides of the desktop variance column threshold.
const sizes = ['320x568', '568x320', '402x681', '390x760', '844x390', '1361x900', '1362x900', '1440x900']
const { values } = parseArgs({
  args: process.argv.slice(3),
  options: { viewport: { type: 'string', multiple: true } },
})
const viewports = [...new Set(values.viewport ?? sizes)]
for (const size of viewports) assert.match(size, /^[1-9]\d*x[1-9]\d*$/, 'Expected WIDTHxHEIGHT')

// Read the published chart coordinates independently of the button renderer,
// which chooses its pressed values from the individual operation fields.
assert.equal(Object.keys(charts).length, 2)
assert.equal(vertices.length, 16)
function matrix({ axes, coordinates }) {
  const points = vertices.map(op => {
    const bits = coordinates.get(op)
    const selectors = axes.map(({ choices }, i) => choices[Number(bits[i] > 0)])
    return [op.id, { selectors, name: op.className, equation: expressions(op).join(' → ') }]
  })
  return { expected: Object.fromEntries(points), product: axes[0].choices[0] }
}

function walk({ expected, product }) {
  const $ = s => document.querySelector(s)
  const all = s => [...document.querySelectorAll(s)]
  const box = el => el.getBoundingClientRect()
  const value = n => $('#selectors [data-axis="'+n+'"][aria-pressed=true]').dataset.value
  const layout = () => JSON.stringify(all('#projectionPicker,.current .choice,.tensors .choice,#drawing,.binary svg').map(el => {
    const b = box(el)
    return [b.x,b.y,b.width,b.height].map(x => Math.round(x*100))
  }))
  const before = layout()
  const [dial,peek,tensor] = ['.current .dial','.dial.peek','.tensors .rowLabel'].map($)
  const center = el => box(el).top + box(el).height/2
  const level = (a,b) => Math.abs(center(a)-center(b)) <= 1
  const slide = $('#chartPicker')
  if (!level(dial,$('.current .choice')) || !level(tensor,$('.tensors .choice')) ||
      Math.abs(center(dial)-center(peek)-parseFloat(getComputedStyle(slide).getPropertyValue('--step')))>1 || $('.readout') ||
      !(box(peek).height>0 && box(peek).height<box(dial).height)) return 'row alignment'
  const anchor = box(tensor).left + box(tensor).width/2
  for (const el of [dial,peek,tensor]) {
    const icon = box(el.querySelector('svg')), word = box(el.querySelector('span'))
    if (Math.abs((icon.left+word.right)/2-anchor)>1 ||
        icon.left<box(el).left-1 || word.right>box(el).right+1)
      return 'row centre or clipping '+el.innerText
  }
  if (peek.parentElement === dial.parentElement || all('#chartPicker .dial').length !== 2 ||
      [dial,peek].some(el => (getComputedStyle(el.querySelector('.chartSuffix')).display !== 'none')
        !== (box(slide).width >= 330))) return 'responsive chart names'
  const preview = all('.peek').filter(el => {
    const b = box(el)
    return b.width>0 && document.elementFromPoint(b.x+b.width/2,center(el))?.closest('.peek')===el
  })
  if (preview.length!==1 || preview[0]!==peek) return 'alternate preview'
  const seen = new Set()
  for (let i = 0; i < Object.keys(expected).length; ++i) {
    // A Gray walk visits every vertex by flipping just one axis per step.
    if (i) {
      const axis = Math.log2(i & -i)
      $('#selectors [data-axis="'+axis+'"][aria-pressed=false]').click()
    }
    const name = $('#vertices .chosen')
    const point = expected[name.dataset.point]
    seen.add(name.dataset.point)
    if (!point || point.selectors.some((label, n) => value(n)!==label)) return 'selectors '+name.dataset.point
    const summary = innerWidth===844
    if (layout()!==before || $('#operations').dataset.sheet!==(summary?'preview':'collapsed')) return 'shift or sheet '+name.dataset.point
    if ($('#structureName').textContent!==name.textContent || name.textContent!==point.name) return 'identity'
    if (summary) {
      if ($('#inspector').inert || $('#square').inert || box($('#meaning')).height===0 ||
          box($('#sheet')).top<box($('#selectors')).bottom ||
          $('#sheetHandle').hasAttribute('aria-description')) return 'landscape summary'
    } else if ($('#operations').classList.contains('compact')) {
      const [a,b] = all('.tensors .choice').map(box), arrow = box($('#formulaArrow'))
      const title = box($('#structureName')), eq = box($('#equation'))
      if (Math.abs(arrow.left+arrow.width/2-(a.right+b.left)/2)>1 ||
          Math.abs(title.left-box(tensor).left)>1 || title.right+3>eq.left ||
          eq.bottom>innerHeight || eq.right>innerWidth || eq.top<box($('#sheet')).top)
        return ['handle placement',name.textContent,title,eq,a,b,arrow]
      if ($('#equation').textContent!==point.equation ||
          $('#sheetHandle').getAttribute('aria-description')!==point.equation ||
          !$('#inspector').inert) return 'collapsed expression'
    }
    for (const b of all('#projectionPicker button,[data-axis]')) {
      const caption = b.querySelector('span')
      const active = b.getAttribute('aria-pressed')==='true'
      if (!b.title || b.title !== b.getAttribute('aria-label') || !b.querySelector('svg')) return 'icon '+b.outerHTML
      if (b.hasAttribute('data-projection')) {
        const target = box(b), icon = box(b.querySelector('svg'))
        if (caption || b.textContent.trim() || target.width<34 || target.height<36 ||
            Math.abs(icon.x+icon.width/2-target.x-target.width/2)>1 ||
            [target.left+1,target.right-1,icon.x+icon.width/2].some(
              x => document.elementFromPoint(x,target.y+target.height/2)?.closest('button')!==b))
          return 'projection hit '+b.title
        continue
      }
      if (+getComputedStyle(caption).opacity !== Number(active)) return 'caption '+b.title
      const hit = (x,y) => document.elementFromPoint(x,y)?.closest('button')
      const label = box(caption), target = box(b), cy = target.y+target.height/2
      const icon = box(b.querySelector('svg'))
      if (hit(icon.x+icon.width/2,cy)!==b) return 'icon hit '+b.title
      if (!active && (target.width < 24 || target.height < 34 ||
          [target.left+1,target.right-1].some(x => hit(x,cy)!==b)))
        return 'inactive hit '+b.title+' '+target.width
      if (active && (label.left < target.left+3 || label.right>target.right-3 ||
          [label.left+1,label.right-1,target.left+3,target.right-3].some(x => hit(x,cy)!==b)))
        return 'caption hit or padding '+b.title+' '+[label.left-target.left,target.right-label.right]
      if (active && b.title===product && target.right-label.right <
          Math.min(7, (box(b.parentNode).width-6-label.width)/2-24)-.5)
        return 'Product clearance '+(target.right-label.right)
      const group = b.parentNode, r = box(group)
      const [left,right] = [...group.querySelectorAll('svg')].map(box)
      if (Math.abs(box(caption).x+box(caption).width/2-r.x-r.width/2)>1 ||
          box(caption).x < left.right+1 || box(caption).right > right.x-1) return 'alignment '+b.title+' '+r.width
    }
  }
  if (document.documentElement.scrollHeight > innerHeight+1 || box($('#selectors')).bottom>innerHeight+1) return 'overflow'
  return seen.size
}

async function controls(page, data) {
  // Keep every label in place but change the reported choice. Then remove
  // only the hit target from a visible projection button.
  const button = page.locator('#selectors [data-axis][aria-pressed=true]').first()
  const choice = await button.getAttribute('data-value')
  await button.evaluate(el => { el.dataset.value = 'wrong' })
  assert.match(await page.evaluate(walk, data), /^selectors /)
  await button.evaluate((el, value) => { el.dataset.value = value }, choice)
  const block = await page.addStyleTag({ content: '#projectionPicker button *, #projectionPicker button {pointer-events:none!important}' })
  assert.match(await page.evaluate(walk, data), /^projection hit /)
  await block.evaluate(el => el.remove())
}

await suite(async ({ newPage, url, engine }) => {
  let testedControls = false
  await cases(viewports, async size => {
    const [width, height] = size.split('x').map(Number)
    const page = await newPage({ viewport: { width, height } })
    try {
      for (const projection of ['cube', 'nested']) {
        // A distinct document for each projection keeps the exhaustive
        // matrix below WebKit's history limit. Share only the browser cache.
        await loadCube(page, url + '?coordinates=' + projection + '-' + size)
        assert.equal(await page.locator('[data-projection=cube]').getAttribute('aria-pressed'), 'true')
        const target = page.locator('[data-projection='+projection+']')
        await target.click()
        assert.equal(await target.getAttribute('aria-pressed'), 'true')
        for (const [system, chart] of Object.entries(charts)) {
          const picker = page.locator('#chartPicker')
          if (await picker.getAttribute('data-system') !== system) await page.locator('.current .dial').click()
          assert.equal(await page.locator('.current').getAttribute('data-chart'), system)
          const data = matrix(chart)
          const light = () => page.evaluate(() => document.documentElement.classList.contains('light'))
          for (let theme = 0; theme < 2; ++theme) {
            const wasLight = await light()
            await page.locator('#theme').click()
            assert.equal(await light(), !wasLight)
            if (!testedControls) {
              await controls(page, data)
              testedControls = true
            }
            const seen = await page.evaluate(walk, data)
            assert.equal(seen, vertices.length, [engine, size, projection, system, theme, JSON.stringify(seen)].join(' '))
          }
        }
        assert(await page.evaluate(() => !localStorage.length && !sessionStorage.length))
      }
    } finally {
      await page.close()
    }
  })
})
console.log('Harness finished coordinates-' + process.argv[2])
