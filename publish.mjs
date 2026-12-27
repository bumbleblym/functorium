// Publish the four downloads together. Only this release step changes the web pin.
import { strict as assert } from 'node:assert'
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { gzipSync } from 'node:zlib'
import { files, published, sha256 } from './snapshot.mjs'
import { semanticHash } from './test/semantic-hash.mjs'

const [directory] = process.argv.slice(2)
assert(directory, 'Usage: node publish.mjs <catalogue output directory>')
const semantic = semanticHash(directory + '/catalogue.json')
assert.equal(semantic, readFileSync('test/catalogue.sha256', 'utf8').trim(), 'Unreviewed catalogue')
const data = Object.fromEntries(files.map(file => [file, readFileSync(directory + '/' + file, 'utf8')]))
const bytes = gzipSync(JSON.stringify(data), { level: 9 })
mkdirSync('published', { recursive: true })
writeFileSync(published + '.gz', bytes)
writeFileSync(published, JSON.stringify({ sha256: sha256(bytes), semantic }, null, 2) + '\n')
