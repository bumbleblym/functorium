// Drive branded Chrome over its private DevTools pipe. Keep one fresh
// profile per run, with a separate incognito context for each window.
import { sandbox } from './sandbox.mjs'
import { spawn } from 'node:child_process'
import { once } from 'node:events'
import { mkdtemp, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

async function* replies(stream) {
  let tail = ''
  for await (const chunk of stream.setEncoding('utf8')) {
    const messages = (tail + chunk).split('\0')
    tail = messages.pop()
    for (const message of messages) {
      const packet = JSON.parse(message)
      if (packet.error) throw Error(JSON.stringify(packet.error))
      if (packet.id) yield packet
    }
  }
}

export function deadline(promise, ms, label) {
  let timer
  const timeout = new Promise((_, reject) => {
    timer = setTimeout(() => reject(Error('Timed out waiting for ' + label)), ms)
  })
  return Promise.race([promise, timeout]).finally(() => clearTimeout(timer))
}

export async function chrome(urls, visit, seconds, args = []) {
  const dir = await mkdtemp(join(tmpdir(), 'chrome-'))
  sandbox({args})
  if (!process.env.FUNCTORIUM_CHROME) throw Error('Missing locked Chrome')
  const browser = spawn(process.env.FUNCTORIUM_CHROME, [
    ...args, '--headless', '--no-first-run', '--user-data-dir=' + dir,
    '--remote-debugging-pipe', 'about:blank',
  ], {stdio: ['ignore', 'ignore', 'inherit', 'pipe', 'pipe']})
  const exit = once(browser, 'exit')
  const answers = replies(browser.stdio[4])
  let id = 0
  async function command(method, params = {}) {
    browser.stdio[3].write(JSON.stringify({id: ++id, method, params}) + '\0')
    const {value} = await answers.next()
    if (value?.id !== id) throw Error('Chrome closed its debugging pipe or replied out of order')
    return value.result
  }
  async function inspect() {
    for (const url of urls) {
      const {browserContextId} = await command('Target.createBrowserContext')
      await command('Target.createTarget', {url, newWindow: true, browserContextId})
    }
    await visit()
  }
  try {
    const gone = exit.then(status => { throw Error('Premature Chrome exit ' + status) })
    await deadline(Promise.race([gone, inspect()]), seconds*1000, 'Chrome')
  } finally {
    if (browser.kill()) {
      try { await deadline(exit, 10000, 'Chrome shutdown') }
      catch (error) { browser.kill('SIGKILL'); throw error }
    }
    await rm(dir, {recursive: true, force: true, maxRetries: 6})
  }
}

export async function post(req) {
  const chunks = []
  for await (const chunk of req) chunks.push(chunk)
  return Buffer.concat(chunks).toString()
}
