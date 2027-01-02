import { createServer } from 'node:http'
import { once } from 'node:events'
import { readFileSync } from 'node:fs'

export const types = { html: 'text/html', js: 'text/javascript', json: 'application/json',
  css: 'text/css', svg: 'image/svg+xml' }

export function checkRequests(requests) {
  const actual = [...requests].sort()
  console.log('Requested', actual.join(' '))
  if (process.env.FUNCTORIUM_REQUESTS && JSON.stringify(actual) !== process.env.FUNCTORIUM_REQUESTS)
    throw Error('Request set changed, expected ' + process.env.FUNCTORIUM_REQUESTS)
}

export async function withSite(visit, { transform, errors = [], requests = new Set(), handle } = {}) {
  const server = createServer(async (req, res) => {
    const path = new URL(req.url, 'http://localhost').pathname.slice(1) || 'index.html'
    try {
      if (handle && await handle(req, res, path)) return
      if (!/^[\w.-]+$/.test(path)) throw Error('Invalid asset ' + path)
      if (process.env.FUNCTORIUM_REQUESTS && !JSON.parse(process.env.FUNCTORIUM_REQUESTS).includes(path))
        throw Error('Undeclared request ' + path)
      requests.add(path)
      const body = readFileSync('dist/' + path)
      const ext = path.split('.').at(-1)
      res.setHeader('Content-Type', (types[ext] ?? 'text/plain') + '; charset=utf-8')
      res.end(transform ? transform(path, body) : body)
    } catch (error) {
      errors.push(error)
      res.writeHead(404).end()
    }
  })
  server.listen(0, '127.0.0.1')
  await once(server, 'listening')
  try {
    const result = await visit('http://127.0.0.1:' + server.address().port + '/')
    if (errors.length) throw new AggregateError(errors.map(e => e instanceof Error ? e : Error(e)), 'Browser errors')
    return result
  } finally {
    server.close()
    server.closeAllConnections()
  }
}
