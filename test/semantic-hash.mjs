// Object field order and indentation may change across encoders. Array order matters.
import { createHash } from 'node:crypto'
import { readFileSync } from 'node:fs'

function canonical(_key, value) {
  if (value === null || typeof value !== 'object' || Array.isArray(value)) return value
  return Object.fromEntries(Object.keys(value).sort().map(key => [key, value[key]]))
}

const catalogue = JSON.parse(readFileSync(process.argv[2], 'utf8'))
console.log(createHash('sha256').update(JSON.stringify(catalogue, canonical)).digest('hex'))
