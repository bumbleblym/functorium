import { execFileSync } from 'node:child_process'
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
    'drum.js',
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

// Resolve Cabal's executable once for all four exports. Nix supplies it directly.
export function generateData(generator) {
  if (!generator) {
    const target = 'exe:functorium-catalogue'
    execFileSync('cabal', ['build', '-v0', target], { stdio: 'inherit' })
    generator = execFileSync('cabal', ['list-bin', '-v0', target], { encoding: 'utf8' }).trim()
  }
  const exportData = (...args) => execFileSync(generator, args)
  mkdirSync('dist', { recursive: true })
  writeFileSync('dist/catalogue.json', exportData())
  writeFileSync('dist/operations.json', exportData('--operations'))

  // Display the exact definitions compiled by Cabal.
  const guide = JSON.parse(exportData('--guide'))
  const source = readFileSync('src/Functorium/Constructions.hs', 'utf8')
  guide.snippets = Object.fromEntries(
    [...source.matchAll(/^-- snippet (\w+)\n([\s\S]*?)\n-- end$/gm)].map(([, id, body]) => [id, body]),
  )
  writeFileSync('dist/guide.json', JSON.stringify(guide))
  writeFileSync('dist/comparisons.json', exportData('--comparisons'))
}

if (import.meta.main) {
  buildFrontend()
  generateData(process.argv[2])
}
