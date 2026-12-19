import { execFileSync } from 'node:child_process'
import { copyFileSync, mkdirSync, writeFileSync } from 'node:fs'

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
  'camera.js',
  'light.js',
  'operations.js',
  'operations.css',
]) {
  copyFileSync('web/' + asset, 'dist/' + asset)
}
for (const notice of ['LICENSE', 'THIRD_PARTY_NOTICES.txt']) {
  copyFileSync(notice, 'dist/' + notice)
}
writeFileSync('dist/catalogue.json', exportData())
writeFileSync('dist/operations.json', exportData('--operations'))
