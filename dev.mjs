import { createHash } from 'node:crypto'
import { existsSync, readdirSync, readFileSync, watch } from 'node:fs'
import { createServer } from 'node:http'
import { extname } from 'node:path'
import { buildFrontend, generateData } from './build.mjs'

const clients = new Set()
const metadata = ['functorium.cabal', 'cabal.project', 'cabal.project.local', 'cabal.project.freeze']
const notices = ['LICENSE', 'THIRD_PARTY_NOTICES.txt']

// Editors may replace files atomically or emit several notifications per save.
function fingerprint() {
  const hash = createHash('sha256')
  for (const file of metadata.filter(existsSync).concat(
    ['src', 'app'].flatMap((dir) =>
      readdirSync(dir, { recursive: true })
        .filter((file) => file.endsWith('.hs'))
        .sort()
        .map((file) => dir + '/' + file),
    ),
  ))
    hash.update(file).update('\0').update(readFileSync(file)).update('\0')
  return hash.digest('hex')
}

let generated
function rebuild() {
  const inputs = fingerprint()
  if (generated !== inputs) {
    console.log('Generating catalogue')
    generateData()
    generated = inputs
  }
  buildFrontend()
  for (const client of clients) client.write('data: reload\n\n')
}

let timer
function schedule() {
  clearTimeout(timer)
  timer = setTimeout(() => {
    try {
      rebuild()
    } catch (error) {
      console.error(error.message)
    }
  }, 75)
}
for (const dir of ['src', 'app', 'web']) watch(dir, { recursive: true }, schedule)
watch('.', (_, file) => {
  if (!file || metadata.includes(file) || notices.includes(file)) schedule()
})
rebuild()

const reload = "<script>new EventSource('/events').onmessage = () => location.reload()</script>"
const types = {
  '.js': 'text/javascript',
  '.css': 'text/css',
  '.html': 'text/html',
  '.svg': 'image/svg+xml',
  '.json': 'application/json',
}
const server = createServer((req, res) => {
  const path = req.url.split('?')[0]
  res.setHeader('Cache-Control', 'no-store')
  if (path === '/events') {
    res.writeHead(200, { 'Content-Type': 'text/event-stream' })
    res.write(': connected\n\n')
    clients.add(res)
    res.on('close', () => clients.delete(res))
    return
  }
  const file = path === '/' ? 'index.html' : path.slice(1)
  if (!/^[\w-]+(?:\.[\w-]+)?$/.test(file) || !existsSync('dist/' + file)) {
    res.writeHead(404).end()
    return
  }
  const body = readFileSync('dist/' + file)
  res.setHeader('Content-Type', (types[extname(file)] || 'text/plain') + '; charset=utf-8')
  res.end(file.endsWith('.html') ? body.toString().replace('</body>', reload + '</body>') : body)
})
server.listen(Number(process.env.PORT ?? 8000), '127.0.0.1', () => {
  console.log('Watching http://127.0.0.1:' + server.address().port + '/')
})
