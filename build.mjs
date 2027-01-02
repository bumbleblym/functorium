import { execFileSync } from 'node:child_process'
import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { allocate, allocateModules } from './web/stations.js'
import { polaris } from './polaris.mjs'
import { anchoredCatalogue } from './web/identities.js'
import { mapTables, mapSignatures, mapClaims, packCredits } from './web/columns.js'

function dictionary() {
  const indices = new Map(), values = []
  function index(value) {
    const key = JSON.stringify(value)
    if (!indices.has(key)) {
      indices.set(key, values.length)
      values.push(value)
    }
    return indices.get(key)
  }
  return { index, values }
}

// An absent property uses -1 so it remains distinct from null, false and an empty string.
function pack(rows) {
  const keys = new Set(rows.flatMap(Object.keys))
  const columns = Object.fromEntries(Array.from(keys, key => {
    const { index, values } = dictionary()
    const indices = rows.map(row => Object.hasOwn(row, key) ? index(row[key]) : -1)
    return [key, { values, indices }]
  }))
  return { size: rows.length, columns }
}

export function buildViews() {
  const { findings, ...wire } = JSON.parse(readFileSync('dist/catalogue.json', 'utf8'))
  // Resolve class links once, before packing. Concepts keep their public
  // keys and the alias needed to reverse this projection exactly.
  const shared = anchoredCatalogue(wire)
  // Adjacent classes share heads, contexts and descriptions. Factor out
  // the public spelling reversibly, including repetitions and no match.
  // Keep dictionary addresses separate from the displayed spelling.
  const rows = []
  const concepts = Object.fromEntries(Object.entries(shared.concepts).map(([owner, concept]) => {
    for (const instance of concept.instances) {
      rows.push({ ...instance, owner, type: instance.type.split(concept.anchor) })
    }
    return [owner, { ...concept, instances: concept.instances.length }]
  }))
  const { index: law, values: lawRefs } = dictionary()
  const views = mapTables(mapClaims({ ...shared, concepts }, law, packCredits), pack)
  const { index, values: signatures } = dictionary()
  const atlas = mapSignatures(views.atlas, index)
  writeFileSync('dist/views.json', JSON.stringify({ ...views, atlas, signatures, lawRefs, instances: pack(rows) }))
  writeFileSync('dist/frontier.json', JSON.stringify(findings))
}

export function buildFrontend() {
  mkdirSync('dist', { recursive: true })
  const assets = [
    'index.html',
    'polaris.css',
    'appearance.js',
    'style.css',
    'mark.svg',
    'app.js',
    'start.js',
    'start-frontier.js',
    'workspace.js',
    'articles.js',
    'atlas.js',
    'atlas.css',
    'icons.js',
    'markup.js',
    'pluralize.js',
    'graph.js',
    'branches.js',
    'data.js',
    'columns.js',
    'identities.js',
    'laws.js',
    'facts.js',
    'model.js',
    'hierarchy.js',
    'findings.js',
    'elevator.js',
    'stations.js',
    'transit.js',
    'questions.js',
    'findings.css',
    'renames.json',
    'space.js',
    'surfaces.js',
    'settings.js',
    'preferences.js',
    'camera.js',
    'labels.js',
    'light.js',
    'study.js',
    'edges.js',
    'operations.js',
    'formula.js',
    'coordinates.js',
    'toggles.js',
    'sheet.js',
    'operations.css',
  ]
  // Keep module boundaries, imports, public names and first-use loading.
  // The pinned transformer only shortens local bindings and whitespace.
  const scripts = []
  for (const asset of assets) {
    if (asset.endsWith('.js')) scripts.push('web/' + asset)
    else copyFileSync('web/' + asset, 'dist/' + asset)
  }
  execFileSync('esbuild', [...scripts, '--outdir=dist', '--minify-whitespace',
    '--minify-identifiers', '--charset=utf8', '--log-level=warning'], { stdio: 'inherit' })
  writeFileSync('dist/polaris.html',polaris(readFileSync('PHILOSOPHY.md','utf8')))
  // Preserve the original files and generate a readable static version
  // from the same texts, including when served from a Pages subdirectory.
  const licences = ['LICENSE', 'THIRD_PARTY_NOTICES.txt'].map((name) => {
    copyFileSync(name, 'dist/' + name)
    return readFileSync(name, 'utf8').replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;')
  })
  writeFileSync(
    'dist/licences.html',
    `<!doctype html>
<html lang="en"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Licences · Functorium</title>
<link rel="icon" href="mark.svg">
<script src="appearance.js"></script>
<link rel="stylesheet" href="style.css">
</head>
<body class="licencesPage"><main><a class="brand" href="./"><img src="mark.svg" width="30" alt="">Functorium</a><h1>Licences</h1>
<h2>MIT</h2>
<pre>${licences[0]}</pre>
<h2>Third-party notices</h2>
<pre>${licences[1]}</pre></main></body></html>
`,
  )
}

// The source reservations record permanent choices, including retired
// slots. Allocate the preview from the same publication as the page.
export function journeyAssets(milestones, rows) {
  return {
    'dist/planets.json': allocate(milestones),
    'dist/modules.json': allocateModules(rows),
  }
}

if (import.meta.main) {
  buildFrontend()
  const { installPublication } = await import('./publication.mjs')
  installPublication()
  buildViews()
  const { journey, inventory } = await import('./dist/findings.js')
  for (const [file, slots] of Object.entries(journeyAssets(journey.milestones, inventory())))
    writeFileSync(file, JSON.stringify(slots, null, 2)+'\n')
  // Rank and route each page once, before publication. Both layers use
  // the same coordinates. The viewport chooses only a density and camera.
  const {pages,unionOf}=await import('./dist/model.js')
  const {unionLayout,pathFor}=await import('./dist/graph.js')
  const layouts={}
  for (const page of pages) {
    layouts[page.id]=[false,true].map(compact=>{
      const layout=unionLayout(page,compact)
      const {coords,w,h,outline}=layout
      const wires=unionOf(page).edges.map(edge=>pathFor(layout,edge))
      return {coords,w,h,outline,compact,wires}
    })
  }
  writeFileSync('dist/orion.json',JSON.stringify(layouts))
}
