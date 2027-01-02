import { checkRequests } from './server.mjs'
import { suite } from './playwright.mjs'
import assert from 'node:assert/strict'
const group = process.argv[3]
assert.match(group, /^\w+$/)
const { default: test } = await import('./groups/' + group + '.mjs')
const requests = await suite(test, group)
checkRequests(requests)
console.log('Harness finished', process.argv[2], group)
