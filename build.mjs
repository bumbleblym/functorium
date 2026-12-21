import { execFileSync } from 'node:child_process'
import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'

// Nix supplies the packaged executable. Local development uses the Cabal project.
const generator = process.argv[2]
function exportData(...args) {
  return generator
    ? execFileSync(generator, args)
    : execFileSync('cabal', ['run', '-v0', 'exe:functorium-catalogue', '--', ...args], {
        stdio: ['ignore', 'pipe', 'inherit'],
      })
}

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
  'sheet.js',
  'operations.css',
]) {
  copyFileSync('web/' + asset, 'dist/' + asset)
}
for (const notice of ['LICENSE', 'THIRD_PARTY_NOTICES.txt']) {
  copyFileSync(notice, 'dist/' + notice)
}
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
