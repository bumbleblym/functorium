// Read the visible sentences independently of the domain and evidence renderers.
import assert from 'node:assert/strict'
import * as words from '../dist/markup.js'

const domain={carrier:'Maybe',bound:1,positionLimit:2}
const one=words.shapeRow({domain,cases:1,samples:1}).replace(/<[^>]+>/g,'')
assert.equal(one,'For Maybe the test covers 1 shape. Each input has at most 2 input positions. The results agree in 1 case. The test includes 1 sampled input.')
const failed=words.shapeRow({domain:{...domain,bound:2},cases:2,difference:'shape',failure:'example'})
assert.match(failed,/all 2 shapes\./)
assert.match(failed,/The test found a difference in shape across 2 cases\./)
assert.doesNotMatch(failed,/results agree/)
assert.equal(words.evidenceText(1,['[]']),'The checks passed for 1 carrier and failed for [].')
assert.equal(words.evidenceText(36,['Maybe','[]']),'The checks passed for 36 carriers and failed for Maybe and [].')
assert.equal(words.evidenceText(0,['[]']),'The checks failed for [].')
assert.equal(words.evidenceText(0,[]),'No carrier was tested.')
assert.equal(words.evidenceText(3,[]),'The checks passed for 3 carriers.')

// Explain the technical adjective without calling an operation “the point”.
assert.equal(words.numerals('Use the point-free equality.'),'Use the equality without explicit arguments.')
assert.equal(words.numerals('In one direction only.'),'In 1 direction only.')
