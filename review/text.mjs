// A line is a fact addressed by a typed key. Array order inside a fact
// (application, a tuple, a derivation) is meaningful. Row order is not.
import assert from 'node:assert/strict'

export const json = value => JSON.stringify(value, (_, x) =>
  x && typeof x === 'object' && !Array.isArray(x)
    ? Object.fromEntries(Object.keys(x).sort().map(k => [k, x[k]])) : x)

export function render(facts) {
  return facts.map(([key, value]) => json(key) + '\t' + json(value) + '\n').sort().join('')
}

export function parse(text) {
  const seen = new Set()
  if (!text) return []
  assert(text.endsWith('\n'), 'Truncated review')
  return text.slice(0,-1).split('\n').map(line => {
    const fields = line.split('\t')
    assert.equal(fields.length, 2)
    const [key, value] = fields.map(field => JSON.parse(field))
    assert(Array.isArray(key) && key.length && !seen.has(json(key)), 'Invalid or duplicate fact ' + fields[0])
    seen.add(json(key))
    return [key, value]
  })
}

export function checked(facts, print = render) {
  const text = print(facts)
  const decoded = parse(text)
  const byId = rows => new Map(rows.map(([key,value]) => [json(key), value]))
  assert.equal(decoded.length, facts.length, 'Omitted fact')
  assert.deepStrictEqual(byId(decoded), byId(facts), 'Review did not preserve the facts')
  return text
}
