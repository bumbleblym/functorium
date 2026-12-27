// Derive the release archive and pin from the same checked catalogue.
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { gzipSync } from 'node:zlib'
import { files, sha256 } from './publication.mjs'
import { semanticHash } from './test/semantic-hash.mjs'

const [directory,output] = process.argv.slice(2)
const semantic = semanticHash(directory + '/catalogue.json')
const data = Object.fromEntries(files.map(file => [file, readFileSync(directory + '/' + file, 'utf8')]))
const bytes = Buffer.from(JSON.stringify(data))
mkdirSync(output, { recursive: true })
const published = output + '/export.json'
writeFileSync(published + '.gz', gzipSync(bytes, { level: 9 }))
writeFileSync(published, JSON.stringify({ sha256: sha256(bytes), semantic }, null, 2) + '\n')
