import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'

export const frontendOnly = process.env.FUNCTORIUM_FRONTEND_ONLY === '1'
export const metadata = [
  'functorium.cabal', 'cabal.project', 'cabal.project.local', 'cabal.project.freeze',
  'flake.nix', 'flake.lock', 'src/evidence/packages', 'src/evidence/import-modules',
  'src/laws/readings.json', 'src/laws/sources.json', 'src/evidence/exclusions.jsonl', 'src/previous.json', 'web/renames.json',
]

const outputs = ['catalogue', 'operations', 'guide', 'comparisons'].map((name) => 'dist/' + name + '.json')
const stamp = 'dist-newstyle/functorium-exports.sha256'

// Include the outputs so deleting or editing a generated file repairs it.
// The stamp stays outside the site and is written only after a successful export.
function digest(files) {
  const hash = createHash('sha256')
  for (const file of files) hash.update(file).update('\0').update(readFileSync(file)).update('\0')
  return hash.digest('hex')
}

function inputs() {
  const sources = ['src', 'app'].flatMap((dir) =>
    readdirSync(dir, { recursive: true })
      .filter((file) => file.endsWith('.hs'))
      .sort()
      .map((file) => dir + '/' + file),
  )
  return digest(['catalogue.mjs', ...metadata.filter(existsSync), ...sources])
}

// Bind the files we wrote to the inputs from before Cabal started. An edit
// arriving during compilation will therefore trigger a subsequent rebuild.
const fingerprint = (source) => source + ':' + digest(outputs)

// Resolve Cabal's executable once for all four exports. Nix supplies it directly.
export function generateData(generator, constructions = 'src/Functorium/Constructions.hs') {
  // The frontend shell consumes a snapshot, even on hosts with Cabal installed.
  if (!generator && frontendOnly) {
    const missing = outputs.filter(file => !existsSync(file))
    if (missing.length)
      throw new Error(`Missing ${missing.join(', ')}. See README.md for the published JSON snapshot.`)
    return
  }
  const sourceKey = generator ? null : inputs()
  if (!generator) {
    if (
      existsSync(stamp) &&
      outputs.every(existsSync) &&
      readFileSync(stamp, 'utf8') === fingerprint(sourceKey)
    )
      return
    console.log('Generating catalogue')
    const target = 'exe:functorium-catalogue'
    const env = { ...process.env, PATH: process.env.FUNCTORIUM_CABAL_PATH ?? process.env.PATH }
    execFileSync('cabal', ['build', '-v0', target], { env, stdio: 'inherit' })
    generator = execFileSync('cabal', ['list-bin', '-v0', target], { env, encoding: 'utf8' }).trim()
  }
  const exportData = (...args) => execFileSync(generator, args, { maxBuffer: Infinity })
  mkdirSync('dist', { recursive: true })
  const catalogue = exportData()
  writeFileSync('dist/catalogue.json', catalogue)
  // Preserve the standalone downloads as projections of the same atlas.
  const { slices, pairs, interactions, statuses, missingComparison, disagreements, roundTripCases } = JSON.parse(catalogue).atlas
  const cells = slices.find(s => s.id === 'cube').cells
  const operations = cells.map(({ id, operation, unit, providers, unitProviders, mirror, converse, ...op }) => op)
  writeFileSync('dist/operations.json', JSON.stringify(operations))

  // Display the exact definitions compiled by Cabal.
  const guide = JSON.parse(exportData('--guide'))
  const source = readFileSync(constructions, 'utf8')
  guide.snippets = Object.fromEntries(
    [...source.matchAll(/^-- snippet (\w+)\n([\s\S]*?)\n-- end$/gm)].map(([, id, body]) => [id, body]),
  )
  writeFileSync('dist/guide.json', JSON.stringify(guide))
  writeFileSync('dist/comparisons.json', JSON.stringify({ pairs, interactions, statuses, missingComparison, disagreements, roundTripCases }))
  if (sourceKey) {
    mkdirSync('dist-newstyle', { recursive: true })
    writeFileSync(stamp, fingerprint(sourceKey))
  }
}

if (import.meta.main) generateData(process.argv[2], process.argv[3])
