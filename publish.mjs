// Derive the release archive and pin from the same checked catalogue.
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { gzipSync } from 'node:zlib'
import { files } from './publication.mjs'
import { guard } from './review/guard.mjs'

const [directory,output] = process.argv.slice(2)
const data = Object.fromEntries(files.map(file => [file, readFileSync(directory + '/' + file, 'utf8')]))
const bytes = Buffer.from(JSON.stringify(data))
mkdirSync(output, { recursive: true })
const published = output + '/export.json'
writeFileSync(published + '.gz', gzipSync(bytes, { level: 9 }))
writeFileSync(published, JSON.stringify(JSON.parse(guard('hash',bytes)), ['sha256','semantic'], 2) + '\n')
