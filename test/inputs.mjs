// The manifest consists only of observed entry points. Ordinary imports
// come from the built modules, including JSON imports and re-exports.
import { readFileSync, writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { SourceTextModule } from 'node:vm'
import assert from 'node:assert/strict'

const read = file => readFileSync(file, 'utf8')
function edges(file) {
  const text = read(file)
  if (/\.m?js$/.test(file)) {
    const module = new SourceTextModule(text, {identifier:file})
    return module.moduleRequests.map(r => r.specifier).filter(s => !s.startsWith('node:'))
  }
  if (file.endsWith('.html')) {
    return Array.from(text.matchAll(/<(?:link|script|img)\b[^>]*?\b(?:href|src)=["']([\w.-]+)["']/gi), m => m[1])
  }
  if (file.endsWith('.css')) {
    return Array.from(text.matchAll(/url\(["']?(?:\.\/)?([\w.-]+)["']?\)/g), m => m[1])
  }
  return []
}

function closure(files) {
  const found = new Set(files)
  for (const file of found) {
    assert.match(file, /^(?:dist|test)\/(?:[\w-]+\/)*[\w.-]+$/)
    // The count observer is injected inline and resolves at the document URL.
    const base = file === "test/counts.mjs" ? "dist" : dirname(file)
    for (const path of edges(file)) found.add(join(base,path))
  }
  return [...found].sort()
}

// Keep only roots of the actual HTTP request graph. A module that is
// reached only by a dynamic import is a root too.
function roots(assets) {
  const covered = new Set()
  const entries = []
  for (const file of assets.sort()) {
    if (covered.has(file)) continue
    const imports = closure(['dist/'+file]).map(f => f.slice(5))
    for (const imported of imports) covered.add(imported)
    for (let i = entries.length-1; i>=0; i--) if (imports.includes(entries[i])) entries.splice(i,1)
    entries.push(file)
  }
  assert.deepEqual([...covered].sort(), assets)
  return entries
}

function inputs(group, pages) {
  const http = closure(pages.map(path => 'dist/'+path))
  const entry = group === 'native' ? ['test/native.mjs','test/browser.html'] :
    ['test/group.mjs','test/groups/'+group+'.mjs','test/counts.mjs']
  const files = closure([...entry,...http])
  return {files, requests:http.map(file => file.slice(5))}
}

const record = 'test/requests.json'
const groups = JSON.parse(read(record))
if (process.argv[2] === 'record') {
  const [, , , group, log] = process.argv
  const all = [...read(log).matchAll(/^Requested (.+)$/gm)]
  assert.equal(all.length,1,'Expected one completed group')
  const pages = roots(all[0][1].split(' '))
  groups[group] = pages
  const rows = Object.keys(groups).sort().map(key => '  '+JSON.stringify(key)+': '+JSON.stringify(groups[key]))
  writeFileSync(record, '{\n'+rows.join(',\n')+'\n}\n')
} else {
  process.stdout.write(JSON.stringify(Object.fromEntries(
    Object.entries(groups).map(([group, observed]) => [group,inputs(group,observed)]))))
}
