// Replay the publication pin once per independent edit in one Node process.
// The unmodified file must pass first (in exports.mjs).
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import { assertPinned } from './exports.mjs'

const original = readFileSync('dist/catalogue.json', 'utf8')
function edited(edit) {
  const catalogue = JSON.parse(original)
  edit(catalogue)
  return Buffer.from(JSON.stringify(catalogue))
}

function corruption(field, edit) {
  test(field, () => {
    const bytes = edited(edit)
    assert.throws(() => assertPinned(bytes), /Catalogue content changed/)
  })
}

const facts = d => d.lawBook.facts
const work = d => facts(d).readings.find(r => r.document).document
const local = d => facts(d).readings.find(r => r.functorium).functorium[0]
const witness = d => facts(d).propositions.find(p => p.evidence.length).evidence[0]
const review = d => facts(d).propositions.flatMap(p => p.attributions)
  .find(([,a]) => a.review?.reasons.length)[1].review

for (const field of ['id', 'name', 'signature'])
  corruption(field, d => d.atlas.operations[0][field] = 'changed')
corruption('version', d => d.packages.base = 'changed')
corruption('term', d => d.lawBook.blocks[0].definitions[0].terms = [])
corruption('quotation', d => work(d).entries[0][1][0].quotationTextAt = 'changed')
corruption('unread target', d => facts(d).pending.pop())
corruption('attribution', d => facts(d).propositions[0].attributions.pop())
for (const form of ['raw', 'rendered', 'printed'])
  corruption(form, d => review(d)[form] = 'changed')
corruption('explanation', d => review(d).reasons.pop())
corruption('reference', d => work(d).pin.contents = 'changed')
corruption('authors', d => work(d).citation.authors.push('changed'))
corruption('location', d => work(d).entries[0][0].contents = 'changed')
corruption('generated trials', d => d.lawBook.trials.pop())
corruption('obligation', d => d.lawAssessment.pop())
corruption('hierarchy', d => delete d.hierarchy.projection.assessments['edge/Apply/Applicative'])
corruption('proposal rename', d => d.hierarchy.evidence.renames.pop())
corruption('date', d => local(d).date = '2000-01-01')
corruption('package set', d => d.nixpkgs = '0'.repeat(40))
corruption('baseline', d => d.hierarchy.evidence.previous.revision = 'changed')
corruption('observation', d => witness(d).shift())
corruption('scope', d => witness(d).pop())
corruption('interaction link', d => delete d.atlas.interactions[0].unit.section)
corruption('comparison', d => delete d.hierarchy.projection.changes['class/Phantom'])

// Object key order and operation enumeration are serializer choices.
test('equivalent encoding', () => assertPinned(edited(d => {
  d.atlas.operations = d.atlas.operations.reverse().map(op =>
    Object.fromEntries(Object.entries(op).reverse()))
})))
