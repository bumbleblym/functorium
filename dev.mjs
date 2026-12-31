import { existsSync, readFileSync, watch } from 'node:fs'
import { createServer } from 'node:http'
import { extname } from 'node:path'
import { buildFrontend } from './build.mjs'
import { execFileSync } from 'node:child_process'

const clients = new Set()
const pages = ['PHILOSOPHY.md', 'LICENSE', 'THIRD_PARTY_NOTICES.txt']

function rebuild(refresh = false) {
  // A fresh module graph picks up edited routing and catalogue inputs.
  // CSS, artwork and markup edits need only the asset copy.
  if (refresh) execFileSync(process.execPath,['build.mjs'])
  else buildFrontend()
  for (const client of clients) client.write('data: reload\n\n')
}

let timer
let refresh = false
function schedule(publication = false) {
  refresh ||= publication
  clearTimeout(timer)
  timer = setTimeout(() => {
    try {
      rebuild(refresh)
      refresh = false
    } catch (error) {
      console.error(error.message)
    }
  }, 75)
}
watch('web', { recursive: true }, (_,file) => schedule(!file || /\.(js|json)$/.test(file)))
watch('published', () => schedule(true))
watch('.', (_, file) => {
  if (!file || pages.includes(file)) schedule()
})
rebuild(true)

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
