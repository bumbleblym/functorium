import assert from 'node:assert/strict'

export async function freshDocument(page, url) {
  // A fragment-only navigation returns no response.
  assert((await page.goto(url))?.ok(), url)
}

export async function reject(check, ...args) {
  await assert.rejects(
    async () => check(...args),
    assert.AssertionError,
    `${check.name} missed an injected regression`,
  )
}

export function ordered(actual, expected) {
  assert(expected.length > 0 && expected.every(Boolean))
  assert.deepEqual(actual, expected)
}
