import { execFileSync } from 'node:child_process'
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'

// Produce all four downloads from the same binary, outside the site build.
function generateData(generator, constructions) {
  const exportData = (...args) => execFileSync(generator, args, { maxBuffer: Infinity })
  mkdirSync('dist', { recursive: true })
  const catalogue = exportData()
  writeFileSync('dist/catalogue.json', catalogue)
  // Preserve the standalone downloads as projections of the same atlas.
  const { slices, pairs, interactions, parallel, roundTripCases } = JSON.parse(catalogue).atlas
  const cells = slices.find(s => s.id === 'cube').cells
  const operations = cells.map(({ id, operation, unit, methods, unitMethods, mirror, converse, ...op }) =>
    ({...op,relatedClass:parallel.members[methods[0]]?.class ?? null}))
  writeFileSync('dist/operations.json', JSON.stringify(operations))

  // Display the exact definitions compiled by Cabal.
  const guide = JSON.parse(exportData('--guide'))
  const source = readFileSync(constructions, 'utf8')
  guide.snippets = Object.fromEntries(
    [...source.matchAll(/^-- snippet (\w+)\n([\s\S]*?)\n-- end$/gm)].map(([, id, body]) => [id, body]),
  )
  writeFileSync('dist/guide.json', JSON.stringify(guide))
  writeFileSync('dist/comparisons.json', JSON.stringify({ pairs, interactions, roundTripCases }))
}

if (import.meta.main) generateData(process.argv[2], process.argv[3])
