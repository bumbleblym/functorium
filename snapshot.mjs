import { createHash } from 'node:crypto'
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { gunzipSync } from 'node:zlib'

export const files = ['catalogue.json', 'operations.json', 'guide.json', 'comparisons.json']
export const sha256 = bytes => createHash('sha256').update(bytes).digest('hex')
export const frontendOnly = process.env.FUNCTORIUM_FRONTEND_ONLY === '1'
export const published = 'published/export.json'

// Only the explicit downloaded-snapshot mode accepts caller-supplied JSON.
export function installSnapshot() {
  if (frontendOnly) {
    const missing = files.map(file => 'dist/' + file).filter(file => !existsSync(file))
    if (missing.length) throw new Error('Missing ' + missing.join(', '))
    return
  }
  const pin = JSON.parse(readFileSync(published))
  const bytes = readFileSync('published/export.json.gz')
  if (sha256(bytes) !== pin.sha256) throw new Error('Published export SHA-256 mismatch')
  const data = JSON.parse(gunzipSync(bytes))
  if (files.some(file => typeof data[file] !== 'string')) throw new Error('Incomplete export')
  mkdirSync('dist', { recursive: true })
  for (const file of files) {
    const path = 'dist/' + file
    if (!existsSync(path) || readFileSync(path, 'utf8') !== data[file]) writeFileSync(path, data[file])
  }
}
