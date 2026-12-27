import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { published } from '../publication.mjs'
import { semanticHash } from './semantic-hash.mjs'

assert.equal(semanticHash('dist/catalogue.json'), JSON.parse(readFileSync(published)).semantic,
  'Catalogue content changed')
