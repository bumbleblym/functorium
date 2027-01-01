import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { polaris } from './polaris.mjs'
import { mapTables, mapSignatures } from './web/columns.js'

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
  const { findings, ...shared } = JSON.parse(readFileSync('dist/catalogue.json', 'utf8'))
  // Adjacent classes share heads, contexts and descriptions. Factor out
  // the owner's spelling reversibly, including repetitions and no match.
  const rows = []
  const concepts = Object.fromEntries(Object.entries(shared.concepts).map(([owner, concept]) => {
    for (const instance of concept.instances) {
      rows.push({ ...instance, owner, type: instance.type.split(owner) })
    }
    return [owner, { ...concept, instances: concept.instances.length }]
  }))
  const views = mapTables({ ...shared, concepts }, pack)
  const { index, values: signatures } = dictionary()
  const atlas = mapSignatures(views.atlas, index)
  writeFileSync('dist/views.json', JSON.stringify({ ...views, atlas, signatures, instances: pack(rows) }))
  writeFileSync('dist/frontier.json', JSON.stringify(findings))
}

export function buildFrontend() {
  mkdirSync('dist', { recursive: true })
  for (const asset of [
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
    'laws.js',
    'facts.js',
    'model.js',
    'hierarchy.js',
    'findings.js',
    'elevator.js',
    'stations.js',
    'transit.js',
    'questions.js',
    'planets.json',
    'modules.json',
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
  ]) {
    copyFileSync('web/' + asset, 'dist/' + asset)
  }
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

if (import.meta.main && process.argv[2]==='--planets') {
  const { allocate } = await import('./web/stations.js')
  const { milestones } = JSON.parse(readFileSync('src/Functorium/journey.json','utf8'))
  writeFileSync('web/planets.json', JSON.stringify(allocate(milestones),null,2)+'\n')
} else if (import.meta.main) {
  buildFrontend()
  const { installPublication } = await import('./publication.mjs')
  installPublication()
  buildViews()
  if (process.argv[2]==='--modules') {
    const { allocateModules } = await import('./dist/stations.js')
    const { inventory } = await import('./dist/findings.js')
    writeFileSync('web/modules.json', JSON.stringify(allocateModules(inventory()),null,2)+'\n')
    copyFileSync('web/modules.json','dist/modules.json')
  }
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
