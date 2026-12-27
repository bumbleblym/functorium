import { createHash } from 'node:crypto'
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { semanticHash } from './test/semantic-hash.mjs'

export const files = ['catalogue.json', 'operations.json', 'guide.json', 'comparisons.json']
export const sha256 = bytes => createHash('sha256').update(bytes).digest('hex')
export const published = 'published/export.json'

export function installPublication() {
  const pin = JSON.parse(readFileSync(published))
  const archive = process.env.FUNCTORIUM_EXPORT
  if (!archive) throw Error('Missing FUNCTORIUM_EXPORT. Run in nix develop .#web')
  const bytes = readFileSync(archive)
  if (sha256(bytes) !== pin.sha256) throw Error('Published export SHA-256 mismatch')
  const data = JSON.parse(bytes)
  if (Object.keys(data).length !== files.length || files.some(file => typeof data[file] !== 'string')) throw Error('Incomplete export')
  if (semanticHash(Buffer.from(data['catalogue.json'])) !== pin.semantic)
    throw Error('Catalogue content changed')
  mkdirSync('dist', { recursive: true })
  // The exact pinned download determines the only schema the site reads.
  data['schema.json'] = JSON.stringify(JSON.parse(data['catalogue.json']).schemaVersion)
  for (const file of Object.keys(data)) {
    const path = 'dist/' + file
    if (!existsSync(path) || readFileSync(path, 'utf8') !== data[file]) writeFileSync(path, data[file])
  }
}
