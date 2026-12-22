import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'

export function buildFrontend() {
  mkdirSync('dist', { recursive: true })
  for (const asset of [
    'index.html',
    'style.css',
    'mark.svg',
    'app.js',
    'graph.js',
    'data.js',
    'model.js',
    'space.js',
    'surfaces.js',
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
<style>
:root {color-scheme:light dark;font:16px/1.6 system-ui,sans-serif}
body {max-width:48rem;margin:2rem auto;padding:0 1rem}
pre {font: .875rem/1.6 monospace;white-space:pre-wrap;overflow-wrap:anywhere}
a {color:inherit}
</style></head>
<body><a href="./">Functorium</a><h1>Licences</h1>
<pre>${licences[0]}</pre>
<h2>Third-party notices</h2>
<pre>${licences[1]}</pre></body></html>
`,
  )
}

if (import.meta.main) {
  buildFrontend()
  if (process.argv[2] !== '--frontend') {
    const { generateData } = await import('./catalogue.mjs')
    generateData(process.argv[2])
  }
}
